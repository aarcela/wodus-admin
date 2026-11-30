import { describe, expect, it } from 'vitest';
import { isCheckinBlocked, parseMemberPaymentStatus } from '@/lib/member-payment-status';

describe('parseMemberPaymentStatus', () => {
  it('parses a full RPC payload', () => {
    expect(
      parseMemberPaymentStatus({
        status: 'overdue',
        reason: 'expired',
        days_overdue: 4,
        expires_at: '2026-11-24',
        has_pending_proof: false,
        plan_name: 'Unlimited',
        booking_mode: 'block',
        checkin_blocked: true,
        booking_blocked: true,
      }),
    ).toMatchObject({
      status: 'overdue',
      reason: 'expired',
      days_overdue: 4,
      plan_name: 'Unlimited',
      checkin_blocked: true,
      booking_blocked: true,
      checkin_alert: false,
    });
  });

  it('accepts a JSON string and Postgres-style booleans', () => {
    const parsed = parseMemberPaymentStatus(
      JSON.stringify({ status: 'in_grace', days_overdue: '2', checkin_blocked: 't', booking_blocked: 'true' }),
    );
    expect(parsed).toMatchObject({ status: 'in_grace', days_overdue: 2, checkin_blocked: true, booking_blocked: true });
  });

  it('defaults an unknown reason to ok and bad numbers to 0', () => {
    expect(parseMemberPaymentStatus({ status: 'ok', reason: 'weird', days_overdue: 'x' })).toMatchObject({
      reason: 'ok',
      days_overdue: 0,
    });
  });

  it.each([null, undefined, [], 'not json', { status: 'unknown' }, {}])('rejects %j', (value) => {
    expect(parseMemberPaymentStatus(value)).toBeNull();
  });
});

describe('isCheckinBlocked', () => {
  it('is false when status is missing', () => {
    expect(isCheckinBlocked(null)).toBe(false);
    expect(isCheckinBlocked(undefined)).toBe(false);
  });

  it('follows checkin_blocked', () => {
    const status = parseMemberPaymentStatus({ status: 'overdue', checkin_blocked: true });
    expect(isCheckinBlocked(status)).toBe(true);
  });
});
