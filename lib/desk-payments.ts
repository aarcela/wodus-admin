import type { SupabaseClient } from '@supabase/supabase-js';

/**
 * Desk payments (POST /api/admin/payments/register) are stored already approved, so a
 * double click or a retried request would record the money twice and renew twice.
 * There is no idempotency key column, so the guard is a short window: the same gym,
 * athlete, amount, currency and method saved by staff (no proof image) within
 * DESK_PAYMENT_DEDUP_WINDOW_MS is treated as the same payment.
 */
export const DESK_PAYMENT_DEDUP_WINDOW_MS = 30_000;

export interface DeskPaymentRow {
  user_id: string;
  tenant_id: string;
  amount: number;
  currency: string;
  status: 'approved';
  method: string;
  payment_method_id: string | null;
  exchange_rate_at_time: number | null;
  reference_currency_amount: number | null;
  plan_period_start: string | null;
  proof_image_url: string | null;
}

type Candidate = { id: string; proof_image_url: string | null };

/** Oldest matching desk payment inside the window (created_at, then id), or null. */
async function findOldestMatch(
  client: SupabaseClient,
  row: DeskPaymentRow,
  sinceIso: string
): Promise<string | null> {
  const { data, error } = await client
    .from('payments')
    .select('id, proof_image_url')
    .eq('tenant_id', row.tenant_id)
    .eq('user_id', row.user_id)
    .eq('amount', row.amount)
    .eq('currency', row.currency)
    .eq('method', row.method)
    .eq('status', 'approved')
    .gte('created_at', sinceIso)
    .order('created_at', { ascending: true })
    .order('id', { ascending: true })
    .limit(20);
  if (error) throw error;
  // Desk payments have no proof image (null, or '' on older schemas).
  const match = ((data ?? []) as Candidate[]).find((p) => !p.proof_image_url);
  return match?.id ?? null;
}

/**
 * Inserts a desk payment unless an identical one was just saved.
 * `duplicate: true` means nothing new was recorded and `id` is the existing payment;
 * the caller must then skip renewing the membership and notifying.
 *
 * Two requests racing each other can both pass the first check, so after inserting we
 * look again: the oldest matching row wins and the loser deletes its own row.
 */
export async function insertDeskPaymentOnce(
  client: SupabaseClient,
  row: DeskPaymentRow,
  now: number = Date.now()
): Promise<{ id: string; duplicate: boolean }> {
  const sinceIso = new Date(now - DESK_PAYMENT_DEDUP_WINDOW_MS).toISOString();

  const existing = await findOldestMatch(client, row, sinceIso);
  if (existing) return { id: existing, duplicate: true };

  let { data: payment, error: insertError } = await client
    .from('payments')
    .insert(row)
    .select('id')
    .single();
  // Older schemas keep proof_image_url NOT NULL — store an empty path instead.
  if (insertError?.code === '23502') {
    ({ data: payment, error: insertError } = await client
      .from('payments')
      .insert({ ...row, proof_image_url: '' })
      .select('id')
      .single());
  }
  if (insertError) throw insertError;
  const myId = payment?.id as string | undefined;
  if (!myId) throw new Error('Payment insert returned no id');

  const winner = await findOldestMatch(client, row, sinceIso);
  if (winner && winner !== myId) {
    const { error: deleteError } = await client.from('payments').delete().eq('id', myId);
    if (deleteError) throw deleteError;
    return { id: winner, duplicate: true };
  }
  return { id: myId, duplicate: false };
}
