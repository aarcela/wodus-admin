import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fakeSupabase } from './fake-supabase';

// financialService talks to the browser Supabase client; swap it for a fake per test.
const state = vi.hoisted(() => ({ client: null as unknown }));
vi.mock('@/lib/supabase', () => ({
  supabase: new Proxy({}, { get: (_t, prop) => (state.client as Record<string, unknown>)[prop as string] }),
}));

import { financialService, PaymentAlreadyReviewedError } from '@/lib/services/financialService';

const fetchMock = vi.fn();

beforeEach(() => {
  fetchMock.mockReset().mockResolvedValue({ ok: true });
  vi.stubGlobal('fetch', fetchMock);
  vi.spyOn(console, 'error').mockImplementation(() => {});
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

const rpcReturning = (result: { data: unknown; error: null | { message: string } }) => {
  const rpc = vi.fn(async () => result);
  state.client = { rpc };
  return rpc;
};

describe('approvePayment (approve_payment RPC)', () => {
  it('calls the RPC with the payment id and notifies once on success', async () => {
    const rpc = rpcReturning({ data: { status: 'approved', activated: true }, error: null });

    await expect(financialService.approvePayment('pay-1', 'user-1')).resolves.toEqual({ activated: true });

    expect(rpc).toHaveBeenCalledWith('approve_payment', { p_payment_id: 'pay-1' });
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0][0]).toBe('/api/admin/notifications/payment-status');
    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toMatchObject({ userId: 'user-1', status: 'approved' });
  });

  it('reports a partial payment as not activated', async () => {
    rpcReturning({ data: { status: 'approved', activated: false }, error: null });
    await expect(financialService.approvePayment('pay-1', 'user-1')).resolves.toEqual({ activated: false });
  });

  it('stale click: already reviewed throws PaymentAlreadyReviewedError and sends no push', async () => {
    rpcReturning({ data: { status: 'already_reviewed' }, error: null });

    await expect(financialService.approvePayment('pay-1', 'user-1')).rejects.toBeInstanceOf(
      PaymentAlreadyReviewedError,
    );
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('database error is rethrown as is (not mistaken for already reviewed) and sends no push', async () => {
    const dbError = { message: 'trial_readonly', code: '42501' };
    rpcReturning({ data: null, error: dbError });

    const err = await financialService.approvePayment('pay-1', 'user-1').catch((e) => e);
    expect(err).toBe(dbError);
    expect(err).not.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('an unexpected RPC response fails loudly', async () => {
    rpcReturning({ data: null, error: null });
    await expect(financialService.approvePayment('pay-1', 'user-1')).rejects.toThrow(/Unexpected/);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('a failing push does not fail the approval', async () => {
    rpcReturning({ data: { status: 'approved', activated: true }, error: null });
    fetchMock.mockRejectedValue(new Error('network'));
    await expect(financialService.approvePayment('pay-1', 'user-1')).resolves.toEqual({ activated: true });
  });
});

describe('rejectPayment (pending-only guard)', () => {
  const setup = (status: string) => {
    const tables = { payments: [{ id: 'pay-1', status }] };
    state.client = fakeSupabase(tables);
    return tables;
  };

  it('rejects a pending payment, stores the reason and notifies', async () => {
    const tables = setup('pending');
    await financialService.rejectPayment('pay-1', 'user-1', 'wrong amount');
    expect(tables.payments[0]).toMatchObject({ status: 'rejected', rejection_reason: 'wrong amount' });
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('stale click on an already approved payment throws and changes nothing', async () => {
    const tables = setup('approved');
    await expect(financialService.rejectPayment('pay-1', 'user-1', 'x')).rejects.toBeInstanceOf(
      PaymentAlreadyReviewedError,
    );
    expect(tables.payments[0].status).toBe('approved');
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('surfaces database errors', async () => {
    state.client = fakeSupabase({ payments: [{ id: 'pay-1', status: 'pending' }] }, {
      failures: { 'payments.update': { message: 'boom' } },
    });
    await expect(financialService.rejectPayment('pay-1', 'user-1')).rejects.toMatchObject({ message: 'boom' });
  });
});
