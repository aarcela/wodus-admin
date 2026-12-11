# Migrations: how to add and apply them safely

Last synced with production history: 2026-12-07 (project `mcbzisibacsjtumkfpad`).

## State after the history sync

`supabase/migrations/` and production's `supabase_migrations.schema_migrations` now agree version for version, with two deliberate exceptions (both never applied, see below).

What the sync did (history metadata only, no schema or data change on production):

- Production versions that had no repo file were pulled into the repo from the recorded statements: `20260507000506` and `20260508095444` (`remote_schema`, the baseline), `20260908014105`, `20260919143024`, and the empty marker rows `20261005010000` and `20261127214000`.
- 18 repo files whose production copy was applied through the Supabase tooling (so it got a different timestamp) were renamed to the version production recorded. Content is unchanged.
- 15 repo migrations that were applied by hand (SQL editor or `execute_sql`) got a history row on production (`created_by = 'history-backfill'`, a no-op marker statement), after checking that their functions, tables, columns, indexes, policies, triggers and grants are live.

Not applied on production yet (left unrecorded on purpose):

- `20261017210000_ai_payment_proof_enhancements.sql`: the columns exist, but the indexes `payments_tenant_reference_idx` and `payments_tenant_idx` do not.
- `20261022180000_tenant_settings_terms.sql`: only a `COMMENT ON COLUMN`, not set on production.

Both files are idempotent and low risk. Apply them by hand when decided (below), then record them.

## Rules

1. **Never run `supabase db push` against production.** Production's history used to diverge from the repo, and a push can try to re-run old SQL. Treat `db push` as off-limits unless someone has first run `supabase migration list` and the output is clean.
2. Merging a PR does not apply a migration. Neither does the Vercel deploy.
3. New file: `supabase/migrations/<UTC timestamp YYYYMMDDHHMMSS>_<snake_case_name>.sql`. The timestamp must be later than the newest version in both the repo and production. Make it idempotent (`IF NOT EXISTS`, `CREATE OR REPLACE`, `DROP ... IF EXISTS`) and keep each file to one change.
4. Test it first: the PGlite suite (`pnpm test`) loads the production schema snapshot, and new SQL tests belong in `tests/sql/`.
5. If a function is replaced, keep the grants: after `CREATE OR REPLACE`, re-check `REVOKE ... FROM PUBLIC, anon` and `GRANT ... TO authenticated, service_role` (see `20261201120000_security_hardening.sql`).

## Applying a migration to production

1. Back up the history table (all columns) and keep the restore SQL.
2. Apply the file's SQL in the Supabase SQL editor (or the `execute_sql` tool), inside `begin; ... commit;`.
3. Verify the live objects (function body, grants, columns) match the file.
4. Record it so the history stays in agreement. The same SQL, with the file's version and name:

   ```sql
   insert into supabase_migrations.schema_migrations (version, name, statements, created_by)
   values ('<version>', '<name>', array['-- applied manually; see supabase/migrations/<file>'], 'history-backfill')
   on conflict (version) do nothing;
   ```

   `supabase migration repair --status applied <version>` does the same thing from the CLI.
5. Check there is no drift: every file in `supabase/migrations/` has the same version in `supabase_migrations.schema_migrations`, and the other way round.

## Rolling the history back

Only the history table was changed. To undo the 15 inserts: `delete from supabase_migrations.schema_migrations where created_by = 'history-backfill' and version in (...)` for the 15 versions listed in the PR (the older backfill rows `20261004180000` and `20261004220000` are untouched).
