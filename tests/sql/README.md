# Database tests on the production schema (PGlite)

These tests load `supabase/snapshots/prod-2026-11-30/schema.sql` into PGlite (in-process Postgres, no network, no Supabase project) and exercise production's own tables, RLS policies, triggers and functions.

| File | What it covers |
|---|---|
| `helpers/prod-db.ts` | Snapshot loader, Supabase stubs, `asUser` / `as` (acts as an `authenticated` or `anon` caller with a JWT), seed helpers (two gyms, staff, members, plans, classes) |
| `core-flows.test.ts` | Snapshot loads cleanly (42 public tables, all with RLS). Booking capacity (never more bookings than seats, guests count, overdue/no plan blocked, double booking, other gym). Cancel (window, nothing to cancel, other gym). Waitlist (FIFO promotion on cancel, ineligible members skipped, leaving, capacity increase, notification outbox). `approve_payment` on the real schema. Waitlist join counts guests (needs migration `20261201180000_waitlist_join_counts_guests.sql`, which the test applies to the in-memory copy only) |
| `rls-tenant-isolation.test.ts` | What each role sees and can change across two gyms (members, coach, manager, admin, anon). Correct behaviour that must stay correct |
| `security-known-issues.test.ts` | The open findings from the 2026-12-01 audit (PR #31): staff self-promotion, members reading others' medical fields, sign-up trusting user metadata, members inserting approved payments, coaches approving payments, tenant billing edits by gym admins, direct booking writes, profile insert, anon function exposure. Each test pins today's behaviour next to a control that proves the guard that does work |
| `integrity-checks.test.ts` | `supabase/checks/integrity.sql` on clean data and with planted anomalies |
| `approve-payment.test.ts`, `proof-reference-unique.test.ts` | Older tests on a minimal hand-written schema (PR #29) |

## KNOWN ISSUE tests

They assert the **current, insecure** behaviour so CI stays green while PR #31 is open, and they prove each hole can really be reproduced. The expected "after PR #31" behaviour is written in a comment on the assertion.
When PR #31 (or the staged guards) is applied to production: take a new snapshot, then these tests **fail on purpose**. Invert each assertion to the comment's value and move the test to `rls-tenant-isolation.test.ts`. Nothing in this folder applies PR #31 anywhere.

## Tests that apply a pending migration

`core-flows.test.ts` has one block that applies `supabase/migrations/20261201180000_waitlist_join_counts_guests.sql` to the PGlite copy before testing. The snapshot (2026-11-30) still has the old `private.join_class_waitlist`, which ignored guests when counting seats, so a member joining the waitlist could be booked into a full class. The block checks the fixed behaviour, the grants, and that the UNDO SQL at the bottom of the migration restores the old function. Nothing is applied to production by these tests. Once the migration is applied to production and the snapshot is refreshed, the block keeps passing (the migration is `CREATE OR REPLACE`) and can drop the `exec(MIGRATION)` line.

## What is stubbed, skipped and not covered

- Stubs: `auth.users`, `auth.uid()`, `auth.jwt()`, `auth.role()`, the roles `anon`, `authenticated`, `service_role`, `vault.decrypted_secrets`, `net.http_post` (recorded in `net.calls`). `pgcrypto` and `uuid-ossp` are loaded from PGlite.
- Skipped: `pg_cron`, `pg_net`, `pg_stat_statements`, `supabase_vault` extensions and everything in the `storage` schema (tables, functions, triggers, policies). Cron job definitions are not in the snapshot, so scheduled functions are only tested by calling them directly.
- Table privileges are not in the snapshot. The loader grants API roles `ALL` on public tables, as Supabase's default privileges do, so RLS decides access. Function `EXECUTE` grants are loaded from the snapshot.
- One connection only: no true concurrency, so the `FOR UPDATE` locks in `book_class` / `promote_class_waitlist` are not exercised. Real races need a real Postgres.
- GoTrue (the auth server), Edge/Next API routes, push delivery and the apps are not part of this.
- `now()` is real time. Tests build their dates relative to now.
- The loader retries statements until no more apply because the snapshot is a catalog dump, not an ordered migration. A test fails if any non-skipped statement still cannot be applied.
- The snapshot is a point in time. Refresh it (see `supabase/snapshots/prod-2026-11-30/README.md`) when production changes, then update these tests.
