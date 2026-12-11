// A small supabase-js look-alike that runs against the PGlite copy of the production schema
// (tests/sql/helpers/prod-db.ts). It lets the real API route handlers run end to end in tests:
// the routes call `supabaseAdmin.from('bookings').select(...)...` and get real rows back, with
// real constraints, triggers and RLS (for user clients), instead of hand-written fake rows.
//
// Scope: only what the routes and services under test use. It is not a PostgREST clone:
//   from(t).select(cols[, {count, head}]) with embedded to-one relations
//     (`classes!inner(a, b)` and `alias:fk_column (a, b)`), .insert, .update, .upsert, .delete,
//   .eq .neq .in .is .gte .lte .gt .lt .order .range .limit .single .maybeSingle, and .rpc().
// `asService()` behaves like the service-role key (bypasses RLS); `asAuthenticated(uid)` behaves
// like a signed-in browser client (RLS applies).
import type { PGlite } from '@electric-sql/pglite';
import { asOwner, asService, asUser } from '../../sql/helpers/prod-db';

type Json = Record<string, unknown>;
type DbError = { message: string; code?: string; details?: string; hint?: string };
type Result = { data: unknown; error: DbError | null; count?: number | null };

type Actor = { kind: 'service' } | { kind: 'user'; uid: string | null; tenantId?: string | null };

const queues = new WeakMap<PGlite, Promise<unknown>>();

/** One statement at a time per database: the role switch, the query and the reset must not interleave. */
function serialized<T>(db: PGlite, fn: () => Promise<T>): Promise<T> {
  const prev = queues.get(db) ?? Promise.resolve();
  const next = prev.then(fn, fn);
  queues.set(db, next.catch(() => undefined));
  return next;
}

/** Waits for queries still queued after a route gave up early (e.g. Promise.all rejected), so they cannot leak into the next test. */
export async function settled(db: PGlite) {
  await (queues.get(db) ?? Promise.resolve());
}

const PARSERS = {
  1184: (v: string) => new Date(v).toISOString(), // timestamptz
  1114: (v: string) => v, // timestamp
  1700: (v: string) => Number(v), // numeric (PostgREST returns JSON numbers)
};

const q = (ident: string) => `"${ident.replace(/"/g, '""')}"`;

function splitTop(input: string): string[] {
  const parts: string[] = [];
  let depth = 0;
  let cur = '';
  for (const ch of input) {
    if (ch === '(') depth++;
    if (ch === ')') depth--;
    if (ch === ',' && depth === 0) {
      parts.push(cur.trim());
      cur = '';
    } else cur += ch;
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts;
}

interface Embed {
  alias: string;
  table: string;
  inner: boolean;
  fkColumn: string | null; // column on the base table, when written as alias:column
  cols: string[];
}
interface SelectSpec {
  cols: string[];
  embeds: Embed[];
}

function parseSelect(select: string): SelectSpec {
  const cols: string[] = [];
  const embeds: Embed[] = [];
  for (const item of splitTop(select)) {
    const m = /^(?:(\w+):)?(\w+)(!inner)?\s*\(([^)]*)\)$/.exec(item);
    if (m) {
      const [, aliasPart, name, inner, inside] = m;
      // `profiles:user_id (…)` = table `profiles` through the base column `user_id`;
      // `classes!inner(…)` / `classes(…)` = table `classes`, foreign key looked up in the catalog.
      const isFkAlias = Boolean(aliasPart) && !inner;
      embeds.push({
        alias: isFkAlias ? aliasPart! : name,
        table: isFkAlias ? aliasPart! : name,
        inner: Boolean(inner),
        fkColumn: isFkAlias ? name : null,
        cols: inside.split(',').map((c) => c.trim()).filter(Boolean),
      });
    } else {
      cols.push(item);
    }
  }
  return { cols, embeds };
}

async function findJoin(db: PGlite, base: string, embed: Embed): Promise<string> {
  if (embed.fkColumn) return `${q('e_' + embed.alias)}.id = b.${q(embed.fkColumn)}`;
  const { rows } = await db.query<{ child: string; parent: string; ccol: string; pcol: string }>(
    `select c.conrelid::regclass::text child, c.confrelid::regclass::text parent,
            (select attname from pg_attribute where attrelid = c.conrelid and attnum = c.conkey[1]) ccol,
            (select attname from pg_attribute where attrelid = c.confrelid and attnum = c.confkey[1]) pcol
       from pg_constraint c
      where c.contype = 'f' and c.connamespace = 'public'::regnamespace
        and ((c.conrelid = $1::regclass and c.confrelid = $2::regclass) or (c.conrelid = $2::regclass and c.confrelid = $1::regclass))`,
    [`public.${base}`, `public.${embed.table}`],
  );
  const fk = rows[0];
  if (!fk) throw new Error(`pg-supabase: no foreign key between ${base} and ${embed.table}`);
  const baseIsChild = fk.child.replace(/^public\./, '') === base;
  return baseIsChild
    ? `${q('e_' + embed.alias)}.${q(fk.pcol)} = b.${q(fk.ccol)}`
    : `${q('e_' + embed.alias)}.${q(fk.ccol)} = b.${q(fk.pcol)}`;
}

class Query implements PromiseLike<Result> {
  private op: 'select' | 'insert' | 'update' | 'delete' | 'upsert' = 'select';
  private selectStr = '*';
  private payload: Json | Json[] | null = null;
  private conflict: { onConflict?: string; ignoreDuplicates?: boolean } = {};
  private filters: { col: string; sql: (ref: string, add: (v: unknown) => string) => string }[] = [];
  private orders: { col: string; asc: boolean }[] = [];
  private lim: number | null = null;
  private off = 0;
  private count = false;
  private head = false;
  private cardinality: 'many' | 'single' | 'maybe' = 'many';
  private selected = false;

  constructor(private db: PGlite, private actor: Actor, private table: string) {}

  select(cols = '*', opts?: { count?: 'exact'; head?: boolean }) {
    this.selectStr = cols;
    this.selected = true;
    this.count = Boolean(opts?.count);
    this.head = Boolean(opts?.head);
    return this;
  }
  insert(row: Json | Json[]) { this.op = 'insert'; this.payload = row; return this; }
  update(values: Json) { this.op = 'update'; this.payload = values; return this; }
  upsert(row: Json | Json[], opts: { onConflict?: string; ignoreDuplicates?: boolean } = {}) {
    this.op = 'upsert'; this.payload = row; this.conflict = opts; return this;
  }
  delete() { this.op = 'delete'; return this; }

  private add(col: string, sql: (ref: string, add: (v: unknown) => string) => string) {
    this.filters.push({ col, sql });
    return this;
  }
  eq(col: string, val: unknown) { return this.add(col, (r, p) => `${r} = ${p(val)}`); }
  neq(col: string, val: unknown) { return this.add(col, (r, p) => `${r} is distinct from ${p(val)}`); }
  gt(col: string, val: unknown) { return this.add(col, (r, p) => `${r} > ${p(val)}`); }
  gte(col: string, val: unknown) { return this.add(col, (r, p) => `${r} >= ${p(val)}`); }
  lt(col: string, val: unknown) { return this.add(col, (r, p) => `${r} < ${p(val)}`); }
  lte(col: string, val: unknown) { return this.add(col, (r, p) => `${r} <= ${p(val)}`); }
  is(col: string, val: unknown) { return this.add(col, (r) => `${r} is ${val === null ? 'null' : String(val)}`); }
  in(col: string, vals: unknown[]) {
    return this.add(col, (r, p) => (vals.length ? `${r} in (${vals.map((v) => p(v)).join(', ')})` : 'false'));
  }
  order(col: string, opts?: { ascending?: boolean }) { this.orders.push({ col, asc: opts?.ascending !== false }); return this; }
  limit(n: number) { this.lim = n; return this; }
  range(from: number, to: number) { this.off = from; this.lim = to - from + 1; return this; }
  single() { this.cardinality = 'single'; return this; }
  maybeSingle() { this.cardinality = 'maybe'; return this; }

  then<R1 = Result, R2 = never>(
    onfulfilled?: ((value: Result) => R1 | PromiseLike<R1>) | null,
    onrejected?: ((reason: unknown) => R2 | PromiseLike<R2>) | null,
  ): PromiseLike<R1 | R2> {
    return this.execute().then(onfulfilled, onrejected);
  }

  private async execute(): Promise<Result> {
    return serialized(this.db, async () => {
      if (this.actor.kind === 'service') await asService(this.db);
      else await asUser(this.db, this.actor.uid, this.actor.tenantId);
      try {
        return await this.run();
      } catch (e) {
        const err = e as { message?: string; code?: string; detail?: string; hint?: string };
        return { data: null, error: { message: err.message ?? String(e), code: err.code, details: err.detail, hint: err.hint } };
      } finally {
        await asOwner(this.db);
      }
    });
  }

  private async run(): Promise<Result> {
    const params: unknown[] = [];
    const add = (v: unknown) => {
      params.push(v !== null && typeof v === 'object' && !(v instanceof Date) ? JSON.stringify(v) : v);
      return `$${params.length}`;
    };
    const base = `public.${q(this.table)}`;
    const spec = parseSelect(this.selectStr);

    if (this.op === 'select') {
      return this.shape(await this.selectRows(spec, base, add, params), this.count ? await this.countRows(base, spec) : null);
    }

    // Writes: build the statement, then return the requested columns for the affected rows.
    let sql: string;
    if (this.op === 'insert' || this.op === 'upsert') {
      const rows = Array.isArray(this.payload) ? this.payload : [this.payload as Json];
      const cols = [...new Set(rows.flatMap((r) => Object.keys(r)))];
      const values = rows.map((r) => `(${cols.map((c) => (r[c] === undefined ? 'default' : add(r[c]))).join(', ')})`).join(', ');
      sql = `insert into ${base} (${cols.map(q).join(', ')}) values ${values}`;
      if (this.op === 'upsert') {
        const target = this.conflict.onConflict ? `(${this.conflict.onConflict.split(',').map((c) => q(c.trim())).join(', ')})` : '';
        sql += this.conflict.ignoreDuplicates
          ? ` on conflict ${target} do nothing`
          : ` on conflict ${target} do update set ${cols.map((c) => `${q(c)} = excluded.${q(c)}`).join(', ')}`;
      }
    } else if (this.op === 'update') {
      const set = Object.entries(this.payload as Json).map(([c, v]) => `${q(c)} = ${add(v)}`).join(', ');
      sql = `update ${base} as b set ${set}${this.where('b', add)}`;
    } else {
      sql = `delete from ${base} as b${this.where('b', add)}`;
    }

    if (!this.selected) {
      await this.db.query(sql, params, { parsers: PARSERS });
      return { data: null, error: null };
    }
    const returning = this.op === 'insert' || this.op === 'upsert' ? 'returning *' : 'returning b.*';
    const { rows } = await this.db.query<Json>(`${sql} ${returning}`, params, { parsers: PARSERS });
    if (spec.embeds.length === 0) {
      const wanted = spec.cols.length && !spec.cols.includes('*') ? spec.cols : null;
      return this.shape(wanted ? rows.map((r) => Object.fromEntries(wanted.map((c) => [c, r[c]]))) : rows, null);
    }
    // Embedded columns on a write: re-read the affected rows by id.
    const ids = rows.map((r) => r.id);
    const reread = new Query(this.db, { kind: 'service' }, this.table).select(this.selectStr).in('id', ids);
    const res = await reread.run();
    return this.shape((res.data as Json[]) ?? [], null);
  }

  private where(ref: string, add: (v: unknown) => string, embedAliases: Set<string> = new Set()) {
    const parts = this.filters.map(({ col, sql }) => {
      const [head, tail] = col.includes('.') ? col.split('.') : [null, col];
      const target = head && embedAliases.has(head) ? `${q('e_' + head)}.${q(tail)}` : `${ref}.${q(tail)}`;
      return sql(target, add);
    });
    return parts.length ? ` where ${parts.join(' and ')}` : '';
  }

  private async selectRows(spec: SelectSpec, base: string, add: (v: unknown) => string, params: unknown[]): Promise<Json[]> {
    const aliases = new Set(spec.embeds.map((e) => e.alias));
    const baseCols = spec.cols.length === 0 || spec.cols.includes('*') ? ['b.*'] : spec.cols.map((c) => `b.${q(c)}`);
    const embedCols: string[] = [];
    const joins: string[] = [];
    for (const e of spec.embeds) {
      const on = await findJoin(this.db, this.table, e);
      joins.push(`${e.inner ? 'inner' : 'left'} join public.${q(e.table)} ${q('e_' + e.alias)} on ${on}`);
      const obj = e.cols.map((c) => `'${c}', ${q('e_' + e.alias)}.${q(c)}`).join(', ');
      embedCols.push(`case when ${q('e_' + e.alias)}.id is null then null else jsonb_build_object(${obj}) end as ${q(e.alias)}`);
    }
    let sql = `select ${[...baseCols, ...embedCols].join(', ')} from ${base} b ${joins.join(' ')}${this.where('b', add, aliases)}`;
    if (this.orders.length) sql += ` order by ${this.orders.map((o) => `b.${q(o.col)} ${o.asc ? 'asc' : 'desc'}`).join(', ')}`;
    if (this.lim != null) sql += ` limit ${this.lim}`;
    if (this.off) sql += ` offset ${this.off}`;
    void params;
    const { rows } = await this.db.query<Json>(sql, params, { parsers: PARSERS });
    return rows;
  }

  private async countRows(base: string, spec: SelectSpec): Promise<number> {
    const params: unknown[] = [];
    const add = (v: unknown) => { params.push(v); return `$${params.length}`; };
    const aliases = new Set(spec.embeds.map((e) => e.alias));
    const { rows } = await this.db.query<{ n: number }>(`select count(*)::int n from ${base} b${this.where('b', add, aliases)}`, params);
    return rows[0].n;
  }

  private shape(rows: Json[], count: number | null): Result {
    if (this.head) return { data: null, error: null, count };
    if (this.cardinality === 'many') return { data: rows, error: null, count };
    if (rows.length === 1) return { data: rows[0], error: null, count };
    if (rows.length === 0 && this.cardinality === 'maybe') return { data: null, error: null, count };
    return {
      data: null,
      error: { code: 'PGRST116', message: `JSON object requested, multiple (or no) rows returned (${rows.length})` },
      count,
    };
  }
}

export type PgSupabase = {
  from: (table: string) => Query;
  rpc: (fn: string, args?: Json) => PromiseLike<Result>;
  auth: { getUser: () => Promise<{ data: { user: { id: string } | null }; error: null }> };
};

function makeClient(db: PGlite, actor: Actor): PgSupabase {
  return {
    from: (table) => new Query(db, actor, table),
    rpc: (fn, args = {}) => ({
      then(onfulfilled, onrejected) {
        const run = serialized(db, async (): Promise<Result> => {
          if (actor.kind === 'service') await asService(db);
          else await asUser(db, actor.uid, actor.tenantId);
          try {
            const params: unknown[] = [];
            const named = Object.entries(args).map(([k, v]) => {
              params.push(v !== null && typeof v === 'object' ? JSON.stringify(v) : v);
              return `${k} => $${params.length}`;
            });
            const { rows } = await db.query<{ r: unknown }>(`select to_jsonb(public.${q(fn)}(${named.join(', ')})) as r`, params, { parsers: PARSERS });
            return { data: rows[0]?.r ?? null, error: null };
          } catch (e) {
            const err = e as { message?: string; code?: string };
            return { data: null, error: { message: err.message ?? String(e), code: err.code } };
          } finally {
            await asOwner(db);
          }
        });
        return run.then(onfulfilled, onrejected);
      },
    }),
    auth: { getUser: async () => ({ data: { user: actor.kind === 'user' && actor.uid ? { id: actor.uid } : null }, error: null }) },
  };
}

/** Service-role client: bypasses RLS, like `supabaseAdmin` in the routes. */
export const serviceClient = (db: PGlite) => makeClient(db, { kind: 'service' });
/** Signed-in client: RLS applies, like the browser client in `lib/supabase.ts`. */
export const userClient = (db: PGlite, uid: string | null, tenantId?: string | null) =>
  makeClient(db, { kind: 'user', uid, tenantId });
