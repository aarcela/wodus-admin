import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  DESK_PAYMENT_DEDUP_WINDOW_MS,
  insertDeskPaymentOnce,
  type DeskPaymentRow,
} from '@/lib/desk-payments';
import { fakeSupabase } from './fake-supabase';

const NOW = new Date('2026-11-30T15:00:00Z');

const row = (over: Partial<DeskPaymentRow> = {}): DeskPaymentRow => ({
  user_id: 'u1',
  tenant_id: 't1',
  amount: 25,
  currency: 'USD',
  status: 'approved',
  method: 'Cash',
  payment_method_id: null,
  exchange_rate_at_time: null,
  reference_currency_amount: 25,
  plan_period_start: null,
  proof_image_url: null,
  ...over,
});

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => vi.useRealTimers());

describe('insertDeskPaymentOnce', () => {
  it('records a new desk payment', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const res = await insertDeskPaymentOnce(fakeSupabase(tables), row());
    expect(res.duplicate).toBe(false);
    expect(tables.payments).toHaveLength(1);
    expect(tables.payments[0]).toMatchObject({ id: res.id, amount: 25, status: 'approved' });
  });

  it('double click one after the other: the second call returns the first payment and records nothing', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const client = fakeSupabase(tables);
    const first = await insertDeskPaymentOnce(client, row());
    vi.advanceTimersByTime(2_000);
    const second = await insertDeskPaymentOnce(client, row());
    expect(second).toEqual({ id: first.id, duplicate: true });
    expect(tables.payments).toHaveLength(1);
  });

  it('two requests racing each other still end with a single payment', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const client = fakeSupabase(tables);
    const [a, b] = await Promise.all([insertDeskPaymentOnce(client, row()), insertDeskPaymentOnce(client, row())]);
    expect(tables.payments).toHaveLength(1);
    expect(a.id).toBe(b.id);
    expect([a.duplicate, b.duplicate].sort()).toEqual([false, true]);
  });

  it('the same payment after the window is a new payment', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const client = fakeSupabase(tables);
    await insertDeskPaymentOnce(client, row());
    vi.advanceTimersByTime(DESK_PAYMENT_DEDUP_WINDOW_MS + 1_000);
    const again = await insertDeskPaymentOnce(client, row(), Date.now());
    expect(again.duplicate).toBe(false);
    expect(tables.payments).toHaveLength(2);
  });

  it.each([
    ['another amount', { amount: 30 }],
    ['another athlete', { user_id: 'u2' }],
    ['another currency', { currency: 'VES' }],
    ['another method', { method: 'Zelle' }],
    ['another gym', { tenant_id: 't2' }],
  ])('%s is not a duplicate', async (_name, over) => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const client = fakeSupabase(tables);
    await insertDeskPaymentOnce(client, row());
    const res = await insertDeskPaymentOnce(client, row(over as Partial<DeskPaymentRow>));
    expect(res.duplicate).toBe(false);
    expect(tables.payments).toHaveLength(2);
  });

  it('an athlete payment with a proof image of the same amount is not treated as a desk duplicate', async () => {
    const tables = {
      payments: [
        {
          id: 'proof-1',
          tenant_id: 't1',
          user_id: 'u1',
          amount: 25,
          currency: 'USD',
          method: 'Cash',
          status: 'approved',
          proof_image_url: 'payment-proofs/u1/a.jpg',
          created_at: NOW.toISOString(),
        },
      ] as Record<string, unknown>[],
    };
    const res = await insertDeskPaymentOnce(fakeSupabase(tables), row());
    expect(res.duplicate).toBe(false);
    expect(tables.payments).toHaveLength(2);
  });

  it('falls back to an empty proof path on older NOT NULL schemas', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    let calls = 0;
    const base = fakeSupabase(tables);
    const client = {
      ...base,
      from: (table: string) => {
        const b = base.from(table) as unknown as Record<string, (...a: unknown[]) => unknown>;
        const insert = b.insert;
        b.insert = (r: unknown) => {
          calls += 1;
          if (calls === 1) {
            return { select: () => ({ single: async () => ({ data: null, error: { code: '23502', message: 'null' } }) }) };
          }
          return insert(r);
        };
        return b;
      },
    } as unknown as Parameters<typeof insertDeskPaymentOnce>[0];
    const res = await insertDeskPaymentOnce(client, row());
    expect(res.duplicate).toBe(false);
    expect(tables.payments[0].proof_image_url).toBe('');
  });

  it('surfaces insert errors', async () => {
    const tables = { payments: [] as Record<string, unknown>[] };
    const client = fakeSupabase(tables, { failures: { 'payments.insert': { message: 'db down' } } });
    await expect(insertDeskPaymentOnce(client, row())).rejects.toMatchObject({ message: 'db down' });
    expect(tables.payments).toHaveLength(0);
  });
});
