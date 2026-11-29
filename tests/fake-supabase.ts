import type { SupabaseClient } from '@supabase/supabase-js';

type Row = Record<string, unknown>;

/** Minimal in-memory stand-in for the read paths used by lib/plan-period.ts. */
export function fakeSupabase(tables: Record<string, Row[]>): SupabaseClient {
  const from = (table: string) => {
    let rows = [...(tables[table] ?? [])];
    const builder = {
      select: () => builder,
      eq: (col: string, val: unknown) => {
        rows = rows.filter((r) => r[col] === val);
        return builder;
      },
      is: (col: string, val: unknown) => {
        rows = rows.filter((r) => (r[col] ?? null) === val);
        return builder;
      },
      maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
      single: async () =>
        rows[0] ? { data: rows[0], error: null } : { data: null, error: { message: 'no rows' } },
      then: (resolve: (v: { data: Row[]; error: null }) => unknown) => resolve({ data: rows, error: null }),
    };
    return builder;
  };
  return { from } as unknown as SupabaseClient;
}
