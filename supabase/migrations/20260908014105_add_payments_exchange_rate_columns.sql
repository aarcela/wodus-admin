-- Pulled from production supabase_migrations.schema_migrations (version 20260908014105, name add_payments_exchange_rate_columns).
-- Already applied on production; kept here so repo and prod history agree. Do not re-apply.

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS payment_method_id uuid REFERENCES public.payment_methods(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS exchange_rate_at_time numeric,
  ADD COLUMN IF NOT EXISTS exchange_rate_source text,
  ADD COLUMN IF NOT EXISTS reference_currency_amount numeric,
  ADD COLUMN IF NOT EXISTS plan_period_start timestamptz,
  ADD COLUMN IF NOT EXISTS rejection_reason text;

COMMENT ON COLUMN public.payments.exchange_rate_at_time IS 'Effective local-currency rate snapshot at report time; null for reference-currency payments.';
COMMENT ON COLUMN public.payments.reference_currency_amount IS 'Amount converted to the tenant reference currency at report time.';
COMMENT ON COLUMN public.payments.plan_period_start IS 'Member plan period this payment applies to, copied from profiles.plan_period_start.';

UPDATE public.payments
SET reference_currency_amount = amount
WHERE reference_currency_amount IS NULL
  AND currency::text IN ('USD', 'EUR');

CREATE INDEX IF NOT EXISTS payments_user_status_period_idx
  ON public.payments (user_id, status, plan_period_start);

NOTIFY pgrst, 'reload schema';
