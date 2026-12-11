import { test, expect, gymPath } from './fixtures';
import { athleteBooking, deleteAthleteBooking, findFreeClass, openTestGym, type TestClass, type TestGym } from './test-gym';

// Staff book the test athlete into a class from the daily attendance screen, then take them out again.
// Cleanup: whatever happens, the athlete's booking in that class is deleted at the end.
test.describe('booking an athlete into a class and cancelling', () => {
  let gym: TestGym;
  let cls: TestClass;

  test.beforeAll(async () => {
    gym = await openTestGym();
    cls = await findFreeClass(gym);
  });

  test.afterEach(async () => {
    if (gym && cls) await deleteAthleteBooking(gym, cls.id);
  });

  test('book the athlete, see them on the roster, then remove the booking', async ({ page }) => {
    await page.goto(gymPath(`/dashboard/attendance?date=${cls.date}&class=${cls.id}`));
    await expect(page.locator(`[data-testid="attendance-class"][data-class-id="${cls.id}"]`)).toBeVisible();

    await page.getByTestId('add-athlete').first().click();
    await page.getByTestId('add-athlete-search').fill(gym.athlete.full_name);
    await page.getByTestId('add-athlete-option').filter({ hasText: gym.athlete.full_name }).first().click();

    const row = page.getByTestId('roster-row').filter({ hasText: gym.athlete.full_name });
    await expect(row).toBeVisible();
    await expect(row).toHaveAttribute('data-status', 'booked');
    await expect.poll(async () => (await athleteBooking(gym, cls.id)).map((b) => b.status)).toEqual(['booked']);

    // Cancel: remove the booking from the roster and confirm.
    await row.getByTestId('roster-remove').click();
    await page.getByTestId('confirm-dialog-confirm').click();
    await expect(row).toHaveCount(0);
    await expect.poll(async () => (await athleteBooking(gym, cls.id)).length).toBe(0);
  });
});
