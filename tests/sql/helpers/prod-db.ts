// Loads the production schema snapshot (supabase/snapshots/prod-2026-11-30/schema.sql) into an
// in-process Postgres (PGlite) so tests can exercise the real tables, RLS policies, triggers and
// functions. It never connects to Supabase. See tests/sql/README.md for what is stubbed and skipped.
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { uuid_ossp } from '@electric-sql/pglite/contrib/uuid_ossp';

const SNAPSHOT = new URL('../../../supabase/snapshots/prod-2026-11-30/schema.sql', import.meta.url);

// Stand-ins for the parts of Supabase that are not in the snapshot.
const SUPABASE_STUBS = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create schema extensions;
  -- pg_net and Supabase Vault are not available in PGlite. The notification outbox trigger reads a secret
  -- from vault and posts through net.http_post; both are stubbed, and every "HTTP" call is recorded.
  create schema vault;
  create table vault.decrypted_secrets (name text, decrypted_secret text);
  create schema net;
  create table net.calls (url text, body jsonb, headers jsonb);
  create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000)
    returns bigint language plpgsql as $$ begin insert into net.calls values (url, body, headers); return 1; end $$;
  create table auth.users (
    id uuid primary key,
    email text,
    raw_user_meta_data jsonb not null default '{}',
    raw_app_meta_data jsonb not null default '{}'
  );
  -- Same lookup order as Supabase: the combined claims JSON first, then the per-claim GUC.
  create function auth.jwt() returns jsonb language sql stable as $$
    select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
  $$;
  create function auth.uid() returns uuid language sql stable as $$
    select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                    (auth.jwt() ->> 'sub'))::uuid
  $$;
  create function auth.role() returns text language sql stable as $$
    select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), auth.jwt() ->> 'role')
  $$;
`;

// Statements that cannot or need not run in PGlite (managed Supabase objects, extensions PGlite lacks).
const SKIP = [
  /^CREATE EXTENSION IF NOT EXISTS (pg_cron|pg_net|pg_stat_statements|supabase_vault|plpgsql)\b/i,
  /\bstorage\./i,
  /\bON\s+storage\b/i,
  /^COMMENT ON EXTENSION/i,
];

export type LoadReport = { total: number; applied: number; skipped: number; failed: { sql: string; error: string }[] };

/** Splits SQL into statements, honouring $tag$ dollar quotes, '' strings and comments. */
export function splitStatements(sql: string): string[] {
  const out: string[] = [];
  let cur = '';
  let i = 0;
  const n = sql.length;
  while (i < n) {
    const c = sql[i];
    const two = sql.slice(i, i + 2);
    if (two === '--') {
      const j = sql.indexOf('\n', i);
      const end = j === -1 ? n : j;
      i = end;
      continue;
    }
    if (two === '/*') {
      const j = sql.indexOf('*/', i + 2);
      i = j === -1 ? n : j + 2;
      continue;
    }
    if (c === "'") {
      let j = i + 1;
      while (j < n) {
        if (sql[j] === "'" && sql[j + 1] === "'") j += 2;
        else if (sql[j] === "'") break;
        else j++;
      }
      cur += sql.slice(i, j + 1);
      i = j + 1;
      continue;
    }
    if (c === '$') {
      const m = /^\$[A-Za-z_]*\$/.exec(sql.slice(i, i + 64));
      if (m) {
        const tag = m[0];
        const j = sql.indexOf(tag, i + tag.length);
        const end = j === -1 ? n : j + tag.length;
        cur += sql.slice(i, end);
        i = end;
        continue;
      }
    }
    if (c === ';') {
      if (cur.trim()) out.push(cur.trim());
      cur = '';
      i++;
      continue;
    }
    cur += c;
    i++;
  }
  if (cur.trim()) out.push(cur.trim());
  return out;
}

export type ProdDb = PGlite & { report: LoadReport };

/** A fresh PGlite with the production snapshot loaded. Takes a few seconds; call it once per test file. */
export async function loadProdDb(): Promise<ProdDb> {
  const db = new PGlite({ extensions: { pgcrypto, uuid_ossp } }) as ProdDb;
  await db.exec(SUPABASE_STUBS);
  // The snapshot is a catalog dump, not a dependency-ordered migration: skip body validation and retry
  // statements whose dependencies appear later in the file until a pass makes no progress.
  await db.exec('set check_function_bodies = off');

  const statements = splitStatements(readFileSync(SNAPSHOT, 'utf8'));
  const report: LoadReport = { total: statements.length, applied: 0, skipped: 0, failed: [] };
  let pending: { stmt: string; error?: string }[] = [];
  for (const stmt of statements) {
    if (SKIP.some((re) => re.test(stmt))) report.skipped++;
    else pending.push({ stmt });
  }
  for (let pass = 0; pass < 6 && pending.length; pass++) {
    const next: typeof pending = [];
    for (const item of pending) {
      try {
        await db.exec(item.stmt);
        report.applied++;
      } catch (e) {
        next.push({ stmt: item.stmt, error: (e as Error).message });
      }
    }
    const progressed = next.length < pending.length;
    pending = next;
    if (!progressed) break;
  }
  report.failed = pending.map((p) => ({ sql: p.stmt.slice(0, 160).replace(/\s+/g, ' '), error: p.error! }));

  // Supabase's default privileges: API roles can use the schemas and reach every table; RLS decides the rest.
  await db.exec(`
    grant usage on schema public, private, auth to anon, authenticated, service_role;
    grant all on all tables in schema public to anon, authenticated, service_role;
    grant all on all sequences in schema public to anon, authenticated, service_role;
    grant select on auth.users to service_role;
  `);
  db.report = report;
  return db;
}

type Claims = { sub?: string; role?: string; tenant_id?: string | null };

/** Run as an API caller. `null` = anon. The next call to `asSuperuser` goes back to the owner role. */
export async function asUser(db: PGlite, uid: string | null, tenantId?: string | null) {
  await db.exec('reset role');
  const claims: Claims = uid ? { sub: uid, role: 'authenticated' } : { role: 'anon' };
  const json = JSON.stringify({ ...claims, app_metadata: tenantId ? { tenant_id: tenantId } : {} });
  await db.query(`select set_config('request.jwt.claims', $1, false), set_config('request.jwt.claim.sub', $2, false), set_config('request.jwt.claim.role', $3, false)`, [json, uid ?? '', claims.role!]);
  await db.exec(`set role ${uid ? 'authenticated' : 'anon'}`);
}

export async function asService(db: PGlite) {
  await db.exec('reset role');
  await db.query(`select set_config('request.jwt.claims', $1, false), set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', 'service_role', false)`, [JSON.stringify({ role: 'service_role' })]);
  await db.exec('set role service_role');
}

/** Back to the database owner (bypasses RLS, no JWT). Use for seeding and for asserting final state. */
export async function asOwner(db: PGlite) {
  await db.exec('reset role');
  await db.query(`select set_config('request.jwt.claims', '', false), set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', '', false)`);
}

/** Runs fn as the given caller, then returns to the owner role. */
export async function as<T>(db: PGlite, uid: string | null, fn: () => Promise<T>, tenantId?: string | null): Promise<T> {
  await asUser(db, uid, tenantId);
  try {
    return await fn();
  } finally {
    await asOwner(db);
  }
}

// ---- seed helpers (run as owner) ----
export const T1 = '00000000-0000-4000-8000-0000000000a1';
export const T2 = '00000000-0000-4000-8000-0000000000a2';
export const PLAN1 = '00000000-0000-4000-8000-0000000000d1';
export const PLAN2 = '00000000-0000-4000-8000-0000000000d2';
export const U = {
  admin1: '00000000-0000-4000-8000-0000000000b1',
  coach1: '00000000-0000-4000-8000-0000000000b2',
  manager1: '00000000-0000-4000-8000-0000000000b3',
  m1: '00000000-0000-4000-8000-0000000000c1',
  m2: '00000000-0000-4000-8000-0000000000c2',
  m3: '00000000-0000-4000-8000-0000000000c3',
  m4: '00000000-0000-4000-8000-0000000000c4',
  admin2: '00000000-0000-4000-8000-0000000000e1',
  member2: '00000000-0000-4000-8000-0000000000e2',
} as const;

/**
 * Two gyms on a paid platform plan (growth). Gym 1: admin, manager, coach, four members on a current monthly plan (plan_period_start is the renew date, 20 days ahead).
 * Gym 2: admin and one member. Users are created the way production creates them (auth.users insert,
 * handle_new_user trigger creates the profile), then roles are set as the database owner.
 */
export async function seedTwoGyms(db: PGlite) {
  await asOwner(db);
  await db.exec(`truncate public.tenants, auth.users, public.notification_outbox, net.calls cascade`);
  await db.query(
    `insert into public.tenants (id, name, slug, platform_plan, trial_ends_at) values
       ($1,'Gym One','gym-one','growth',null), ($2,'Gym Two','gym-two','growth',null)`,
    [T1, T2],
  );
  await db.query(
    `insert into public.membership_plans (id, name, price_usd, tenant_id, limit_type) values
       ($1,'Monthly 1',50,$3,'none'), ($2,'Monthly 2',50,$4,'none')`,
    [PLAN1, PLAN2, T1, T2],
  );
  const users: [string, string, string, string][] = [
    [U.admin1, 'admin', T1, 'Admin One'],
    [U.manager1, 'manager', T1, 'Manager One'],
    [U.coach1, 'coach', T1, 'Coach One'],
    [U.m1, 'member', T1, 'Member 1'],
    [U.m2, 'member', T1, 'Member 2'],
    [U.m3, 'member', T1, 'Member 3'],
    [U.m4, 'member', T1, 'Member 4'],
    [U.admin2, 'admin', T2, 'Admin Two'],
    [U.member2, 'member', T2, 'Member Of Two'],
  ];
  for (const [uid, role, tenant, name] of users) {
    await db.query(
      `insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data) values ($1,$2,$3,$4)`,
      [uid, `${uid}@example.test`, JSON.stringify({ full_name: name }), JSON.stringify({ tenant_id: tenant })],
    );
    await db.query(
      `update public.profiles set role = $2::user_role, is_solvent = true, plan = $3,
              plan_period_start = now() + interval '20 days' where id = $1`,
      [uid, role, tenant === T1 ? PLAN1 : PLAN2],
    );
  }
}

/** A future class in gym 1 (or the given gym) with the given seat count. */
export async function createClass(db: PGlite, seats: number, tenant: string = T1, hoursAhead = 30) {
  const r = await db.query<{ id: string }>(
    `insert into public.classes (start_time, end_time, max_capacity, tenant_id)
     values (now() + make_interval(hours => $1), now() + make_interval(hours => $1 + 1), $2, $3) returning id`,
    [hoursAhead, seats, tenant],
  );
  return r.rows[0].id;
}
