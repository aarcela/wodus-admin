# Production schema snapshot — 2026-11-30

This folder is a **schema-only** snapshot of the Wodus production Supabase database.

- **Project ref:** `mcbzisibacsjtumkfpad`
- **Taken:** 30 November 2026, 22:25 America/Caracas (UTC-4)
- **How it was taken:** read-only `SELECT` queries against PostgreSQL catalogs (`pg_class`, `pg_attribute`, `pg_constraint`, `pg_indexes`, `pg_policies`, `pg_proc` / `pg_get_functiondef`, `pg_get_triggerdef`, `pg_get_viewdef`, `pg_extension`, `pg_namespace`) plus `storage.buckets (id, name, public)` and `supabase_migrations.schema_migrations (version, name)` through the Supabase `execute_sql` API. No writes, no DDL, and no row data from application tables were read. Function bodies were scanned for secrets before this snapshot was committed; the only `service_role` hits are role-name checks inside function source, not credentials.
- **What it holds:** structure only — extensions, types, tables, columns, constraints, indexes, views, functions, triggers, RLS policies, function `EXECUTE` grants, and storage bucket id/name/public flags. **No row data, no secrets, no API keys, and no emails or phone numbers.**
- **Files:**
  - `schema.sql` — readable SQL as close to re-runnable `CREATE` statements as practical, ordered as extensions, types, tables, constraints, indexes, functions, triggers, views, RLS + policies, grants, then bucket references.
  - `README.md` — this file.

## Warning

This snapshot is a **reference** of what production actually has. It is **not** a Supabase migration and is **not meant to be run with `supabase db push`**. Applying `schema.sql` as-is can conflict with managed Storage and Auth objects, and it will not reconcile the migration history below.

Use it to stand up a separate test project by reviewing and applying the relevant parts, or as a baseline when comparing future changes. Do not point any test tooling at production (`mcbzisibacsjtumkfpad`).

## Known differences since this snapshot

- `private.join_class_waitlist` in `schema.sql` is the version before the guest-seat fix. The fix is `supabase/migrations/20261201180000_waitlist_join_counts_guests.sql` (open in PR #32, **not applied to production** unless the migration history says so). Its UNDO SQL is at the bottom of that file. When it is applied, refresh this snapshot.

## Counts at snapshot time

| Object | Count |
| --- | ---: |
| Public tables | 42 |
| Storage tables (platform-managed) | 10 |
| Views | 3 |
| Enums / types | 14 |
| RLS policies (public + storage) | 132 |
| Public policies | 122 |
| Storage policies | 10 |
| Functions (public + private + storage) | 121 |
| Public functions | 72 |
| Private functions | 25 |
| Storage functions (platform-managed) | 24 |
| Triggers (public + storage, plus 1 custom auth trigger) | 92 public/storage + 1 auth |
| Public triggers | 81 |
| Storage triggers | 11 |

The `private` schema exists and holds helper and booking functions only. It has no tables.

All 42 public tables and all 10 storage tables have RLS enabled. None use `FORCE ROW LEVEL SECURITY`. The three views do not have RLS enabled; all three are defined with `security_invoker` so they follow the caller's privileges and the underlying table policies.

## Applied migrations on production

| version | name |
| --- | --- |
| 20260507000506 | remote_schema |
| 20260508095444 | remote_schema |
| 20260908014105 | add_payments_exchange_rate_columns |
| 20260909023019 | volatile_capacity_booking_error |
| 20260909023806 | expire_membership_by_renew_date |
| 20260914014942 | tenant_platform_plans |
| 20260914015554 | tenant_lifecycle_controls |
| 20260918010515 | add_push_notifications |
| 20260918010531 | drain_notification_outbox_via_pg_net |
| 20260919114527 | clear_empty_avatar_urls |
| 20260919123002 | expire_memberships_tenant_dry_run |
| 20260919142627 | coach_roster_rpc |
| 20260919143024 | coach_update_booking_status_cast |
| 20260920021405 | payment_currency_columns_to_text |
| 20260920031026 | payment_method_types_and_fields |
| 20260920033758 | tenant_ai_ask |
| 20260920041237 | hq_import_jobs |
| 20260920213248 | onboarding_affidavit_terms |
| 20260928173938 | guest_athletes |
| 20260928174104 | guest_occupancy_in_book_class |
| 20261001180549 | coach_income_select |
| 20261003010327 | coach_own_salary_rates |
| 20261004180000 | plan_usage_offset |
| 20261004220000 | booking_close_windows |
| 20261005010000 | pr_movements_tenant_slug_unique |
| 20261015024354 | hq_delete_tenant |
| 20261017220000 | hq_delete_tenant_profiles |
| 20261026220000 | member_payment_status |
| 20261027140000 | block_booking_in_grace |
| 20261027153000 | block_overdue_despite_pending_proof |
| 20261027180000 | overdue_review_fixes |
| 20261027210000 | align_overdue_spec |
| 20261027223000 | pending_proof_same_tenant_recent |
| 20261028210000 | self_serve_signup |
| 20261112190000 | gym_timezone |
| 20261127214000 | purge_profile_dependents |

The two 30 November 2026 migrations in this repo, `20261130180000_approve_payment_rpc` and `20261130181000_payment_proof_reference_unique`, were applied to production as SQL (the `approve_payment` function and the `payments_tenant_reference_live_uniq` index are present) but were **not** inserted into `supabase_migrations.schema_migrations`. They therefore do not appear in the list above.

## Migration drift

Comparison is by **version string** against files in `supabase/migrations/`. Many earlier changes were applied on production under a different timestamp than the file in the repo (same or very similar name, different version). Those show up in both “prod but not repo” and “repo but not prod” below. A name-level view follows the version lists.

### Versions in production but not in the repo

| version | name |
| --- | --- |
| 20260507000506 | remote_schema |
| 20260508095444 | remote_schema |
| 20260908014105 | add_payments_exchange_rate_columns |
| 20260909023019 | volatile_capacity_booking_error |
| 20260909023806 | expire_membership_by_renew_date |
| 20260914014942 | tenant_platform_plans |
| 20260914015554 | tenant_lifecycle_controls |
| 20260918010515 | add_push_notifications |
| 20260918010531 | drain_notification_outbox_via_pg_net |
| 20260919123002 | expire_memberships_tenant_dry_run |
| 20260919142627 | coach_roster_rpc |
| 20260919143024 | coach_update_booking_status_cast |
| 20260920021405 | payment_currency_columns_to_text |
| 20260920031026 | payment_method_types_and_fields |
| 20260920033758 | tenant_ai_ask |
| 20260920041237 | hq_import_jobs |
| 20260920213248 | onboarding_affidavit_terms |
| 20260928173938 | guest_athletes |
| 20260928174104 | guest_occupancy_in_book_class |
| 20261001180549 | coach_income_select |
| 20261003010327 | coach_own_salary_rates |
| 20261005010000 | pr_movements_tenant_slug_unique |
| 20261015024354 | hq_delete_tenant |
| 20261127214000 | purge_profile_dependents |

Of these, the names that do not appear on any repo migration file at all are: `add_payments_exchange_rate_columns`, `coach_update_booking_status_cast`, `payment_currency_columns_to_text`, `payment_method_types_and_fields`, `pr_movements_tenant_slug_unique`, `purge_profile_dependents`, `remote_schema`.

### Versions in the repo but not in production

| version | name |
| --- | --- |
| 20260716141000 | consolidate_tenant_audit_fixes |
| 20260906120000 | add_payment_method_types |
| 20260906120100 | coach_roster_rpc |
| 20260906120200 | add_push_notifications |
| 20260908224500 | volatile_capacity_booking_error |
| 20260908233000 | expire_membership_by_renew_date |
| 20260914010000 | tenant_platform_plans |
| 20260914020000 | tenant_lifecycle_controls |
| 20260914120000 | platform_hq_ledger |
| 20260918010000 | drain_notification_outbox_via_pg_net |
| 20260919123000 | expire_memberships_tenant_dry_run |
| 20260919220000 | payment_currency_text |
| 20260920010000 | tenant_ai_ask |
| 20260920020000 | hq_import_jobs |
| 20260920160000 | tenants_realtime_palette |
| 20260920193000 | onboarding_affidavit_terms |
| 20260928173000 | guest_athletes |
| 20260928174500 | guest_occupancy_in_book_class |
| 20261001180000 | coach_income_select |
| 20261002210000 | coach_own_salary_rates |
| 20261015024500 | hq_delete_tenant |
| 20261017210000 | ai_payment_proof_enhancements |
| 20261017225000 | milestone_detection |
| 20261020220000 | class_reminder_push |
| 20261022180000 | tenant_settings_terms |
| 20261109120000 | per_tenant_checkin_code |
| 20261113120000 | staff_coach_roster |
| 20261118120000 | demo_tenants |
| 20261122120000 | racha_streak |
| 20261122150000 | racha_monthly_overall |
| 20261126010000 | profiles_phone_unique |
| 20261130180000 | approve_payment_rpc |
| 20261130181000 | payment_proof_reference_unique |

Of these, the names that do not appear in production's migration history at all are: `add_payment_method_types`, `ai_payment_proof_enhancements`, `approve_payment_rpc`, `class_reminder_push`, `consolidate_tenant_audit_fixes`, `demo_tenants`, `milestone_detection`, `payment_currency_text`, `payment_proof_reference_unique`, `per_tenant_checkin_code`, `platform_hq_ledger`, `profiles_phone_unique`, `racha_monthly_overall`, `racha_streak`, `staff_coach_roster`, `tenant_settings_terms`, `tenants_realtime_palette`.

Note that several of those repo-only files still have matching objects on production (for example `approve_payment`, `tenant_checkin_codes`, demo columns on `tenants`, and `ai_extracted_bank` / `ai_extracted_reference` on `payments`). They were applied under a different version, by hand, or both, and may be missing from `schema_migrations`.

### Same name, different version

- `add_push_notifications`: production version(s) `20260918010515`; repo file version(s) `20260906120200`
- `coach_income_select`: production version(s) `20261001180549`; repo file version(s) `20261001180000`
- `coach_own_salary_rates`: production version(s) `20261003010327`; repo file version(s) `20261002210000`
- `coach_roster_rpc`: production version(s) `20260919142627`; repo file version(s) `20260906120100`
- `drain_notification_outbox_via_pg_net`: production version(s) `20260918010531`; repo file version(s) `20260918010000`
- `expire_membership_by_renew_date`: production version(s) `20260909023806`; repo file version(s) `20260908233000`
- `expire_memberships_tenant_dry_run`: production version(s) `20260919123002`; repo file version(s) `20260919123000`
- `guest_athletes`: production version(s) `20260928173938`; repo file version(s) `20260928173000`
- `guest_occupancy_in_book_class`: production version(s) `20260928174104`; repo file version(s) `20260928174500`
- `hq_delete_tenant`: production version(s) `20261015024354`; repo file version(s) `20261015024500`
- `hq_import_jobs`: production version(s) `20260920041237`; repo file version(s) `20260920020000`
- `onboarding_affidavit_terms`: production version(s) `20260920213248`; repo file version(s) `20260920193000`
- `tenant_ai_ask`: production version(s) `20260920033758`; repo file version(s) `20260920010000`
- `tenant_lifecycle_controls`: production version(s) `20260914015554`; repo file version(s) `20260914020000`
- `tenant_platform_plans`: production version(s) `20260914014942`; repo file version(s) `20260914010000`
- `volatile_capacity_booking_error`: production version(s) `20260909023019`; repo file version(s) `20260908224500`

### Same version in both

| version | name |
| --- | --- |
| 20260919114527 | clear_empty_avatar_urls |
| 20261004180000 | plan_usage_offset |
| 20261004220000 | booking_close_windows |
| 20261017220000 | hq_delete_tenant_profiles |
| 20261026220000 | member_payment_status |
| 20261027140000 | block_booking_in_grace |
| 20261027153000 | block_overdue_despite_pending_proof |
| 20261027180000 | overdue_review_fixes |
| 20261027210000 | align_overdue_spec |
| 20261027223000 | pending_proof_same_tenant_recent |
| 20261028210000 | self_serve_signup |
| 20261112190000 | gym_timezone |

## Things worth noting

- **Anonymous read of `tenants`:** policy `tenants_select_anon` is `PERMISSIVE SELECT` to `anon` with `USING (true)`. Unauthenticated clients can read every row and column of `public.tenants` (plans, trial dates, settings, owner id, and so on). This is the only public-schema policy granted to `anon`.
- **SECURITY DEFINER search_path:** all 78 `SECURITY DEFINER` functions in `public` and `private` have a fixed `search_path` (typically `public, private, pg_temp` or similar). None were found without one.
- **Unrecorded November 30 migrations:** `approve_payment(p_payment_id uuid)` and `payments_tenant_reference_live_uniq` exist on production, but `schema_migrations` has no rows for `20261130180000` or `20261130181000`. Future `db pull` / branch work will not see those changes in history until the rows are added.
- **`community` storage policies without a bucket:** ten storage policies include six for `avatars` and `payment-proofs` (which exist) and four for a `community` bucket that is **not** in `storage.buckets`.
- **Default EXECUTE grants:** many trigger helper functions still have `EXECUTE` granted to `PUBLIC` and `anon`. Sensitive RPCs such as `approve_payment`, `hq_delete_tenant`, and `hq_lookup_auth_users_by_email` do not; `approve_payment` is granted to `authenticated`, `service_role`, and `postgres` only, and the HQ lookup/delete helpers are `service_role` / `postgres` only.
- **Storage buckets captured:** `avatars` (public) and `payment-proofs` (private). Only `id`, `name`, and `public` were read.
