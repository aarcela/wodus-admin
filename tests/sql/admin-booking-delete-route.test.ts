// Route-level tests for DELETE /api/admin/bookings (and the related series routes) against the
// production schema snapshot in PGlite. The routes use the service role (RLS bypassed), so the
// tenant scoping has to happen in the route itself; these tests prove it does.
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import type { PGlite } from '@electric-sql/pglite';
import { asOwner, createClass, loadProdDb, seedTwoGyms, T1, T2, U, type ProdDb } from './helpers/prod-db';

type Staff = { id: string; tenant_id: string | null } | 'unauthorized';
let staff: Staff = { id: U.admin1, tenant_id: T1 };
let db: ProdDb;

vi.mock('@/lib/require-staff-api', async () => {
  const { NextResponse } = await import('next/server');
  return {
    requireStaffApi: async () => {
      if (staff === 'unauthorized') {
        return { error: NextResponse.json({ error: 'Unauthorized' }, { status: 401 }) };
      }
      return { user: { id: staff.id }, profile: { role: 'admin', tenant_id: staff.tenant_id } };
    },
  };
});

// Minimal stand-in for the supabase-js query builder that runs the same SQL on PGlite as the
// service role would (no RLS). Supports the select/delete + eq/in/order/range/maybeSingle chains
// used by the booking routes.
vi.mock('@/lib/supabase-admin', () => ({
  get supabaseAdmin() {
    return {
      from(table: string) {
        type Filter = { sql: string };
        const filters: Filter[] = [];
        const params: unknown[] = [];
        const p = (v: unknown) => {
          params.push(v);
          return `$${params.length}`;
        };
        let op: 'select' | 'delete' = 'select';
        let cols = '*';
        let returning: string | null = null;
        let single = false;
        let orderBy = '';
        let range: [number, number] | null = null;

        const where = () => (filters.length ? ` where ${filters.map((f) => f.sql).join(' and ')}` : '');
        const run = async () => {
          try {
            let sql: string;
            if (op === 'delete') {
              sql = `delete from public.${table}${where()}${returning ? ` returning ${returning}` : ''}`;
            } else {
              sql = `select ${cols} from public.${table}${where()}${orderBy}`;
              if (range) sql += ` limit ${range[1] - range[0] + 1} offset ${range[0]}`;
            }
            const res = await (db as PGlite).query(sql, params);
            if (single) {
              if (res.rows.length > 1) return { data: null, error: { message: 'multiple rows', code: 'PGRST116' } };
              return { data: res.rows[0] ?? null, error: null };
            }
            if (op === 'delete' && !returning) return { data: null, error: null };
            return { data: res.rows, error: null };
          } catch (e) {
            const err = e as Error & { code?: string };
            return { data: null, error: { message: err.message, code: err.code } };
          }
        };
        const ident = (c: string) => {
          if (!/^[a-z_]+$/.test(c)) throw new Error(`unsupported column ${c}`);
          return c;
        };
        const builder = {
          select(c = '*') {
            if (op === 'delete') returning = c;
            else cols = c;
            return builder;
          },
          delete() {
            op = 'delete';
            return builder;
          },
          eq(c: string, v: unknown) {
            filters.push({ sql: `${ident(c)} = ${p(v)}` });
            return builder;
          },
          in(c: string, vs: unknown[]) {
            filters.push({ sql: `${ident(c)} = any(${p(vs)})` });
            return builder;
          },
          gte() {
            return builder;
          },
          lte() {
            return builder;
          },
          order(c: string) {
            orderBy = ` order by ${ident(c)}`;
            return builder;
          },
          range(a: number, b: number) {
            range = [a, b];
            return builder;
          },
          maybeSingle() {
            single = true;
            return run();
          },
          single() {
            single = true;
            return run();
          },
          then<T1r, T2r>(ok?: (v: unknown) => T1r, bad?: (e: unknown) => T2r) {
            return run().then(ok, bad);
          },
        };
        return builder;
      },
    };
  },
}));

type Handler = (request: Request) => Promise<Response>;
const deleteBooking = (await import('@/app/api/admin/bookings/route')).DELETE as Handler;
const seriesModule = await import('@/app/api/admin/bookings/series/route');
const series = { DELETE: seriesModule.DELETE as Handler, POST: seriesModule.POST as Handler };

function req(method: string, body: unknown) {
  return new Request('http://localhost/api/admin/bookings', {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

async function book(userId: string, classId: string, tenant: string, status = 'booked') {
  const r = await db.query<{ id: string }>(
    `insert into public.bookings (user_id, class_id, tenant_id, status) values ($1,$2,$3,$4) returning id`,
    [userId, classId, tenant, status],
  );
  return r.rows[0].id;
}

async function exists(id: string) {
  const r = await db.query(`select 1 from public.bookings where id = $1`, [id]);
  return r.rows.length === 1;
}

const MISSING = '00000000-0000-4000-8000-00000000ffff';

let gym1Booking = '';
let gym2Booking = '';
let gym1Class = '';
let gym2Class = '';

beforeAll(async () => {
  db = await loadProdDb();
});
afterAll(async () => {
  await db?.close();
});
beforeEach(async () => {
  await seedTwoGyms(db);
  await asOwner(db);
  gym1Class = await createClass(db, 10, T1);
  gym2Class = await createClass(db, 10, T2);
  gym1Booking = await book(U.m1, gym1Class, T1);
  gym2Booking = await book(U.member2, gym2Class, T2);
  staff = { id: U.admin1, tenant_id: T1 };
});

describe('DELETE /api/admin/bookings', () => {
  it('refuses to delete another gym\'s booking and leaves it in place (404)', async () => {
    const res = await deleteBooking(req('DELETE', { bookingId: gym2Booking }));
    expect(res.status).toBe(404);
    expect(await res.json()).toEqual({ error: 'Booking not found' });
    expect(await exists(gym2Booking)).toBe(true);
  });

  it('deletes a booking of the caller\'s own gym', async () => {
    const res = await deleteBooking(req('DELETE', { bookingId: gym1Booking }));
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ success: true });
    expect(await exists(gym1Booking)).toBe(false);
    expect(await exists(gym2Booking)).toBe(true);
  });

  it('works the other way round: gym 2 admin cannot delete a gym 1 booking, can delete its own', async () => {
    staff = { id: U.admin2, tenant_id: T2 };
    expect((await deleteBooking(req('DELETE', { bookingId: gym1Booking }))).status).toBe(404);
    expect(await exists(gym1Booking)).toBe(true);
    expect((await deleteBooking(req('DELETE', { bookingId: gym2Booking }))).status).toBe(200);
    expect(await exists(gym2Booking)).toBe(false);
  });

  it('returns 404 for a booking id that does not exist', async () => {
    const res = await deleteBooking(req('DELETE', { bookingId: MISSING }));
    expect(res.status).toBe(404);
  });

  it.each(['not-a-uuid', '123', "1' or '1'='1", 42, { id: 1 }])(
    'returns 400 (not 500) for malformed booking id %j',
    async (bookingId) => {
      const res = await deleteBooking(req('DELETE', { bookingId }));
      expect(res.status).toBe(400);
      expect(await exists(gym1Booking)).toBe(true);
      expect(await exists(gym2Booking)).toBe(true);
    },
  );

  it('still returns 400 when bookingId is missing', async () => {
    expect((await deleteBooking(req('DELETE', {}))).status).toBe(400);
  });

  it('returns 400 when the caller has no tenant', async () => {
    staff = { id: U.admin1, tenant_id: null };
    const res = await deleteBooking(req('DELETE', { bookingId: gym1Booking }));
    expect(res.status).toBe(400);
    expect(await exists(gym1Booking)).toBe(true);
  });

  it('still requires staff auth', async () => {
    staff = 'unauthorized';
    const res = await deleteBooking(req('DELETE', { bookingId: gym1Booking }));
    expect(res.status).toBe(401);
    expect(await exists(gym1Booking)).toBe(true);
  });
});

describe('DELETE /api/admin/bookings/series', () => {
  it('refuses another gym\'s booking, preview and commit (404)', async () => {
    for (const commit of [false, true]) {
      const res = await series.DELETE(req('DELETE', { bookingId: gym2Booking, weekdays: [1, 2, 3, 4, 5, 6, 7], commit }));
      expect(res.status).toBe(404);
      expect(await exists(gym2Booking)).toBe(true);
    }
  });

  it('removes the caller\'s own booking on commit', async () => {
    const res = await series.DELETE(req('DELETE', { bookingId: gym1Booking, weekdays: [1, 2, 3, 4, 5, 6, 7], commit: true }));
    expect(res.status).toBe(200);
    expect((await res.json()).removed).toBe(1);
    expect(await exists(gym1Booking)).toBe(false);
    expect(await exists(gym2Booking)).toBe(true);
  });

  it('returns 400 (not 500) for a malformed booking id', async () => {
    const res = await series.DELETE(req('DELETE', { bookingId: 'abc', weekdays: [1] }));
    expect(res.status).toBe(400);
  });
});

describe('POST /api/admin/bookings/series', () => {
  it('returns 400 (not 500) for malformed class or athlete ids', async () => {
    const base = { weekdays: [1], untilDate: '2030-01-01', commit: false };
    expect((await series.POST(req('POST', { ...base, classId: 'abc', userIds: [U.m1] }))).status).toBe(400);
    expect((await series.POST(req('POST', { ...base, classId: gym1Class, userIds: ['abc'] }))).status).toBe(400);
  });

});
