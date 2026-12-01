-- One live payment per proof reference inside a gym.
--
-- read-proof stores the reference the AI reads from a payment proof in
-- payments.ai_extracted_reference. Until now duplicates were only detected with a
-- SELECT in the API route; nothing in the database stopped the same transfer from
-- being stored (and approved) twice. This partial unique index does: two payments
-- of the same tenant cannot hold the same reference while both are pending or
-- approved. Rejected payments are excluded so a member can re-send a proof after a
-- rejection.
--
-- The columns below were added by 20261017210000_ai_payment_proof_enhancements.sql,
-- which was NOT applied in production when this was written (checked read-only on
-- 2026-11-30: payments had no ai_extracted_* columns). IF NOT EXISTS keeps this file
-- safe whether or not that migration ran. It also aborts, with a readable message,
-- if duplicates already exist, instead of failing halfway through CREATE INDEX.

BEGIN;

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS ai_extracted_bank text,
  ADD COLUMN IF NOT EXISTS ai_extracted_reference text;

DO $$
DECLARE
  dup_count integer;
BEGIN
  SELECT count(*) INTO dup_count FROM (
    SELECT 1
    FROM public.payments
    WHERE ai_extracted_reference IS NOT NULL
      AND status IN ('pending', 'approved')
    GROUP BY tenant_id, ai_extracted_reference
    HAVING count(*) > 1
  ) d;
  IF dup_count > 0 THEN
    RAISE EXCEPTION
      'payments has % duplicated (tenant_id, ai_extracted_reference) groups among pending/approved rows; resolve them before creating the unique index', dup_count;
  END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS payments_tenant_reference_live_uniq
  ON public.payments (tenant_id, ai_extracted_reference)
  WHERE ai_extracted_reference IS NOT NULL
    AND status IN ('pending', 'approved');

COMMIT;
