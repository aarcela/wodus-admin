import { test, expect, apiPost, gymPath } from './fixtures';
import { athleteBooking, deleteAthleteBooking, findFreeClass, openTestGym, type TestClass, type TestGym } from './test-gym';

// Check-in: a booked athlete is marked as present with one tap on the attendance screen.
// The booking is created through the same staff API the app uses and is always deleted afterwards.
test.describe('check-in', () => {
  let gym: TestGym;
  let cls: TestClass;

  test.beforeAll(async () => {
    gym = await openTestGym();
    cls = await findFreeClass(gym);
  });

  test.afterEach(async () => {
    if (gym && cls) await deleteAthleteBooking(gym, cls.id);
  });

  test('tapping a booked athlete marks them attended; tapping again undoes it', async ({ page }) => {
    const created = await apiPost(page, '/api/admin/bookings', { classId: cls.id, userId: gym.athlete.id });
    expect(created.status(), await created.text()).toBe(200);

    await page.goto(gymPath(`/dashboard/attendance?date=${cls.date}&class=${cls.id}`));
    const row = page.getByTestId('roster-row').filter({ hasText: gym.athlete.full_name });
    await expect(row).toBeVisible();
    await expect(row).toHaveAttribute('data-status', 'booked');

    await row.getByTestId('roster-checkin').click();
    await expect(row).toHaveAttribute('data-status', 'attended');
    await expect.poll(async () => (await athleteBooking(gym, cls.id)).map((b) => b.status)).toEqual(['attended']);

    await row.getByTestId('roster-checkin').click();
    await expect(row).toHaveAttribute('data-status', 'booked');
    await expect.poll(async () => (await athleteBooking(gym, cls.id)).map((b) => b.status)).toEqual(['booked']);
  });
});
