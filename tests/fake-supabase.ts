import type { SupabaseClient } from '@supabase/supabase-js';

type Row = Record<string, unknown>;
type Result = { data: unknown; error: { message: string; code?: string } | null };

export interface FakeOptions {
  /** Inject errors: key is `${table}.insert`, `${table}.update` or `${table}.delete`. */
  failures?: Record<string, { message: string; code?: string }>;
  /** Stand-ins for supabase.rpc(name, args). */
  rpc?: Record<string, (args: unknown) => Result | Promise<Result>>;
}

let idCounter = 0;

/**
 * Minimal in-memory stand-in for the Supabase query builder. Reads (select/eq/is/gte/neq/
 * order/limit) are what lib/plan-period.ts uses; insert/update/delete mutate the `tables`
 * object you pass in, so tests can inspect it afterwards. Not a database: no RLS, no
 * constraints, no transactions.
 */
export function fakeSupabase(tables: Record<string, Row[]>, options: FakeOptions = {}): SupabaseClient {
  const from = (table: string) => {
    if (!tables[table]) tables[table] = [];
    type Op = 'select' | 'insert' | 'update' | 'delete';
    let op: Op = 'select';
    let payload: Row | Row[] | null = null;
    let wantRows = false;
    const filters: ((r: Row) => boolean)[] = [];
    const orders: { col: string; asc: boolean }[] = [];
    let limitN: number | null = null;

    const matches = () => tables[table].filter((r) => filters.every((f) => f(r)));

    const run = (): Result => {
      const failure = options.failures?.[`${table}.${op}`];
      if (failure && op !== 'select') return { data: null, error: failure };
      if (op === 'insert') {
        const inserted = (Array.isArray(payload) ? payload : [payload as Row]).map((r) => ({
          id: `fake-${++idCounter}`,
          created_at: new Date().toISOString(),
          ...r,
        }));
        tables[table].push(...inserted);
        return { data: wantRows ? inserted : null, error: null };
      }
      if (op === 'update') {
        const hit = matches();
        hit.forEach((r) => Object.assign(r, payload));
        return { data: wantRows ? hit : null, error: null };
      }
      if (op === 'delete') {
        const hit = new Set(matches());
        tables[table] = tables[table].filter((r) => !hit.has(r));
        return { data: null, error: null };
      }
      let rows = matches();
      for (const { col, asc } of [...orders].reverse()) {
        rows = [...rows].sort((a, b) => {
          const x = String(a[col] ?? '');
          const y = String(b[col] ?? '');
          return (x < y ? -1 : x > y ? 1 : 0) * (asc ? 1 : -1);
        });
      }
      if (limitN != null) rows = rows.slice(0, limitN);
      return { data: rows, error: null };
    };

    const builder = {
      select: () => {
        if (op === 'select') op = 'select';
        wantRows = true;
        return builder;
      },
      insert: (row: Row | Row[]) => {
        op = 'insert';
        payload = row;
        return builder;
      },
      update: (values: Row) => {
        op = 'update';
        payload = values;
        return builder;
      },
      delete: () => {
        op = 'delete';
        return builder;
      },
      eq: (col: string, val: unknown) => {
        filters.push((r) => r[col] === val);
        return builder;
      },
      neq: (col: string, val: unknown) => {
        filters.push((r) => r[col] !== val);
        return builder;
      },
      is: (col: string, val: unknown) => {
        filters.push((r) => (r[col] ?? null) === val);
        return builder;
      },
      gte: (col: string, val: unknown) => {
        filters.push((r) => String(r[col] ?? '') >= String(val));
        return builder;
      },
      order: (col: string, opts?: { ascending?: boolean }) => {
        orders.push({ col, asc: opts?.ascending !== false });
        return builder;
      },
      limit: (n: number) => {
        limitN = n;
        return builder;
      },
      maybeSingle: async () => {
        const res = run();
        return { data: (res.data as Row[] | null)?.[0] ?? null, error: res.error };
      },
      single: async () => {
        const res = run();
        const row = (res.data as Row[] | null)?.[0];
        return row ? { data: row, error: null } : { data: null, error: res.error ?? { message: 'no rows' } };
      },
      then: (resolve: (v: Result) => unknown) => resolve(run()),
    };
    return builder;
  };

  const rpc = async (name: string, args: unknown): Promise<Result> => {
    const handler = options.rpc?.[name];
    if (!handler) return { data: null, error: { message: `rpc ${name} not faked` } };
    return handler(args);
  };

  return { from, rpc } as unknown as SupabaseClient;
}
