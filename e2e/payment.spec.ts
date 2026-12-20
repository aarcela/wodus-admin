import { test, expect, gymPath } from './fixtures';
import { TEST_PAYMENT_METHOD } from './env';
import { openTestGym, type TestGym } from './test-gym';

// Approving a payment changes the athlete's plan period for real, and an approved payment cannot be approved
// again. So the test works on one standing "pending" test payment and PUTS EVERYTHING BACK afterwards: the payment
// returns to pending and the athlete's profile gets its old plan fields.
type ProfileFields = {
  is_solvent: boolean | null;
  plan_period_start: string | null;
  plan_usage_offset: number | null;
  plan_usage_offset_week_start: string | null;
};

test.describe('approving a pending payment', () => {
  let gym: TestGym;
  let paymentId: string;
  let profileBefore: ProfileFields;

  test.beforeAll(async () => {
    gym = await openTestGym();
    const { data: payments, error } = await gym.db
      .from('payments')
      .select('id')
      .eq('tenant_id', gym.tenantId)
      .eq('user_id', gym.athlete.id)
      .eq('status', 'pending')
      .eq('method', TEST_PAYMENT_METHOD)
      .order('created_at', { ascending: false });
    if (error) throw new Error(`Cannot read payments: ${error.message}`);
    if (!payments?.length) {
      throw new Error(`No pending payment with method "${TEST_PAYMENT_METHOD}" for the test athlete. Create one (see README, "End-to-end tests").`);
    }
    paymentId = payments[0].id;

    const { data: profile, error: profileError } = await gym.db
      .from('profiles')
      .select('is_solvent, plan_period_start, plan_usage_offset, plan_usage_offset_week_start')
      .eq('id', gym.athlete.id)
      .single();
    if (profileError || !profile) throw new Error(`Cannot read the test athlete: ${profileError?.message}`);
    profileBefore = profile;
  });

  test.afterEach(async () => {
    if (!gym || !paymentId || !profileBefore) return;
    const { error: paymentError } = await gym.db.from('payments').update({ status: 'pending', rejection_reason: null }).eq('id', paymentId);
    if (paymentError) throw new Error(`Cleanup failed (payment back to pending): ${paymentError.message}`);
    const { error: profileError } = await gym.db.from('profiles').update(profileBefore).eq('id', gym.athlete.id);
    if (profileError) throw new Error(`Cleanup failed (restore athlete): ${profileError.message}`);
  });

  test('review the payment from Today and approve it', async ({ page }) => {
    await page.goto(gymPath('/dashboard'));
    const review = page.locator(`[data-testid="payment-review"][data-payment-id="${paymentId}"]:visible`);
    await expect(review).toBeVisible();
    await review.click();

    const approve = page.getByTestId('payment-approve');
    await approve.click();
    // Without a proof image the button asks for a second tap ("Approve without proof?").
    const label = await approve.innerText({ timeout: 2000 }).catch(() => '');
    if (/proof|comprobante/i.test(label)) await approve.click();

    await expect(page.getByText(/payment approved|partial payment recorded/i).first()).toBeVisible();
    await expect.poll(async () => {
      const { data } = await gym.db.from('payments').select('status').eq('id', paymentId).single();
      return data?.status;
    }).toBe('approved');

    // Approving is the whole point of the payment: the review row is gone from the pending list.
    await page.reload();
    await expect(page.locator(`[data-testid="payment-review"][data-payment-id="${paymentId}"]`)).toHaveCount(0);
  });
});
