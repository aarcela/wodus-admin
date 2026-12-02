# Production integrity checks

`integrity.sql` is one read-only `SELECT` that looks for data that should not exist in the production database.
It writes nothing and calls no function that writes. The output has counts and ids only (profile, class, payment, booking or tenant uuids, plus a few table, index and trigger names). No names, emails, phones or proof references.

## How to run it

- Supabase SQL editor on project `mcbzisibacsjtumkfpad`: paste the file and run it, or
- the Supabase connector's `execute_sql` with the file contents as the query.

Do **not** run it through `supabase db push` or add it to `supabase/migrations/`. It is not a migration.

Result: one row per check, `check_id, severity, n, sample_ids (max 10), what_it_means`, ordered high to info. **`n = 0` on every high and medium row is the healthy state.** For a scheduled run, alert when any `high` or `medium` row has `n > 0` and compare `n` with the previous run (a stable non-zero `n` is a known leftover, a rising one is new).

## What it checks

| Group | check_id | Severity |
|---|---|---|
| Money | `approved_payment_period_not_advanced`, `approved_payment_not_positive`, `pending_payment_older_than_7_days` | high, medium, info |
| Capacity | `class_over_capacity_upcoming`, `class_over_capacity_past` | high, info |
| Proof references | `duplicate_payment_reference_exact`, `duplicate_payment_reference_lookalike` | high, medium |
| Membership state | `solvent_but_period_expired`, `not_solvent_but_period_current`, `member_has_plan_but_no_period_start` | medium, low, low |
| Cross-gym and orphan rows | `booking_gym_differs_from_class_gym`, `booking_gym_differs_from_member_gym`, `payment_gym_differs_from_member_gym`, `member_plan_belongs_to_other_gym`, `rows_without_tenant`, `staff_without_tenant`, `member_without_tenant`, `active_gym_without_admin` | high to low |
| Login vs profile gym | `profile_gym_differs_from_login_gym`, `login_gym_comes_from_user_editable_metadata`, `login_points_to_deleted_gym` | high, medium, low |
| Waitlist | `waitlist_active_but_already_booked`, `waitlist_stuck_with_free_seat`, `waitlist_active_on_finished_class` | medium, medium, low |
| Safety nets | `safety_index_missing_or_invalid`, `application_trigger_disabled`, `public_table_without_rls` | high |

The `what_it_means` column of each row says what the rule is.

## Known limits

- `approved_payment_period_not_advanced` is a heuristic. It uses the same sum `approve_payment` uses (`reference_currency_amount` of approved payments stamped with the member's current `plan_period_start`). An admin who edits the renew date by hand after a payment produces a hit that is not a bug. Look at the member before acting.
- `profile_gym_differs_from_login_gym` and the two `login_*` checks read `auth.users` metadata (tenant ids only). They are the only trace of the staff self-promotion and open sign-up findings in PR #31, because a moved profile leaves no log.
- `solvent_but_period_expired` allows one full day for the daily expiry job.
- It cannot see concurrency problems that were healed afterwards, and it does not look at storage objects.

## Tests

`tests/sql/integrity-checks.test.ts` runs this file in PGlite on the production schema snapshot: clean data returns zero on every check, and each check is triggered by a planted anomaly. Change a check and its test together. `pnpm test` runs it.
