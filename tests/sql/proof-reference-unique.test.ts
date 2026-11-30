import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
import { describe, expect, it } from 'vitest';

// Runs the real migration in an in-process Postgres (PGlite) against a minimal payments table.
const migration = readFileSync(
  new URL('../../supabase/migrations/20261130181000_payment_proof_reference_unique.sql', import.meta.url),
  'utf8',
);

async function paymentsDb() {
  const db = new PGlite();
  await db.exec(`
    create type payment_status as enum ('pending','approved','rejected');
    create table payments(id uuid primary key default gen_random_uuid(), tenant_id uuid, status payment_status default 'pending');
  `);
  return db;
}

const T1 = '00000000-0000-0000-0000-0000000000a1';
const T2 = '00000000-0000-0000-0000-0000000000a2';
const add = (db: PGlite, tenant: string, ref: string | null, status = 'pending') =>
  db.query(`insert into payments(tenant_id, status, ai_extracted_reference) values ($1,$2::payment_status,$3)`, [
    tenant,
    status,
    ref,
  ]);

describe('payments_tenant_reference_live_uniq', () => {
  it('blocks the same reference twice in a gym while pending/approved, but not across gyms, rejected rows or null', async () => {
    const db = await paymentsDb();
    await db.exec(migration);

    await add(db, T1, '123456');
    await expect(add(db, T1, '123456')).rejects.toMatchObject({ code: '23505' });
    await expect(add(db, T1, '123456', 'approved')).rejects.toMatchObject({ code: '23505' });

    await add(db, T2, '123456'); // another gym
    await add(db, T1, '123456', 'rejected'); // rejected proofs can be re-sent
    await add(db, T1, null);
    await add(db, T1, null);
  });

  it('is safe to run twice', async () => {
    const db = await paymentsDb();
    await db.exec(migration);
    await db.exec(migration);
  });

  it('aborts with a readable message when duplicates already exist', async () => {
    const db = await paymentsDb();
    await db.exec(`alter table payments add column ai_extracted_reference text`);
    await add(db, T1, '999');
    await add(db, T1, '999', 'approved');
    await expect(db.exec(migration)).rejects.toThrow(/duplicated .* groups/);
  });
});
