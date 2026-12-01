/*
  Production schema snapshot (structure only, no row data).
  Project: mcbzisibacsjtumkfpad
  Taken:   30 November 2026, 22:25 America/Caracas (UTC-4)
  Source:  read-only catalog queries via the Supabase execute_sql API.

  WARNING: This file is a reference of what production actually has.
  It is not a Supabase migration and is not meant to be run with
  `supabase db push`. Applying it as-is can conflict with managed
  storage/auth objects and will not reconcile migration history.

  Applied migrations (version + name only) are listed in README.md.
*/

-- ---------------------------------------------------------------------------
-- Extensions (installed on production)
-- ---------------------------------------------------------------------------

-- pg_cron 1.6.4 in schema pg_catalog
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;

-- pg_net 0.20.0 in schema extensions
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- pg_stat_statements 1.11 in schema extensions
CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA extensions;

-- pgcrypto 1.3 in schema extensions
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- plpgsql 1.0 in schema pg_catalog
CREATE EXTENSION IF NOT EXISTS plpgsql WITH SCHEMA pg_catalog;

-- supabase_vault 0.3.1 in schema vault
CREATE EXTENSION IF NOT EXISTS supabase_vault WITH SCHEMA vault;

-- uuid-ossp 1.1 in schema extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;

-- ---------------------------------------------------------------------------
-- Schemas
-- public and storage already exist on Supabase. private holds app functions
-- only (no tables).
-- ---------------------------------------------------------------------------

CREATE SCHEMA IF NOT EXISTS private;

-- ---------------------------------------------------------------------------
-- Types and enums
-- ---------------------------------------------------------------------------

CREATE TYPE public.attendance_status AS ENUM ('booked', 'attended', 'no_show');

CREATE TYPE public.class_category AS ENUM ('CrossFit', 'Halterofilia', 'Gymnastic', 'Open Box', 'Endurance', 'Yoga', 'Pilates');

CREATE TYPE public.expense_category AS ENUM ('Staff', 'Rent', 'Utilities', 'Maintenance', 'Services', 'Marketing', 'Taxes', 'Other');

CREATE TYPE public.expense_status AS ENUM ('pending', 'paid', 'due');

CREATE TYPE public.inscription_tier AS ENUM ('standard', 'promo', 're-entry', 'founder');

CREATE TYPE public.news_tag AS ENUM ('ALERT', 'INFO', 'EVENT');

CREATE TYPE public.payment_status AS ENUM ('pending', 'approved', 'rejected');

CREATE TYPE public.plan_limit_type AS ENUM ('weekly', 'period', 'none');

CREATE TYPE public.plan_tier AS ENUM ('unlimited', '3x_week', '5x_week', 'open_box', '4x_week');

CREATE TYPE public.post_type AS ENUM ('general', 'achievement', 'wod_share', 'announcement');

CREATE TYPE public.tenant_plan_type AS ENUM ('basic', 'advance', 'ultimate');

CREATE TYPE public.user_role AS ENUM ('member', 'coach', 'manager', 'admin');

CREATE TYPE public.wod_division AS ENUM ('RX', 'Scaled', 'Beginner');

CREATE TYPE storage.buckettype AS ENUM ('STANDARD', 'ANALYTICS', 'VECTOR');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

CREATE TABLE public.bookings (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    class_id uuid NOT NULL,
    status attendance_status DEFAULT 'booked'::attendance_status,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.box_settings (
    key text NOT NULL,
    value text NOT NULL,
    updated_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid NOT NULL
);

CREATE TABLE public.checkin_overrides (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    booking_id uuid NOT NULL,
    member_id uuid NOT NULL,
    staff_id uuid NOT NULL,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.class_types (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    name text NOT NULL,
    color_hex text NOT NULL DEFAULT '#ef4444'::text,
    default_duration_min integer NOT NULL DEFAULT 60,
    is_open_box boolean NOT NULL DEFAULT false,
    is_active boolean NOT NULL DEFAULT true,
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamp with time zone NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE TABLE public.class_waitlist (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    class_id uuid NOT NULL,
    user_id uuid NOT NULL,
    status text NOT NULL DEFAULT 'active'::text,
    joined_at timestamp with time zone NOT NULL DEFAULT now(),
    promoted_at timestamp with time zone,
    status_reason text,
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.classes (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    start_time timestamp with time zone NOT NULL,
    end_time timestamp with time zone NOT NULL,
    coach_id uuid,
    max_capacity integer DEFAULT 12,
    is_cancelled boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    class_type text DEFAULT 'CrossFit'::text,
    tenant_id uuid,
    payroll_confirmed boolean NOT NULL DEFAULT false
);

CREATE TABLE public.coach_feedback (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    booking_id uuid,
    user_id uuid,
    coach_id uuid,
    class_id uuid,
    rating integer NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.coach_salary_tier_rates (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    tier_id uuid NOT NULL,
    class_type text NOT NULL,
    rate_usd numeric(10,2) NOT NULL
);

CREATE TABLE public.coach_salary_tiers (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    name text NOT NULL,
    description text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.expenses (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    description text NOT NULL,
    category expense_category NOT NULL,
    amount numeric(12,2) NOT NULL,
    currency text NOT NULL DEFAULT 'USD'::text,
    exchange_rate_at_time numeric(12,4) NOT NULL DEFAULT 1.0,
    expense_date date DEFAULT CURRENT_DATE,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    created_by uuid,
    status expense_status,
    payment_method uuid,
    tenant_id uuid
);

CREATE TABLE public.feedback (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    class_id uuid NOT NULL,
    user_id uuid NOT NULL,
    rating integer,
    comment text,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.guest_athletes (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    full_name text NOT NULL,
    whatsapp text,
    instagram text,
    created_by uuid,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.guest_bookings (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    class_id uuid NOT NULL,
    guest_athlete_id uuid NOT NULL,
    status text NOT NULL DEFAULT 'booked'::text,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.hq_import_jobs (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    kind text NOT NULL,
    status text NOT NULL,
    file_hash text NOT NULL,
    file_name text,
    actor_user_id uuid,
    row_count integer NOT NULL DEFAULT 0,
    create_count integer NOT NULL DEFAULT 0,
    skip_count integer NOT NULL DEFAULT 0,
    error_count integer NOT NULL DEFAULT 0,
    send_invites boolean NOT NULL DEFAULT false,
    result jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_ids uuid[] NOT NULL DEFAULT '{}'::uuid[],
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    committed_at timestamp with time zone,
    error_message text
);

CREATE TABLE public.incomes (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    description text NOT NULL,
    category text NOT NULL,
    amount numeric(12,2) NOT NULL,
    currency text NOT NULL,
    exchange_rate_at_time numeric(12,4) NOT NULL DEFAULT 1,
    income_date date NOT NULL DEFAULT CURRENT_DATE,
    payment_method text,
    status text NOT NULL DEFAULT 'confirmed'::text,
    created_by uuid,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    tenant_id uuid
);

CREATE TABLE public.intervention_events (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL DEFAULT current_tenant_id(),
    intervention_id uuid NOT NULL,
    actor_id uuid DEFAULT auth.uid(),
    event_type text NOT NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.member_interventions (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    member_id uuid NOT NULL,
    assigned_to uuid,
    created_by uuid DEFAULT auth.uid(),
    signal_key text NOT NULL,
    signal_type text NOT NULL,
    status text NOT NULL DEFAULT 'open'::text,
    priority text NOT NULL DEFAULT 'medium'::text,
    title text NOT NULL,
    explanation text NOT NULL,
    suggested_action text NOT NULL,
    whatsapp_message text NOT NULL DEFAULT ''::text,
    monthly_value numeric(12,2) NOT NULL DEFAULT 0,
    evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
    due_at timestamp with time zone,
    contacted_at timestamp with time zone,
    snoozed_until timestamp with time zone,
    snooze_reason text,
    resolution_reason text,
    outcome_type text,
    outcome_detected_at timestamp with time zone,
    recovered_amount numeric(12,2) NOT NULL DEFAULT 0,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.membership_plans (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    name text NOT NULL,
    price_usd numeric(10,2) NOT NULL,
    description text,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    weekly_limit integer,
    tenant_id uuid,
    limit_type plan_limit_type DEFAULT 'none'::plan_limit_type,
    session_limit integer,
    validity_days integer
);

CREATE TABLE public.milestones_achieved (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    milestone_type text NOT NULL,
    milestone_value text NOT NULL,
    achieved_at timestamp with time zone NOT NULL DEFAULT now(),
    push_sent_at timestamp with time zone,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.news (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    title text NOT NULL,
    content text,
    tag news_tag DEFAULT 'INFO'::news_tag,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.notification_outbox (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    kind text NOT NULL,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    processed_at timestamp with time zone
);

CREATE TABLE public.payment_methods (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    label text NOT NULL,
    currency text NOT NULL DEFAULT 'USD'::text,
    details text NOT NULL,
    is_active boolean DEFAULT true,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid,
    method_type text NOT NULL DEFAULT 'otro'::text,
    fields jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE public.payments (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    amount numeric(10,2) NOT NULL,
    proof_image_url text,
    status payment_status DEFAULT 'pending'::payment_status,
    admin_note text,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    method text,
    currency text NOT NULL DEFAULT 'USD'::text,
    tenant_id uuid,
    payment_method_id uuid,
    exchange_rate_at_time numeric,
    exchange_rate_source text,
    reference_currency_amount numeric,
    plan_period_start timestamp with time zone,
    rejection_reason text,
    ai_extracted_bank text,
    ai_extracted_reference text
);

CREATE TABLE public.personal_records (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    movement_slug text NOT NULL,
    record_type text NOT NULL,
    value numeric NOT NULL,
    unit text NOT NULL,
    performed_at date NOT NULL,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    tenant_id uuid
);

CREATE TABLE public.pilot_baselines (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    start_date date NOT NULL DEFAULT CURRENT_DATE,
    target_end_date date NOT NULL DEFAULT (CURRENT_DATE + 60),
    starting_active_members integer NOT NULL DEFAULT 0,
    starting_mrr numeric(12,2) NOT NULL DEFAULT 0,
    starting_at_risk integer NOT NULL DEFAULT 0,
    notes text,
    created_by uuid DEFAULT auth.uid(),
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_expenses (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    description text NOT NULL,
    category text NOT NULL DEFAULT 'Other'::text,
    amount numeric NOT NULL,
    currency text NOT NULL DEFAULT 'USD'::text,
    expense_date date NOT NULL,
    status text NOT NULL DEFAULT 'paid'::text,
    notes text,
    created_by uuid,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_incomes (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    description text NOT NULL,
    category text NOT NULL DEFAULT 'other_income'::text,
    amount numeric NOT NULL,
    currency text NOT NULL DEFAULT 'USD'::text,
    income_date date NOT NULL,
    status text NOT NULL DEFAULT 'confirmed'::text,
    notes text,
    created_by uuid,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_payments (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    amount numeric NOT NULL,
    currency text NOT NULL DEFAULT 'USD'::text,
    status text NOT NULL DEFAULT 'approved'::text,
    method text,
    period_start date NOT NULL,
    notes text,
    created_by uuid,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.post_comments (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    post_id uuid,
    user_id uuid,
    comment_text text NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.post_likes (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    post_id uuid,
    user_id uuid,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.posts (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid,
    content text NOT NULL,
    media_url text,
    type post_type DEFAULT 'general'::post_type,
    metadata jsonb DEFAULT '{}'::jsonb,
    likes_count integer DEFAULT 0,
    comments_count integer DEFAULT 0,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.pr_movements (
    slug text NOT NULL,
    name text NOT NULL,
    category text NOT NULL,
    record_type text NOT NULL,
    sort_order integer NOT NULL DEFAULT 0,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    tenant_id uuid NOT NULL
);

CREATE TABLE public.product_events (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid,
    user_id uuid,
    name text NOT NULL,
    props jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    full_name text,
    avatar_url text,
    role user_role DEFAULT 'member'::user_role,
    is_solvent boolean DEFAULT false,
    qr_code uuid DEFAULT gen_random_uuid(),
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    plan uuid,
    birth_date date,
    sex text,
    height_cm numeric,
    weight_kg numeric,
    phone text,
    level text,
    crossfit_years numeric,
    home_box text,
    has_allergies boolean,
    allergies_text text,
    has_medical_condition boolean,
    medical_condition_text text,
    has_injury boolean,
    injury_text text,
    emergency_contact_name text,
    emergency_contact_phone text,
    onboarding_affidavit_accepted_at timestamp with time zone,
    onboarding_affidavit_version integer NOT NULL DEFAULT 1,
    onboarding_affidavit_truth boolean NOT NULL DEFAULT false,
    onboarding_affidavit_fit boolean NOT NULL DEFAULT false,
    onboarding_affidavit_release boolean NOT NULL DEFAULT false,
    inscription_plan inscription_tier DEFAULT 'standard'::inscription_tier,
    inscription_paid boolean DEFAULT false,
    instagram text,
    admin_note text,
    inscription_cost real NOT NULL DEFAULT '0'::real,
    discount numeric,
    tenant_id uuid,
    salary_tier_id uuid,
    plan_period_start timestamp with time zone,
    last_expiry_reminder_sent_at timestamp with time zone,
    onboarding_affidavit_terms boolean NOT NULL DEFAULT false,
    plan_usage_offset integer NOT NULL DEFAULT 0,
    plan_usage_offset_week_start date,
    allow_birthday_milestone boolean DEFAULT true,
    weekly_goal smallint
);

CREATE TABLE public.push_tokens (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    expo_push_token text NOT NULL,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tenant_ai_usage (
    tenant_id uuid NOT NULL,
    period_ym text NOT NULL,
    questions_used integer NOT NULL DEFAULT 0,
    prompt_tokens integer NOT NULL DEFAULT 0,
    completion_tokens integer NOT NULL DEFAULT 0,
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tenant_checkin_codes (
    tenant_id uuid NOT NULL,
    code text NOT NULL,
    accept_legacy_qr boolean NOT NULL DEFAULT false,
    rotated_at timestamp with time zone NOT NULL DEFAULT now(),
    rotated_by uuid
);

CREATE TABLE public.tenant_setup_progress (
    tenant_id uuid NOT NULL,
    steps jsonb NOT NULL DEFAULT '{}'::jsonb,
    dismissed_at timestamp with time zone,
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tenant_signups (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    tenant_id uuid NOT NULL,
    owner_user_id uuid,
    owner_name text NOT NULL,
    email text NOT NULL,
    phone_e164 text,
    instagram text,
    city text,
    ip_hash text,
    user_agent text,
    captcha_ok boolean NOT NULL DEFAULT false,
    possible_duplicate boolean NOT NULL DEFAULT false,
    email_verified_at timestamp with time zone,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tenants (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    name text NOT NULL,
    slug text NOT NULL,
    plan_type tenant_plan_type NOT NULL DEFAULT 'basic'::tenant_plan_type,
    settings jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    timezone text NOT NULL DEFAULT 'UTC'::text,
    platform_plan text NOT NULL DEFAULT 'trial'::text,
    platform_plan_started_at timestamp with time zone NOT NULL DEFAULT now(),
    trial_ends_at timestamp with time zone,
    is_active boolean NOT NULL DEFAULT true,
    deactivated_at timestamp with time zone,
    deactivation_reason text,
    ai_monthly_question_limit integer,
    signup_source text NOT NULL DEFAULT 'hq'::text,
    owner_user_id uuid,
    activated_at timestamp with time zone,
    last_staff_login_at timestamp with time zone,
    inactive_flagged_at timestamp with time zone,
    trial_extended_days integer NOT NULL DEFAULT 0,
    is_demo boolean NOT NULL DEFAULT false,
    demo_expires_at timestamp with time zone,
    demo_label text,
    demo_source text
);

CREATE TABLE public.wod_results (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    wod_id uuid,
    user_id uuid,
    division wod_division NOT NULL DEFAULT 'RX'::wod_division,
    score_value numeric NOT NULL,
    score_display text NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    tenant_id uuid
);

CREATE TABLE public.wods (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    date date NOT NULL,
    title text,
    content text,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()),
    score_type text DEFAULT 'none'::text,
    tenant_id uuid
);

-- Storage tables are managed by the Supabase platform. Included as
-- a reference of what production actually has; do not apply these
-- CREATE TABLE statements to a managed Supabase project.

CREATE TABLE storage.bucket_lifecycle_states (
    bucket_id text NOT NULL,
    generation uuid,
    next_run_at timestamp with time zone,
    claim_id uuid,
    claim_until timestamp with time zone,
    continuation jsonb,
    last_started_at timestamp with time zone,
    last_completed_at timestamp with time zone,
    last_success_at timestamp with time zone,
    last_result jsonb,
    failure_count integer NOT NULL DEFAULT 0,
    last_error jsonb,
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE storage.buckets (
    id text NOT NULL,
    name text NOT NULL,
    owner uuid,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    public boolean DEFAULT false,
    avif_autodetection boolean DEFAULT false,
    file_size_limit bigint,
    allowed_mime_types text[],
    owner_id text,
    type storage.buckettype NOT NULL DEFAULT 'STANDARD'::storage.buckettype,
    versioning_status text NOT NULL DEFAULT 'DISABLED'::text,
    lifecycle_configuration jsonb,
    lifecycle_configuration_generation uuid
);

CREATE TABLE storage.buckets_analytics (
    name text NOT NULL,
    type storage.buckettype NOT NULL DEFAULT 'ANALYTICS'::storage.buckettype,
    format text NOT NULL DEFAULT 'ICEBERG'::text,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    deleted_at timestamp with time zone
);

CREATE TABLE storage.buckets_vectors (
    id text NOT NULL,
    type storage.buckettype NOT NULL DEFAULT 'VECTOR'::storage.buckettype,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE storage.lifecycle_abandoned_artifacts (
    bucket_id text NOT NULL,
    key text NOT NULL,
    name text NOT NULL,
    version text,
    attempted_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE storage.migrations (
    id integer NOT NULL,
    name character varying(100) NOT NULL,
    hash character varying(40) NOT NULL,
    executed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE storage.objects (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    bucket_id text,
    name text,
    owner uuid,
    created_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    last_accessed_at timestamp with time zone DEFAULT now(),
    metadata jsonb,
    path_tokens text[] GENERATED ALWAYS AS (string_to_array(name, '/'::text)) STORED,
    version text,
    owner_id text,
    user_metadata jsonb,
    archived_at timestamp with time zone,
    is_delete_marker boolean NOT NULL DEFAULT false,
    is_versioned boolean NOT NULL DEFAULT false
);

CREATE TABLE storage.s3_multipart_uploads (
    id text NOT NULL,
    in_progress_size bigint NOT NULL DEFAULT 0,
    upload_signature text NOT NULL,
    bucket_id text NOT NULL,
    key text COLLATE "C" NOT NULL,
    version text NOT NULL,
    owner_id text,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    user_metadata jsonb,
    metadata jsonb
);

CREATE TABLE storage.s3_multipart_uploads_parts (
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    upload_id text NOT NULL,
    size bigint NOT NULL DEFAULT 0,
    part_number integer NOT NULL,
    bucket_id text NOT NULL,
    key text COLLATE "C" NOT NULL,
    etag text NOT NULL,
    owner_id text,
    version text NOT NULL,
    created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE storage.vector_indexes (
    id text NOT NULL DEFAULT gen_random_uuid(),
    name text COLLATE "C" NOT NULL,
    bucket_id text NOT NULL,
    data_type text NOT NULL,
    dimension integer NOT NULL,
    distance_metric text NOT NULL,
    metadata_configuration jsonb,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- Constraints (primary, unique, check, then foreign keys)
-- ---------------------------------------------------------------------------

ALTER TABLE public.bookings ADD CONSTRAINT bookings_pkey PRIMARY KEY (id);

ALTER TABLE public.box_settings ADD CONSTRAINT box_settings_pkey PRIMARY KEY (tenant_id, key);

ALTER TABLE public.checkin_overrides ADD CONSTRAINT checkin_overrides_pkey PRIMARY KEY (id);

ALTER TABLE public.class_types ADD CONSTRAINT class_types_pkey PRIMARY KEY (id);

ALTER TABLE public.class_waitlist ADD CONSTRAINT class_waitlist_pkey PRIMARY KEY (id);

ALTER TABLE public.classes ADD CONSTRAINT classes_pkey PRIMARY KEY (id);

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_pkey PRIMARY KEY (id);

ALTER TABLE public.coach_salary_tier_rates ADD CONSTRAINT coach_salary_tier_rates_pkey PRIMARY KEY (id);

ALTER TABLE public.coach_salary_tiers ADD CONSTRAINT coach_salary_tiers_pkey PRIMARY KEY (id);

ALTER TABLE public.expenses ADD CONSTRAINT expenses_pkey PRIMARY KEY (id);

ALTER TABLE public.feedback ADD CONSTRAINT feedback_pkey PRIMARY KEY (id);

ALTER TABLE public.guest_athletes ADD CONSTRAINT guest_athletes_pkey PRIMARY KEY (id);

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_pkey PRIMARY KEY (id);

ALTER TABLE public.hq_import_jobs ADD CONSTRAINT hq_import_jobs_pkey PRIMARY KEY (id);

ALTER TABLE public.incomes ADD CONSTRAINT incomes_pkey PRIMARY KEY (id);

ALTER TABLE public.intervention_events ADD CONSTRAINT intervention_events_pkey PRIMARY KEY (id);

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_pkey PRIMARY KEY (id);

ALTER TABLE public.membership_plans ADD CONSTRAINT membership_plans_pkey PRIMARY KEY (id);

ALTER TABLE public.milestones_achieved ADD CONSTRAINT milestones_achieved_pkey PRIMARY KEY (id);

ALTER TABLE public.news ADD CONSTRAINT news_pkey PRIMARY KEY (id);

ALTER TABLE public.notification_outbox ADD CONSTRAINT notification_outbox_pkey PRIMARY KEY (id);

ALTER TABLE public.payment_methods ADD CONSTRAINT payment_methods_pkey PRIMARY KEY (id);

ALTER TABLE public.payments ADD CONSTRAINT payments_pkey PRIMARY KEY (id);

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_pkey PRIMARY KEY (id);

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_pkey PRIMARY KEY (id);

ALTER TABLE public.platform_expenses ADD CONSTRAINT platform_expenses_pkey PRIMARY KEY (id);

ALTER TABLE public.platform_incomes ADD CONSTRAINT platform_incomes_pkey PRIMARY KEY (id);

ALTER TABLE public.platform_payments ADD CONSTRAINT platform_payments_pkey PRIMARY KEY (id);

ALTER TABLE public.post_comments ADD CONSTRAINT post_comments_pkey PRIMARY KEY (id);

ALTER TABLE public.post_likes ADD CONSTRAINT post_likes_pkey PRIMARY KEY (id);

ALTER TABLE public.posts ADD CONSTRAINT posts_pkey PRIMARY KEY (id);

ALTER TABLE public.pr_movements ADD CONSTRAINT pr_movements_pkey PRIMARY KEY (tenant_id, slug);

ALTER TABLE public.product_events ADD CONSTRAINT product_events_pkey PRIMARY KEY (id);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);

ALTER TABLE public.push_tokens ADD CONSTRAINT push_tokens_pkey PRIMARY KEY (id);

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_pkey PRIMARY KEY (tenant_id, period_ym);

ALTER TABLE public.tenant_checkin_codes ADD CONSTRAINT tenant_checkin_codes_pkey PRIMARY KEY (tenant_id);

ALTER TABLE public.tenant_setup_progress ADD CONSTRAINT tenant_setup_progress_pkey PRIMARY KEY (tenant_id);

ALTER TABLE public.tenant_signups ADD CONSTRAINT tenant_signups_pkey PRIMARY KEY (id);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_pkey PRIMARY KEY (id);

ALTER TABLE public.wod_results ADD CONSTRAINT wod_results_pkey PRIMARY KEY (id);

ALTER TABLE public.wods ADD CONSTRAINT wods_pkey PRIMARY KEY (id);

ALTER TABLE public.bookings ADD CONSTRAINT bookings_user_id_class_id_key UNIQUE (user_id, class_id);

ALTER TABLE public.class_types ADD CONSTRAINT class_types_tenant_name_key UNIQUE (tenant_id, name);

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_booking_id_key UNIQUE (booking_id);

ALTER TABLE public.coach_salary_tier_rates ADD CONSTRAINT coach_salary_tier_rates_tier_id_class_type_key UNIQUE (tier_id, class_type);

ALTER TABLE public.coach_salary_tiers ADD CONSTRAINT coach_salary_tiers_tenant_id_name_key UNIQUE (tenant_id, name);

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_class_guest_unique UNIQUE (class_id, guest_athlete_id);

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_tenant_id_member_id_signal_key_key UNIQUE (tenant_id, member_id, signal_key);

ALTER TABLE public.milestones_achieved ADD CONSTRAINT milestones_achieved_user_id_tenant_id_milestone_type_milest_key UNIQUE (user_id, tenant_id, milestone_type, milestone_value);

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_tenant_id_key UNIQUE (tenant_id);

ALTER TABLE public.post_likes ADD CONSTRAINT post_likes_post_id_user_id_key UNIQUE (post_id, user_id);

ALTER TABLE public.post_likes ADD CONSTRAINT unique_user_post_like UNIQUE (user_id, post_id);

ALTER TABLE public.push_tokens ADD CONSTRAINT push_tokens_expo_push_token_key UNIQUE (expo_push_token);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_slug_key UNIQUE (slug);

ALTER TABLE public.wod_results ADD CONSTRAINT wod_results_wod_id_user_id_key UNIQUE (wod_id, user_id);

ALTER TABLE public.wods ADD CONSTRAINT wods_tenant_date_key UNIQUE (tenant_id, date);

ALTER TABLE public.class_types ADD CONSTRAINT class_types_default_duration_min_check CHECK (default_duration_min > 0 AND default_duration_min <= 480);

ALTER TABLE public.class_waitlist ADD CONSTRAINT class_waitlist_status_check CHECK (status = ANY (ARRAY['active'::text, 'promoted'::text, 'cancelled'::text, 'ineligible'::text]));

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_rating_check CHECK (rating >= 1 AND rating <= 5);

ALTER TABLE public.coach_salary_tier_rates ADD CONSTRAINT coach_salary_tier_rates_rate_usd_check CHECK (rate_usd >= 0::numeric);

ALTER TABLE public.feedback ADD CONSTRAINT feedback_rating_check CHECK (rating >= 1 AND rating <= 5);

ALTER TABLE public.guest_athletes ADD CONSTRAINT guest_athletes_name_nonempty CHECK (length(TRIM(BOTH FROM full_name)) > 0);

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_status_check CHECK (status = ANY (ARRAY['booked'::text, 'attended'::text, 'no_show'::text]));

ALTER TABLE public.hq_import_jobs ADD CONSTRAINT hq_import_jobs_kind_check CHECK (kind = ANY (ARRAY['plans'::text, 'members'::text]));

ALTER TABLE public.hq_import_jobs ADD CONSTRAINT hq_import_jobs_status_check CHECK (status = ANY (ARRAY['validated'::text, 'committed'::text, 'failed'::text]));

ALTER TABLE public.incomes ADD CONSTRAINT incomes_amount_check CHECK (amount > 0::numeric);

ALTER TABLE public.incomes ADD CONSTRAINT incomes_category_check CHECK (category = ANY (ARRAY['merchandise_sales'::text, 'supplement_sales'::text, 'food_beverage_sales'::text, 'workshops_seminars'::text, 'events_competitions'::text, 'space_rental'::text, 'sponsorships'::text, 'income_adjustments'::text, 'other_income'::text]));

ALTER TABLE public.incomes ADD CONSTRAINT incomes_currency_check CHECK (currency = ANY (ARRAY['EUR'::text, 'USD'::text, 'VES'::text]));

ALTER TABLE public.incomes ADD CONSTRAINT incomes_status_check CHECK (status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'cancelled'::text]));

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_monthly_value_check CHECK (monthly_value >= 0::numeric);

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_priority_check CHECK (priority = ANY (ARRAY['urgent'::text, 'high'::text, 'medium'::text]));

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_recovered_amount_check CHECK (recovered_amount >= 0::numeric);

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_signal_type_check CHECK (signal_type = ANY (ARRAY['payment'::text, 'attendance'::text, 'onboarding'::text, 'no_show'::text, 'feedback'::text, 'registration'::text]));

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_status_check CHECK (status = ANY (ARRAY['open'::text, 'contacted'::text, 'snoozed'::text, 'resolved'::text, 'escalated'::text]));

ALTER TABLE public.payment_methods ADD CONSTRAINT payment_methods_method_type_check CHECK (method_type = ANY (ARRAY['pago_movil'::text, 'zelle'::text, 'binance'::text, 'efectivo'::text, 'otro'::text]));

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_integer_check CHECK (record_type = 'weight'::text OR value = trunc(value));

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_record_type_check CHECK (record_type = ANY (ARRAY['weight'::text, 'reps'::text, 'time'::text]));

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_unit_check CHECK (record_type = 'weight'::text AND (unit = ANY (ARRAY['kg'::text, 'lb'::text])) OR record_type = 'reps'::text AND unit = 'reps'::text OR record_type = 'time'::text AND unit = 's'::text);

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_value_check CHECK (value > 0::numeric);

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_starting_active_members_check CHECK (starting_active_members >= 0);

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_starting_at_risk_check CHECK (starting_at_risk >= 0);

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_starting_mrr_check CHECK (starting_mrr >= 0::numeric);

ALTER TABLE public.platform_expenses ADD CONSTRAINT platform_expenses_amount_check CHECK (amount >= 0::numeric);

ALTER TABLE public.platform_expenses ADD CONSTRAINT platform_expenses_status_check CHECK (status = ANY (ARRAY['pending'::text, 'paid'::text, 'due'::text]));

ALTER TABLE public.platform_incomes ADD CONSTRAINT platform_incomes_amount_check CHECK (amount >= 0::numeric);

ALTER TABLE public.platform_incomes ADD CONSTRAINT platform_incomes_status_check CHECK (status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'cancelled'::text]));

ALTER TABLE public.platform_payments ADD CONSTRAINT platform_payments_amount_check CHECK (amount >= 0::numeric);

ALTER TABLE public.platform_payments ADD CONSTRAINT platform_payments_status_check CHECK (status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]));

ALTER TABLE public.pr_movements ADD CONSTRAINT pr_movements_category_check CHECK (category = ANY (ARRAY['weightlifting'::text, 'gymnastics'::text, 'conditioning'::text, 'benchmark_wods'::text, 'bodyweight'::text]));

ALTER TABLE public.pr_movements ADD CONSTRAINT pr_movements_record_type_check CHECK (record_type = ANY (ARRAY['weight'::text, 'reps'::text, 'time'::text]));

ALTER TABLE public.profiles ADD CONSTRAINT profiles_admin_note_check CHECK (length(admin_note) <= 150);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_level_check CHECK (level IS NULL OR (level = ANY (ARRAY['Beginner'::text, 'Intermediate'::text, 'Advanced'::text])));

ALTER TABLE public.profiles ADD CONSTRAINT profiles_plan_usage_offset_check CHECK (plan_usage_offset >= '-1000'::integer AND plan_usage_offset <= 1000);

ALTER TABLE public.profiles ADD CONSTRAINT profiles_weekly_goal_range CHECK (weekly_goal IS NULL OR weekly_goal >= 1 AND weekly_goal <= 7);

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_completion_tokens_check CHECK (completion_tokens >= 0);

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_period_ym_check CHECK (period_ym ~ '^\d{4}-\d{2}$'::text);

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_prompt_tokens_check CHECK (prompt_tokens >= 0);

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_questions_used_check CHECK (questions_used >= 0);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_ai_monthly_question_limit_check CHECK (ai_monthly_question_limit IS NULL OR ai_monthly_question_limit >= 0 AND ai_monthly_question_limit <= 10000);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_deactivation_reason_length_check CHECK (deactivation_reason IS NULL OR char_length(deactivation_reason) <= 500);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_demo_expiry_check CHECK (NOT is_demo OR demo_expires_at IS NOT NULL);

ALTER TABLE public.tenants ADD CONSTRAINT tenants_platform_plan_check CHECK (platform_plan = ANY (ARRAY['trial'::text, 'starter'::text, 'growth'::text, 'pro'::text]));

ALTER TABLE public.tenants ADD CONSTRAINT tenants_signup_source_check CHECK (signup_source = ANY (ARRAY['hq'::text, 'self_serve'::text]));

ALTER TABLE public.tenants ADD CONSTRAINT tenants_trial_extended_days_check CHECK (trial_extended_days >= 0 AND trial_extended_days <= 3650);

-- Foreign keys

ALTER TABLE public.bookings ADD CONSTRAINT bookings_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id);

ALTER TABLE public.bookings ADD CONSTRAINT bookings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.bookings ADD CONSTRAINT bookings_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id);

ALTER TABLE public.box_settings ADD CONSTRAINT box_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.checkin_overrides ADD CONSTRAINT checkin_overrides_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;

ALTER TABLE public.checkin_overrides ADD CONSTRAINT checkin_overrides_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.checkin_overrides ADD CONSTRAINT checkin_overrides_staff_id_fkey FOREIGN KEY (staff_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.checkin_overrides ADD CONSTRAINT checkin_overrides_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.class_types ADD CONSTRAINT class_types_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.class_waitlist ADD CONSTRAINT class_waitlist_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

ALTER TABLE public.class_waitlist ADD CONSTRAINT class_waitlist_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.class_waitlist ADD CONSTRAINT class_waitlist_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.classes ADD CONSTRAINT classes_coach_id_fkey FOREIGN KEY (coach_id) REFERENCES profiles(id);

ALTER TABLE public.classes ADD CONSTRAINT classes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE;

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_coach_id_fkey FOREIGN KEY (coach_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.coach_feedback ADD CONSTRAINT coach_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.coach_salary_tier_rates ADD CONSTRAINT coach_salary_tier_rates_tier_id_fkey FOREIGN KEY (tier_id) REFERENCES coach_salary_tiers(id) ON DELETE CASCADE;

ALTER TABLE public.expenses ADD CONSTRAINT expenses_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id);

ALTER TABLE public.expenses ADD CONSTRAINT expenses_payment_method_fkey FOREIGN KEY (payment_method) REFERENCES payment_methods(id);

ALTER TABLE public.expenses ADD CONSTRAINT expenses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.feedback ADD CONSTRAINT feedback_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id);

ALTER TABLE public.feedback ADD CONSTRAINT feedback_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.feedback ADD CONSTRAINT feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id);

ALTER TABLE public.guest_athletes ADD CONSTRAINT guest_athletes_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.guest_athletes ADD CONSTRAINT guest_athletes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_guest_athlete_id_fkey FOREIGN KEY (guest_athlete_id) REFERENCES guest_athletes(id) ON DELETE CASCADE;

ALTER TABLE public.guest_bookings ADD CONSTRAINT guest_bookings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.hq_import_jobs ADD CONSTRAINT hq_import_jobs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.incomes ADD CONSTRAINT incomes_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id);

ALTER TABLE public.incomes ADD CONSTRAINT incomes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.intervention_events ADD CONSTRAINT intervention_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.intervention_events ADD CONSTRAINT intervention_events_intervention_id_fkey FOREIGN KEY (intervention_id) REFERENCES member_interventions(id) ON DELETE CASCADE;

ALTER TABLE public.intervention_events ADD CONSTRAINT intervention_events_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.member_interventions ADD CONSTRAINT member_interventions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.membership_plans ADD CONSTRAINT membership_plans_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.milestones_achieved ADD CONSTRAINT milestones_achieved_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.milestones_achieved ADD CONSTRAINT milestones_achieved_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.news ADD CONSTRAINT news_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.payment_methods ADD CONSTRAINT payment_methods_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.payments ADD CONSTRAINT payments_payment_method_id_fkey FOREIGN KEY (payment_method_id) REFERENCES payment_methods(id) ON DELETE SET NULL;

ALTER TABLE public.payments ADD CONSTRAINT payments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.payments ADD CONSTRAINT payments_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id);

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_tenant_movement_fkey FOREIGN KEY (tenant_id, movement_slug) REFERENCES pr_movements(tenant_id, slug);

ALTER TABLE public.personal_records ADD CONSTRAINT personal_records_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.pilot_baselines ADD CONSTRAINT pilot_baselines_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.platform_payments ADD CONSTRAINT platform_payments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.post_comments ADD CONSTRAINT post_comments_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;

ALTER TABLE public.post_comments ADD CONSTRAINT post_comments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.post_comments ADD CONSTRAINT post_comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.post_likes ADD CONSTRAINT post_likes_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;

ALTER TABLE public.post_likes ADD CONSTRAINT post_likes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.post_likes ADD CONSTRAINT post_likes_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.posts ADD CONSTRAINT posts_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.posts ADD CONSTRAINT posts_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.pr_movements ADD CONSTRAINT pr_movements_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.product_events ADD CONSTRAINT product_events_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE SET NULL;

ALTER TABLE public.profiles ADD CONSTRAINT fk_profiles_membership_plans FOREIGN KEY (plan) REFERENCES membership_plans(id) ON DELETE SET NULL;

ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.profiles ADD CONSTRAINT profiles_salary_tier_id_fkey FOREIGN KEY (salary_tier_id) REFERENCES coach_salary_tiers(id) ON DELETE SET NULL;

ALTER TABLE public.profiles ADD CONSTRAINT profiles_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.push_tokens ADD CONSTRAINT push_tokens_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.push_tokens ADD CONSTRAINT push_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.tenant_ai_usage ADD CONSTRAINT tenant_ai_usage_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.tenant_checkin_codes ADD CONSTRAINT tenant_checkin_codes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.tenant_setup_progress ADD CONSTRAINT tenant_setup_progress_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.tenant_signups ADD CONSTRAINT tenant_signups_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id) ON DELETE CASCADE;

ALTER TABLE public.wod_results ADD CONSTRAINT wod_results_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE public.wod_results ADD CONSTRAINT wod_results_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.wod_results ADD CONSTRAINT wod_results_wod_id_fkey FOREIGN KEY (wod_id) REFERENCES wods(id) ON DELETE CASCADE;

ALTER TABLE public.wods ADD CONSTRAINT wods_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES tenants(id);

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_states_pkey PRIMARY KEY (bucket_id);

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_pkey PRIMARY KEY (id);

ALTER TABLE storage.buckets_analytics ADD CONSTRAINT buckets_analytics_pkey PRIMARY KEY (id);

ALTER TABLE storage.buckets_vectors ADD CONSTRAINT buckets_vectors_pkey PRIMARY KEY (id);

ALTER TABLE storage.lifecycle_abandoned_artifacts ADD CONSTRAINT lifecycle_abandoned_artifacts_pkey PRIMARY KEY (bucket_id, key);

ALTER TABLE storage.migrations ADD CONSTRAINT migrations_pkey PRIMARY KEY (id);

ALTER TABLE storage.objects ADD CONSTRAINT objects_pkey PRIMARY KEY (id);

ALTER TABLE storage.s3_multipart_uploads ADD CONSTRAINT s3_multipart_uploads_pkey PRIMARY KEY (id);

ALTER TABLE storage.s3_multipart_uploads_parts ADD CONSTRAINT s3_multipart_uploads_parts_pkey PRIMARY KEY (id);

ALTER TABLE storage.vector_indexes ADD CONSTRAINT vector_indexes_pkey PRIMARY KEY (id);

ALTER TABLE storage.migrations ADD CONSTRAINT migrations_name_key UNIQUE (name);

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_continuation_object_check CHECK (continuation IS NULL OR jsonb_typeof(continuation) = 'object'::text);

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_failure_count_check CHECK (failure_count >= 0);

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_last_result_object_check CHECK (last_result IS NULL OR jsonb_typeof(last_result) = 'object'::text);

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_recovery_due_check CHECK (next_run_at IS NOT NULL OR NOT jsonb_path_exists(COALESCE(continuation, '{}'::jsonb), '$."batch"."inFlight"'::jsonpath));

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_lifecycle_configuration_pair_check CHECK ((lifecycle_configuration IS NULL) = (lifecycle_configuration_generation IS NULL));

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_lifecycle_configuration_shape_check CHECK (lifecycle_configuration IS NULL OR jsonb_typeof(lifecycle_configuration) = 'object'::text AND lifecycle_configuration ? 'rules'::text AND
CASE
    WHEN jsonb_typeof(lifecycle_configuration -> 'rules'::text) = 'array'::text THEN jsonb_array_length(lifecycle_configuration -> 'rules'::text) >= 1 AND jsonb_array_length(lifecycle_configuration -> 'rules'::text) <= 1000
    ELSE false
END);

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_lifecycle_configuration_standard_only_check CHECK (type = 'STANDARD'::storage.buckettype OR lifecycle_configuration IS NULL AND lifecycle_configuration_generation IS NULL);

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_versioning_standard_only_check CHECK (type = 'STANDARD'::storage.buckettype OR versioning_status = 'DISABLED'::text);

ALTER TABLE storage.buckets ADD CONSTRAINT buckets_versioning_status_check CHECK (versioning_status = ANY (ARRAY['DISABLED'::text, 'ENABLED'::text, 'SUSPENDED'::text]));

ALTER TABLE storage.bucket_lifecycle_states ADD CONSTRAINT bucket_lifecycle_states_bucket_id_fkey FOREIGN KEY (bucket_id) REFERENCES storage.buckets(id) ON DELETE CASCADE;

ALTER TABLE storage.objects ADD CONSTRAINT "objects_bucketId_fkey" FOREIGN KEY (bucket_id) REFERENCES storage.buckets(id);

ALTER TABLE storage.s3_multipart_uploads ADD CONSTRAINT s3_multipart_uploads_bucket_id_fkey FOREIGN KEY (bucket_id) REFERENCES storage.buckets(id);

ALTER TABLE storage.s3_multipart_uploads_parts ADD CONSTRAINT s3_multipart_uploads_parts_bucket_id_fkey FOREIGN KEY (bucket_id) REFERENCES storage.buckets(id);

ALTER TABLE storage.s3_multipart_uploads_parts ADD CONSTRAINT s3_multipart_uploads_parts_upload_id_fkey FOREIGN KEY (upload_id) REFERENCES storage.s3_multipart_uploads(id) ON DELETE CASCADE;

ALTER TABLE storage.vector_indexes ADD CONSTRAINT vector_indexes_bucket_id_fkey FOREIGN KEY (bucket_id) REFERENCES storage.buckets_vectors(id);

-- ---------------------------------------------------------------------------
-- Indexes (excluding those already created by PRIMARY KEY / UNIQUE constraints)
-- ---------------------------------------------------------------------------

CREATE INDEX checkin_overrides_tenant_created_idx ON public.checkin_overrides USING btree (tenant_id, created_at DESC);

CREATE INDEX class_types_tenant_active_sort ON public.class_types USING btree (tenant_id, is_active, sort_order);

CREATE UNIQUE INDEX class_waitlist_one_active_per_member ON public.class_waitlist USING btree (class_id, user_id) WHERE (status = 'active'::text);

CREATE INDEX class_waitlist_promotion_queue ON public.class_waitlist USING btree (class_id, joined_at, id) WHERE (status = 'active'::text);

CREATE INDEX class_waitlist_tenant_status ON public.class_waitlist USING btree (tenant_id, status);

CREATE INDEX guest_athletes_tenant_created_idx ON public.guest_athletes USING btree (tenant_id, created_at DESC);

CREATE INDEX guest_athletes_tenant_name_idx ON public.guest_athletes USING btree (tenant_id, lower(full_name));

CREATE INDEX guest_bookings_class_status_idx ON public.guest_bookings USING btree (class_id, status);

CREATE INDEX guest_bookings_tenant_idx ON public.guest_bookings USING btree (tenant_id);

CREATE INDEX hq_import_jobs_tenant_idx ON public.hq_import_jobs USING btree (tenant_id, created_at DESC);

CREATE INDEX idx_incomes_category ON public.incomes USING btree (category);

CREATE INDEX idx_incomes_income_date ON public.incomes USING btree (income_date DESC);

CREATE INDEX intervention_events_intervention_created_idx ON public.intervention_events USING btree (intervention_id, created_at DESC);

CREATE INDEX member_interventions_assignee_due_idx ON public.member_interventions USING btree (assigned_to, due_at) WHERE (status = ANY (ARRAY['open'::text, 'contacted'::text, 'escalated'::text]));

CREATE INDEX member_interventions_tenant_status_idx ON public.member_interventions USING btree (tenant_id, status, priority);

CREATE INDEX idx_milestones_achieved_push_pending ON public.milestones_achieved USING btree (push_sent_at) WHERE (push_sent_at IS NULL);

CREATE INDEX idx_milestones_achieved_type ON public.milestones_achieved USING btree (milestone_type);

CREATE INDEX idx_milestones_achieved_user_tenant ON public.milestones_achieved USING btree (user_id, tenant_id);

CREATE UNIQUE INDEX notification_outbox_class_reminder_booking_uidx ON public.notification_outbox USING btree (((payload ->> 'booking_id'::text))) WHERE (kind = 'class_reminder'::text);

CREATE UNIQUE INDEX notification_outbox_streak_at_risk_week ON public.notification_outbox USING btree (user_id, ((payload ->> 'week'::text))) WHERE (kind = 'streak_at_risk'::text);

CREATE UNIQUE INDEX payments_tenant_reference_live_uniq ON public.payments USING btree (tenant_id, ai_extracted_reference) WHERE ((ai_extracted_reference IS NOT NULL) AND (status = ANY (ARRAY['pending'::payment_status, 'approved'::payment_status])));

CREATE INDEX payments_user_status_period_idx ON public.payments USING btree (user_id, status, plan_period_start);

CREATE INDEX personal_records_user_idx ON public.personal_records USING btree (user_id);

CREATE INDEX personal_records_user_movement_idx ON public.personal_records USING btree (user_id, movement_slug);

CREATE INDEX platform_expenses_date_idx ON public.platform_expenses USING btree (expense_date DESC);

CREATE INDEX platform_incomes_date_idx ON public.platform_incomes USING btree (income_date DESC);

CREATE INDEX platform_payments_period_idx ON public.platform_payments USING btree (period_start DESC);

CREATE INDEX platform_payments_tenant_idx ON public.platform_payments USING btree (tenant_id, period_start DESC);

CREATE INDEX product_events_name_created_idx ON public.product_events USING btree (name, created_at DESC);

CREATE INDEX product_events_tenant_idx ON public.product_events USING btree (tenant_id, created_at DESC);

CREATE UNIQUE INDEX profiles_phone_unique_not_null ON public.profiles USING btree (phone) WHERE ((phone IS NOT NULL) AND (btrim(phone) <> ''::text));

CREATE INDEX tenant_ai_usage_period_ym_idx ON public.tenant_ai_usage USING btree (period_ym);

CREATE UNIQUE INDEX tenant_checkin_codes_code_uidx ON public.tenant_checkin_codes USING btree (code);

CREATE UNIQUE INDEX tenant_signups_email_lower_idx ON public.tenant_signups USING btree (lower(email));

CREATE INDEX tenant_signups_instagram_idx ON public.tenant_signups USING btree (lower(instagram));

CREATE INDEX tenant_signups_phone_e164_idx ON public.tenant_signups USING btree (phone_e164);

CREATE INDEX tenant_signups_tenant_id_idx ON public.tenant_signups USING btree (tenant_id);

CREATE INDEX tenants_demo_idx ON public.tenants USING btree (demo_expires_at) WHERE is_demo;

CREATE INDEX bucket_lifecycle_states_due_idx ON storage.bucket_lifecycle_states USING btree (next_run_at, bucket_id) WHERE (next_run_at IS NOT NULL);

CREATE UNIQUE INDEX bname ON storage.buckets USING btree (name);

CREATE UNIQUE INDEX buckets_analytics_unique_name_idx ON storage.buckets_analytics USING btree (name) WHERE (deleted_at IS NULL);

CREATE INDEX lifecycle_abandoned_artifacts_attempted_at_idx ON storage.lifecycle_abandoned_artifacts USING btree (attempted_at);

CREATE INDEX idx_objects_bucket_id_name ON storage.objects USING btree (bucket_id, name COLLATE "C");

CREATE INDEX idx_objects_bucket_id_name_lower ON storage.objects USING btree (bucket_id, lower(name) COLLATE "C");

CREATE UNIQUE INDEX idx_objects_current_version ON storage.objects USING btree (bucket_id, name COLLATE "C") WHERE (archived_at IS NULL);

CREATE INDEX idx_objects_delete_markers ON storage.objects USING btree (bucket_id, name COLLATE "C") WHERE is_delete_marker;

CREATE UNIQUE INDEX idx_objects_null_version ON storage.objects USING btree (bucket_id, name COLLATE "C") WHERE (NOT is_versioned);

CREATE INDEX name_prefix_search ON storage.objects USING btree (name text_pattern_ops);

CREATE INDEX objects_archived_due_idx ON storage.objects USING btree (bucket_id, archived_at, name COLLATE "C") INCLUDE (id, version, is_delete_marker) WHERE (archived_at IS NOT NULL);

CREATE UNIQUE INDEX objects_archived_order_uq ON storage.objects USING btree (bucket_id, name COLLATE "C", archived_at) WHERE (archived_at IS NOT NULL);

CREATE UNIQUE INDEX objects_bucket_id_name_version_key ON storage.objects USING btree (bucket_id, name COLLATE "C", version) NULLS NOT DISTINCT;

CREATE INDEX idx_multipart_uploads_list ON storage.s3_multipart_uploads USING btree (bucket_id, key, created_at);

CREATE INDEX idx_multipart_uploads_parts_upload_part ON storage.s3_multipart_uploads_parts USING btree (upload_id, part_number);

CREATE UNIQUE INDEX vector_indexes_name_bucket_id_idx ON storage.vector_indexes USING btree (name, bucket_id);

-- ---------------------------------------------------------------------------
-- Functions and procedures (full source from pg_get_functiondef)
-- ---------------------------------------------------------------------------

-- Schema private

CREATE OR REPLACE FUNCTION private.add_calendar_months(p_date date, p_months integer)
 RETURNS date
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
  y integer := extract(year FROM p_date)::integer;
  m integer := extract(month FROM p_date)::integer + p_months;
  d integer := extract(day FROM p_date)::integer;
  last_day integer;
BEGIN
  WHILE m > 12 LOOP
    m := m - 12;
    y := y + 1;
  END LOOP;
  WHILE m < 1 LOOP
    m := m + 12;
    y := y - 1;
  END LOOP;
  last_day := extract(day FROM (make_date(y, m, 1) + interval '1 month' - interval '1 day'))::integer;
  RETURN make_date(y, m, least(d, last_day));
END;
$function$;

CREATE OR REPLACE FUNCTION private.autopilot_after_booking_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
BEGIN
  PERFORM private.promote_class_waitlist(OLD.class_id);
  RETURN OLD;
END;
$function$;

CREATE OR REPLACE FUNCTION private.autopilot_after_capacity_increase()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
BEGIN
  IF NEW.max_capacity > OLD.max_capacity THEN
    PERFORM private.promote_class_waitlist(NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.book_class(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  target_class record;
  booking_error text;
  window_error text;
  current_occupancy integer;
  pay jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN json_build_object('status', 'error', 'message', 'Authentication required.');
  END IF;

  SELECT id, tenant_id, max_capacity
  INTO target_class
  FROM public.classes
  WHERE id = class_row_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN json_build_object('status', 'error', 'message', 'Class not found.');
  END IF;

  window_error := private.class_booking_window_error(class_row_id, 'book');
  IF window_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', window_error);
  END IF;

  PERFORM 1 FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
  pay := private.member_payment_status(target_class.tenant_id, auth.uid());
  IF COALESCE((pay ->> 'booking_blocked')::boolean, false) THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'blocked_overdue',
      'message', 'Membership overdue. Please pay to book.',
      'payment_status', pay
    );
  END IF;

  booking_error := private.capacity_booking_error(auth.uid(), class_row_id);
  IF booking_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', booking_error, 'payment_status', pay);
  END IF;

  current_occupancy := public.class_active_occupancy(class_row_id);
  IF current_occupancy >= target_class.max_capacity THEN
    RETURN json_build_object('status', 'error', 'message', 'Class is full.', 'payment_status', pay);
  END IF;

  PERFORM private.initialize_plan_period(auth.uid());
  INSERT INTO public.bookings (user_id, class_id, tenant_id)
  VALUES (auth.uid(), class_row_id, target_class.tenant_id);

  UPDATE public.class_waitlist
  SET status = 'promoted', promoted_at = now(), status_reason = NULL, updated_at = now()
  WHERE class_id = class_row_id AND user_id = auth.uid() AND status = 'active';

  RETURN json_build_object(
    'status', 'success',
    'message', 'Class booked successfully!',
    'payment_status', pay
  );
EXCEPTION WHEN unique_violation THEN
  RETURN json_build_object('status', 'error', 'message', 'Already booked.', 'payment_status', pay);
END;
$function$;

CREATE OR REPLACE FUNCTION private.caller_can_read_payment_status(p_tenant uuid, p_member uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  caller_row record;
BEGIN
  IF auth.role() = 'service_role' THEN
    RETURN true;
  END IF;
  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;
  IF auth.uid() = p_member THEN
    RETURN true;
  END IF;

  SELECT tenant_id, role::text AS role
  INTO caller_row
  FROM public.profiles
  WHERE id = auth.uid();

  IF caller_row.tenant_id IS DISTINCT FROM p_tenant THEN
    RETURN false;
  END IF;
  RETURN caller_row.role IN ('admin', 'manager', 'coach');
END;
$function$;

CREATE OR REPLACE FUNCTION private.cancel_booking(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  affected_rows integer;
  window_error text;
BEGIN
  PERFORM 1
  FROM public.classes
  WHERE id = class_row_id AND tenant_id = public.current_tenant_id()
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN json_build_object('status', 'error', 'message', 'Class not found.');
  END IF;

  window_error := private.class_booking_window_error(class_row_id, 'cancel');
  IF window_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', window_error);
  END IF;

  DELETE FROM public.bookings
  WHERE class_id = class_row_id AND user_id = auth.uid();
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows = 0 THEN
    RETURN json_build_object('status', 'error', 'message', 'Booking not found or could not be cancelled.');
  END IF;

  PERFORM private.promote_class_waitlist(class_row_id);
  RETURN json_build_object('status', 'success', 'message', 'Booking cancelled successfully.');
END;
$function$;

CREATE OR REPLACE FUNCTION private.capacity_booking_error(member_id uuid, target_class_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  member_record record;
  class_record record;
  class_is_open_box boolean;
  effective_limit_type public.plan_limit_type;
  period_start timestamptz;
  period_end timestamptz;
  range_start timestamptz;
  range_end timestamptz;
  usage_count integer;
  usage_offset integer;
BEGIN
  SELECT p.tenant_id, p.is_solvent, p.plan, p.plan_period_start,
         p.plan_usage_offset, p.plan_usage_offset_week_start,
         m.name AS plan_name, m.limit_type, m.weekly_limit,
         m.session_limit, m.validity_days
  INTO member_record
  FROM public.profiles p
  LEFT JOIN public.membership_plans m ON m.id = p.plan
  WHERE p.id = member_id;

  SELECT tenant_id, class_type, start_time, is_cancelled
  INTO class_record
  FROM public.classes
  WHERE id = target_class_id;

  IF member_record IS NULL OR class_record IS NULL THEN
    RETURN 'Class or membership was not found.';
  END IF;
  IF member_record.tenant_id IS DISTINCT FROM class_record.tenant_id THEN
    RETURN 'Class is not available for your box.';
  END IF;
  IF class_record.is_cancelled IS TRUE THEN
    RETURN 'This class has been cancelled.';
  END IF;
  IF class_record.start_time <= now() THEN
    RETURN 'This class has already started.';
  END IF;

  SELECT COALESCE(
    (
      SELECT ct.is_open_box
      FROM public.class_types ct
      WHERE ct.tenant_id = class_record.tenant_id
        AND ct.name = class_record.class_type
      LIMIT 1
    ),
    class_record.class_type = 'Open Box'
  ) INTO class_is_open_box;

  IF member_record.plan_name IS NOT NULL
     AND (lower(trim(member_record.plan_name)) LIKE '%open box%'
          OR lower(trim(member_record.plan_name)) = 'open_box')
     AND class_is_open_box IS NOT TRUE THEN
    RETURN 'Your plan is restricted to Open Box hours only.';
  END IF;

  effective_limit_type := COALESCE(
    member_record.limit_type,
    CASE WHEN member_record.weekly_limit IS NOT NULL
              AND member_record.weekly_limit > 0
         THEN 'weekly'::public.plan_limit_type
         ELSE 'none'::public.plan_limit_type END
  );

  IF effective_limit_type = 'weekly'
     AND member_record.weekly_limit IS NOT NULL
     AND member_record.weekly_limit > 0 THEN
    range_start := date_trunc('week', class_record.start_time);
    range_end := range_start + interval '1 week';
    SELECT count(*) INTO usage_count
    FROM public.bookings b
    JOIN public.classes c ON c.id = b.class_id
    WHERE b.user_id = member_id
      AND b.status <> 'no_show'
      AND c.tenant_id = member_record.tenant_id
      AND c.start_time >= range_start
      AND c.start_time < range_end;
    usage_offset := CASE
      WHEN member_record.plan_usage_offset_week_start IS NOT NULL
           AND member_record.plan_usage_offset_week_start = (range_start)::date
      THEN COALESCE(member_record.plan_usage_offset, 0)
      ELSE 0
    END;
    IF usage_count + usage_offset >= member_record.weekly_limit THEN
      RETURN 'Weekly limit reached (' || member_record.weekly_limit || ' sessions).';
    END IF;
  ELSIF effective_limit_type = 'period'
     AND member_record.session_limit IS NOT NULL
     AND member_record.session_limit > 0
     AND member_record.validity_days IS NOT NULL
     AND member_record.validity_days > 0 THEN
    period_start := COALESCE(member_record.plan_period_start, now());
    period_end := period_start + make_interval(days => member_record.validity_days);
    SELECT count(*) INTO usage_count
    FROM public.bookings b
    JOIN public.classes c ON c.id = b.class_id
    WHERE b.user_id = member_id
      AND b.status <> 'no_show'
      AND c.tenant_id = member_record.tenant_id
      AND c.start_time >= period_start
      AND c.start_time < period_end;
    usage_offset := COALESCE(member_record.plan_usage_offset, 0);
    IF usage_count + usage_offset >= member_record.session_limit THEN
      RETURN 'Session pack limit reached (' || member_record.session_limit || ' sessions).';
    END IF;
  END IF;

  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION private.check_streak_milestones()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_tenant uuid := NEW.tenant_id;
  v_push boolean;
  v_streak int;
  v_value int;
  v_new int;
  v_total int;
  v_first timestamptz;
  v_target int;
  v_count int;
  v_inserted int;
BEGIN
  IF NEW.status IS DISTINCT FROM 'attended'
     OR (TG_OP = 'UPDATE' AND OLD.status = 'attended')
     OR NOT private.milestone_flag(v_tenant, 'enabled', true) THEN
    RETURN NEW;
  END IF;

  v_push := private.milestone_flag(v_tenant, 'pushEnabled', true);

  IF private.milestone_flag(v_tenant, 'streakEnabled', true) THEN
    -- Weekly streak: insert every reached threshold; push only the highest new one.
    SELECT s.current_streak INTO v_streak FROM private.week_streak(NEW.user_id, v_tenant) s;
    v_new := NULL;
    FOREACH v_value IN ARRAY ARRAY[4, 8, 12, 26, 52] LOOP
      EXIT WHEN v_streak < v_value;
      INSERT INTO public.milestones_achieved (user_id, tenant_id, milestone_type, milestone_value)
      VALUES (NEW.user_id, v_tenant, 'streak', v_value || '_weeks')
      ON CONFLICT (user_id, tenant_id, milestone_type, milestone_value) DO NOTHING;
      GET DIAGNOSTICS v_inserted = ROW_COUNT;
      IF v_inserted > 0 THEN v_new := v_value; END IF;
    END LOOP;
    IF v_new IS NOT NULL AND v_push THEN
      INSERT INTO public.notification_outbox (user_id, kind, payload)
      VALUES (NEW.user_id, 'milestone_streak', jsonb_build_object('weeks', v_new));
    END IF;

    -- Monthly streak.
    SELECT s.current_streak INTO v_streak FROM private.month_streak(NEW.user_id, v_tenant) s;
    v_new := NULL;
    FOREACH v_value IN ARRAY ARRAY[3, 6, 12, 24] LOOP
      EXIT WHEN v_streak < v_value;
      INSERT INTO public.milestones_achieved (user_id, tenant_id, milestone_type, milestone_value)
      VALUES (NEW.user_id, v_tenant, 'month_streak', v_value || '_months')
      ON CONFLICT (user_id, tenant_id, milestone_type, milestone_value) DO NOTHING;
      GET DIAGNOSTICS v_inserted = ROW_COUNT;
      IF v_inserted > 0 THEN v_new := v_value; END IF;
    END LOOP;
    IF v_new IS NOT NULL AND v_push THEN
      INSERT INTO public.notification_outbox (user_id, kind, payload)
      VALUES (NEW.user_id, 'milestone_month_streak', jsonb_build_object('months', v_new));
    END IF;
  END IF;

  -- Overall: every 50 attended classes. Configured thresholds stay with check_class_count_milestone.
  SELECT count(*)::int INTO v_total
  FROM public.bookings b
  JOIN public.classes c ON c.id = b.class_id
  WHERE b.user_id = NEW.user_id AND c.tenant_id = v_tenant AND b.status = 'attended';

  v_new := NULL;
  FOR v_value IN SELECT generate_series(50, v_total, 50) LOOP
    CONTINUE WHEN v_value = ANY (get_milestone_thresholds(v_tenant));
    INSERT INTO public.milestones_achieved (user_id, tenant_id, milestone_type, milestone_value)
    VALUES (NEW.user_id, v_tenant, 'class_count', v_value::text)
    ON CONFLICT (user_id, tenant_id, milestone_type, milestone_value) DO NOTHING;
    GET DIAGNOSTICS v_inserted = ROW_COUNT;
    IF v_inserted > 0 THEN v_new := v_value; END IF;
  END LOOP;
  IF v_new IS NOT NULL AND v_push THEN
    INSERT INTO public.notification_outbox (user_id, kind, payload)
    VALUES (NEW.user_id, 'milestone_class_count', jsonb_build_object('count', v_new));
  END IF;

  -- First month: firstMonthTarget attended classes within 30 days of the first one.
  SELECT min(c.start_time) INTO v_first
  FROM public.bookings b
  JOIN public.classes c ON c.id = b.class_id
  WHERE b.user_id = NEW.user_id AND c.tenant_id = v_tenant AND b.status = 'attended';

  IF v_first IS NOT NULL AND now() < v_first + interval '31 days' THEN
    v_target := private.milestone_int(v_tenant, 'firstMonthTarget', 8, 1, 60);
    SELECT count(*) INTO v_count
    FROM public.bookings b
    JOIN public.classes c ON c.id = b.class_id
    WHERE b.user_id = NEW.user_id AND c.tenant_id = v_tenant AND b.status = 'attended'
      AND c.start_time < v_first + interval '30 days';

    IF v_count >= v_target THEN
      INSERT INTO public.milestones_achieved (user_id, tenant_id, milestone_type, milestone_value)
      VALUES (NEW.user_id, v_tenant, 'first_month', 'completed')
      ON CONFLICT (user_id, tenant_id, milestone_type, milestone_value) DO NOTHING;
      GET DIAGNOSTICS v_inserted = ROW_COUNT;
      IF v_inserted > 0 AND v_push THEN
        INSERT INTO public.notification_outbox (user_id, kind, payload)
        VALUES (NEW.user_id, 'milestone_first_month', jsonb_build_object('classes', v_target));
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.class_booking_window_error(class_row_id uuid, kind text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  class_start timestamptz;
  tenant_uuid uuid;
  settings_bag jsonb;
  minutes_before integer;
  booking_bag jsonb;
BEGIN
  SELECT c.start_time, c.tenant_id
  INTO class_start, tenant_uuid
  FROM public.classes c
  WHERE c.id = class_row_id;

  IF NOT FOUND THEN
    RETURN 'Class not found.';
  END IF;

  IF kind IS DISTINCT FROM 'cancel'
     AND NOT public.tenant_member_bookings_allowed(tenant_uuid) THEN
    RETURN 'tenant_updating';
  END IF;

  SELECT t.settings INTO settings_bag
  FROM public.tenants t
  WHERE t.id = tenant_uuid;

  booking_bag := CASE
    WHEN settings_bag IS NULL THEN '{}'::jsonb
    ELSE COALESCE(settings_bag -> 'booking', '{}'::jsonb)
  END;

  IF kind = 'cancel' THEN
    minutes_before := COALESCE(
      NULLIF(booking_bag ->> 'cancelClosesMinutesBefore', '')::integer,
      60
    );
  ELSE
    minutes_before := COALESCE(
      NULLIF(booking_bag ->> 'bookClosesMinutesBefore', '')::integer,
      0
    );
  END IF;

  IF minutes_before < 0 THEN
    minutes_before := 0;
  END IF;

  IF class_start <= now() + make_interval(mins => minutes_before) THEN
    IF kind = 'cancel' THEN
      IF minutes_before <= 0 THEN
        RETURN 'You cannot cancel a class that has already started.';
      END IF;
      RETURN format(
        'Cancellations are only allowed up to %s minutes before class.',
        minutes_before
      );
    END IF;

    IF minutes_before <= 0 THEN
      RETURN 'You cannot book a class that has already started.';
    END IF;
    RETURN format(
      'Booking closes %s minutes before class starts.',
      minutes_before
    );
  END IF;

  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION private.enqueue_class_reminders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  inserted_count integer := 0;
BEGIN
  INSERT INTO public.notification_outbox (user_id, kind, payload)
  SELECT
    b.user_id,
    'class_reminder',
    jsonb_build_object(
      'booking_id', b.id,
      'class_id', c.id,
      'class_type', c.class_type,
      'start_time', c.start_time
    )
  FROM public.bookings AS b
  INNER JOIN public.classes AS c
    ON c.id = b.class_id
  INNER JOIN public.tenants AS t
    ON t.id = c.tenant_id
  CROSS JOIN LATERAL (
    SELECT GREATEST(
      0,
      LEAST(
        120,
        CASE
          WHEN (t.settings #>> '{booking,reminderMinutesBefore}') ~ '^[0-9]+$'
            THEN (t.settings #>> '{booking,reminderMinutesBefore}')::integer
          ELSE 15
        END
      )
    ) AS minutes
  ) AS cfg
  WHERE b.status = 'booked'
    AND COALESCE(c.is_cancelled, false) IS FALSE
    AND cfg.minutes > 0
    AND c.start_time > now()
    AND c.start_time <= now() + make_interval(mins => cfg.minutes)
    AND b.created_at <= c.start_time - make_interval(mins => cfg.minutes)
  ON CONFLICT ((payload->>'booking_id')) WHERE (kind = 'class_reminder')
  DO NOTHING;

  GET DIAGNOSTICS inserted_count = ROW_COUNT;
  RETURN inserted_count;
END;
$function$;

CREATE OR REPLACE FUNCTION private.gym_timezone(p_tenant uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (SELECT NULLIF(btrim(t.settings ->> 'timezone'), '') FROM public.tenants t WHERE t.id = p_tenant),
    'America/Caracas'
  );
$function$;

CREATE OR REPLACE FUNCTION private.initialize_plan_period(member_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  UPDATE public.profiles p
  SET plan_period_start = now(),
      plan_usage_offset = 0,
      plan_usage_offset_week_start = NULL
  FROM public.membership_plans m
  WHERE p.id = member_id
    AND p.plan = m.id
    AND m.limit_type = 'period'
    AND p.plan_period_start IS NULL
$function$;

CREATE OR REPLACE FUNCTION private.join_class_waitlist(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  target_class record;
  existing_entry record;
  booking_error text;
  window_error text;
  current_occupancy integer;
  new_entry_id uuid;
  queue_position integer;
  pay jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN json_build_object('status', 'error', 'message', 'Authentication required.');
  END IF;

  SELECT id, tenant_id, max_capacity
  INTO target_class
  FROM public.classes
  WHERE id = class_row_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN json_build_object('status', 'error', 'message', 'Class not found.');
  END IF;

  window_error := private.class_booking_window_error(class_row_id, 'book');
  IF window_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', window_error);
  END IF;

  PERFORM 1 FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
  pay := private.member_payment_status(target_class.tenant_id, auth.uid());
  IF COALESCE((pay ->> 'booking_blocked')::boolean, false) THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'blocked_overdue',
      'message', 'Membership overdue. Please pay to book.',
      'payment_status', pay
    );
  END IF;

  booking_error := private.capacity_booking_error(auth.uid(), class_row_id);
  IF booking_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', booking_error, 'payment_status', pay);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.bookings
    WHERE class_id = class_row_id AND user_id = auth.uid()
  ) THEN
    RETURN json_build_object('status', 'error', 'message', 'Already booked.', 'payment_status', pay);
  END IF;

  SELECT id, joined_at INTO existing_entry
  FROM public.class_waitlist
  WHERE class_id = class_row_id AND user_id = auth.uid() AND status = 'active';
  IF FOUND THEN
    SELECT count(*) INTO queue_position
    FROM public.class_waitlist w
    WHERE w.class_id = class_row_id AND w.status = 'active'
      AND (w.joined_at, w.id) <= (existing_entry.joined_at, existing_entry.id);
    RETURN json_build_object(
      'status', 'success', 'action', 'waitlisted',
      'message', 'You are already on the waitlist.', 'position', queue_position,
      'payment_status', pay
    );
  END IF;

  SELECT count(*) INTO current_occupancy
  FROM public.bookings WHERE class_id = class_row_id;
  IF current_occupancy < target_class.max_capacity THEN
    PERFORM private.initialize_plan_period(auth.uid());
    INSERT INTO public.bookings (user_id, class_id, tenant_id)
    VALUES (auth.uid(), class_row_id, target_class.tenant_id);
    RETURN json_build_object(
      'status', 'success', 'action', 'booked',
      'message', 'A spot opened and you were booked.',
      'payment_status', pay
    );
  END IF;

  INSERT INTO public.class_waitlist (tenant_id, class_id, user_id)
  VALUES (target_class.tenant_id, class_row_id, auth.uid())
  RETURNING id INTO new_entry_id;

  SELECT count(*) INTO queue_position
  FROM public.class_waitlist w
  WHERE w.class_id = class_row_id AND w.status = 'active'
    AND (w.joined_at, w.id) <= (
      SELECT joined_at, id FROM public.class_waitlist WHERE id = new_entry_id
    );

  RETURN json_build_object(
    'status', 'success', 'action', 'waitlisted',
    'message', 'Added to the waitlist.', 'position', queue_position,
    'payment_status', pay
  );
EXCEPTION WHEN unique_violation THEN
  RETURN json_build_object('status', 'error', 'message', 'You are already on the waitlist.', 'payment_status', pay);
END;
$function$;

CREATE OR REPLACE FUNCTION private.leave_class_waitlist(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  affected_rows integer;
BEGIN
  UPDATE public.class_waitlist
  SET status = 'cancelled', status_reason = 'Left by member', updated_at = now()
  WHERE class_id = class_row_id
    AND user_id = auth.uid()
    AND tenant_id = public.current_tenant_id()
    AND status = 'active';
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows = 0 THEN
    RETURN json_build_object('status', 'error', 'message', 'Active waitlist entry not found.');
  END IF;
  RETURN json_build_object('status', 'success', 'message', 'You left the waitlist.');
END;
$function$;

CREATE OR REPLACE FUNCTION private.member_payment_status(p_tenant uuid, p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  pending_proof_max_days constant integer := 7;
  gym_tz text := private.gym_timezone(p_tenant);
  today_local date := (timezone(private.gym_timezone(p_tenant), now()))::date;
  member_row record;
  settings_row record;
  expires_at date;
  days_over integer := 0;
  status_text text := 'ok';
  reason_text text := 'ok';
  pending_proof boolean := false;
  checkin_blocked boolean := false;
  booking_blocked boolean := false;
  checkin_alert boolean := false;
  booking_alert boolean := false;
  flag_status boolean := false;
  remaining integer;
  usage_count integer := 0;
  usage_offset integer := 0;
  period_start timestamptz;
  period_end timestamptz;
BEGIN
  SELECT
    p.id,
    p.tenant_id,
    p.role::text AS role,
    p.plan,
    p.is_solvent,
    p.plan_period_start,
    p.created_at,
    p.plan_usage_offset,
    m.name AS plan_name,
    m.limit_type,
    m.validity_days,
    m.session_limit
  INTO member_row
  FROM public.profiles p
  LEFT JOIN public.membership_plans m ON m.id = p.plan
  WHERE p.id = p_member;

  IF member_row.id IS NULL THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF member_row.tenant_id IS DISTINCT FROM p_tenant THEN
    RAISE EXCEPTION 'Tenant mismatch';
  END IF;

  SELECT * INTO settings_row FROM private.read_overdue_settings(p_tenant);

  SELECT EXISTS (
    SELECT 1
    FROM public.payments pay
    WHERE pay.user_id = p_member
      AND pay.tenant_id = p_tenant
      AND pay.status = 'pending'
      AND (timezone(gym_tz, pay.created_at))::date
            >= today_local - pending_proof_max_days
  ) INTO pending_proof;

  IF member_row.role IS DISTINCT FROM 'member' AND member_row.plan IS NULL THEN
    RETURN jsonb_build_object(
      'status', 'ok',
      'reason', 'ok',
      'days_overdue', 0,
      'expires_at', NULL,
      'has_pending_proof', pending_proof,
      'plan_name', member_row.plan_name,
      'checkin_mode', settings_row.checkin_mode,
      'booking_mode', settings_row.booking_mode,
      'checkin_blocked', false,
      'booking_blocked', false,
      'checkin_alert', false,
      'booking_alert', false
    );
  END IF;

  IF member_row.plan IS NULL THEN
    status_text := 'no_plan';
    reason_text := 'no_plan';
  ELSIF member_row.limit_type = 'period' THEN
    -- Packs: never use plan_period_start as the expiry date.
    IF member_row.validity_days IS NOT NULL AND member_row.validity_days > 0 THEN
      expires_at := (
        COALESCE(member_row.plan_period_start, member_row.created_at)
        AT TIME ZONE gym_tz
      )::date + member_row.validity_days;
    ELSE
      expires_at := NULL;
    END IF;

    IF member_row.session_limit IS NOT NULL AND member_row.session_limit > 0 THEN
      period_start := COALESCE(member_row.plan_period_start, member_row.created_at);
      IF member_row.validity_days IS NOT NULL AND member_row.validity_days > 0 THEN
        period_end := period_start + make_interval(days => member_row.validity_days);
        SELECT count(*) INTO usage_count
        FROM public.bookings b
        JOIN public.classes c ON c.id = b.class_id
        WHERE b.user_id = p_member
          AND b.status <> 'no_show'
          AND c.tenant_id = p_tenant
          AND c.start_time >= period_start
          AND c.start_time < period_end;
      ELSE
        SELECT count(*) INTO usage_count
        FROM public.bookings b
        JOIN public.classes c ON c.id = b.class_id
        WHERE b.user_id = p_member
          AND b.status <> 'no_show'
          AND c.tenant_id = p_tenant
          AND c.start_time >= period_start;
      END IF;
      usage_offset := COALESCE(member_row.plan_usage_offset, 0);
      remaining := member_row.session_limit - usage_count - usage_offset;
    END IF;

    IF remaining IS NOT NULL AND remaining <= 0 THEN
      status_text := 'overdue';
      reason_text := 'expired';
      days_over := GREATEST(
        0,
        CASE WHEN expires_at IS NOT NULL THEN today_local - expires_at ELSE 0 END
      );
    ELSIF expires_at IS NULL THEN
      days_over := 0;
      IF member_row.is_solvent IS NOT TRUE THEN
        status_text := 'overdue';
        reason_text := 'revoked';
      ELSE
        status_text := 'ok';
        reason_text := 'ok';
      END IF;
    ELSIF today_local < expires_at THEN
      days_over := 0;
      IF member_row.is_solvent IS NOT TRUE THEN
        status_text := 'overdue';
        reason_text := 'revoked';
      ELSE
        status_text := 'ok';
        reason_text := 'ok';
      END IF;
    ELSE
      days_over := GREATEST(0, today_local - expires_at);
      IF days_over <= settings_row.grace_days THEN
        status_text := 'in_grace';
        reason_text := 'expired';
      ELSE
        status_text := 'overdue';
        reason_text := CASE
          WHEN member_row.is_solvent IS NOT TRUE THEN 'unpaid'
          ELSE 'expired'
        END;
      END IF;
    END IF;
  ELSE
    -- weekly / none: same calendar end as expire_monthly_memberships.
    IF member_row.plan_period_start IS NOT NULL THEN
      expires_at := (member_row.plan_period_start AT TIME ZONE gym_tz)::date;
    ELSE
      expires_at := (member_row.created_at AT TIME ZONE gym_tz)::date + 31;
    END IF;

    days_over := GREATEST(0, today_local - expires_at);

    IF today_local < expires_at THEN
      IF member_row.is_solvent IS NOT TRUE THEN
        status_text := 'overdue';
        reason_text := 'revoked';
      ELSE
        status_text := 'ok';
        reason_text := 'ok';
      END IF;
    ELSIF days_over <= settings_row.grace_days THEN
      status_text := 'in_grace';
      reason_text := 'expired';
    ELSE
      status_text := 'overdue';
      reason_text := CASE
        WHEN member_row.is_solvent IS NOT TRUE THEN 'unpaid'
        ELSE 'expired'
      END;
    END IF;
  END IF;

  IF pending_proof THEN
    status_text := 'pending_review';
    reason_text := 'pending_review';
  END IF;

  flag_status := status_text IN ('pending_review', 'in_grace', 'overdue', 'no_plan');
  checkin_blocked :=
    settings_row.checkin_mode = 'block'
    AND status_text IN ('overdue', 'no_plan');
  booking_blocked :=
    settings_row.booking_mode = 'block'
    AND status_text IN ('overdue', 'no_plan');
  checkin_alert := settings_row.checkin_mode <> 'allow' AND flag_status;
  booking_alert := settings_row.booking_mode <> 'allow' AND flag_status;

  RETURN jsonb_build_object(
    'status', status_text,
    'reason', reason_text,
    'days_overdue', days_over,
    'expires_at', expires_at,
    'has_pending_proof', pending_proof,
    'plan_name', member_row.plan_name,
    'checkin_mode', settings_row.checkin_mode,
    'booking_mode', settings_row.booking_mode,
    'checkin_blocked', checkin_blocked,
    'booking_blocked', booking_blocked,
    'checkin_alert', checkin_alert,
    'booking_alert', booking_alert
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.milestone_flag(p_tenant uuid, p_key text, p_default boolean)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (SELECT CASE WHEN jsonb_typeof(t.settings -> 'milestones' -> p_key) = 'boolean'
                 THEN (t.settings -> 'milestones' ->> p_key)::boolean END
     FROM public.tenants t WHERE t.id = p_tenant),
    p_default
  );
$function$;

CREATE OR REPLACE FUNCTION private.milestone_int(p_tenant uuid, p_key text, p_default integer, p_min integer, p_max integer)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT LEAST(p_max, GREATEST(p_min, COALESCE(
    (SELECT CASE WHEN jsonb_typeof(t.settings -> 'milestones' -> p_key) = 'number'
                 THEN floor((t.settings -> 'milestones' ->> p_key)::numeric)::int END
     FROM public.tenants t WHERE t.id = p_tenant),
    p_default
  )));
$function$;

CREATE OR REPLACE FUNCTION private.month_streak(p_user uuid, p_tenant uuid)
 RETURNS TABLE(current_streak integer, best_streak integer, monthly_target integer, attended_this_month integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  lookback constant int := 36;
  tz text := private.gym_timezone(p_tenant);
  this_month date := date_trunc('month', (timezone(tz, now()))::date)::date;
  target int := 4 * COALESCE(private.streak_target(p_user, p_tenant), 1);
  counts int[];
  run int := 0;
  best int := 0;
  i int;
BEGIN
  SELECT array_agg(COALESCE(m.days, 0) ORDER BY g.months_ago)
  INTO counts
  FROM generate_series(0, lookback) AS g(months_ago)
  LEFT JOIN (
    SELECT ((EXTRACT(YEAR FROM this_month)::int * 12 + EXTRACT(MONTH FROM this_month)::int)
          - (EXTRACT(YEAR FROM d.local_day)::int * 12 + EXTRACT(MONTH FROM d.local_day)::int)) AS months_ago,
           count(*)::int AS days
    FROM (
      SELECT DISTINCT (c.start_time AT TIME ZONE tz)::date AS local_day
      FROM public.bookings b
      JOIN public.classes c ON c.id = b.class_id
      WHERE b.user_id = p_user
        AND c.tenant_id = p_tenant
        AND b.status = 'attended'
        AND c.start_time >= (((this_month - make_interval(months => lookback))::date)::timestamp AT TIME ZONE tz)
        AND c.start_time < ((((this_month + interval '1 month')::date)::timestamp) AT TIME ZONE tz)
    ) d
    GROUP BY 1
  ) m ON m.months_ago = g.months_ago;

  FOR i IN REVERSE lookback..1 LOOP
    IF counts[i + 1] >= target THEN
      run := run + 1;
    ELSE
      run := 0;
    END IF;
    best := GREATEST(best, run);
  END LOOP;

  IF counts[1] >= target THEN
    run := run + 1;
  END IF;
  best := GREATEST(best, run);

  current_streak := run;
  best_streak := best;
  monthly_target := target;
  attended_this_month := counts[1];
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION private.next_monthly_renew_start(p_current timestamp with time zone, p_tz text)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
  tz text := COALESCE(NULLIF(btrim(p_tz), ''), 'America/Caracas');
  today date;
  cursor_day date;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = tz) THEN
    tz := 'America/Caracas';
  END IF;
  today := (now() AT TIME ZONE tz)::date;

  IF p_current IS NULL THEN
    cursor_day := private.add_calendar_months(today, 1);
  ELSE
    cursor_day := (p_current AT TIME ZONE tz)::date;
    WHILE cursor_day <= today LOOP
      cursor_day := private.add_calendar_months(cursor_day, 1);
    END LOOP;
  END IF;

  RETURN cursor_day::timestamp AT TIME ZONE tz;
END;
$function$;

CREATE OR REPLACE FUNCTION private.promote_class_waitlist(target_class_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  class_record record;
  candidate record;
  booking_error text;
  window_error text;
  current_occupancy integer;
  inserted_rows integer;
  promoted_count integer := 0;
  pay jsonb;
BEGIN
  SELECT id, tenant_id, max_capacity, start_time, is_cancelled
  INTO class_record
  FROM public.classes
  WHERE id = target_class_id
  FOR UPDATE;

  IF NOT FOUND OR class_record.is_cancelled IS TRUE
     OR class_record.start_time <= now() THEN
    RETURN 0;
  END IF;

  window_error := private.class_booking_window_error(target_class_id, 'book');
  IF window_error IS NOT NULL THEN
    RETURN 0;
  END IF;

  LOOP
    current_occupancy := public.class_active_occupancy(target_class_id);
    EXIT WHEN current_occupancy >= class_record.max_capacity;

    SELECT w.id, w.user_id
    INTO candidate
    FROM public.class_waitlist w
    WHERE w.class_id = target_class_id
      AND w.tenant_id = class_record.tenant_id
      AND w.status = 'active'
    ORDER BY w.joined_at, w.id
    FOR UPDATE SKIP LOCKED
    LIMIT 1;
    EXIT WHEN NOT FOUND;

    PERFORM 1 FROM public.profiles
    WHERE id = candidate.user_id
    FOR UPDATE;

    pay := private.member_payment_status(class_record.tenant_id, candidate.user_id);
    IF COALESCE((pay ->> 'booking_blocked')::boolean, false) THEN
      UPDATE public.class_waitlist
      SET status = 'ineligible', status_reason = 'blocked_overdue', updated_at = now()
      WHERE id = candidate.id;
      CONTINUE;
    END IF;

    booking_error := private.capacity_booking_error(candidate.user_id, target_class_id);
    IF booking_error IS NOT NULL THEN
      UPDATE public.class_waitlist
      SET status = 'ineligible', status_reason = booking_error, updated_at = now()
      WHERE id = candidate.id;
      CONTINUE;
    END IF;

    PERFORM private.initialize_plan_period(candidate.user_id);
    INSERT INTO public.bookings (user_id, class_id, tenant_id)
    VALUES (candidate.user_id, target_class_id, class_record.tenant_id)
    ON CONFLICT (user_id, class_id) DO NOTHING;
    GET DIAGNOSTICS inserted_rows = ROW_COUNT;

    UPDATE public.class_waitlist
    SET status = 'promoted', promoted_at = now(), status_reason = NULL, updated_at = now()
    WHERE id = candidate.id;

    IF inserted_rows > 0 THEN
      promoted_count := promoted_count + 1;
    END IF;
  END LOOP;

  RETURN promoted_count;
END;
$function$;

CREATE OR REPLACE FUNCTION private.read_overdue_settings(p_tenant uuid)
 RETURNS TABLE(grace_days integer, checkin_mode text, booking_mode text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  bag jsonb;
  grace integer;
  cin text;
  book text;
BEGIN
  SELECT COALESCE(t.settings -> 'overdue', '{}'::jsonb)
  INTO bag
  FROM public.tenants t
  WHERE t.id = p_tenant;
  IF bag IS NULL THEN
    bag := '{}'::jsonb;
  END IF;
  BEGIN
    grace := (bag ->> 'graceDays')::integer;
  EXCEPTION WHEN others THEN
    grace := NULL;
  END;
  IF grace IS NULL THEN
    grace := 3;
  END IF;
  grace := GREATEST(0, LEAST(15, grace));
  cin := lower(COALESCE(NULLIF(bag ->> 'checkinMode', ''), 'warn'));
  IF cin NOT IN ('allow', 'warn', 'block') THEN
    cin := 'warn';
  END IF;
  book := lower(COALESCE(NULLIF(bag ->> 'bookingMode', ''), 'block'));
  IF book NOT IN ('allow', 'warn', 'block') THEN
    book := 'block';
  END IF;
  grace_days := grace;
  checkin_mode := cin;
  booking_mode := book;
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION private.request_notification_drain()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'net', 'vault', 'pg_temp'
AS $function$
DECLARE
  drain_url text;
  cron_secret text;
  req_headers jsonb := jsonb_build_object('Content-Type', 'application/json');
BEGIN
  SELECT ds.decrypted_secret INTO drain_url
  FROM vault.decrypted_secrets AS ds
  WHERE ds.name = 'notification_drain_url'
  LIMIT 1;

  SELECT ds.decrypted_secret INTO cron_secret
  FROM vault.decrypted_secrets AS ds
  WHERE ds.name = 'notification_drain_secret'
  LIMIT 1;

  drain_url := nullif(btrim(coalesce(drain_url, '')), '');
  IF drain_url IS NULL THEN
    drain_url := 'https://hq.getwodus.com/api/admin/cron/notifications';
  END IF;

  cron_secret := nullif(btrim(coalesce(cron_secret, '')), '');
  IF cron_secret IS NOT NULL THEN
    req_headers := req_headers || jsonb_build_object('Authorization', 'Bearer ' || cron_secret);
  END IF;

  BEGIN
    PERFORM net.http_post(
      url := drain_url,
      body := jsonb_build_object('id', NEW.id),
      headers := req_headers,
      timeout_milliseconds := 8000
    );
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'notification drain request failed: %', SQLERRM;
  END;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.streak_target(p_user uuid, p_tenant uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
  SELECT LEAST(7, GREATEST(1,
    CASE
      WHEN mp.limit_type = 'weekly' AND COALESCE(mp.weekly_limit, 0) > 0 THEN mp.weekly_limit
      ELSE COALESCE(p.weekly_goal::int, private.milestone_int(p_tenant, 'defaultWeeklyTarget', 3, 1, 7))
    END
  ))
  FROM public.profiles p
  LEFT JOIN public.membership_plans mp ON mp.id = p.plan
  WHERE p.id = p_user;
$function$;

CREATE OR REPLACE FUNCTION private.validate_tenant_timezone()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  tz text := NULLIF(btrim(NEW.settings ->> 'timezone'), '');
BEGIN
  IF tz IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = tz) THEN
    RAISE EXCEPTION 'Invalid timezone: %', tz USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.week_streak(p_user uuid, p_tenant uuid)
 RETURNS TABLE(current_streak integer, best_streak integer, weekly_target integer, attended_this_week integer, freeze_used_recently boolean, broke_last_week boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  lookback constant int := 104;
  tz text := private.gym_timezone(p_tenant);
  today_local date := (timezone(tz, now()))::date;
  this_monday date := date_trunc('week', today_local)::date;
  target int := COALESCE(private.streak_target(p_user, p_tenant), 1);
  counts int[];
  run int := 0;
  best int := 0;
  last_forgiven int;  -- weeks ago of the most recent forgiven week
  broke boolean := false;
  i int;
BEGIN
  -- counts[i + 1] = attended days i weeks ago (i = 0 is the current week).
  SELECT array_agg(COALESCE(w.days, 0) ORDER BY g.weeks_ago)
  INTO counts
  FROM generate_series(0, lookback) AS g(weeks_ago)
  LEFT JOIN (
    SELECT ((this_monday - date_trunc('week', d.local_day)::date) / 7) AS weeks_ago,
           count(*)::int AS days
    FROM (
      SELECT DISTINCT (c.start_time AT TIME ZONE tz)::date AS local_day
      FROM public.bookings b
      JOIN public.classes c ON c.id = b.class_id
      WHERE b.user_id = p_user
        AND c.tenant_id = p_tenant
        AND b.status = 'attended'
        AND c.start_time >= ((this_monday - lookback * 7)::timestamp AT TIME ZONE tz)
        AND c.start_time < (((this_monday + 7)::timestamp) AT TIME ZONE tz)
    ) d
    GROUP BY 1
  ) w ON w.weeks_ago = g.weeks_ago;

  -- Completed weeks, oldest first.
  FOR i IN REVERSE lookback..1 LOOP
    IF counts[i + 1] >= target THEN
      run := run + 1;
    ELSIF run > 0 AND (last_forgiven IS NULL OR last_forgiven - i > 6) THEN
      last_forgiven := i;
    ELSE
      IF i = 1 AND run >= 4 THEN
        broke := true;
      END IF;
      run := 0;
    END IF;
    best := GREATEST(best, run);
  END LOOP;

  -- The current week only ever adds.
  IF counts[1] >= target THEN
    run := run + 1;
  END IF;
  best := GREATEST(best, run);

  current_streak := run;
  best_streak := best;
  weekly_target := target;
  attended_this_week := counts[1];
  freeze_used_recently := run > 0 AND last_forgiven IS NOT NULL AND last_forgiven <= 6;
  broke_last_week := broke;
  RETURN NEXT;
END;
$function$;

-- Schema public

CREATE OR REPLACE FUNCTION public.approve_payment(p_payment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  caller_role text;
  caller_tenant uuid;
  pay record;
  member record;
  plan_price numeric;
  plan_limit text;
  plan_weekly integer;
  paid numeric;
  new_period timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;

  SELECT role::text, tenant_id INTO caller_role, caller_tenant
  FROM public.profiles WHERE id = auth.uid();
  IF caller_tenant IS NULL OR caller_role NOT IN ('admin', 'manager') THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT id, user_id, tenant_id, status::text AS status INTO pay
  FROM public.payments
  WHERE id = p_payment_id AND tenant_id = caller_tenant
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment not found' USING ERRCODE = 'P0002';
  END IF;

  IF pay.status <> 'pending' THEN
    RETURN jsonb_build_object('status', 'already_reviewed');
  END IF;

  SELECT id, plan, tenant_id, plan_period_start INTO member
  FROM public.profiles
  WHERE id = pay.user_id AND tenant_id = caller_tenant
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Athlete not found' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.payments SET status = 'approved' WHERE id = pay.id;

  IF member.plan IS NOT NULL THEN
    SELECT COALESCE(price_usd, 0) INTO plan_price
    FROM public.membership_plans WHERE id = member.plan;
    plan_price := COALESCE(plan_price, 0);

    SELECT COALESCE(sum(reference_currency_amount), 0) INTO paid
    FROM public.payments
    WHERE user_id = member.id
      AND status = 'approved'
      AND plan_period_start IS NOT DISTINCT FROM member.plan_period_start;

    IF greatest(0, plan_price - paid) > 0 THEN
      RETURN jsonb_build_object('status', 'approved', 'activated', false);
    END IF;

    SELECT limit_type::text, weekly_limit INTO plan_limit, plan_weekly
    FROM public.membership_plans
    WHERE id = member.plan AND tenant_id = member.tenant_id;
    IF plan_limit IS NULL AND plan_weekly IS NOT NULL AND plan_weekly > 0 THEN
      plan_limit := 'weekly';
    END IF;
  END IF;

  IF plan_limit = 'period' THEN
    new_period := now();
  ELSE
    new_period := private.next_monthly_renew_start(
      member.plan_period_start,
      private.gym_timezone(member.tenant_id)
    );
  END IF;

  UPDATE public.profiles
  SET is_solvent = true,
      plan_period_start = new_period,
      plan_usage_offset = 0,
      plan_usage_offset_week_start = NULL
  WHERE id = member.id;

  RETURN jsonb_build_object('status', 'approved', 'activated', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.are_milestone_pushes_enabled(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_settings jsonb;
  v_push_enabled boolean;
BEGIN
  SELECT settings INTO v_settings FROM public.tenants WHERE id = p_tenant_id;
  
  -- Extract milestones.pushEnabled, default to true
  v_push_enabled := (v_settings->'milestones'->>'pushEnabled')::boolean;
  
  RETURN COALESCE(v_push_enabled, true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.are_milestones_enabled(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_settings jsonb;
  v_enabled boolean;
BEGIN
  SELECT settings INTO v_settings FROM public.tenants WHERE id = p_tenant_id;
  
  -- Extract milestones.enabled, default to true
  v_enabled := (v_settings->'milestones'->>'enabled')::boolean;
  
  RETURN COALESCE(v_enabled, true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.attach_set_tenant_id_trigger(p_table text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF to_regclass(format('public.%I', p_table)) IS NULL THEN
    RETURN;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = p_table AND column_name = 'tenant_id'
  ) THEN
    RETURN;
  END IF;
  EXECUTE format('DROP TRIGGER IF EXISTS set_tenant_id_%I ON public.%I', p_table, p_table);
  EXECUTE format(
    'CREATE TRIGGER set_tenant_id_%I BEFORE INSERT ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_tenant_id_from_profile()',
    p_table, p_table
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.auth_email_exists(p_email text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM auth.users u
    WHERE lower(u.email) = lower(trim(p_email))
  );
$function$;

CREATE OR REPLACE FUNCTION public.backfill_class_count_milestones(p_tenant_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(tenant_id uuid, user_id uuid, milestone_value text, count bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN QUERY
  WITH user_counts AS (
    SELECT 
      b.tenant_id,
      b.user_id,
      COUNT(*) as attended_count
    FROM public.bookings b
    WHERE b.status = 'attended'
      AND (p_tenant_id IS NULL OR b.tenant_id = p_tenant_id)
    GROUP BY b.tenant_id, b.user_id
  ),
  thresholds_expanded AS (
    SELECT DISTINCT
      uc.tenant_id,
      uc.user_id,
      uc.attended_count,
      unnest(get_milestone_thresholds(uc.tenant_id)) as threshold
    FROM user_counts uc
    WHERE are_milestones_enabled(uc.tenant_id)
  ),
  milestones_to_add AS (
    SELECT 
      te.tenant_id,
      te.user_id,
      te.threshold::text as milestone_value
    FROM thresholds_expanded te
    WHERE te.attended_count >= te.threshold
      AND NOT EXISTS (
        SELECT 1 FROM public.milestones_achieved ma
        WHERE ma.user_id = te.user_id
          AND ma.tenant_id = te.tenant_id
          AND ma.milestone_type = 'class_count'
          AND ma.milestone_value = te.threshold::text
      )
  )
  INSERT INTO public.milestones_achieved (
    user_id,
    tenant_id,
    milestone_type,
    milestone_value,
    achieved_at,
    push_sent_at
  )
  SELECT 
    mta.user_id,
    mta.tenant_id,
    'class_count',
    mta.milestone_value,
    now(),
    now() -- Mark as already sent to avoid backfill spam
  FROM milestones_to_add mta
  RETURNING 
    milestones_achieved.tenant_id,
    milestones_achieved.user_id,
    milestones_achieved.milestone_value,
    1::bigint as count;
END;
$function$;

CREATE OR REPLACE FUNCTION public.book_class(class_row_id uuid)
 RETURNS json
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
  SELECT private.book_class(class_row_id);
$function$;

CREATE OR REPLACE FUNCTION public.cancel_booking(class_row_id uuid)
 RETURNS json
 LANGUAGE sql
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$ SELECT private.cancel_booking(class_row_id) $function$;

CREATE OR REPLACE FUNCTION public.check_class_count_milestone()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid;
  v_tenant_id uuid;
  v_lifetime_count int;
  v_thresholds int[];
  v_threshold int;
  v_already_achieved boolean;
  v_push_enabled boolean;
  v_milestones_enabled boolean;
BEGIN
  -- Only trigger when status changes TO 'attended'
  IF NEW.status = 'attended' AND (OLD.status IS NULL OR OLD.status != 'attended') THEN
    v_user_id := NEW.user_id;
    v_tenant_id := NEW.tenant_id;
    
    -- Check if milestones are enabled for this tenant
    v_milestones_enabled := are_milestones_enabled(v_tenant_id);
    IF NOT v_milestones_enabled THEN
      RETURN NEW;
    END IF;
    
    -- Count lifetime attended bookings for this user in this tenant
    SELECT COUNT(*) INTO v_lifetime_count
    FROM public.bookings
    WHERE user_id = v_user_id 
      AND tenant_id = v_tenant_id 
      AND status = 'attended';
    
    -- Get thresholds from tenant settings
    v_thresholds := get_milestone_thresholds(v_tenant_id);
    v_push_enabled := are_milestone_pushes_enabled(v_tenant_id);
    
    -- Check each threshold
    FOREACH v_threshold IN ARRAY v_thresholds
    LOOP
      IF v_lifetime_count >= v_threshold THEN
        -- Check if already achieved (idempotent)
        SELECT EXISTS(
          SELECT 1 FROM public.milestones_achieved
          WHERE user_id = v_user_id
            AND tenant_id = v_tenant_id
            AND milestone_type = 'class_count'
            AND milestone_value = v_threshold::text
        ) INTO v_already_achieved;
        
        IF NOT v_already_achieved THEN
          -- Insert milestone achievement
          INSERT INTO public.milestones_achieved (
            user_id, 
            tenant_id, 
            milestone_type, 
            milestone_value, 
            achieved_at
          ) VALUES (
            v_user_id,
            v_tenant_id,
            'class_count',
            v_threshold::text,
            now()
          );
          
          -- Enqueue push notification if enabled
          IF v_push_enabled THEN
            INSERT INTO public.notification_outbox (user_id, kind, payload)
            VALUES (
              v_user_id, 
              'milestone_class_count',
              jsonb_build_object('count', v_threshold)
            );
          END IF;
        END IF;
      END IF;
    END LOOP;
  END IF;
  
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.check_daily_milestones()
 RETURNS TABLE(milestone_type text, user_id uuid, tenant_id uuid, milestone_value text, inserted boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_today_caracas date;
  v_year int;
  v_month int;
  v_day int;
  v_profile record;
  v_birth_year int;
  v_age int;
  v_anniversary_years int;
  v_milestone_value text;
  v_inserted boolean;
  v_milestones_enabled boolean;
  v_push_enabled boolean;
  v_anniversary_date date;
BEGIN
  -- Get today's date in Caracas timezone
  v_today_caracas := (now() AT TIME ZONE 'America/Caracas')::date;
  v_year := EXTRACT(YEAR FROM v_today_caracas);
  v_month := EXTRACT(MONTH FROM v_today_caracas);
  v_day := EXTRACT(DAY FROM v_today_caracas);
  
  -- Check birthdays
  FOR v_profile IN 
    SELECT 
      p.id as user_id,
      p.tenant_id,
      p.birth_date,
      p.allow_birthday_milestone
    FROM public.profiles p
    WHERE p.birth_date IS NOT NULL
      AND p.allow_birthday_milestone = true
      AND EXTRACT(MONTH FROM p.birth_date::date) = v_month
      AND EXTRACT(DAY FROM p.birth_date::date) = v_day
      AND are_milestones_enabled(p.tenant_id)
  LOOP
    v_milestone_value := 'birthday_' || v_year::text;
    v_milestones_enabled := are_milestones_enabled(v_profile.tenant_id);
    v_push_enabled := are_milestone_pushes_enabled(v_profile.tenant_id);
    
    -- Check if already achieved this year
    IF NOT EXISTS (
      SELECT 1 FROM public.milestones_achieved
      WHERE user_id = v_profile.user_id
        AND tenant_id = v_profile.tenant_id
        AND milestone_type = 'birthday'
        AND milestone_value = v_milestone_value
    ) THEN
      -- Insert birthday milestone
      INSERT INTO public.milestones_achieved (
        user_id,
        tenant_id,
        milestone_type,
        milestone_value,
        achieved_at
      ) VALUES (
        v_profile.user_id,
        v_profile.tenant_id,
        'birthday',
        v_milestone_value,
        now()
      );
      
      v_inserted := true;
      
      -- Enqueue push notification if enabled
      IF v_push_enabled THEN
        v_birth_year := EXTRACT(YEAR FROM v_profile.birth_date::date);
        v_age := v_year - v_birth_year;
        
        INSERT INTO public.notification_outbox (user_id, kind, payload)
        VALUES (
          v_profile.user_id,
          'milestone_birthday',
          jsonb_build_object('age', v_age)
        );
      END IF;
    ELSE
      v_inserted := false;
    END IF;
    
    RETURN QUERY SELECT 'birthday'::text, v_profile.user_id, v_profile.tenant_id, v_milestone_value, v_inserted;
  END LOOP;
  
  -- Check membership anniversaries
  FOR v_profile IN 
    SELECT 
      p.id as user_id,
      p.tenant_id,
      COALESCE(p.plan_period_start, p.created_at) as start_date
    FROM public.profiles p
    WHERE COALESCE(p.plan_period_start, p.created_at) IS NOT NULL
      AND are_milestones_enabled(p.tenant_id)
  LOOP
    v_anniversary_date := v_profile.start_date::date;
    
    -- Check if anniversary is today (month and day match)
    IF EXTRACT(MONTH FROM v_anniversary_date) = v_month
      AND EXTRACT(DAY FROM v_anniversary_date) = v_day THEN
      
      -- Calculate years
      v_anniversary_years := v_year - EXTRACT(YEAR FROM v_anniversary_date);
      
      -- Only celebrate if at least 1 year and anniversary date is before today
      IF v_anniversary_years >= 1 THEN
        v_milestone_value := v_anniversary_years::text || '_year';
        v_milestones_enabled := are_milestones_enabled(v_profile.tenant_id);
        v_push_enabled := are_milestone_pushes_enabled(v_profile.tenant_id);
        
        -- Check if already achieved this year
        IF NOT EXISTS (
          SELECT 1 FROM public.milestones_achieved
          WHERE user_id = v_profile.user_id
            AND tenant_id = v_profile.tenant_id
            AND milestone_type = 'anniversary'
            AND milestone_value = v_milestone_value
        ) THEN
          -- Insert anniversary milestone
          INSERT INTO public.milestones_achieved (
            user_id,
            tenant_id,
            milestone_type,
            milestone_value,
            achieved_at
          ) VALUES (
            v_profile.user_id,
            v_profile.tenant_id,
            'anniversary',
            v_milestone_value,
            now()
          );
          
          v_inserted := true;
          
          -- Enqueue push notification if enabled
          IF v_push_enabled THEN
            INSERT INTO public.notification_outbox (user_id, kind, payload)
            VALUES (
              v_profile.user_id,
              'milestone_anniversary',
              jsonb_build_object('years', v_anniversary_years)
            );
          END IF;
        ELSE
          v_inserted := false;
        END IF;
        
        RETURN QUERY SELECT 'anniversary'::text, v_profile.user_id, v_profile.tenant_id, v_milestone_value, v_inserted;
      END IF;
    END IF;
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.check_in_athlete(qr_payload text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_member_tenant uuid;
  v_member_slug text;
  v_tenant_name text;
  v_scanned_tenant uuid;
  v_payload text := trim(COALESCE(qr_payload, ''));
  v_code text;
  v_slug text;
  v_accept_legacy boolean := false;
  v_booking_id uuid;
  v_booking_status text;
  v_class_id uuid;
  pay jsonb;
BEGIN
  IF v_uid IS NULL OR v_payload = '' THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'invalid_qr',
      'message', 'QR no válido'
    );
  END IF;

  SELECT p.tenant_id, t.slug, t.name
  INTO v_member_tenant, v_member_slug, v_tenant_name
  FROM public.profiles p
  JOIN public.tenants t ON t.id = p.tenant_id
  WHERE p.id = v_uid;

  IF v_member_tenant IS NULL THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'invalid_qr',
      'message', 'QR no válido'
    );
  END IF;

  -- New per-tenant check-in URL or bare code (preserve code casing)
  IF v_payload ~* '^https?://(www\.)?getwodus\.com/checkin/[^/?#]+' THEN
    v_code := (regexp_match(v_payload, 'getwodus\.com/checkin/([^/?#]+)', 'i'))[1];
  ELSIF v_payload ~ '^[A-Za-z0-9_-]{16}$' THEN
    v_code := v_payload;
  END IF;

  IF v_code IS NOT NULL THEN
    SELECT c.tenant_id INTO v_scanned_tenant
    FROM public.tenant_checkin_codes c
    WHERE c.code = v_code;
  ELSE
    -- Legacy lobby string
    IF v_payload = 'PITS_LOBBY_ACCESS' THEN
      SELECT c.accept_legacy_qr INTO v_accept_legacy
      FROM public.tenant_checkin_codes c
      WHERE c.tenant_id = v_member_tenant;

      IF COALESCE(v_accept_legacy, false) THEN
        v_scanned_tenant := v_member_tenant;
      END IF;
    ELSE
      -- Join deep link / HTTPS join URL whose slug matches the member's gym
      IF v_payload ~* '^boxwaveapp://join' THEN
        IF v_payload ~* 'slug=' THEN
          v_slug := lower((regexp_match(v_payload, '[?&]slug=([^&#]+)', 'i'))[1]);
        ELSE
          v_slug := lower((regexp_match(v_payload, 'boxwaveapp://join/([^/?#]+)', 'i'))[1]);
        END IF;
      ELSIF v_payload ~* '^https?://(www\.)?getwodus\.com/join/[^/?#]+' THEN
        v_slug := lower((regexp_match(v_payload, 'getwodus\.com/join/([^/?#]+)', 'i'))[1]);
      END IF;

      IF v_slug IS NOT NULL THEN
        v_slug := nullif(trim(both from replace(replace(v_slug, '%20', '-'), '+', '-')), '');
      END IF;

      IF v_slug IS NOT NULL AND v_slug = lower(v_member_slug) THEN
        SELECT c.accept_legacy_qr INTO v_accept_legacy
        FROM public.tenant_checkin_codes c
        WHERE c.tenant_id = v_member_tenant;

        IF COALESCE(v_accept_legacy, false) THEN
          v_scanned_tenant := v_member_tenant;
        END IF;
      END IF;
    END IF;
  END IF;

  IF v_scanned_tenant IS NULL THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'invalid_qr',
      'message', 'QR no válido',
      'tenant_name', v_tenant_name
    );
  END IF;

  IF v_scanned_tenant IS DISTINCT FROM v_member_tenant THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'wrong_gym',
      'message', 'Este QR es de otro gym',
      'tenant_name', v_tenant_name
    );
  END IF;

  pay := private.member_payment_status(v_member_tenant, v_uid);
  IF COALESCE((pay ->> 'checkin_blocked')::boolean, false) THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'blocked_overdue',
      'message', 'Membresía vencida. Debes pagar para marcar asistencia.',
      'tenant_name', v_tenant_name,
      'payment_status', pay
    );
  END IF;

  SELECT b.id, b.status::text, b.class_id
  INTO v_booking_id, v_booking_status, v_class_id
  FROM public.bookings b
  JOIN public.classes c ON c.id = b.class_id
  WHERE b.tenant_id = v_member_tenant
    AND b.user_id = v_uid
    AND COALESCE(c.is_cancelled, false) = false
    AND c.start_time BETWEEN now() - interval '30 minutes' AND now() + interval '30 minutes'
  ORDER BY abs(extract(epoch FROM (c.start_time - now())))
  LIMIT 1;

  IF v_booking_id IS NULL OR v_booking_status NOT IN ('booked', 'attended') THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'no_booking',
      'message', 'No tienes una reserva para esta hora',
      'tenant_name', v_tenant_name,
      'payment_status', pay
    );
  END IF;

  IF v_booking_status = 'attended' THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'already_checked_in',
      'message', 'Ya marcaste asistencia',
      'tenant_name', v_tenant_name,
      'class_id', v_class_id,
      'payment_status', pay
    );
  END IF;

  UPDATE public.bookings
  SET status = 'attended'
  WHERE id = v_booking_id
    AND status = 'booked';

  RETURN json_build_object(
    'status', 'success',
    'code', 'ok',
    'message', format('¡Bienvenido a %s! Asistencia marcada.', v_tenant_name),
    'tenant_name', v_tenant_name,
    'class_id', v_class_id,
    'payment_status', pay
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.class_active_occupancy(p_class_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT
    COALESCE((
      SELECT count(*)::integer
      FROM public.bookings b
      WHERE b.class_id = p_class_id
        AND b.status IN ('booked', 'attended')
    ), 0)
    +
    COALESCE((
      SELECT count(*)::integer
      FROM public.guest_bookings gb
      WHERE gb.class_id = p_class_id
        AND gb.status IN ('booked', 'attended')
    ), 0);
$function$;

CREATE OR REPLACE FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text DEFAULT NULL::text, p_instagram text DEFAULT NULL::text, p_guest_athlete_id uuid DEFAULT NULL::uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coach_id uuid;
  v_tenant_id uuid;
  v_max_capacity integer;
  v_guest_id uuid;
  v_name text;
  v_whatsapp text;
  v_instagram text;
  v_booking public.guest_bookings%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  v_name := nullif(trim(COALESCE(p_full_name, '')), '');
  v_whatsapp := nullif(trim(COALESCE(p_whatsapp, '')), '');
  v_instagram := nullif(trim(COALESCE(p_instagram, '')), '');

  IF p_guest_athlete_id IS NULL AND v_name IS NULL THEN
    RAISE EXCEPTION 'Name is required';
  END IF;

  SELECT c.coach_id, c.tenant_id, c.max_capacity
  INTO v_coach_id, v_tenant_id, v_max_capacity
  FROM public.classes c
  WHERE c.id = p_class_id;

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  IF public.class_active_occupancy(p_class_id) >= COALESCE(v_max_capacity, 0) THEN
    RAISE EXCEPTION 'Class is at full capacity';
  END IF;

  IF p_guest_athlete_id IS NOT NULL THEN
    SELECT ga.id INTO v_guest_id
    FROM public.guest_athletes ga
    WHERE ga.id = p_guest_athlete_id
      AND ga.tenant_id = v_tenant_id;

    IF v_guest_id IS NULL THEN
      RAISE EXCEPTION 'Guest not found';
    END IF;
  ELSE
    INSERT INTO public.guest_athletes (
      tenant_id, full_name, whatsapp, instagram, created_by
    ) VALUES (
      v_tenant_id, v_name, v_whatsapp, v_instagram, auth.uid()
    )
    RETURNING id INTO v_guest_id;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.guest_bookings gb
    WHERE gb.class_id = p_class_id AND gb.guest_athlete_id = v_guest_id
  ) THEN
    RAISE EXCEPTION 'Guest is already on this class';
  END IF;

  INSERT INTO public.guest_bookings (
    tenant_id, class_id, guest_athlete_id, status
  ) VALUES (
    v_tenant_id, p_class_id, v_guest_id, 'booked'
  )
  RETURNING * INTO v_booking;

  RETURN json_build_object(
    'id', v_booking.id,
    'status', v_booking.status,
    'guest_athlete_id', v_guest_id,
    'full_name', (SELECT full_name FROM public.guest_athletes WHERE id = v_guest_id),
    'whatsapp', (SELECT whatsapp FROM public.guest_athletes WHERE id = v_guest_id),
    'instagram', (SELECT instagram FROM public.guest_athletes WHERE id = v_guest_id)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_add_member_to_class(p_class_id uuid, p_member_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coach_id uuid;
  v_tenant_id uuid;
  v_max_capacity integer;
  v_booking_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT c.coach_id, c.tenant_id, c.max_capacity
  INTO v_coach_id, v_tenant_id, v_max_capacity
  FROM public.classes c
  WHERE c.id = p_class_id;

  IF v_tenant_id IS NULL OR NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = p_member_id AND p.tenant_id = v_tenant_id
  ) THEN
    RAISE EXCEPTION 'Athlete not found';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.bookings b
    WHERE b.class_id = p_class_id AND b.user_id = p_member_id
  ) THEN
    RAISE EXCEPTION 'already_booked';
  END IF;

  IF public.class_active_occupancy(p_class_id) >= COALESCE(v_max_capacity, 0) THEN
    RAISE EXCEPTION 'class_full';
  END IF;

  INSERT INTO public.bookings (class_id, user_id, status, tenant_id)
  VALUES (p_class_id, p_member_id, 'booked', v_tenant_id)
  RETURNING id INTO v_booking_id;

  RETURN json_build_object('id', v_booking_id, 'status', 'booked');
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_get_roster(p_class_id uuid)
 RETURNS TABLE(id uuid, status text, user_id uuid, full_name text, avatar_url text, payment_status text, days_overdue integer, has_pending_proof boolean, checkin_blocked boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  pay jsonb;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.classes c
    WHERE c.id = p_class_id
      AND public.same_tenant(c.tenant_id)
      AND (
        (c.coach_id = auth.uid()
          AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'coach'))
        OR public.is_tenant_staff()
      )
  ) THEN
    RAISE EXCEPTION 'Not authorized for this class';
  END IF;

  RETURN QUERY
  SELECT
    b.id,
    b.status::text,
    b.user_id,
    pr.full_name,
    pr.avatar_url,
    pay.payment ->> 'status',
    COALESCE((pay.payment ->> 'days_overdue')::integer, 0),
    COALESCE((pay.payment ->> 'has_pending_proof')::boolean, false),
    COALESCE((pay.payment ->> 'checkin_blocked')::boolean, false)
  FROM public.bookings b
  JOIN public.profiles pr ON pr.id = b.user_id
  CROSS JOIN LATERAL (
    SELECT private.member_payment_status(pr.tenant_id, pr.id) AS payment
  ) pay
  WHERE b.class_id = p_class_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_list_class_guests(p_class_id uuid)
 RETURNS TABLE(id uuid, status text, guest_athlete_id uuid, full_name text, whatsapp text, instagram text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coach_id uuid;
  v_tenant_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT c.coach_id, c.tenant_id INTO v_coach_id, v_tenant_id
  FROM public.classes c
  WHERE c.id = p_class_id;

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  RETURN QUERY
  SELECT
    gb.id,
    gb.status,
    ga.id AS guest_athlete_id,
    ga.full_name,
    ga.whatsapp,
    ga.instagram
  FROM public.guest_bookings gb
  JOIN public.guest_athletes ga ON ga.id = gb.guest_athlete_id
  WHERE gb.class_id = p_class_id
  ORDER BY ga.full_name ASC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_list_recent_guests(p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, full_name text, whatsapp text, instagram text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT public.is_tenant_staff()
     AND NOT EXISTS (
       SELECT 1 FROM public.profiles p
       WHERE p.id = auth.uid() AND p.role::text = 'coach'
     ) THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  RETURN QUERY
  SELECT ga.id, ga.full_name, ga.whatsapp, ga.instagram, ga.created_at
  FROM public.guest_athletes ga
  WHERE public.same_tenant(ga.tenant_id)
  ORDER BY ga.created_at DESC
  LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 50));
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_class_id uuid;
  v_coach_id uuid;
  v_tenant_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT gb.class_id, c.coach_id, gb.tenant_id
  INTO v_class_id, v_coach_id, v_tenant_id
  FROM public.guest_bookings gb
  JOIN public.classes c ON c.id = gb.class_id
  WHERE gb.id = p_guest_booking_id;

  IF v_class_id IS NULL THEN
    RAISE EXCEPTION 'Guest booking not found';
  END IF;

  IF NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Guest booking not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  DELETE FROM public.guest_bookings WHERE id = p_guest_booking_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_search_members(p_class_id uuid, p_query text DEFAULT ''::text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, full_name text, avatar_url text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coach_id uuid;
  v_tenant_id uuid;
  v_query text := nullif(trim(COALESCE(p_query, '')), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT c.coach_id, c.tenant_id INTO v_coach_id, v_tenant_id
  FROM public.classes c
  WHERE c.id = p_class_id;

  IF v_tenant_id IS NULL OR NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Class not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  RETURN QUERY
  SELECT p.id, p.full_name, p.avatar_url
  FROM public.profiles p
  WHERE p.tenant_id = v_tenant_id
    AND p.role = 'member'
    AND (v_query IS NULL OR p.full_name ILIKE '%' || v_query || '%')
    AND NOT EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.class_id = p_class_id AND b.user_id = p.id
    )
  ORDER BY p.full_name
  LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text, p_override boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_booking record;
  pay jsonb;
BEGIN
  IF p_status NOT IN ('booked', 'attended', 'no_show') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  SELECT b.id, b.class_id, b.user_id, b.tenant_id, b.status::text AS status
  INTO v_booking
  FROM public.bookings b
  WHERE b.id = p_booking_id;
  IF v_booking.id IS NULL THEN
    RAISE EXCEPTION 'Booking not found';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.classes c
    WHERE c.id = v_booking.class_id
      AND public.same_tenant(c.tenant_id)
      AND (
        (c.coach_id = auth.uid()
          AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'coach'))
        OR public.is_tenant_staff()
      )
  ) THEN
    RAISE EXCEPTION 'Not authorized for this booking';
  END IF;

  IF p_status = 'attended' AND v_booking.status IS DISTINCT FROM 'attended' THEN
    pay := private.member_payment_status(v_booking.tenant_id, v_booking.user_id);
    IF COALESCE((pay ->> 'checkin_blocked')::boolean, false) AND NOT COALESCE(p_override, false) THEN
      RAISE EXCEPTION 'blocked_overdue';
    END IF;
    IF COALESCE((pay ->> 'checkin_blocked')::boolean, false) AND COALESCE(p_override, false) THEN
      INSERT INTO public.checkin_overrides (tenant_id, booking_id, member_id, staff_id)
      VALUES (v_booking.tenant_id, v_booking.id, v_booking.user_id, auth.uid());
    END IF;
  END IF;

  UPDATE public.bookings SET status = p_status::attendance_status WHERE id = p_booking_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_class_id uuid;
  v_coach_id uuid;
  v_tenant_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('booked', 'attended', 'no_show') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  SELECT gb.class_id, c.coach_id, gb.tenant_id
  INTO v_class_id, v_coach_id, v_tenant_id
  FROM public.guest_bookings gb
  JOIN public.classes c ON c.id = gb.class_id
  WHERE gb.id = p_guest_booking_id;

  IF v_class_id IS NULL THEN
    RAISE EXCEPTION 'Guest booking not found';
  END IF;

  IF NOT public.same_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'Guest booking not found';
  END IF;

  IF v_coach_id IS DISTINCT FROM auth.uid() AND NOT public.is_tenant_staff() THEN
    RAISE EXCEPTION 'Not allowed';
  END IF;

  UPDATE public.guest_bookings
  SET status = p_status, updated_at = now()
  WHERE id = p_guest_booking_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.consume_tenant_ai_question(p_tenant_id uuid, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_period text := to_char((timezone('utc', now())), 'YYYY-MM');
  v_used integer;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id required';
  END IF;
  IF p_limit IS NULL OR p_limit <= 0 THEN
    RETURN jsonb_build_object(
      'allowed', false,
      'used', 0,
      'question_limit', COALESCE(p_limit, 0),
      'period_ym', v_period
    );
  END IF;

  INSERT INTO public.tenant_ai_usage (tenant_id, period_ym, questions_used)
  VALUES (p_tenant_id, v_period, 0)
  ON CONFLICT (tenant_id, period_ym) DO NOTHING;

  UPDATE public.tenant_ai_usage
  SET questions_used = questions_used + 1,
      updated_at = now()
  WHERE tenant_id = p_tenant_id
    AND period_ym = v_period
    AND questions_used < p_limit
  RETURNING questions_used INTO v_used;

  IF v_used IS NULL THEN
    SELECT questions_used INTO v_used
    FROM public.tenant_ai_usage
    WHERE tenant_id = p_tenant_id AND period_ym = v_period;

    RETURN jsonb_build_object(
      'allowed', false,
      'used', COALESCE(v_used, 0),
      'question_limit', p_limit,
      'period_ym', v_period
    );
  END IF;

  RETURN jsonb_build_object(
    'allowed', true,
    'used', v_used,
    'question_limit', p_limit,
    'period_ym', v_period
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_tenant_checkin_code_row()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_code text;
  v_attempt int := 0;
BEGIN
  LOOP
    v_attempt := v_attempt + 1;
    v_code := public.generate_tenant_checkin_code();
    BEGIN
      INSERT INTO public.tenant_checkin_codes (tenant_id, code, accept_legacy_qr)
      VALUES (NEW.id, v_code, false);
      EXIT;
    EXCEPTION
      WHEN unique_violation THEN
        IF v_attempt >= 8 THEN
          RAISE;
        END IF;
    END;
  END LOOP;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.current_tenant_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT tenant_id FROM public.profiles WHERE id = auth.uid()
$function$;

CREATE OR REPLACE FUNCTION public.current_user_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT role FROM public.profiles WHERE id = auth.uid()
$function$;

CREATE OR REPLACE FUNCTION public.debug_my_jwt_claims()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  current_jwt JSONB;
  extracted_tenant TEXT;
BEGIN
  -- Read the raw JWT claim structure
  current_jwt := auth.jwt();
  
  -- Extract tenant_id from app_metadata claim (the token key format)
  extracted_tenant := current_jwt -> 'app_metadata' ->> 'tenant_id';
  
  RETURN jsonb_build_object(
    'user_id', auth.uid(),
    'raw_jwt_claims', current_jwt,
    'jwt_has_tenant_id', (extracted_tenant IS NOT NULL),
    'extracted_tenant_id', extracted_tenant
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_post_likes_tenant()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.posts p
    WHERE p.id = NEW.post_id AND p.tenant_id = NEW.tenant_id
  ) THEN
    RAISE EXCEPTION 'post_id does not belong to tenant';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enqueue_streak_nudges()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_enqueued int := 0;
  v_rows int;
  t record;
  tz text;
  today_local date;
  this_monday date;
  days_left int;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  FOR t IN
    SELECT id FROM public.tenants
    WHERE COALESCE(is_active, true)
      AND private.milestone_flag(id, 'enabled', true)
      AND private.milestone_flag(id, 'streakEnabled', true)
      AND private.milestone_flag(id, 'streakNudgeEnabled', true)
  LOOP
    tz := private.gym_timezone(t.id);
    today_local := (timezone(tz, now()))::date;
    this_monday := date_trunc('week', today_local)::date;
    days_left := 7 - EXTRACT(ISODOW FROM today_local)::int;  -- full days after today

    INSERT INTO public.notification_outbox (user_id, kind, payload)
    SELECT p.id, 'streak_at_risk',
           jsonb_build_object(
             'week', this_monday,
             'streak', s.current_streak,
             'needs', s.weekly_target - s.attended_this_week
           )
    FROM public.profiles p
    CROSS JOIN LATERAL private.week_streak(p.id, t.id) s
    CROSS JOIN LATERAL (
      SELECT count(DISTINCT (c.start_time AT TIME ZONE tz)::date)::int AS days
      FROM public.bookings b
      JOIN public.classes c ON c.id = b.class_id
      WHERE b.user_id = p.id
        AND c.tenant_id = t.id
        AND b.status = 'booked'
        AND c.start_time > now()
        AND (c.start_time AT TIME ZONE tz)::date <= this_monday + 6
    ) booked
    WHERE p.tenant_id = t.id
      AND p.role::text = 'member'
      AND p.is_solvent IS TRUE
      AND s.current_streak >= 2
      AND s.weekly_target - s.attended_this_week >= 1
      AND s.weekly_target - s.attended_this_week <= days_left
      AND s.attended_this_week + booked.days < s.weekly_target
    ON CONFLICT (user_id, (payload ->> 'week')) WHERE kind = 'streak_at_risk' DO NOTHING;

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    v_enqueued := v_enqueued + v_rows;
  END LOOP;

  RETURN v_enqueued;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enqueue_waitlist_promotion_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status = 'promoted' AND OLD.status IS DISTINCT FROM 'promoted' THEN
    INSERT INTO public.notification_outbox (user_id, kind, payload)
    VALUES (NEW.user_id, 'waitlist_promoted', jsonb_build_object('class_id', NEW.class_id));
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.expire_monthly_memberships(p_tenant_id uuid DEFAULT NULL::uuid, p_dry_run boolean DEFAULT false)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  expired_ids uuid[] := ARRAY[]::uuid[];
  affected_rows int := 0;
BEGIN
  SELECT COALESCE(array_agg(p.id), ARRAY[]::uuid[]), COUNT(*)::int
  INTO expired_ids, affected_rows
  FROM public.profiles p
  LEFT JOIN public.membership_plans mp ON mp.id = p.plan
  CROSS JOIN LATERAL (
    SELECT private.gym_timezone(p.tenant_id) AS tz
  ) gym
  WHERE p.role::text = 'member'
    AND p.is_solvent = true
    AND (p_tenant_id IS NULL OR p.tenant_id = p_tenant_id)
    AND (
      (
        mp.limit_type = 'period'
        AND mp.validity_days IS NOT NULL
        AND mp.validity_days > 0
        AND (
          (COALESCE(p.plan_period_start, p.created_at) AT TIME ZONE gym.tz)::date
          + mp.validity_days
        ) <= (timezone(gym.tz, now()))::date
      )
      OR
      (
        (mp.limit_type IS DISTINCT FROM 'period')
        AND (
          CASE
            WHEN p.plan_period_start IS NOT NULL THEN
              (p.plan_period_start AT TIME ZONE gym.tz)::date
            ELSE
              (p.created_at AT TIME ZONE gym.tz)::date + 31
          END
        ) <= (timezone(gym.tz, now()))::date
      )
    );

  IF NOT p_dry_run AND cardinality(expired_ids) > 0 THEN
    UPDATE public.profiles
    SET is_solvent = false
    WHERE id = ANY(expired_ids)
      AND is_solvent = true;
  END IF;

  RETURN json_build_object(
    'status', 'success',
    'dry_run', p_dry_run,
    'message', CASE
      WHEN affected_rows = 0 THEN 'No memberships to expire.'
      WHEN p_dry_run THEN 'Due memberships: ' || affected_rows || '.'
      ELSE 'Processed expiry for ' || affected_rows || ' members.'
    END,
    'count', affected_rows,
    'user_ids', to_json(expired_ids),
    'timestamp', now()
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.generate_tenant_checkin_code()
 RETURNS text
 LANGUAGE sql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
  SELECT rtrim(translate(encode(extensions.gen_random_bytes(12), 'base64'), '+/', '-_'), '=');
$function$;

CREATE OR REPLACE FUNCTION public.get_milestone_thresholds(p_tenant_id uuid)
 RETURNS integer[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_settings jsonb;
  v_thresholds jsonb;
  v_result int[];
BEGIN
  SELECT settings INTO v_settings FROM public.tenants WHERE id = p_tenant_id;
  
  -- Extract milestones.classCountThresholds, default to [1, 10, 25, 50, 100, 200]
  v_thresholds := v_settings->'milestones'->'classCountThresholds';
  
  IF v_thresholds IS NOT NULL AND jsonb_typeof(v_thresholds) = 'array' THEN
    SELECT array_agg((value::text)::int) INTO v_result
    FROM jsonb_array_elements(v_thresholds)
    WHERE jsonb_typeof(value) = 'number';
  END IF;
  
  IF v_result IS NULL OR array_length(v_result, 1) = 0 THEN
    v_result := ARRAY[1, 10, 25, 50, 100, 200];
  END IF;
  
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_streak()
 RETURNS TABLE(current_streak integer, best_streak integer, weekly_target integer, attended_this_week integer, freeze_used_recently boolean, streak_enabled boolean, monthly_streak integer, best_monthly_streak integer, monthly_target integer, attended_this_month integer, total_attended integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  caller_tenant uuid;
BEGIN
  SELECT p.tenant_id INTO caller_tenant FROM public.profiles p WHERE p.id = auth.uid();
  IF caller_tenant IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN QUERY
  SELECT w.current_streak, w.best_streak, w.weekly_target, w.attended_this_week,
         w.freeze_used_recently,
         private.milestone_flag(caller_tenant, 'enabled', true)
           AND private.milestone_flag(caller_tenant, 'streakEnabled', true),
         m.current_streak, m.best_streak, m.monthly_target, m.attended_this_month,
         (SELECT count(*)::int
          FROM public.bookings b
          JOIN public.classes c ON c.id = b.class_id
          WHERE b.user_id = auth.uid() AND c.tenant_id = caller_tenant AND b.status = 'attended')
  FROM private.week_streak(auth.uid(), caller_tenant) w
  CROSS JOIN private.month_streak(auth.uid(), caller_tenant) m;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_tenant_wod(p_tenant_id uuid)
 RETURNS TABLE(wod_id uuid, title text, description text, scheduled_date date)
 LANGUAGE plpgsql
AS $function$
begin
  return query
  select w.id, w.title, w.description, w.scheduled_date
  from wods w
  where w.scheduled_date = (now() at time zone (
    select timezone from tenants taxpayers where id = p_tenant_id
  ))::date;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  resolved_tenant_id uuid;
BEGIN
  resolved_tenant_id := COALESCE(
    NULLIF(new.raw_app_meta_data->>'tenant_id', '')::uuid,
    NULLIF(new.raw_user_meta_data->>'tenant_id', '')::uuid
  );

  INSERT INTO public.profiles (
    id, full_name, avatar_url, role, tenant_id, is_solvent
  )
  VALUES (
    new.id,
    COALESCE(new.raw_user_meta_data->>'full_name', 'New Athlete'),
    new.raw_user_meta_data->>'avatar_url',
    'member',
    resolved_tenant_id,
    true
  )
  ON CONFLICT (id) DO UPDATE
  SET
    tenant_id = COALESCE(EXCLUDED.tenant_id, public.profiles.tenant_id),
    full_name = COALESCE(EXCLUDED.full_name, public.profiles.full_name);

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.handle_post_like_change()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if (TG_OP = 'INSERT') then
    update public.posts set likes_count = likes_count + 1 where id = NEW.post_id;
  elsif (TG_OP = 'DELETE') then
    update public.posts set likes_count = likes_count - 1 where id = OLD.post_id;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.hq_delete_tenant(p_tenant_id uuid)
 RETURNS uuid[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  member_ids uuid[];
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant id is required';
  END IF;

  PERFORM 1 FROM public.tenants WHERE id = p_tenant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant not found';
  END IF;

  SELECT COALESCE(array_agg(id), ARRAY[]::uuid[])
  INTO member_ids
  FROM public.profiles
  WHERE tenant_id = p_tenant_id;

  DELETE FROM public.coach_feedback
  WHERE tenant_id = p_tenant_id
     OR user_id = ANY (member_ids)
     OR coach_id = ANY (member_ids)
     OR class_id IN (SELECT id FROM public.classes WHERE tenant_id = p_tenant_id);
  DELETE FROM public.class_waitlist
  WHERE tenant_id = p_tenant_id
     OR user_id = ANY (member_ids)
     OR class_id IN (SELECT id FROM public.classes WHERE tenant_id = p_tenant_id);
  DELETE FROM public.guest_bookings
  WHERE tenant_id = p_tenant_id
     OR class_id IN (SELECT id FROM public.classes WHERE tenant_id = p_tenant_id);
  DELETE FROM public.bookings
  WHERE tenant_id = p_tenant_id
     OR user_id = ANY (member_ids)
     OR class_id IN (SELECT id FROM public.classes WHERE tenant_id = p_tenant_id);
  DELETE FROM public.feedback
  WHERE tenant_id = p_tenant_id
     OR user_id = ANY (member_ids)
     OR class_id IN (SELECT id FROM public.classes WHERE tenant_id = p_tenant_id);
  UPDATE public.classes SET coach_id = NULL WHERE coach_id = ANY (member_ids);
  DELETE FROM public.classes WHERE tenant_id = p_tenant_id;
  DELETE FROM public.guest_athletes WHERE tenant_id = p_tenant_id;

  DELETE FROM public.wod_results WHERE tenant_id = p_tenant_id;
  DELETE FROM public.wods WHERE tenant_id = p_tenant_id;

  DELETE FROM public.post_comments WHERE tenant_id = p_tenant_id;
  DELETE FROM public.post_likes WHERE tenant_id = p_tenant_id;
  DELETE FROM public.posts WHERE tenant_id = p_tenant_id;

  DELETE FROM public.personal_records WHERE tenant_id = p_tenant_id;
  DELETE FROM public.pr_movements WHERE tenant_id = p_tenant_id;

  DELETE FROM public.payments
  WHERE tenant_id = p_tenant_id OR user_id = ANY (member_ids);
  DELETE FROM public.expenses
  WHERE tenant_id = p_tenant_id OR created_by = ANY (member_ids);
  DELETE FROM public.incomes
  WHERE tenant_id = p_tenant_id OR created_by = ANY (member_ids);
  DELETE FROM public.payment_methods WHERE tenant_id = p_tenant_id;

  DELETE FROM public.news WHERE tenant_id = p_tenant_id;
  DELETE FROM public.push_tokens WHERE tenant_id = p_tenant_id;
  DELETE FROM public.tenant_ai_usage WHERE tenant_id = p_tenant_id;
  DELETE FROM public.hq_import_jobs WHERE tenant_id = p_tenant_id;
  DELETE FROM public.box_settings WHERE tenant_id = p_tenant_id;
  DELETE FROM public.class_types WHERE tenant_id = p_tenant_id;
  DELETE FROM public.platform_payments WHERE tenant_id = p_tenant_id;

  DELETE FROM public.intervention_events WHERE tenant_id = p_tenant_id;
  DELETE FROM public.member_interventions WHERE tenant_id = p_tenant_id;
  DELETE FROM public.pilot_baselines WHERE tenant_id = p_tenant_id;

  DELETE FROM public.notification_outbox
  WHERE user_id = ANY (member_ids);

  DELETE FROM public.coach_salary_tier_rates WHERE tenant_id = p_tenant_id;
  DELETE FROM public.coach_salary_tiers WHERE tenant_id = p_tenant_id;

  DELETE FROM public.membership_plans WHERE tenant_id = p_tenant_id;

  ALTER TABLE public.profiles DISABLE TRIGGER USER;
  BEGIN
    DELETE FROM public.profiles WHERE tenant_id = p_tenant_id;
    DELETE FROM auth.users WHERE id = ANY (member_ids);
    DELETE FROM public.profiles WHERE tenant_id = p_tenant_id;
    DELETE FROM public.tenants WHERE id = p_tenant_id;
    ALTER TABLE public.profiles ENABLE TRIGGER USER;
  EXCEPTION WHEN OTHERS THEN
    ALTER TABLE public.profiles ENABLE TRIGGER USER;
    RAISE;
  END;

  RETURN member_ids;
END;
$function$;

CREATE OR REPLACE FUNCTION public.hq_lookup_auth_users_by_email(p_emails text[])
 RETURNS TABLE(id uuid, email text, tenant_id uuid, role text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
  SELECT
    u.id,
    lower(u.email::text),
    p.tenant_id,
    p.role::text
  FROM auth.users u
  LEFT JOIN public.profiles p ON p.id = u.id
  WHERE u.email IS NOT NULL
    AND lower(u.email::text) = ANY (
      SELECT lower(trim(e))
      FROM unnest(COALESCE(p_emails, ARRAY[]::text[])) AS e
      WHERE trim(e) <> ''
    );
$function$;

CREATE OR REPLACE FUNCTION public.insert_tenant_allowed(row_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT
    (
      public.current_tenant_id() IS NOT NULL
      AND COALESCE(row_tenant_id, public.current_tenant_id()) = public.current_tenant_id()
    )
    OR (
      public.is_tenant_staff()
      AND row_tenant_id IS NOT NULL
      AND (
        public.current_tenant_id() IS NULL
        OR row_tenant_id = public.current_tenant_id()
      )
    )
$function$;

CREATE OR REPLACE FUNCTION public.is_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = (SELECT auth.uid())::uuid
      AND role IN ('admin','manager')
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_tenant_admin_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(
    (SELECT role IN ('manager', 'admin')
     FROM public.profiles WHERE id = auth.uid()),
    false
  )
$function$;

CREATE OR REPLACE FUNCTION public.is_tenant_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(
    (SELECT role IN ('coach', 'manager', 'admin')
     FROM public.profiles WHERE id = auth.uid()),
    false
  )
$function$;

CREATE OR REPLACE FUNCTION public.join_class_waitlist(class_row_id uuid)
 RETURNS json
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
  SELECT private.join_class_waitlist(class_row_id);
$function$;

CREATE OR REPLACE FUNCTION public.leave_class_waitlist(class_row_id uuid)
 RETURNS json
 LANGUAGE sql
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$ SELECT private.leave_class_waitlist(class_row_id) $function$;

CREATE OR REPLACE FUNCTION public.maybe_activate_tenant(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  already timestamptz;
  has_class boolean;
  has_member boolean;
BEGIN
  IF p_tenant_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT activated_at INTO already
  FROM public.tenants
  WHERE id = p_tenant_id
  FOR UPDATE;
  IF NOT FOUND OR already IS NOT NULL THEN
    RETURN already IS NOT NULL;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.classes c WHERE c.tenant_id = p_tenant_id
  ) INTO has_class;

  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.tenant_id = p_tenant_id AND p.role = 'member'
  ) INTO has_member;

  IF has_class AND has_member THEN
    UPDATE public.tenants
    SET activated_at = now()
    WHERE id = p_tenant_id AND activated_at IS NULL;
    RETURN true;
  END IF;

  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
BEGIN
  IF NOT private.caller_can_read_payment_status(p_tenant, p_member) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN private.member_payment_status(p_tenant, p_member);
END;
$function$;

CREATE OR REPLACE FUNCTION public.members_payment_status(p_member_ids uuid[])
 RETURNS TABLE(member_id uuid, payment jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  caller_tenant uuid;
  caller_role text;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    SELECT tenant_id, role::text INTO caller_tenant, caller_role
    FROM public.profiles
    WHERE id = auth.uid();
    IF caller_tenant IS NULL OR caller_role NOT IN ('admin', 'manager', 'coach') THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
  ELSE
    caller_tenant := NULL;
  END IF;
  RETURN QUERY
  SELECT p.id, private.member_payment_status(p.tenant_id, p.id)
  FROM public.profiles p
  WHERE p.id = ANY (p_member_ids)
    AND (caller_tenant IS NULL OR p.tenant_id = caller_tenant);
END;
$function$;

CREATE OR REPLACE FUNCTION public.overdue_members_today(p_tenant uuid)
 RETURNS TABLE(member_id uuid, full_name text, avatar_url text, plan_name text, days_overdue integer, expires_at date, has_booking_today boolean, payment_status text, has_pending_proof boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  gym_tz text := private.gym_timezone(p_tenant);
  today_local date := (timezone(private.gym_timezone(p_tenant), now()))::date;
  caller_role text;
  caller_tenant uuid;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    SELECT tenant_id, role::text INTO caller_tenant, caller_role
    FROM public.profiles
    WHERE id = auth.uid();
    IF caller_tenant IS DISTINCT FROM p_tenant OR caller_role NOT IN ('admin', 'manager') THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
  END IF;

  RETURN QUERY
  SELECT
    p.id,
    p.full_name,
    p.avatar_url,
    pay.payment ->> 'plan_name',
    COALESCE((pay.payment ->> 'days_overdue')::integer, 0),
    (pay.payment ->> 'expires_at')::date,
    EXISTS (
      SELECT 1
      FROM public.bookings b
      JOIN public.classes c ON c.id = b.class_id
      WHERE b.user_id = p.id
        AND b.status IN ('booked', 'attended')
        AND (c.start_time AT TIME ZONE gym_tz)::date = today_local
    ),
    pay.payment ->> 'status',
    COALESCE((pay.payment ->> 'has_pending_proof')::boolean, false)
  FROM public.profiles p
  CROSS JOIN LATERAL (
    SELECT private.member_payment_status(p.tenant_id, p.id) AS payment
  ) pay
  WHERE p.tenant_id = p_tenant
    AND p.role::text = 'member'
    AND (pay.payment ->> 'status') IN ('overdue', 'no_plan')
  ORDER BY COALESCE((pay.payment ->> 'days_overdue')::integer, 0) DESC, p.full_name;
END;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_staff_trial_readonly()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  tid uuid;
BEGIN
  IF auth.role() = 'service_role' THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  IF NOT public.is_tenant_staff() THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  IF TG_TABLE_NAME = 'tenants' THEN
    tid := COALESCE(NEW.id, OLD.id);
  ELSE
    tid := COALESCE(NEW.tenant_id, OLD.tenant_id);
  END IF;

  IF tid IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.tenants t
    WHERE t.id = tid
      AND t.platform_plan = 'trial'
      AND t.trial_ends_at IS NOT NULL
      AND t.trial_ends_at < now()
  ) THEN
    RAISE EXCEPTION 'trial_readonly'
      USING ERRCODE = '42501';
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$function$;

CREATE OR REPLACE FUNCTION public.profiles_guard_member_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR public.is_tenant_staff() THEN
    RETURN NEW;
  END IF;

  IF NEW.id <> auth.uid() THEN
    RAISE EXCEPTION 'Members may only update their own profile';
  END IF;

  NEW.role := OLD.role;
  NEW.tenant_id := OLD.tenant_id;
  NEW.is_solvent := OLD.is_solvent;
  NEW.plan := OLD.plan;
  NEW.inscription_plan := OLD.inscription_plan;
  NEW.inscription_paid := OLD.inscription_paid;
  NEW.inscription_cost := OLD.inscription_cost;
  NEW.discount := OLD.discount;
  NEW.salary_tier_id := OLD.salary_tier_id;
  NEW.admin_note := OLD.admin_note;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.purge_profile_dependents()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  DELETE FROM public.bookings WHERE user_id = OLD.id;
  DELETE FROM public.payments WHERE user_id = OLD.id;
  DELETE FROM public.feedback WHERE user_id = OLD.id;

  UPDATE public.classes SET coach_id = NULL WHERE coach_id = OLD.id;
  UPDATE public.expenses SET created_by = NULL WHERE created_by = OLD.id;
  UPDATE public.incomes SET created_by = NULL WHERE created_by = OLD.id;

  DELETE FROM public.notification_outbox WHERE user_id = OLD.id;

  RETURN OLD;
END;
$function$;

CREATE OR REPLACE FUNCTION public.release_tenant_ai_question(p_tenant_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_period text := to_char((timezone('utc', now())), 'YYYY-MM');
BEGIN
  UPDATE public.tenant_ai_usage
  SET questions_used = GREATEST(questions_used - 1, 0),
      updated_at = now()
  WHERE tenant_id = p_tenant_id
    AND period_ym = v_period
    AND questions_used > 0;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rls_auto_enable()
 RETURNS event_trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  cmd record;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        EXECUTE format('alter table if exists %s enable row level security', cmd.object_identity);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rotate_checkin_code()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_tenant uuid := public.current_tenant_id();
  v_code text;
  v_attempt int := 0;
BEGIN
  IF NOT public.is_tenant_admin_staff() OR v_tenant IS NULL THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  LOOP
    v_attempt := v_attempt + 1;
    v_code := public.generate_tenant_checkin_code();
    BEGIN
      UPDATE public.tenant_checkin_codes
      SET
        code = v_code,
        rotated_at = now(),
        rotated_by = auth.uid()
      WHERE tenant_id = v_tenant;

      IF NOT FOUND THEN
        INSERT INTO public.tenant_checkin_codes (tenant_id, code, accept_legacy_qr, rotated_by)
        VALUES (v_tenant, v_code, false, auth.uid());
      END IF;

      RETURN v_code;
    EXCEPTION
      WHEN unique_violation THEN
        IF v_attempt >= 8 THEN
          RAISE;
        END IF;
    END;
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.same_tenant(tid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT tid IS NOT NULL AND tid = public.current_tenant_id()
$function$;

CREATE OR REPLACE FUNCTION public.set_accept_legacy_qr(p_value boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  v_tenant uuid := public.current_tenant_id();
BEGIN
  IF NOT public.is_tenant_admin_staff() OR v_tenant IS NULL THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  UPDATE public.tenant_checkin_codes
  SET accept_legacy_qr = COALESCE(p_value, false)
  WHERE tenant_id = v_tenant;

  IF NOT FOUND THEN
    INSERT INTO public.tenant_checkin_codes (tenant_id, code, accept_legacy_qr)
    VALUES (v_tenant, public.generate_tenant_checkin_code(), COALESCE(p_value, false));
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_my_weekly_goal(p_goal smallint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_goal IS NOT NULL AND (p_goal < 1 OR p_goal > 7) THEN
    RAISE EXCEPTION 'Weekly goal must be between 1 and 7' USING ERRCODE = '22023';
  END IF;
  UPDATE public.profiles SET weekly_goal = p_goal WHERE id = auth.uid();
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_pr_record_type_and_unit()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  rt text;
begin
  select record_type into rt
  from public.pr_movements
  where slug = new.movement_slug and is_active = true;

  if rt is null then
    raise exception 'Unknown or inactive movement: %', new.movement_slug;
  end if;

  new.record_type := rt;

  if rt = 'reps' then
    new.unit := 'reps';
  elsif rt = 'time' then
    new.unit := 's';
  else
    if new.unit is null then
      new.unit := 'kg';
    end if;
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_tenant_id_from_jwt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.tenant_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  NEW.tenant_id := public.tenant_id();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_tenant_id_from_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.tenant_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  NEW.tenant_id := public.current_tenant_id();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.staff_streak_overview()
 RETURNS TABLE(member_id uuid, full_name text, avatar_url text, current_streak integer, best_streak integer, weekly_target integer, attended_this_week integer, needs_this_week integer, broke_last_week boolean, freeze_used_recently boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  caller_tenant uuid;
  caller_role text;
BEGIN
  SELECT p.tenant_id, p.role::text INTO caller_tenant, caller_role
  FROM public.profiles p WHERE p.id = auth.uid();
  IF caller_tenant IS NULL OR caller_role NOT IN ('admin', 'manager', 'coach') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN QUERY
  SELECT p.id, p.full_name, p.avatar_url,
         s.current_streak, s.best_streak, s.weekly_target, s.attended_this_week,
         GREATEST(0, s.weekly_target - s.attended_this_week),
         s.broke_last_week, s.freeze_used_recently
  FROM public.profiles p
  CROSS JOIN LATERAL private.week_streak(p.id, caller_tenant) s
  WHERE p.tenant_id = caller_tenant
    AND p.role::text = 'member'
    AND p.is_solvent IS TRUE
  ORDER BY s.current_streak DESC, p.full_name;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_tenant_id_triggers()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE tbl text;
BEGIN
  FOR tbl IN
    SELECT c.table_name
    FROM information_schema.columns c
    JOIN information_schema.tables t
      ON t.table_schema = c.table_schema AND t.table_name = c.table_name
    WHERE c.table_schema = 'public'
      AND c.column_name = 'tenant_id'
      AND t.table_type = 'BASE TABLE'
      AND c.table_name <> 'profiles'
    ORDER BY c.table_name
  LOOP
    PERFORM public.attach_set_tenant_id_trigger(tbl);
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.tenant_feature_on(flag text, fallback boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (
      SELECT CASE jsonb_typeof(t.settings->'features'->flag)
        WHEN 'boolean' THEN (t.settings->'features'->>flag)::boolean
        ELSE NULL
      END
      FROM public.tenants t
      WHERE t.id = public.current_tenant_id()
    ),
    fallback
  );
$function$;

CREATE OR REPLACE FUNCTION public.tenant_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE
AS $function$SELECT (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid;$function$;

CREATE OR REPLACE FUNCTION public.tenant_member_bookings_allowed(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(
    (
      SELECT NOT (
        t.platform_plan = 'trial'
        AND t.trial_ends_at IS NOT NULL
        AND now() > t.trial_ends_at + interval '7 days'
      )
      FROM public.tenants t
      WHERE t.id = p_tenant_id
    ),
    true
  );
$function$;

CREATE OR REPLACE FUNCTION public.touch_member_intervention()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.touch_pilot_baseline()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_maybe_activate_from_class()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public.maybe_activate_tenant(NEW.tenant_id);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_maybe_activate_from_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.role = 'member' AND NEW.tenant_id IS NOT NULL THEN
    PERFORM public.maybe_activate_tenant(NEW.tenant_id);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_post_stats()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF (TG_OP = 'INSERT') THEN
    IF (TG_TABLE_NAME = 'post_likes') THEN
      UPDATE public.posts SET likes_count = likes_count + 1 WHERE id = NEW.post_id;
    ELSIF (TG_TABLE_NAME = 'post_comments') THEN
      UPDATE public.posts SET comments_count = comments_count + 1 WHERE id = NEW.post_id;
    END IF;
  ELSIF (TG_OP = 'DELETE') THEN
    IF (TG_TABLE_NAME = 'post_likes') THEN
      UPDATE public.posts SET likes_count = likes_count - 1 WHERE id = OLD.post_id;
    ELSIF (TG_TABLE_NAME = 'post_comments') THEN
      UPDATE public.posts SET comments_count = comments_count - 1 WHERE id = OLD.post_id;
    END IF;
  END IF;
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_intervention_event_tenant()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  intervention_tenant uuid;
begin
  select tenant_id into intervention_tenant
  from public.member_interventions
  where id = new.intervention_id;

  if intervention_tenant is null then
    raise exception 'Intervention does not exist';
  end if;

  new.tenant_id := intervention_tenant;
  return new;
end;
$function$;

-- Storage functions are managed by the Supabase platform.

CREATE OR REPLACE FUNCTION storage.allow_any_operation(expected_operations text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  WITH current_operation AS (
    SELECT storage.operation() AS raw_operation
  ),
  normalized AS (
    SELECT CASE
      WHEN raw_operation LIKE 'storage.%' THEN substr(raw_operation, 9)
      ELSE raw_operation
    END AS current_operation
    FROM current_operation
  )
  SELECT EXISTS (
    SELECT 1
    FROM normalized n
    CROSS JOIN LATERAL unnest(expected_operations) AS expected_operation
    WHERE expected_operation IS NOT NULL
      AND expected_operation <> ''
      AND n.current_operation = CASE
        WHEN expected_operation LIKE 'storage.%' THEN substr(expected_operation, 9)
        ELSE expected_operation
      END
  );
$function$;

CREATE OR REPLACE FUNCTION storage.allow_only_operation(expected_operation text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  WITH current_operation AS (
    SELECT storage.operation() AS raw_operation
  ),
  normalized AS (
    SELECT
      CASE
        WHEN raw_operation LIKE 'storage.%' THEN substr(raw_operation, 9)
        ELSE raw_operation
      END AS current_operation,
      CASE
        WHEN expected_operation LIKE 'storage.%' THEN substr(expected_operation, 9)
        ELSE expected_operation
      END AS requested_operation
    FROM current_operation
  )
  SELECT CASE
    WHEN requested_operation IS NULL OR requested_operation = '' THEN FALSE
    ELSE COALESCE(current_operation = requested_operation, FALSE)
  END
  FROM normalized;
$function$;

CREATE OR REPLACE FUNCTION storage.can_insert_object(bucketid text, name text, owner uuid, metadata jsonb)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
BEGIN
  INSERT INTO "storage"."objects" ("bucket_id", "name", "owner", "metadata") VALUES (bucketid, name, owner, metadata);
  -- hack to rollback the successful insert
  RAISE sqlstate 'PT200' using
  message = 'ROLLBACK',
  detail = 'rollback successful insert';
END
$function$;

CREATE OR REPLACE FUNCTION storage.delete_lifecycle_objects(object_ids uuid[])
 RETURNS TABLE(id uuid, is_delete_marker boolean, metadata jsonb)
 LANGUAGE plpgsql
AS $function$
DECLARE
    object_id uuid;
    deleted_row storage.objects%ROWTYPE;
    deleted_ids uuid[];
    deleted_markers boolean[];
    deleted_metadata jsonb[];
    bulk_deleted boolean := false;
BEGIN
    -- Surface pre-existing deferred violations instead of treating them as blocked rows.
    SET CONSTRAINTS ALL IMMEDIATE;
    PERFORM set_config('storage.allow_delete_query', 'true', true);

    -- One subxact keeps the subxid cache from overflowing; rows return only once it commits.
    BEGIN
        WITH deleted AS (
            DELETE FROM storage.objects AS object_row
              WHERE object_row.id = ANY(object_ids) AND object_row.archived_at IS NOT NULL
              RETURNING object_row.id, object_row.is_delete_marker, object_row.metadata
        )
        SELECT array_agg(deleted.id), array_agg(deleted.is_delete_marker), array_agg(deleted.metadata)
          INTO deleted_ids, deleted_markers, deleted_metadata
          FROM deleted;
        bulk_deleted := true;
    EXCEPTION
        WHEN OTHERS THEN
            -- User triggers may use insufficient_privilege to block a row.
            IF SQLSTATE <> '42501' AND left(SQLSTATE, 2) IN ('08', '40', '42', '53', '55', '57', '58', 'XX') THEN
                RAISE;
            END IF;
    END;
    IF bulk_deleted THEN
        RETURN QUERY SELECT * FROM unnest(deleted_ids, deleted_markers, deleted_metadata);
        RETURN;
    END IF;

    FOREACH object_id IN ARRAY object_ids LOOP
        BEGIN
            DELETE FROM storage.objects AS object_row
              WHERE object_row.id = object_id AND object_row.archived_at IS NOT NULL
              RETURNING object_row.* INTO deleted_row;
            IF FOUND THEN
                id := deleted_row.id;
                is_delete_marker := deleted_row.is_delete_marker;
                metadata := deleted_row.metadata;
                RETURN NEXT;
            END IF;
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLSTATE <> '42501' AND left(SQLSTATE, 2) IN ('08', '40', '42', '53', '55', '57', '58', 'XX') THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.enforce_bucket_lifecycle_service_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
  IF current_user::text IS DISTINCT FROM TG_ARGV[0] THEN
    -- Keep this check AFTER caller RLS accepts the proposed row. The API
    -- recognizes this exact signal after rolling back its permission probe.
    RAISE EXCEPTION 'bucket control columns may only be changed by the configured storage service role'
      USING ERRCODE = 'PST01',
            SCHEMA = TG_TABLE_SCHEMA,
            TABLE = TG_TABLE_NAME,
            CONSTRAINT = TG_NAME;
  END IF;

  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.enforce_bucket_name_length()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
    if length(new.name) > 100 then
        raise exception 'bucket name "%" is too long (% characters). Max is 100.', new.name, length(new.name);
    end if;
    return new;
end;
$function$;

CREATE OR REPLACE FUNCTION storage.enforce_versioning_status_transition()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    IF NEW.versioning_status = OLD.versioning_status THEN
        RETURN NEW;
    END IF;

    IF NEW.versioning_status = 'DISABLED' OR
       (OLD.versioning_status = 'DISABLED' AND NEW.versioning_status = 'SUSPENDED') THEN
        RAISE EXCEPTION 'Cannot transition bucket versioning status from % to %',
            OLD.versioning_status, NEW.versioning_status;
    END IF;

    RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.extension(name text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    _parts text[];
    _filename text;
BEGIN
    -- Split on "/" to get path segments
    SELECT string_to_array(name, '/') INTO _parts;
    -- Get the last path segment (the actual filename)
    SELECT _parts[array_length(_parts, 1)] INTO _filename;
    -- Extract extension: reverse, split on '.', then reverse again
    RETURN reverse(split_part(reverse(_filename), '.', 1));
END
$function$;

CREATE OR REPLACE FUNCTION storage.filename(name text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    _parts text[];
BEGIN
    SELECT string_to_array(name, '/') INTO _parts;
    RETURN _parts[array_length(_parts, 1)];
END
$function$;

CREATE OR REPLACE FUNCTION storage.foldername(name text)
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    _parts text[];
BEGIN
    -- Split on "/" to get path segments
    SELECT string_to_array(name, '/') INTO _parts;
    -- Return everything except the last segment
    RETURN _parts[1 : array_length(_parts,1) - 1];
END
$function$;

CREATE OR REPLACE FUNCTION storage.get_common_prefix(p_key text, p_prefix text, p_delimiter text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
SELECT CASE
    WHEN p_delimiter <> ''
         AND position(p_delimiter IN substring(p_key FROM length(p_prefix) + 1)) > 0
    THEN left(
        p_key,
        length(p_prefix)
            + position(p_delimiter IN substring(p_key FROM length(p_prefix) + 1))
            + length(p_delimiter) - 1
    )
    ELSE NULL
END;
$function$;

CREATE OR REPLACE FUNCTION storage.get_size_by_bucket(noncurrent_versions text DEFAULT 'include'::text, delete_markers text DEFAULT 'include'::text)
 RETURNS TABLE(size bigint, bucket_id text)
 LANGUAGE plpgsql
 STABLE
AS $function$
BEGIN
    -- COALESCE first: NULL NOT IN (...) evaluates to NULL (not TRUE), so a
    -- bare NOT IN check silently leaves an explicit NULL argument unreset.
    noncurrent_versions := COALESCE(noncurrent_versions, 'include');
    delete_markers := COALESCE(delete_markers, 'include');
    IF noncurrent_versions NOT IN ('exclude', 'only', 'include') THEN
        noncurrent_versions := 'include';
    END IF;
    IF delete_markers NOT IN ('exclude', 'only', 'include') THEN
        delete_markers := 'include';
    END IF;

    return query
        select sum((metadata->>'size')::bigint)::bigint as size, obj.bucket_id
        from "storage".objects as obj
        where (noncurrent_versions != 'exclude' OR obj.archived_at IS NULL)
          and (noncurrent_versions != 'only' OR obj.archived_at IS NOT NULL)
          and (delete_markers != 'exclude' OR NOT obj.is_delete_marker)
          and (delete_markers != 'only' OR obj.is_delete_marker)
        group by obj.bucket_id;
END
$function$;

CREATE OR REPLACE FUNCTION storage.list_multipart_uploads_with_delimiter(bucket_id text, prefix_param text, delimiter_param text, max_keys integer DEFAULT 100, next_key_token text DEFAULT ''::text, next_upload_token text DEFAULT ''::text, raw_prefix_param text DEFAULT NULL::text)
 RETURNS TABLE(key text, id text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE
AS $function$
WITH candidates AS (
    SELECT
        upload.key AS object_key,
        CASE
            WHEN position($3 IN substring(upload.key FROM length(coalesce($7, $2)) + 1)) > 0
            THEN left(
                upload.key,
                length(coalesce($7, $2))
                    + position($3 IN substring(upload.key FROM length(coalesce($7, $2)) + 1))
                    + length($3) - 1
            )
            ELSE upload.key
        END AS result_key,
        upload.id,
        upload.created_at,
        position($3 IN substring(upload.key FROM length(coalesce($7, $2)) + 1)) > 0 AS is_common_prefix
    FROM storage.s3_multipart_uploads AS upload
    WHERE upload.bucket_id = $1
      AND upload.key COLLATE "C" LIKE $2 || '%'
), filtered AS (
    SELECT candidate.*
    FROM candidates AS candidate
    WHERE $5 = ''
       OR candidate.result_key COLLATE "C" > $5
       OR (
           candidate.result_key COLLATE "C" = $5
           AND NOT candidate.is_common_prefix
           AND $6 <> ''
           -- A completed or aborted marker repeats the remaining same-key uploads.
           AND COALESCE(
               (candidate.created_at, candidate.id COLLATE "C") > (
                   SELECT marker.created_at, marker.id COLLATE "C"
                   FROM storage.s3_multipart_uploads AS marker
                   WHERE marker.bucket_id = $1
                     AND marker.key COLLATE "C" = $5
                     AND marker.id = $6
               ),
               TRUE
           )
       )
), ranked AS (
    SELECT
        filtered.*,
        row_number() OVER (
            PARTITION BY filtered.result_key COLLATE "C"
            ORDER BY filtered.created_at, filtered.id COLLATE "C"
        ) AS prefix_rank
    FROM filtered
)
SELECT ranked.result_key, ranked.id, ranked.created_at
FROM ranked
WHERE NOT ranked.is_common_prefix OR ranked.prefix_rank = 1
ORDER BY ranked.result_key COLLATE "C", ranked.created_at, ranked.id COLLATE "C"
LIMIT $4;
$function$;

CREATE OR REPLACE FUNCTION storage.list_objects_with_delimiter(_bucket_id text, prefix_param text, delimiter_param text, max_keys integer DEFAULT 100, start_after text DEFAULT ''::text, next_token text DEFAULT ''::text, sort_order text DEFAULT 'asc'::text, noncurrent_versions text DEFAULT 'exclude'::text, delete_markers text DEFAULT 'exclude'::text, next_token_archived_at timestamp with time zone DEFAULT NULL::timestamp with time zone, next_token_version text DEFAULT ''::text)
 RETURNS TABLE(name text, id uuid, metadata jsonb, updated_at timestamp with time zone, created_at timestamp with time zone, last_accessed_at timestamp with time zone, version text, archived_at timestamp with time zone, is_delete_marker boolean, is_versioned boolean)
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_peek_name TEXT;
    v_current RECORD;
    v_common_prefix TEXT;

    -- Configuration
    v_is_asc BOOLEAN;
    v_prefix TEXT;
    v_start TEXT;
    v_start_relative TEXT;
    v_upper_bound TEXT;
    v_file_batch_size INT;
    v_version_filter TEXT;

    -- true when noncurrent_versions can return >1 row per name; keeps them
    -- ordered most-recent-first and lets pagination resume mid-key
    v_multi_row BOOLEAN;
    v_name_order TEXT;
    v_exact_range_predicate TEXT;
    v_strict_range_predicate TEXT;
    v_inclusive_range_predicate TEXT;

    -- Seek state for the current name. archived_at is normalized to JavaScript's
    -- millisecond precision and version breaks ties within the same millisecond.
    -- Current rows use 'infinity'; NULL means no tiebreak has been established.
    v_next_seek TEXT;
    v_next_seek_at TIMESTAMPTZ;
    v_next_seek_version TEXT;
    v_next_seek_strict BOOLEAN := false;
    v_cursor_is_folder BOOLEAN;
    v_count INT := 0;
    v_previous_seek TEXT;
    v_previous_seek_at TIMESTAMPTZ;
    v_previous_seek_version TEXT;
    v_previous_count INT;

    -- Dynamic SQL for batch query only
    v_batch_query TEXT;
    v_batch_query_strict TEXT;
    v_delete_marker_peek_query TEXT;
    v_delete_marker_peek_query_strict TEXT;

BEGIN
    -- ========================================================================
    -- INITIALIZATION
    -- ========================================================================
    v_is_asc := lower(coalesce(sort_order, 'asc')) = 'asc';
    v_prefix := coalesce(prefix_param, '');
    v_start := CASE WHEN coalesce(next_token, '') <> '' THEN next_token ELSE coalesce(start_after, '') END;
    v_file_batch_size := LEAST(GREATEST(max_keys * 2, 100), 1000);
    v_next_seek_at := NULL;
    v_next_seek_version := '';

    -- COALESCE first: NULL NOT IN (...) evaluates to NULL (not TRUE), so a
    -- bare NOT IN check silently leaves an explicit NULL argument unreset.
    noncurrent_versions := COALESCE(noncurrent_versions, 'exclude');
    delete_markers := COALESCE(delete_markers, 'exclude');
    IF noncurrent_versions NOT IN ('exclude', 'only', 'include') THEN
        noncurrent_versions := 'exclude';
    END IF;
    IF delete_markers NOT IN ('exclude', 'only', 'include') THEN
        delete_markers := 'exclude';
    END IF;

    v_multi_row := noncurrent_versions IN ('only', 'include');
    v_name_order := CASE WHEN v_is_asc THEN 'ASC' ELSE 'DESC' END;

    v_version_filter := '';
    IF noncurrent_versions = 'exclude' THEN
        v_version_filter := v_version_filter || ' AND o.archived_at IS NULL';
    ELSIF noncurrent_versions = 'only' THEN
        v_version_filter := v_version_filter || ' AND o.archived_at IS NOT NULL';
    END IF;
    IF delete_markers = 'exclude' THEN
        v_version_filter := v_version_filter || ' AND NOT o.is_delete_marker';
    ELSIF delete_markers = 'only' THEN
        v_version_filter := v_version_filter || ' AND o.is_delete_marker';
    END IF;

    -- Calculate upper bound for prefix filtering (bytewise, using COLLATE "C")
    IF v_prefix = '' THEN
        v_upper_bound := NULL;
    ELSE
        v_upper_bound := left(v_prefix, -1) || chr(ascii(right(v_prefix, 1)) + 1);
    END IF;

    -- Keep caller-provided cursors inside the requested prefix range.
    IF v_start <> '' AND v_upper_bound IS NOT NULL THEN
        IF v_is_asc THEN
            IF v_start COLLATE "C" < v_prefix COLLATE "C" THEN
                v_start := '';
            ELSIF v_start COLLATE "C" >= v_upper_bound COLLATE "C" THEN
                RETURN;
            END IF;
        ELSE
            IF v_start COLLATE "C" < v_prefix COLLATE "C" THEN
                RETURN;
            ELSIF v_start COLLATE "C" >= v_upper_bound COLLATE "C" THEN
                v_start := '';
            END IF;
        END IF;
    END IF;

    v_start_relative := substring(v_start FROM length(v_prefix) + 1);

    -- Direction affects only the indexed name range and its ordering. Cursor
    -- state transitions and within-key version ordering stay shared.
    IF v_is_asc THEN
        v_exact_range_predicate := 'TRUE';
        v_strict_range_predicate := 'o.name COLLATE "C" > $2';
        v_inclusive_range_predicate := 'o.name COLLATE "C" >= $2';
        IF v_upper_bound IS NOT NULL THEN
            v_exact_range_predicate := 'o.name COLLATE "C" < $3';
            v_strict_range_predicate := v_strict_range_predicate || ' AND o.name COLLATE "C" < $3';
            v_inclusive_range_predicate := v_inclusive_range_predicate || ' AND o.name COLLATE "C" < $3';
        END IF;
    ELSE
        v_exact_range_predicate := 'TRUE';
        v_strict_range_predicate := 'o.name COLLATE "C" < $2';
        v_inclusive_range_predicate := 'o.name COLLATE "C" < $2';
        IF v_prefix <> '' THEN
            v_exact_range_predicate := 'o.name COLLATE "C" >= $3';
            v_strict_range_predicate := v_strict_range_predicate || ' AND o.name COLLATE "C" >= $3';
            v_inclusive_range_predicate := v_inclusive_range_predicate || ' AND o.name COLLATE "C" >= $3';
        END IF;
    END IF;

    -- Build batch query (dynamic SQL - called infrequently, amortized over many rows)
    -- The multi-row order matches the externally serialized cursor exactly:
    -- archived_at at millisecond precision, then version as the final tiebreak.
    --
    -- When v_multi_row, the seek is a keyset tuple comparison ("name > $2 OR
    -- (name = $2 AND tiebreak)") - Postgres won't split that OR into indexable
    -- form (confirmed even with fully literal values), so as one WHERE clause
    -- it forces a full bucket scan filtered row-by-row. Splitting it into two
    -- independently-indexable branches (exact name match with the tiebreak
    -- filter, vs. strictly-past names) combined with UNION ALL lets each
    -- branch keep name as a real index condition; the outer ORDER BY/LIMIT
    -- re-merges them into the same page the single query used to produce.
    IF v_multi_row THEN
        v_batch_query := format(
            $sql$
            SELECT *
            FROM (
                (
                    SELECT o.name, o.id, o.updated_at, o.created_at,
                           o.last_accessed_at, o.metadata, o.version,
                           o.archived_at, o.is_delete_marker, o.is_versioned
                    FROM storage.objects o
                    WHERE o.bucket_id = $1
                      AND o.name COLLATE "C" = $2
                      AND %s
                      AND NOT $7::boolean
                      AND (
                          $5::timestamptz IS NULL
                          OR COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) < $5
                          OR (
                              COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) = $5
                              AND COALESCE(o.version, '') > $6
                          )
                      )
                      %s
                    ORDER BY
                        COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC,
                        COALESCE(o.version, '') ASC
                    LIMIT $4
                )
                UNION ALL
                (
                    SELECT o.name, o.id, o.updated_at, o.created_at,
                           o.last_accessed_at, o.metadata, o.version,
                           o.archived_at, o.is_delete_marker, o.is_versioned
                    FROM storage.objects o
                    WHERE o.bucket_id = $1
                      AND %s
                      %s
                    ORDER BY
                        o.name COLLATE "C" %s,
                        COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC,
                        COALESCE(o.version, '') ASC
                    LIMIT $4
                )
            ) sub
            ORDER BY
                sub.name COLLATE "C" %s,
                COALESCE(date_trunc('milliseconds', sub.archived_at), 'infinity'::timestamptz) DESC,
                COALESCE(sub.version, '') ASC
            LIMIT $4
            $sql$,
            v_exact_range_predicate,
            v_version_filter,
            v_strict_range_predicate,
            v_version_filter,
            v_name_order,
            v_name_order
        );
    ELSE
        v_batch_query := format(
            $sql$
            SELECT o.name, o.id, o.updated_at, o.created_at,
                   o.last_accessed_at, o.metadata, o.version,
                   o.archived_at, o.is_delete_marker, o.is_versioned
            FROM storage.objects o
            WHERE o.bucket_id = $1
              AND %s
              %s
            ORDER BY o.name COLLATE "C" %s, o.archived_at DESC
            LIMIT $4
            $sql$,
            v_inclusive_range_predicate,
            v_version_filter,
            v_name_order
        );

        -- Strict counterpart of the query above: used once the single-row
        -- ASC batch advance (below) has left v_next_seek pointing at the
        -- last row already emitted, so an inclusive predicate would
        -- re-match it forever. Only single-row mode ever sets strict mode,
        -- so this variant is never needed when v_multi_row.
        v_batch_query_strict := format(
            $sql$
            SELECT o.name, o.id, o.updated_at, o.created_at,
                   o.last_accessed_at, o.metadata, o.version,
                   o.archived_at, o.is_delete_marker, o.is_versioned
            FROM storage.objects o
            WHERE o.bucket_id = $1
              AND %s
              %s
            ORDER BY o.name COLLATE "C" %s, o.archived_at DESC
            LIMIT $4
            $sql$,
            v_strict_range_predicate,
            v_version_filter,
            v_name_order
        );
    END IF;

    -- The static peek predicates cannot use the partial delete-marker index
    -- once PL/pgSQL switches to a generic plan because whether
    -- is_delete_marker is required remains parameter-dependent. Reuse the
    -- already-specialized batch query with a one-row limit for this sparse
    -- filter so the plan sees a literal `o.is_delete_marker` predicate.
    IF delete_markers = 'only' THEN
        v_delete_marker_peek_query :=
            'SELECT marker_page.name FROM (' || v_batch_query || ') marker_page LIMIT 1';
        IF NOT v_multi_row THEN
            v_delete_marker_peek_query_strict :=
                'SELECT marker_page.name FROM (' || v_batch_query_strict || ') marker_page LIMIT 1';
        END IF;
    END IF;

    -- ========================================================================
    -- SEEK INITIALIZATION: Determine starting position
    -- ========================================================================
    IF v_start = '' THEN
        IF v_is_asc THEN
            v_next_seek := v_prefix;
        ELSE
            -- DESC without cursor performs one specialized initial seek so
            -- partial current-version and delete-marker indexes remain available.
            EXECUTE format(
                'SELECT o.name FROM storage.objects o WHERE o.bucket_id = $1%s%s ORDER BY o.name COLLATE "C" DESC LIMIT 1',
                CASE WHEN v_upper_bound IS NOT NULL
                    THEN ' AND o.name COLLATE "C" >= $2 AND o.name COLLATE "C" < $3'
                    ELSE ''
                END,
                v_version_filter
            )
            INTO v_next_seek
            USING _bucket_id, v_prefix, v_upper_bound;

            IF v_next_seek IS NOT NULL THEN
                v_next_seek := v_next_seek || delimiter_param;
            ELSE
                RETURN;
            END IF;
        END IF;
    ELSE
        -- Folder continuation tokens retain their trailing delimiter. A
        -- delimiter-less startAfter is always a literal key boundary.
        v_cursor_is_folder := delimiter_param <> ''
            AND v_start_relative <> ''
            AND right(v_start_relative, length(delimiter_param)) = delimiter_param;

        IF v_cursor_is_folder THEN
            v_next_seek := CASE
                WHEN right(v_start, length(delimiter_param)) = delimiter_param
                    THEN v_start
                ELSE v_start || delimiter_param
            END;
            IF v_is_asc THEN
                v_next_seek := left(v_next_seek, -1)
                    || chr(ascii(right(v_next_seek, 1)) + 1);
            END IF;
            v_next_seek_strict := NOT v_is_asc;
        ELSE
            -- leaf object: when v_multi_row, stay on v_start with the
            -- caller-supplied tiebreak so a page boundary mid-key resumes
            -- that key's remaining rows instead of skipping them. Truncate
            -- to milliseconds like every other v_next_seek_at assignment -
            -- harmless today since object.ts's cursor always round-trips
            -- through JS Date first, but this shouldn't rely on that.
            IF v_multi_row THEN
                v_next_seek := v_start;
                v_next_seek_at := date_trunc('milliseconds', next_token_archived_at);
                v_next_seek_version := coalesce(next_token_version, '');
                v_next_seek_strict := coalesce(next_token, '') = '';
            ELSIF v_is_asc THEN
                v_next_seek := v_start;
                v_next_seek_strict := true;
            ELSE
                v_next_seek := v_start;
            END IF;
        END IF;
    END IF;

    -- ========================================================================
    -- MAIN LOOP: Hybrid peek-then-batch algorithm
    -- Uses STATIC SQL for peek (hot path) and DYNAMIC SQL for batch
    -- ========================================================================
    LOOP
        EXIT WHEN v_count >= max_keys;

        v_previous_seek := v_next_seek;
        v_previous_seek_at := v_next_seek_at;
        v_previous_seek_version := v_next_seek_version;
        v_previous_count := v_count;

        -- STEP 1: PEEK using STATIC SQL (plan cached, very fast)
        -- v_multi_row is branched here (rather than folded into the WHERE
        -- clause as a bound parameter) so each concrete query keeps an
        -- unconditional seek predicate - once PL/pgSQL switches to its
        -- cached generic plan (after 5 calls), a parameter-gated
        -- "(NOT v_multi_row AND name >= $x) OR (v_multi_row AND ...)"
        -- predicate stops the planner from using name as an index
        -- condition at all, degrading every subsequent peek to a full
        -- index scan filtered row-by-row instead of a bounded range scan.
        -- v_multi_row's seek predicate is a keyset tuple comparison
        -- ("name > x OR (name = x AND tiebreak)") - Postgres does not
        -- split this OR into indexable form even with fully literal
        -- values, so it falls back to a full scan filtered row-by-row.
        -- Splitting it into two independently-indexable branches (exact
        -- name match with the tiebreak filter, vs. strictly-past name)
        -- combined with UNION ALL lets each branch keep name as a real
        -- index condition; the outer ORDER BY/LIMIT picks whichever of
        -- the (at most 2) rows sorts first.
        IF delete_markers = 'only' THEN
            EXECUTE CASE WHEN v_next_seek_strict AND NOT v_multi_row
                THEN v_delete_marker_peek_query_strict
                ELSE v_delete_marker_peek_query
            END
                INTO v_peek_name
                USING _bucket_id, v_next_seek,
                    CASE WHEN v_is_asc THEN COALESCE(v_upper_bound, v_prefix) ELSE v_prefix END,
                    1, v_next_seek_at, v_next_seek_version, v_next_seek_strict;
        ELSIF v_multi_row THEN
            IF v_is_asc THEN
                IF v_upper_bound IS NOT NULL THEN
                    SELECT sub.name INTO v_peek_name FROM (
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" = v_next_seek
                           AND o.name COLLATE "C" < v_upper_bound
                           AND NOT v_next_seek_strict
                           AND (v_next_seek_at IS NULL
                                OR COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) < v_next_seek_at
                                OR (COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) = v_next_seek_at
                                    AND COALESCE(o.version, '') > v_next_seek_version))
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC, COALESCE(o.version, '') ASC LIMIT 1)
                        UNION ALL
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" > v_next_seek AND o.name COLLATE "C" < v_upper_bound
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY o.name COLLATE "C" ASC LIMIT 1)
                    ) sub ORDER BY sub.name COLLATE "C" ASC LIMIT 1;
                ELSE
                    SELECT sub.name INTO v_peek_name FROM (
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" = v_next_seek
                           AND NOT v_next_seek_strict
                           AND (v_next_seek_at IS NULL
                                OR COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) < v_next_seek_at
                                OR (COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) = v_next_seek_at
                                    AND COALESCE(o.version, '') > v_next_seek_version))
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC, COALESCE(o.version, '') ASC LIMIT 1)
                        UNION ALL
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" > v_next_seek
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY o.name COLLATE "C" ASC LIMIT 1)
                    ) sub ORDER BY sub.name COLLATE "C" ASC LIMIT 1;
                END IF;
            ELSE
                IF v_upper_bound IS NOT NULL THEN
                    SELECT sub.name INTO v_peek_name FROM (
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" = v_next_seek
                           AND o.name COLLATE "C" >= v_prefix
                           AND NOT v_next_seek_strict
                           AND (v_next_seek_at IS NULL
                                OR COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) < v_next_seek_at
                                OR (COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) = v_next_seek_at
                                    AND COALESCE(o.version, '') > v_next_seek_version))
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC, COALESCE(o.version, '') ASC LIMIT 1)
                        UNION ALL
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" < v_next_seek AND o.name COLLATE "C" >= v_prefix
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY o.name COLLATE "C" DESC LIMIT 1)
                    ) sub ORDER BY sub.name COLLATE "C" DESC LIMIT 1;
                ELSE
                    SELECT sub.name INTO v_peek_name FROM (
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" = v_next_seek
                           AND NOT v_next_seek_strict
                           AND (v_next_seek_at IS NULL
                                OR COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) < v_next_seek_at
                                OR (COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) = v_next_seek_at
                                    AND COALESCE(o.version, '') > v_next_seek_version))
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY COALESCE(date_trunc('milliseconds', o.archived_at), 'infinity'::timestamptz) DESC, COALESCE(o.version, '') ASC LIMIT 1)
                        UNION ALL
                        (SELECT o.name FROM storage.objects o
                         WHERE o.bucket_id = _bucket_id AND o.name COLLATE "C" < v_next_seek
                           AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                           AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                           AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                           AND (delete_markers != 'only' OR o.is_delete_marker)
                         ORDER BY o.name COLLATE "C" DESC LIMIT 1)
                    ) sub ORDER BY sub.name COLLATE "C" DESC LIMIT 1;
                END IF;
            END IF;
        ELSE
            -- Single-row mode is always noncurrent_versions='exclude'. Keep
            -- this predicate literal so generic plans use the current index.
            IF v_is_asc THEN
                IF v_next_seek_strict AND v_upper_bound IS NOT NULL THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" > v_next_seek
                      AND o.name COLLATE "C" < v_upper_bound
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" ASC LIMIT 1;
                ELSIF v_next_seek_strict THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" > v_next_seek
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" ASC LIMIT 1;
                ELSIF v_upper_bound IS NOT NULL THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" >= v_next_seek
                      AND o.name COLLATE "C" < v_upper_bound
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" ASC LIMIT 1;
                ELSE
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" >= v_next_seek
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" ASC LIMIT 1;
                END IF;
            ELSE
                IF v_upper_bound IS NOT NULL THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" < v_next_seek
                      AND o.name COLLATE "C" >= v_prefix
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" DESC LIMIT 1;
                ELSE
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = _bucket_id
                      AND o.name COLLATE "C" < v_next_seek
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                      AND (delete_markers != 'only' OR o.is_delete_marker)
                    ORDER BY o.name COLLATE "C" DESC LIMIT 1;
                END IF;
            END IF;
        END IF;

        EXIT WHEN v_peek_name IS NULL;

        -- STEP 2: Check if this is a FOLDER or FILE
        v_common_prefix := storage.get_common_prefix(v_peek_name, v_prefix, delimiter_param);

        IF v_common_prefix IS NOT NULL THEN
            -- FOLDER: Emit and skip to next folder (no heap access needed)
            name := v_common_prefix;
            id := NULL;
            updated_at := NULL;
            created_at := NULL;
            last_accessed_at := NULL;
            metadata := NULL;
            version := NULL;
            archived_at := NULL;
            is_delete_marker := NULL;
            is_versioned := NULL;
            RETURN NEXT;
            v_count := v_count + 1;

            -- Advance seek past the folder range
            IF v_is_asc THEN
                v_next_seek := left(v_common_prefix, -1)
                    || chr(ascii(right(v_common_prefix, 1)) + 1);
            ELSE
                v_next_seek := v_common_prefix;
            END IF;
            v_next_seek_at := NULL;
            v_next_seek_version := '';
            v_next_seek_strict := NOT v_is_asc;
        ELSE
            -- FILE: Batch fetch using DYNAMIC SQL (overhead amortized over many rows)
            -- For ASC: upper_bound is the exclusive upper limit (< condition)
            -- For DESC: prefix is the inclusive lower limit (>= condition)
            FOR v_current IN EXECUTE CASE WHEN v_next_seek_strict AND NOT v_multi_row THEN v_batch_query_strict ELSE v_batch_query END
                USING _bucket_id, v_next_seek,
                CASE WHEN v_is_asc THEN COALESCE(v_upper_bound, v_prefix) ELSE v_prefix END, v_file_batch_size, v_next_seek_at, v_next_seek_version,
                v_next_seek_strict
            LOOP
                v_common_prefix := storage.get_common_prefix(v_current.name, v_prefix, delimiter_param);

                IF v_common_prefix IS NOT NULL THEN
                    -- Hit a folder: exit batch, let peek handle it. Reset
                    -- strict mode too it may have been set by an earlier
                    -- row in this same batch (see the single-row ASC advance
                    -- below), and v_next_seek here is the folder-triggering
                    -- row's own name, which the next peek must find inclusively.
                    v_next_seek := CASE
                        WHEN v_is_asc THEN v_current.name
                        ELSE v_current.name || delimiter_param
                    END;
                    v_next_seek_at := NULL;
                    v_next_seek_version := '';
                    v_next_seek_strict := false;
                    EXIT;
                END IF;

                -- Emit file
                name := v_current.name;
                id := v_current.id;
                updated_at := v_current.updated_at;
                created_at := v_current.created_at;
                last_accessed_at := v_current.last_accessed_at;
                metadata := v_current.metadata;
                version := v_current.version;
                archived_at := v_current.archived_at;
                is_delete_marker := v_current.is_delete_marker;
                is_versioned := v_current.is_versioned;
                RETURN NEXT;
                v_count := v_count + 1;

                -- when v_multi_row, stay on this name and record its
                -- archived_at as the new tiebreak so remaining rows for the
                -- same key are picked up before moving to the next name
                IF v_multi_row THEN
                    v_next_seek := v_current.name;
                    v_next_seek_at := COALESCE(date_trunc('milliseconds', v_current.archived_at), 'infinity'::timestamptz);
                    v_next_seek_version := COALESCE(v_current.version, '');
                    v_next_seek_strict := false;
                ELSIF v_is_asc THEN
                    -- Appending the delimiter as a fake lexical successor
                    -- would skip a real key like `name || '!'` (or any
                    -- character sorting below the delimiter), which sorts
                    -- between `name` and `name || delimiter`. Track the real
                    -- name and mark the next comparison strict instead.
                    v_next_seek := v_current.name;
                    v_next_seek_strict := true;
                ELSE
                    v_next_seek := v_current.name;
                END IF;

                EXIT WHEN v_count >= max_keys;
            END LOOP;
        END IF;

        IF v_count = v_previous_count
           AND v_next_seek IS NOT DISTINCT FROM v_previous_seek
           AND v_next_seek_at IS NOT DISTINCT FROM v_previous_seek_at
           AND v_next_seek_version IS NOT DISTINCT FROM v_previous_seek_version THEN
            RAISE EXCEPTION 'storage.list_objects_with_delimiter made no progress at seek (%, %, %)',
                v_next_seek, v_next_seek_at, v_next_seek_version;
        END IF;
    END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.operation()
 RETURNS text
 LANGUAGE plpgsql
 STABLE
AS $function$
BEGIN
    RETURN current_setting('storage.operation', true);
END;
$function$;

CREATE OR REPLACE FUNCTION storage.protect_active_lifecycle_states()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF EXISTS (
        SELECT 1 FROM storage.bucket_lifecycle_states
        WHERE bucket_id = OLD.id
          AND NOT (
              continuation IS NULL
              OR (continuation @> '{"continuationVersion": 1}' AND continuation #> '{batch,inFlight}' IS NULL)
          )
    ) THEN
        RAISE EXCEPTION 'update or delete on table "buckets" violates foreign key constraint "bucket_lifecycle_states_bucket_id_fkey" on table "bucket_lifecycle_states"'
            USING ERRCODE = 'foreign_key_violation',
                  DETAIL = format('Key (id)=(%s) is still referenced from table "bucket_lifecycle_states".', OLD.id),
                  SCHEMA = 'storage',
                  TABLE = 'bucket_lifecycle_states',
                  CONSTRAINT = 'bucket_lifecycle_states_bucket_id_fkey';
    END IF;
    RETURN OLD;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.protect_bucket_control_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  configuration_changed boolean;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.lifecycle_configuration IS NOT NULL
       OR NEW.lifecycle_configuration_generation IS NOT NULL THEN
      IF NOT pg_has_role(current_user, TG_ARGV[0], 'MEMBER') THEN
        RAISE EXCEPTION 'only members of the configured storage service role may insert lifecycle policy state'
          USING ERRCODE = '42501',
                HINT = format(
                  'Insert with both lifecycle columns NULL and configure lifecycle through the Storage API afterward, or insert as a member of %I.',
                  TG_ARGV[0]
                );
      END IF;
    END IF;

    RETURN NEW;
  END IF;

  configuration_changed =
    OLD.lifecycle_configuration IS DISTINCT FROM NEW.lifecycle_configuration
    OR OLD.lifecycle_configuration_generation IS DISTINCT FROM NEW.lifecycle_configuration_generation;

  IF NOT configuration_changed THEN
    RETURN NEW;
  END IF;

  IF NEW.type IS DISTINCT FROM 'STANDARD' THEN
    RAISE EXCEPTION 'bucket versioning and lifecycle controls require a Standard bucket'
      USING ERRCODE = '0A000';
  END IF;

  IF NEW.lifecycle_configuration IS NULL
     AND NEW.lifecycle_configuration_generation IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.lifecycle_configuration IS NULL
     OR NEW.lifecycle_configuration_generation IS NULL
     OR OLD.lifecycle_configuration IS NOT DISTINCT FROM NEW.lifecycle_configuration
     OR OLD.lifecycle_configuration_generation IS NOT DISTINCT FROM NEW.lifecycle_configuration_generation THEN
    RAISE EXCEPTION 'a changed lifecycle policy requires a new non-null generation'
      USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.protect_delete()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    -- Check if storage.allow_delete_query is set to 'true'
    IF COALESCE(current_setting('storage.allow_delete_query', true), 'false') != 'true' THEN
        RAISE EXCEPTION 'Direct deletion from storage tables is not allowed. Use the Storage API instead.'
            USING HINT = 'This prevents accidental data loss from orphaned objects.',
                  ERRCODE = '42501';
    END IF;
    RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.reconcile_lifecycle_state(target_bucket_id text, policy_changed boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    bucket storage.buckets%ROWTYPE;
    active boolean;
    idle boolean;
    state_generation uuid;
BEGIN
    SELECT * INTO bucket FROM storage.buckets WHERE id = target_bucket_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT continuation IS NULL OR (
               continuation @> '{"continuationVersion": 1}'
               AND continuation #> '{batch,inFlight}' IS NULL
           ), generation
    INTO idle, state_generation
    FROM storage.bucket_lifecycle_states
    WHERE bucket_id = target_bucket_id
    FOR UPDATE;

    IF bucket.lifecycle_configuration IS NULL THEN
        DELETE FROM storage.bucket_lifecycle_states
        WHERE bucket_id = target_bucket_id
          AND idle IS TRUE;

        UPDATE storage.bucket_lifecycle_states
        SET next_run_at = clock_timestamp(), updated_at = clock_timestamp()
        WHERE bucket_id = target_bucket_id
          AND idle IS NOT TRUE;
        RETURN;
    END IF;

    active := bucket.versioning_status <> 'DISABLED'
        AND bucket.lifecycle_configuration @> '{"rules":[{"status":"Enabled"}]}'::jsonb;

    -- The state row records the generation it was reconciled with so callers need not detect
    -- policy changes. Rows without a recorded generation keep their work.
    policy_changed := policy_changed OR (
        state_generation IS NOT NULL AND state_generation <> bucket.lifecycle_configuration_generation
    );

    INSERT INTO storage.bucket_lifecycle_states AS state (bucket_id, generation, next_run_at)
    VALUES (bucket.id, bucket.lifecycle_configuration_generation, CASE WHEN active THEN clock_timestamp() END)
    ON CONFLICT (bucket_id) DO UPDATE
    SET next_run_at = CASE
            WHEN policy_changed THEN
                CASE WHEN active OR idle IS NOT TRUE THEN clock_timestamp() END
            ELSE EXCLUDED.next_run_at
        END,
        generation = EXCLUDED.generation,
        claim_id = CASE WHEN policy_changed AND idle IS TRUE
                        THEN NULL ELSE state.claim_id END,
        claim_until = CASE WHEN policy_changed AND idle IS TRUE
                           THEN NULL ELSE state.claim_until END,
        continuation = CASE WHEN policy_changed AND idle IS TRUE
                            THEN NULL ELSE state.continuation END,
        failure_count = CASE WHEN policy_changed AND idle IS TRUE
                             THEN 0 ELSE state.failure_count END,
        last_error = CASE WHEN policy_changed AND idle IS TRUE
                          THEN NULL ELSE state.last_error END,
        updated_at = clock_timestamp()
    WHERE policy_changed OR (state.next_run_at IS NULL AND EXCLUDED.next_run_at IS NOT NULL);
END;
$function$;

CREATE OR REPLACE FUNCTION storage.search(prefix text, bucketname text, limits integer DEFAULT 100, levels integer DEFAULT 1, offsets integer DEFAULT 0, search text DEFAULT ''::text, sortcolumn text DEFAULT 'name'::text, sortorder text DEFAULT 'asc'::text, noncurrent_versions text DEFAULT 'exclude'::text, delete_markers text DEFAULT 'exclude'::text)
 RETURNS TABLE(name text, id uuid, updated_at timestamp with time zone, created_at timestamp with time zone, last_accessed_at timestamp with time zone, metadata jsonb, version text, archived_at timestamp with time zone, is_delete_marker boolean, is_versioned boolean)
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_peek_name TEXT;
    v_current RECORD;
    v_common_prefix TEXT;
    v_delimiter CONSTANT TEXT := '/';

    -- Configuration
    v_limit INT;
    v_prefix TEXT;
    v_prefix_lower TEXT;
    v_prefix_len INT;
    v_prefix_start INT;
    v_combined_levels INT;
    v_is_asc BOOLEAN;
    v_order_by TEXT;
    v_sort_order TEXT;
    v_upper_bound TEXT;
    v_file_batch_size INT;
    v_version_filter TEXT;
    v_multi_row BOOLEAN;

    -- Dynamic SQL for batch query only
    v_batch_query TEXT;
    v_delete_marker_peek_query TEXT;
    v_delete_marker_peek_query_strict TEXT;

    -- Seek state
    v_next_seek TEXT;
    v_next_seek_at TIMESTAMPTZ;
    v_next_seek_version TEXT;
    v_next_seek_strict BOOLEAN := false;
    v_count INT := 0;
    v_skipped INT := 0;
    v_previous_seek TEXT;
    v_previous_seek_at TIMESTAMPTZ;
    v_previous_seek_version TEXT;
    v_previous_count INT;
    v_previous_skipped INT;
BEGIN
    -- ========================================================================
    -- INITIALIZATION
    -- ========================================================================
    v_limit := LEAST(coalesce(limits, 100), 1500);
    v_prefix := coalesce(prefix, '') || coalesce(search, '');
    v_prefix_lower := lower(v_prefix);
    v_prefix_len := length(coalesce(prefix, ''));
    v_prefix_start := coalesce(array_length(string_to_array(coalesce(prefix, ''), v_delimiter), 1), 1);
    v_combined_levels := coalesce(array_length(string_to_array(v_prefix, v_delimiter), 1), 1);
    v_is_asc := lower(coalesce(sortorder, 'asc')) = 'asc';
    v_file_batch_size := LEAST(GREATEST(v_limit * 2, 100), 1000);
    v_next_seek_at := NULL;
    v_next_seek_version := '';

    -- COALESCE first: NULL NOT IN (...) evaluates to NULL (not TRUE), so a
    -- bare NOT IN check silently leaves an explicit NULL argument unreset.
    noncurrent_versions := COALESCE(noncurrent_versions, 'exclude');
    delete_markers := COALESCE(delete_markers, 'exclude');
    IF noncurrent_versions NOT IN ('exclude', 'only', 'include') THEN
        noncurrent_versions := 'exclude';
    END IF;
    IF delete_markers NOT IN ('exclude', 'only', 'include') THEN
        delete_markers := 'exclude';
    END IF;

    v_multi_row := noncurrent_versions IN ('only', 'include');

    v_version_filter := '';
    IF noncurrent_versions = 'exclude' THEN
        v_version_filter := v_version_filter || ' AND o.archived_at IS NULL';
    ELSIF noncurrent_versions = 'only' THEN
        v_version_filter := v_version_filter || ' AND o.archived_at IS NOT NULL';
    END IF;
    IF delete_markers = 'exclude' THEN
        v_version_filter := v_version_filter || ' AND NOT o.is_delete_marker';
    ELSIF delete_markers = 'only' THEN
        v_version_filter := v_version_filter || ' AND o.is_delete_marker';
    END IF;

    -- Validate sort column
    CASE lower(coalesce(sortcolumn, 'name'))
        WHEN 'name' THEN v_order_by := 'name';
        WHEN 'updated_at' THEN v_order_by := 'updated_at';
        WHEN 'created_at' THEN v_order_by := 'created_at';
        WHEN 'last_accessed_at' THEN v_order_by := 'last_accessed_at';
        ELSE v_order_by := 'name';
    END CASE;

    v_sort_order := CASE WHEN v_is_asc THEN 'asc' ELSE 'desc' END;

    -- ========================================================================
    -- NON-NAME SORTING: Use path_tokens approach
    -- ========================================================================
    IF v_order_by != 'name' THEN
        RETURN QUERY EXECUTE format(
            $sql$
            WITH folders AS (
                SELECT array_to_string(path_tokens[$1:$2], '/') AS folder
                FROM storage.objects
                WHERE objects.name ILIKE $3 || '%%'
                  AND bucket_id = $4
                  AND array_length(objects.path_tokens, 1) <> $2
                  AND ($7 != 'exclude' OR objects.archived_at IS NULL)
                  AND ($7 != 'only' OR objects.archived_at IS NOT NULL)
                  AND ($8 != 'exclude' OR NOT objects.is_delete_marker)
                  AND ($8 != 'only' OR objects.is_delete_marker)
                GROUP BY folder
                ORDER BY folder %s
            )
            (SELECT folder AS "name",
                   NULL::uuid AS id,
                   NULL::timestamptz AS updated_at,
                   NULL::timestamptz AS created_at,
                   NULL::timestamptz AS last_accessed_at,
                   NULL::jsonb AS metadata,
                   NULL::text AS version,
                   NULL::timestamptz AS archived_at,
                   NULL::boolean AS is_delete_marker,
                   NULL::boolean AS is_versioned FROM folders)
            UNION ALL
            (SELECT array_to_string(path_tokens[$1:$2], '/') AS "name",
                   id, updated_at, created_at, last_accessed_at, metadata,
                   version, archived_at, is_delete_marker, is_versioned
             FROM storage.objects
             WHERE objects.name ILIKE $3 || '%%'
               AND bucket_id = $4
               AND array_length(objects.path_tokens, 1) = $2
               AND ($7 != 'exclude' OR objects.archived_at IS NULL)
               AND ($7 != 'only' OR objects.archived_at IS NOT NULL)
               AND ($8 != 'exclude' OR NOT objects.is_delete_marker)
               AND ($8 != 'only' OR objects.is_delete_marker)
             -- name, then version, as tiebreaks so two versions of the same
             -- key tying on the sort column still sort deterministically
             ORDER BY %I %s, name COLLATE "C" %s, COALESCE(version, '') %s)
            LIMIT $5 OFFSET $6
            $sql$, v_sort_order, v_order_by, v_sort_order, v_sort_order, v_sort_order
        ) USING v_prefix_start, v_combined_levels, v_prefix, bucketname, v_limit, offsets, noncurrent_versions, delete_markers;
        RETURN;
    END IF;

    -- ========================================================================
    -- NAME SORTING: Hybrid skip-scan with batch optimization
    -- ========================================================================

    -- Calculate upper bound for prefix filtering
    IF v_prefix_lower = '' THEN
        v_upper_bound := NULL;
    ELSIF right(v_prefix_lower, 1) = v_delimiter THEN
        v_upper_bound := left(v_prefix_lower, -1) || chr(ascii(v_delimiter) + 1);
    ELSE
        v_upper_bound := left(v_prefix_lower, -1) || chr(ascii(right(v_prefix_lower, 1)) + 1);
    END IF;

    -- Build a resume-safe batch query. The exact-name branch returns remaining
    -- versions after the current (archived_at, version) boundary; the strict
    -- name branch returns subsequent keys. UNION ALL keeps both predicates
    -- independently indexable.
    IF v_is_asc THEN
        IF v_upper_bound IS NOT NULL THEN
            v_batch_query := 'SELECT * FROM (' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" = $2 AND ($5::timestamptz IS NULL OR COALESCE(o.archived_at, ''infinity''::timestamptz) < $5 OR (COALESCE(o.archived_at, ''infinity''::timestamptz) = $5 AND COALESCE(o.version, '''') > $6))' ||
                v_version_filter || ' ORDER BY COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4) UNION ALL ' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" > $2 AND lower(o.name) COLLATE "C" < $3' || v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" ASC, COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4)' ||
                ') sub ORDER BY lower(sub.name) COLLATE "C" ASC, COALESCE(sub.archived_at, ''infinity''::timestamptz) DESC, COALESCE(sub.version, '''') ASC LIMIT $4';
        ELSE
            v_batch_query := 'SELECT * FROM (' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" = $2 AND ($5::timestamptz IS NULL OR COALESCE(o.archived_at, ''infinity''::timestamptz) < $5 OR (COALESCE(o.archived_at, ''infinity''::timestamptz) = $5 AND COALESCE(o.version, '''') > $6))' ||
                v_version_filter || ' ORDER BY COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4) UNION ALL ' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" > $2' || v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" ASC, COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4)' ||
                ') sub ORDER BY lower(sub.name) COLLATE "C" ASC, COALESCE(sub.archived_at, ''infinity''::timestamptz) DESC, COALESCE(sub.version, '''') ASC LIMIT $4';
        END IF;
    ELSE
        IF v_upper_bound IS NOT NULL THEN
            v_batch_query := 'SELECT * FROM (' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" = $2 AND ($5::timestamptz IS NULL OR COALESCE(o.archived_at, ''infinity''::timestamptz) < $5 OR (COALESCE(o.archived_at, ''infinity''::timestamptz) = $5 AND COALESCE(o.version, '''') > $6))' ||
                v_version_filter || ' ORDER BY COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4) UNION ALL ' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" < $2 AND lower(o.name) COLLATE "C" >= $3' || v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" DESC, COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4)' ||
                ') sub ORDER BY lower(sub.name) COLLATE "C" DESC, COALESCE(sub.archived_at, ''infinity''::timestamptz) DESC, COALESCE(sub.version, '''') ASC LIMIT $4';
        ELSE
            v_batch_query := 'SELECT * FROM (' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" = $2 AND ($5::timestamptz IS NULL OR COALESCE(o.archived_at, ''infinity''::timestamptz) < $5 OR (COALESCE(o.archived_at, ''infinity''::timestamptz) = $5 AND COALESCE(o.version, '''') > $6))' ||
                v_version_filter || ' ORDER BY COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4) UNION ALL ' ||
                '(SELECT o.name, o.id, o.updated_at, o.created_at, o.last_accessed_at, o.metadata, o.version, o.archived_at, o.is_delete_marker, o.is_versioned FROM storage.objects o ' ||
                'WHERE o.bucket_id = $1 AND lower(o.name) COLLATE "C" < $2' || v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" DESC, COALESCE(o.archived_at, ''infinity''::timestamptz) DESC, COALESCE(o.version, '''') ASC LIMIT $4)' ||
                ') sub ORDER BY lower(sub.name) COLLATE "C" DESC, COALESCE(sub.archived_at, ''infinity''::timestamptz) DESC, COALESCE(sub.version, '''') ASC LIMIT $4';
        END IF;
    END IF;

    -- Keep the delete-marker predicate literal so the cached generic
    -- plan can use idx_objects_delete_markers during the main-loop peek.
    IF delete_markers = 'only' THEN
        IF v_multi_row THEN
            v_delete_marker_peek_query :=
                'SELECT marker_page.name FROM (' || v_batch_query || ') marker_page LIMIT 1';
        ELSIF v_is_asc THEN
            -- Two separate literal query strings, not one gated by a bound
            -- boolean: folding "$n AND op1 OR NOT $n AND op2" into a single
            -- query defeats the generic plan's ability to push either
            -- comparison into the index. Branching in PL/pgSQL control flow
            -- instead keeps each query's index condition intact.
            v_delete_marker_peek_query :=
                'SELECT o.name FROM storage.objects o WHERE o.bucket_id = $1 ' ||
                'AND lower(o.name) COLLATE "C" >= $2' ||
                CASE WHEN v_upper_bound IS NOT NULL
                    THEN ' AND lower(o.name) COLLATE "C" < $3'
                    ELSE ''
                END ||
                v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1';
            -- Strict variant: used once the single-row ASC batch advance
            -- (below) has left v_next_seek pointing at the last row already
            -- emitted, so a plain >= would re-match it forever.
            v_delete_marker_peek_query_strict :=
                'SELECT o.name FROM storage.objects o WHERE o.bucket_id = $1 ' ||
                'AND lower(o.name) COLLATE "C" > $2' ||
                CASE WHEN v_upper_bound IS NOT NULL
                    THEN ' AND lower(o.name) COLLATE "C" < $3'
                    ELSE ''
                END ||
                v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1';
        ELSE
            v_delete_marker_peek_query :=
                'SELECT o.name FROM storage.objects o WHERE o.bucket_id = $1 ' ||
                'AND lower(o.name) COLLATE "C" < $2' ||
                CASE WHEN v_upper_bound IS NOT NULL
                    THEN ' AND lower(o.name) COLLATE "C" >= $3'
                    ELSE ''
                END ||
                v_version_filter ||
                ' ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1';
        END IF;
    END IF;

    -- Initialize seek position
    IF v_is_asc THEN
        v_next_seek := v_prefix_lower;
    ELSE
        -- DESC performs one specialized initial seek so partial current-version
        -- and delete-marker indexes remain available.
        EXECUTE format(
            'SELECT o.name FROM storage.objects o WHERE o.bucket_id = $1%s%s ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1',
            CASE WHEN v_upper_bound IS NOT NULL
                THEN ' AND lower(o.name) COLLATE "C" >= $2 AND lower(o.name) COLLATE "C" < $3'
                ELSE ''
            END,
            v_version_filter
        )
        INTO v_peek_name
        USING bucketname, v_prefix_lower, v_upper_bound;

        IF v_peek_name IS NOT NULL THEN
            v_next_seek := lower(v_peek_name) || v_delimiter;
        ELSE
            RETURN;
        END IF;
    END IF;

    -- ========================================================================
    -- MAIN LOOP: Hybrid peek-then-batch algorithm
    -- Uses STATIC SQL for peek (hot path) and DYNAMIC SQL for batch and
    -- the delete-marker-only path
    -- ========================================================================
    LOOP
        EXIT WHEN v_count >= v_limit;

        v_previous_seek := v_next_seek;
        v_previous_seek_at := v_next_seek_at;
        v_previous_seek_version := v_next_seek_version;
        v_previous_count := v_count;
        v_previous_skipped := v_skipped;

        -- STEP 1: PEEK
        v_peek_name := NULL;
        IF delete_markers = 'only' THEN
            EXECUTE CASE WHEN v_next_seek_strict
                THEN v_delete_marker_peek_query_strict
                ELSE v_delete_marker_peek_query
            END
                INTO v_peek_name
                USING bucketname, v_next_seek,
                    CASE WHEN v_is_asc THEN COALESCE(v_upper_bound, v_prefix_lower) ELSE v_prefix_lower END,
                    1, v_next_seek_at, v_next_seek_version;
        ELSIF v_multi_row AND v_next_seek_at IS NOT NULL THEN
            SELECT o.name INTO v_peek_name
            FROM storage.objects o
            WHERE o.bucket_id = bucketname
              AND lower(o.name) COLLATE "C" = v_next_seek
              AND (COALESCE(o.archived_at, 'infinity'::timestamptz) < v_next_seek_at
                   OR (COALESCE(o.archived_at, 'infinity'::timestamptz) = v_next_seek_at
                       AND COALESCE(o.version, '') > v_next_seek_version))
              AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
              AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
              AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
              AND (delete_markers != 'only' OR o.is_delete_marker)
            ORDER BY COALESCE(o.archived_at, 'infinity'::timestamptz) DESC,
                     COALESCE(o.version, '') ASC
            LIMIT 1;

            -- The current key is exhausted. Clear its version boundary and
            -- make the following ASC name peek strict. Appending '/' is not a
            -- valid lexical successor because keys ending in characters such
            -- as '!' sort between the exhausted name and name || '/'.
            IF v_peek_name IS NULL THEN
                IF v_is_asc THEN
                    v_next_seek_strict := true;
                END IF;
                v_next_seek_at := NULL;
                v_next_seek_version := '';
            END IF;
        END IF;

        -- Single-row mode is always noncurrent_versions='exclude'. Keep the
        -- current-row predicate literal so generic plans use the current index.
        IF delete_markers != 'only' AND v_peek_name IS NULL AND NOT v_multi_row THEN
            IF v_is_asc THEN
                IF v_next_seek_strict AND v_upper_bound IS NOT NULL THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" > v_next_seek AND lower(o.name) COLLATE "C" < v_upper_bound
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                    ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
                ELSIF v_next_seek_strict THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" > v_next_seek
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                    ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
                ELSIF v_upper_bound IS NOT NULL THEN
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" >= v_next_seek AND lower(o.name) COLLATE "C" < v_upper_bound
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                    ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
                ELSE
                    SELECT o.name INTO v_peek_name FROM storage.objects o
                    WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" >= v_next_seek
                      AND o.archived_at IS NULL
                      AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                    ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
                END IF;
            ELSIF v_upper_bound IS NOT NULL THEN
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" < v_next_seek AND lower(o.name) COLLATE "C" >= v_prefix_lower
                  AND o.archived_at IS NULL
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1;
            ELSE
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" < v_next_seek
                  AND o.archived_at IS NULL
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1;
            END IF;
        ELSIF delete_markers != 'only' AND v_peek_name IS NULL AND v_is_asc THEN
            IF v_next_seek_strict AND v_upper_bound IS NOT NULL THEN
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" > v_next_seek AND lower(o.name) COLLATE "C" < v_upper_bound
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
            ELSIF v_next_seek_strict THEN
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" > v_next_seek
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
            ELSIF v_upper_bound IS NOT NULL THEN
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" >= v_next_seek AND lower(o.name) COLLATE "C" < v_upper_bound
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
            ELSE
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" >= v_next_seek
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" ASC LIMIT 1;
            END IF;
        ELSIF delete_markers != 'only' AND v_peek_name IS NULL THEN
            IF v_upper_bound IS NOT NULL THEN
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" < v_next_seek AND lower(o.name) COLLATE "C" >= v_prefix_lower
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1;
            ELSE
                SELECT o.name INTO v_peek_name FROM storage.objects o
                WHERE o.bucket_id = bucketname AND lower(o.name) COLLATE "C" < v_next_seek
                  AND (noncurrent_versions != 'exclude' OR o.archived_at IS NULL)
                  AND (noncurrent_versions != 'only' OR o.archived_at IS NOT NULL)
                  AND (delete_markers != 'exclude' OR NOT o.is_delete_marker)
                  AND (delete_markers != 'only' OR o.is_delete_marker)
                ORDER BY lower(o.name) COLLATE "C" DESC LIMIT 1;
            END IF;
        END IF;

        EXIT WHEN v_peek_name IS NULL;

        -- If the peek landed on a different key than we were tracking, any
        -- version boundary belongs to the OLD key and must not leak into the
        -- new one - e.g. the deleteMarkers='only' peek doesn't know or care
        -- whether it's continuing the same key or jumping to a new one, so
        -- it never clears these itself.
        IF lower(v_peek_name) IS DISTINCT FROM v_next_seek THEN
            v_next_seek_at := NULL;
            v_next_seek_version := '';
        END IF;

        -- The peek is authoritative for the next key to process. This is
        -- especially important after exhausting a multi-version key: the
        -- version boundary has been cleared, so executing the batch against
        -- a stale v_next_seek would replay every version of that old key.
        v_next_seek := lower(v_peek_name);
        v_next_seek_strict := false;

        -- STEP 2: Check if this is a FOLDER or FILE
        v_common_prefix := storage.get_common_prefix(lower(v_peek_name), v_prefix_lower, v_delimiter);

        IF v_common_prefix IS NOT NULL THEN
            -- FOLDER: Handle offset, emit if needed, skip to next folder
            IF v_skipped < offsets THEN
                v_skipped := v_skipped + 1;
            ELSE
                name := substring(rtrim(storage.get_common_prefix(v_peek_name, v_prefix, v_delimiter), v_delimiter) from v_prefix_len + 1);
                id := NULL;
                updated_at := NULL;
                created_at := NULL;
                last_accessed_at := NULL;
                metadata := NULL;
                version := NULL;
                archived_at := NULL;
                is_delete_marker := NULL;
                is_versioned := NULL;
                RETURN NEXT;
                v_count := v_count + 1;
            END IF;

            -- Advance seek past the folder range
            IF v_is_asc THEN
                v_next_seek := lower(left(v_common_prefix, -1)) || chr(ascii(v_delimiter) + 1);
            ELSE
                v_next_seek := lower(v_common_prefix);
            END IF;
            v_next_seek_at := NULL;
            v_next_seek_version := '';
        ELSE
            -- FILE: Batch fetch using DYNAMIC SQL (overhead amortized over many rows)
            -- For ASC: upper_bound is the exclusive upper limit (< condition)
            -- For DESC: prefix_lower is the inclusive lower limit (>= condition)
            FOR v_current IN EXECUTE v_batch_query
                USING bucketname, v_next_seek,
                    CASE WHEN v_is_asc THEN COALESCE(v_upper_bound, v_prefix_lower) ELSE v_prefix_lower END, v_file_batch_size,
                    v_next_seek_at, v_next_seek_version
            LOOP
                v_common_prefix := storage.get_common_prefix(lower(v_current.name), v_prefix_lower, v_delimiter);

                IF v_common_prefix IS NOT NULL THEN
                    -- Hit a folder: exit batch, let peek handle it. Reset
                    -- strict mode too - it may have been set by an earlier
                    -- row in this same batch (see the single-row ASC advance
                    -- below), and v_next_seek here is the folder-triggering
                    -- row's own name, which the next peek must find inclusively.
                    v_next_seek := CASE
                        WHEN v_is_asc THEN lower(v_current.name)
                        ELSE lower(v_current.name) || v_delimiter
                    END;
                    v_next_seek_at := NULL;
                    v_next_seek_version := '';
                    v_next_seek_strict := false;
                    EXIT;
                END IF;

                -- Handle offset skipping
                IF v_skipped < offsets THEN
                    v_skipped := v_skipped + 1;
                ELSE
                    -- Emit file
                    name := substring(v_current.name from v_prefix_len + 1);
                    id := v_current.id;
                    updated_at := v_current.updated_at;
                    created_at := v_current.created_at;
                    last_accessed_at := v_current.last_accessed_at;
                    metadata := v_current.metadata;
                    version := v_current.version;
                    archived_at := v_current.archived_at;
                    is_delete_marker := v_current.is_delete_marker;
                    is_versioned := v_current.is_versioned;
                    RETURN NEXT;
                    v_count := v_count + 1;
                END IF;

                -- Multi-row mode must remain on this key until all of its
                -- versions have crossed the internal batch boundary.
                IF v_multi_row THEN
                    v_next_seek := lower(v_current.name);
                    v_next_seek_at := COALESCE(v_current.archived_at, 'infinity'::timestamptz);
                    v_next_seek_version := COALESCE(v_current.version, '');
                ELSIF v_is_asc THEN
                    -- Appending the delimiter as a fake lexical successor would
                    -- skip a real key like `name || '!'` (or any character
                    -- sorting below the delimiter), which sorts between `name`
                    -- and `name || delimiter`. Track the real name and mark the
                    -- next comparison strict instead - same fix as the
                    -- exhausted-key case above.
                    v_next_seek := lower(v_current.name);
                    v_next_seek_strict := true;
                ELSE
                    v_next_seek := lower(v_current.name);
                END IF;

                EXIT WHEN v_count >= v_limit;
            END LOOP;
        END IF;

        IF v_count = v_previous_count
           AND v_skipped = v_previous_skipped
           AND v_next_seek IS NOT DISTINCT FROM v_previous_seek
           AND v_next_seek_at IS NOT DISTINCT FROM v_previous_seek_at
           AND v_next_seek_version IS NOT DISTINCT FROM v_previous_seek_version THEN
            RAISE EXCEPTION 'storage.search made no progress at seek (%, %, %)',
                v_next_seek, v_next_seek_at, v_next_seek_version;
        END IF;
    END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.search_by_timestamp(p_prefix text, p_bucket_id text, p_limit integer, p_level integer, p_start_after text, p_sort_order text, p_sort_column text, p_sort_column_after text, noncurrent_versions text DEFAULT 'exclude'::text, delete_markers text DEFAULT 'exclude'::text, p_start_after_version text DEFAULT ''::text)
 RETURNS TABLE(key text, name text, id uuid, updated_at timestamp with time zone, created_at timestamp with time zone, last_accessed_at timestamp with time zone, metadata jsonb, version text, archived_at timestamp with time zone, is_delete_marker boolean, is_versioned boolean)
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_cursor_op text;
    v_query text;
    v_prefix text;
    v_prefix_pattern text;
    v_sort_order text;
    v_sort_column text;
    v_version_tiebreak text;
BEGIN
    v_prefix := coalesce(p_prefix, '');
    -- Keep the raw prefix for common-prefix calculations and escape only LIKE metacharacters.
    v_prefix_pattern := replace(v_prefix, chr(92), chr(92) || chr(92));
    v_prefix_pattern := replace(v_prefix_pattern, '%', chr(92) || '%');
    v_prefix_pattern := replace(v_prefix_pattern, '_', chr(92) || '_');

    -- COALESCE first: NULL NOT IN (...) evaluates to NULL (not TRUE), so a
    -- bare NOT IN check silently leaves an explicit NULL argument unreset.
    noncurrent_versions := COALESCE(noncurrent_versions, 'exclude');
    delete_markers := COALESCE(delete_markers, 'exclude');
    IF noncurrent_versions NOT IN ('exclude', 'only', 'include') THEN
        noncurrent_versions := 'exclude';
    END IF;
    IF delete_markers NOT IN ('exclude', 'only', 'include') THEN
        delete_markers := 'exclude';
    END IF;

    -- $9 is only populated in multi-row mode; it's always '' otherwise, so
    -- only use each row's real version as a tiebreak in multi-row mode.
    v_version_tiebreak := CASE WHEN noncurrent_versions IN ('only', 'include') THEN 'COALESCE(version, '''')' ELSE '''''' END;

    -- Defense-in-depth: this function is independently reachable and must
    -- not trust p_sort_order/p_sort_column to already be validated by a
    -- caller. Normalize to the same strict allow-list storage.search_v2
    -- uses before interpolating anything into dynamic SQL below.
    v_sort_order := lower(coalesce(p_sort_order, 'asc'));
    IF v_sort_order NOT IN ('asc', 'desc') THEN
        v_sort_order := 'asc';
    END IF;

    v_sort_column := lower(coalesce(p_sort_column, 'updated_at'));
    IF v_sort_column NOT IN ('updated_at', 'created_at') THEN
        v_sort_column := 'updated_at';
    END IF;

    IF v_sort_order = 'asc' THEN
        v_cursor_op := '>';
    ELSE
        v_cursor_op := '<';
    END IF;

    v_query := format($sql$
        WITH raw_objects AS (
            SELECT
                o.name AS obj_name,
                o.id AS obj_id,
                o.updated_at AS obj_updated_at,
                o.created_at AS obj_created_at,
                o.last_accessed_at AS obj_last_accessed_at,
                o.metadata AS obj_metadata,
                o.version AS obj_version,
                o.archived_at AS obj_archived_at,
                o.is_delete_marker AS obj_is_delete_marker,
                o.is_versioned AS obj_is_versioned,
                storage.get_common_prefix(o.name, $1, '/') AS common_prefix
            FROM storage.objects o
            WHERE o.bucket_id = $2
              AND o.name COLLATE "C" LIKE $10 || '%%'
              AND ($7 != 'exclude' OR o.archived_at IS NULL)
              AND ($7 != 'only' OR o.archived_at IS NOT NULL)
              AND ($8 != 'exclude' OR NOT o.is_delete_marker)
              AND ($8 != 'only' OR o.is_delete_marker)
        ),
        -- Aggregate common prefixes (folders)
        -- Both created_at and updated_at use MIN(obj_created_at) to match the old prefixes table behavior
        aggregated_prefixes AS (
            SELECT
                common_prefix AS name,
                NULL::uuid AS id,
                MIN(obj_created_at) AS updated_at,
                MIN(obj_created_at) AS created_at,
                NULL::timestamptz AS last_accessed_at,
                NULL::jsonb AS metadata,
                NULL::text AS version,
                NULL::timestamptz AS archived_at,
                NULL::boolean AS is_delete_marker,
                NULL::boolean AS is_versioned,
                TRUE AS is_prefix
            FROM raw_objects
            WHERE common_prefix IS NOT NULL
            GROUP BY common_prefix
        ),
        leaf_objects AS (
            SELECT
                obj_name AS name,
                obj_id AS id,
                obj_updated_at AS updated_at,
                obj_created_at AS created_at,
                obj_last_accessed_at AS last_accessed_at,
                obj_metadata AS metadata,
                obj_version AS version,
                obj_archived_at AS archived_at,
                obj_is_delete_marker AS is_delete_marker,
                obj_is_versioned AS is_versioned,
                FALSE AS is_prefix
            FROM raw_objects
            WHERE common_prefix IS NULL
        ),
        combined AS (
            SELECT * FROM aggregated_prefixes
            UNION ALL
            SELECT * FROM leaf_objects
        ),
        filtered AS (
            SELECT *
            FROM combined
            WHERE (
                $5 = ''
                OR ROW(
                    COALESCE(date_trunc('milliseconds', %I), 'epoch'::timestamptz),
                    name COLLATE "C",
                    %s
                ) %s ROW(
                    -- truncated the same way as the stored value above
                    date_trunc('milliseconds', COALESCE(NULLIF($6, '')::timestamptz, 'epoch'::timestamptz)),
                    $5,
                    $9
                )
            )
        )
        SELECT
            split_part(name, '/', $3) AS key,
            name,
            id,
            updated_at,
            created_at,
            last_accessed_at,
            metadata,
            version,
            archived_at,
            is_delete_marker,
            is_versioned
        FROM filtered
        ORDER BY
            COALESCE(date_trunc('milliseconds', %I), 'epoch'::timestamptz) %s,
            name COLLATE "C" %s,
            COALESCE(version, '') %s
        LIMIT $4
    $sql$,
        v_sort_column,
        v_version_tiebreak,
        v_cursor_op,
        v_sort_column,
        v_sort_order,
        v_sort_order,
        v_sort_order
    );

    -- version is the third tiebreak component for two versions of the same
    -- key tying on both timestamp and name (see filtered CTE / ORDER BY above)
    RETURN QUERY EXECUTE v_query
    USING v_prefix, p_bucket_id, p_level, p_limit, p_start_after, p_sort_column_after, noncurrent_versions, delete_markers, coalesce(p_start_after_version, ''), v_prefix_pattern;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.search_v2(prefix text, bucket_name text, limits integer DEFAULT 100, levels integer DEFAULT 1, start_after text DEFAULT ''::text, sort_order text DEFAULT 'asc'::text, sort_column text DEFAULT 'name'::text, sort_column_after text DEFAULT ''::text, noncurrent_versions text DEFAULT 'exclude'::text, delete_markers text DEFAULT 'exclude'::text, start_after_archived_at timestamp with time zone DEFAULT NULL::timestamp with time zone, start_after_version text DEFAULT ''::text, start_after_is_continuation boolean DEFAULT false)
 RETURNS TABLE(key text, name text, id uuid, updated_at timestamp with time zone, created_at timestamp with time zone, last_accessed_at timestamp with time zone, metadata jsonb, version text, archived_at timestamp with time zone, is_delete_marker boolean, is_versioned boolean)
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_sort_col text;
    v_sort_ord text;
    v_limit int;
BEGIN
    -- Cap limit to maximum of 1500 records
    v_limit := LEAST(coalesce(limits, 100), 1500);

    -- Validate and normalize sort_order
    v_sort_ord := lower(coalesce(sort_order, 'asc'));
    IF v_sort_ord NOT IN ('asc', 'desc') THEN
        v_sort_ord := 'asc';
    END IF;

    -- Validate and normalize sort_column
    v_sort_col := lower(coalesce(sort_column, 'name'));
    IF v_sort_col NOT IN ('name', 'updated_at', 'created_at') THEN
        v_sort_col := 'name';
    END IF;

    -- Route to appropriate implementation
    IF v_sort_col = 'name' THEN
        -- Use list_objects_with_delimiter for name sorting (most efficient: O(k * log n))
        RETURN QUERY
        SELECT
            split_part(l.name, '/', levels) AS key,
            l.name AS name,
            l.id,
            l.updated_at,
            l.created_at,
            l.last_accessed_at,
            l.metadata,
            l.version,
            l.archived_at,
            l.is_delete_marker,
            l.is_versioned
        FROM storage.list_objects_with_delimiter(
            bucket_name,
            coalesce(prefix, ''),
            '/',
            v_limit,
            CASE WHEN start_after_is_continuation THEN '' ELSE start_after END,
            CASE WHEN start_after_is_continuation THEN start_after ELSE '' END,
            v_sort_ord,
            noncurrent_versions,
            delete_markers,
            start_after_archived_at,
            start_after_version
        ) l;
    ELSE
        -- Use aggregation approach for timestamp sorting
        -- Not efficient for large datasets but supports correct pagination
        RETURN QUERY SELECT * FROM storage.search_by_timestamp(
            prefix, bucket_name, v_limit, levels, start_after,
            v_sort_ord, v_sort_col, sort_column_after,
            noncurrent_versions, delete_markers, start_after_version
        );
    END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION storage.update_updated_at_column()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
    NEW.updated_at = now();
    RETURN NEW; 
END;
$function$;

CREATE OR REPLACE FUNCTION storage.wake_lifecycle_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.lifecycle_configuration IS NULL THEN
        RETURN NEW;
    END IF;

    PERFORM storage.reconcile_lifecycle_state(NEW.id, false);
    RETURN NEW;
END;
$function$;

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

CREATE TRIGGER promote_waitlist_after_booking_delete AFTER DELETE ON bookings FOR EACH ROW EXECUTE FUNCTION private.autopilot_after_booking_delete();

CREATE TRIGGER set_tenant_id_bookings BEFORE INSERT ON bookings FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_check_class_count_milestone AFTER UPDATE OF status ON bookings FOR EACH ROW EXECUTE FUNCTION check_class_count_milestone();

CREATE TRIGGER tr_check_class_count_milestone_insert AFTER INSERT ON bookings FOR EACH ROW WHEN (new.status = 'attended'::attendance_status) EXECUTE FUNCTION check_class_count_milestone();

CREATE TRIGGER tr_check_streak_milestones AFTER UPDATE OF status ON bookings FOR EACH ROW EXECUTE FUNCTION private.check_streak_milestones();

CREATE TRIGGER tr_check_streak_milestones_insert AFTER INSERT ON bookings FOR EACH ROW WHEN (new.status = 'attended'::attendance_status) EXECUTE FUNCTION private.check_streak_milestones();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON bookings FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_box_settings BEFORE INSERT ON box_settings FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON box_settings FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON checkin_overrides FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_class_types BEFORE INSERT ON class_types FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON class_types FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_class_waitlist BEFORE INSERT ON class_waitlist FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON class_waitlist FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER tr_waitlist_promotion_notify AFTER UPDATE ON class_waitlist FOR EACH ROW EXECUTE FUNCTION enqueue_waitlist_promotion_notification();

CREATE TRIGGER promote_waitlist_after_capacity_increase AFTER UPDATE OF max_capacity ON classes FOR EACH ROW EXECUTE FUNCTION private.autopilot_after_capacity_increase();

CREATE TRIGGER set_tenant_id_classes BEFORE INSERT ON classes FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_maybe_activate_from_class AFTER INSERT ON classes FOR EACH ROW EXECUTE FUNCTION trg_maybe_activate_from_class();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON classes FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_coach_feedback BEFORE INSERT ON coach_feedback FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON coach_feedback FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_coach_salary_tier_rates BEFORE INSERT ON coach_salary_tier_rates FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON coach_salary_tier_rates FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_coach_salary_tiers BEFORE INSERT ON coach_salary_tiers FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON coach_salary_tiers FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_expenses BEFORE INSERT ON expenses FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON expenses FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_feedback BEFORE INSERT ON feedback FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON feedback FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_guest_athletes BEFORE INSERT ON guest_athletes FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON guest_athletes FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_guest_bookings BEFORE INSERT ON guest_bookings FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON guest_bookings FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_hq_import_jobs BEFORE INSERT ON hq_import_jobs FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER set_tenant_id_incomes BEFORE INSERT ON incomes FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON incomes FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_intervention_events BEFORE INSERT ON intervention_events FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON intervention_events FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER validate_intervention_event_tenant BEFORE INSERT OR UPDATE ON intervention_events FOR EACH ROW EXECUTE FUNCTION validate_intervention_event_tenant();

CREATE TRIGGER set_tenant_id_member_interventions BEFORE INSERT ON member_interventions FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER touch_member_intervention_updated_at BEFORE UPDATE ON member_interventions FOR EACH ROW EXECUTE FUNCTION touch_member_intervention();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON member_interventions FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_membership_plans BEFORE INSERT ON membership_plans FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON membership_plans FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_news BEFORE INSERT ON news FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON news FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER tr_notification_outbox_drain AFTER INSERT ON notification_outbox FOR EACH ROW EXECUTE FUNCTION private.request_notification_drain();

CREATE TRIGGER set_tenant_id_payment_methods BEFORE INSERT ON payment_methods FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON payment_methods FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_payments BEFORE INSERT ON payments FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_personal_records BEFORE INSERT ON personal_records FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON personal_records FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_pilot_baselines BEFORE INSERT ON pilot_baselines FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER touch_pilot_baseline_updated_at BEFORE UPDATE ON pilot_baselines FOR EACH ROW EXECUTE FUNCTION touch_pilot_baseline();

CREATE TRIGGER set_tenant_id_platform_payments BEFORE INSERT ON platform_payments FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER set_tenant_id_post_comments BEFORE INSERT ON post_comments FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_post_comments_stats AFTER INSERT OR DELETE ON post_comments FOR EACH ROW EXECUTE FUNCTION update_post_stats();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON post_comments FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER on_post_like_change AFTER INSERT OR DELETE ON post_likes FOR EACH ROW EXECUTE FUNCTION handle_post_like_change();

CREATE TRIGGER post_likes_tenant_check BEFORE INSERT OR UPDATE ON post_likes FOR EACH ROW EXECUTE FUNCTION enforce_post_likes_tenant();

CREATE TRIGGER set_tenant_id_post_likes BEFORE INSERT ON post_likes FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_post_likes_stats AFTER INSERT OR DELETE ON post_likes FOR EACH ROW EXECUTE FUNCTION update_post_stats();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON post_likes FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_posts BEFORE INSERT ON posts FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON posts FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_pr_movements BEFORE INSERT ON pr_movements FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON pr_movements FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER profiles_guard_member_update BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION profiles_guard_member_update();

CREATE TRIGGER tr_maybe_activate_from_profile AFTER INSERT OR UPDATE OF role, tenant_id ON profiles FOR EACH ROW EXECUTE FUNCTION trg_maybe_activate_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER tr_purge_profile_dependents BEFORE DELETE ON profiles FOR EACH ROW EXECUTE FUNCTION purge_profile_dependents();

CREATE TRIGGER set_tenant_id_push_tokens BEFORE INSERT ON push_tokens FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER set_tenant_id_tenant_ai_usage BEFORE INSERT ON tenant_ai_usage FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON tenant_setup_progress FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER tenants_create_checkin_code AFTER INSERT ON tenants FOR EACH ROW EXECUTE FUNCTION create_tenant_checkin_code_row();

CREATE TRIGGER tenants_validate_timezone BEFORE INSERT OR UPDATE OF settings ON tenants FOR EACH ROW EXECUTE FUNCTION private.validate_tenant_timezone();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON tenants FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

CREATE TRIGGER set_tenant_id_wod_results BEFORE INSERT ON wod_results FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER set_tenant_id_wods BEFORE INSERT ON wods FOR EACH ROW EXECUTE FUNCTION set_tenant_id_from_profile();

CREATE TRIGGER tr_prevent_staff_trial_readonly BEFORE INSERT OR DELETE OR UPDATE ON wods FOR EACH ROW EXECUTE FUNCTION prevent_staff_trial_readonly();

-- Storage triggers are managed by the Supabase platform.

CREATE TRIGGER enforce_bucket_name_length_trigger BEFORE INSERT OR UPDATE OF name ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.enforce_bucket_name_length();

CREATE TRIGGER enforce_versioning_status_transition BEFORE UPDATE OF versioning_status ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.enforce_versioning_status_transition();

CREATE TRIGGER protect_active_lifecycle_states BEFORE DELETE ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.protect_active_lifecycle_states();

CREATE TRIGGER protect_bucket_control_insert BEFORE INSERT ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.protect_bucket_control_columns('service_role');

CREATE TRIGGER protect_bucket_control_update BEFORE UPDATE OF lifecycle_configuration, lifecycle_configuration_generation ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.protect_bucket_control_columns();

CREATE TRIGGER protect_bucket_control_update_role AFTER UPDATE OF lifecycle_configuration, lifecycle_configuration_generation ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.enforce_bucket_lifecycle_service_role('service_role');

CREATE TRIGGER protect_buckets_delete BEFORE DELETE ON storage.buckets FOR EACH STATEMENT EXECUTE FUNCTION storage.protect_delete();

CREATE TRIGGER wake_lifecycle_on_policy_write AFTER INSERT OR UPDATE OF lifecycle_configuration_generation ON storage.buckets FOR EACH ROW EXECUTE FUNCTION storage.wake_lifecycle_state();

CREATE TRIGGER wake_lifecycle_on_versioning_enable AFTER UPDATE OF versioning_status ON storage.buckets FOR EACH ROW WHEN (new.lifecycle_configuration IS NOT NULL) EXECUTE FUNCTION storage.wake_lifecycle_state();

CREATE TRIGGER protect_objects_delete BEFORE DELETE ON storage.objects FOR EACH STATEMENT EXECUTE FUNCTION storage.protect_delete();

CREATE TRIGGER update_objects_updated_at BEFORE UPDATE ON storage.objects FOR EACH ROW EXECUTE FUNCTION storage.update_updated_at_column();

-- Custom auth trigger that points at a public function

CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION handle_new_user();

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

CREATE OR REPLACE VIEW public.real_tenants
WITH (security_invoker=true)
AS
 SELECT id,
    name,
    slug,
    plan_type,
    settings,
    created_at,
    timezone,
    platform_plan,
    platform_plan_started_at,
    trial_ends_at,
    is_active,
    deactivated_at,
    deactivation_reason,
    ai_monthly_question_limit,
    signup_source,
    owner_user_id,
    activated_at,
    last_staff_login_at,
    inactive_flagged_at,
    trial_extended_days,
    is_demo,
    demo_expires_at,
    demo_label,
    demo_source
   FROM tenants
  WHERE NOT is_demo;;

CREATE OR REPLACE VIEW public.v_personal_record_bests
WITH (security_invoker=on)
AS
 WITH ranked AS (
         SELECT v.id,
            v.user_id,
            v.movement_slug,
            v.movement_name,
            v.movement_category,
            v.record_type,
            v.value,
            v.unit,
            v.performed_at,
            v.created_at,
            v.updated_at,
            row_number() OVER (PARTITION BY v.user_id, v.movement_slug ORDER BY (
                CASE
                    WHEN v.record_type = 'time'::text THEN v.value
                    ELSE NULL::numeric
                END), (
                CASE
                    WHEN v.record_type = ANY (ARRAY['weight'::text, 'reps'::text]) THEN v.value
                    ELSE NULL::numeric
                END) DESC NULLS LAST, v.performed_at DESC, v.created_at DESC) AS rn
           FROM v_personal_records v
        )
 SELECT id,
    user_id,
    movement_slug,
    movement_name,
    movement_category,
    record_type,
    value,
    unit,
    performed_at,
    created_at,
    updated_at,
    rn
   FROM ranked
  WHERE rn = 1;;

CREATE OR REPLACE VIEW public.v_personal_records
WITH (security_invoker=on)
AS
 SELECT pr.id,
    pr.user_id,
    pr.movement_slug,
    m.name AS movement_name,
    m.category AS movement_category,
    pr.record_type,
    pr.value,
    pr.unit,
    pr.performed_at,
    pr.created_at,
    pr.updated_at
   FROM personal_records pr
     JOIN pr_movements m ON m.slug = pr.movement_slug;;

-- ---------------------------------------------------------------------------
-- Row level security and policies
-- ---------------------------------------------------------------------------

ALTER TABLE public.bookings ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.box_settings ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.checkin_overrides ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.class_types ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.class_waitlist ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.coach_feedback ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.coach_salary_tier_rates ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.coach_salary_tiers ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feedback ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.guest_athletes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.guest_bookings ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.hq_import_jobs ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.incomes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.intervention_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.member_interventions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.membership_plans ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.milestones_achieved ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.news ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.notification_outbox ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_methods ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.personal_records ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pilot_baselines ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.platform_expenses ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.platform_incomes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.platform_payments ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_comments ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.post_likes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pr_movements ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.product_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tenant_ai_usage ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tenant_checkin_codes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tenant_setup_progress ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tenant_signups ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tenants ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.wod_results ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.wods ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.bucket_lifecycle_states ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.buckets_analytics ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.buckets_vectors ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.lifecycle_abandoned_artifacts ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.migrations ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.s3_multipart_uploads ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.s3_multipart_uploads_parts ENABLE ROW LEVEL SECURITY;

ALTER TABLE storage.vector_indexes ENABLE ROW LEVEL SECURITY;

-- Policies

CREATE POLICY bookings_delete_own_or_staff ON public.bookings
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY bookings_insert_own_or_staff ON public.bookings
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY bookings_select_tenant ON public.bookings
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY bookings_update_own_or_staff ON public.bookings
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY box_settings_delete_admin ON public.box_settings
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY box_settings_insert_admin ON public.box_settings
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY box_settings_select_staff ON public.box_settings
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY box_settings_update_admin ON public.box_settings
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY checkin_overrides_insert_staff ON public.checkin_overrides
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY checkin_overrides_select_staff ON public.checkin_overrides
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY class_types_delete_admin ON public.class_types
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY class_types_insert_admin ON public.class_types
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY class_types_select_tenant ON public.class_types
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY class_types_update_admin ON public.class_types
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY class_waitlist_select_own_or_staff ON public.class_waitlist
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY classes_delete_staff ON public.classes
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY classes_insert_staff ON public.classes
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY classes_select_tenant ON public.classes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY classes_update_staff ON public.classes
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY coach_feedback_delete_staff ON public.coach_feedback
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY coach_feedback_insert_member ON public.coach_feedback
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND (user_id = auth.uid())));

CREATE POLICY coach_feedback_select ON public.coach_feedback
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR (coach_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY coach_feedback_update_staff ON public.coach_feedback
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY coach_salary_tier_rates_delete_admin ON public.coach_salary_tier_rates
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY coach_salary_tier_rates_insert_admin ON public.coach_salary_tier_rates
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY coach_salary_tier_rates_select_admin ON public.coach_salary_tier_rates
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY coach_salary_tier_rates_select_own ON public.coach_salary_tier_rates
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'coach'::user_role) AND (p.salary_tier_id = coach_salary_tier_rates.tier_id)))) AND tenant_feature_on('coachPayments'::text, true)));

CREATE POLICY coach_salary_tier_rates_update_admin ON public.coach_salary_tier_rates
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY coach_salary_tiers_delete_admin ON public.coach_salary_tiers
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY coach_salary_tiers_insert_admin ON public.coach_salary_tiers
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY coach_salary_tiers_select_admin ON public.coach_salary_tiers
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY coach_salary_tiers_select_own ON public.coach_salary_tiers
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'coach'::user_role) AND (p.salary_tier_id = coach_salary_tiers.id)))) AND tenant_feature_on('coachPayments'::text, true)));

CREATE POLICY coach_salary_tiers_update_admin ON public.coach_salary_tiers
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY expenses_delete_admin ON public.expenses
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY expenses_insert_admin ON public.expenses
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY expenses_select_admin ON public.expenses
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY expenses_update_admin ON public.expenses
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY feedback_delete_staff ON public.feedback
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY feedback_insert_member ON public.feedback
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND (user_id = auth.uid())));

CREATE POLICY feedback_select ON public.feedback
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY feedback_update_staff ON public.feedback
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY guest_athletes_delete_staff ON public.guest_athletes
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY guest_athletes_insert_staff ON public.guest_athletes
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY guest_athletes_select_tenant ON public.guest_athletes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY guest_athletes_update_staff ON public.guest_athletes
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY guest_bookings_delete_staff ON public.guest_bookings
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY guest_bookings_insert_staff ON public.guest_bookings
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY guest_bookings_select_tenant ON public.guest_bookings
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY guest_bookings_update_staff ON public.guest_bookings
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY incomes_delete_admin ON public.incomes
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY incomes_insert_admin ON public.incomes
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY incomes_select_admin ON public.incomes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY incomes_select_coach ON public.incomes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND COALESCE(( SELECT (profiles.role = 'coach'::user_role)
   FROM profiles
  WHERE (profiles.id = auth.uid())), false) AND tenant_feature_on('coachPayments'::text, true)));

CREATE POLICY incomes_update_admin ON public.incomes
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY intervention_events_insert_staff ON public.intervention_events
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND is_tenant_staff()));

CREATE POLICY intervention_events_select_staff ON public.intervention_events
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY member_interventions_delete_admin ON public.member_interventions
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY member_interventions_insert_staff ON public.member_interventions
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND is_tenant_staff() AND (EXISTS ( SELECT 1
   FROM profiles member_profile
  WHERE ((member_profile.id = member_interventions.member_id) AND (member_profile.tenant_id = member_profile.tenant_id) AND (member_profile.role = 'member'::user_role)))) AND ((assigned_to IS NULL) OR (EXISTS ( SELECT 1
   FROM profiles assignee_profile
  WHERE ((assignee_profile.id = member_interventions.assigned_to) AND (assignee_profile.tenant_id = assignee_profile.tenant_id) AND (assignee_profile.role = ANY (ARRAY['coach'::user_role, 'manager'::user_role, 'admin'::user_role]))))))));

CREATE POLICY member_interventions_select_staff ON public.member_interventions
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY member_interventions_update_staff ON public.member_interventions
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND is_tenant_staff() AND ((assigned_to IS NULL) OR (EXISTS ( SELECT 1
   FROM profiles assignee_profile
  WHERE ((assignee_profile.id = member_interventions.assigned_to) AND (assignee_profile.tenant_id = assignee_profile.tenant_id) AND (assignee_profile.role = ANY (ARRAY['coach'::user_role, 'manager'::user_role, 'admin'::user_role]))))))));

CREATE POLICY membership_plans_delete_admin ON public.membership_plans
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY membership_plans_insert_admin ON public.membership_plans
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY membership_plans_select_tenant ON public.membership_plans
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY membership_plans_update_admin ON public.membership_plans
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY milestones_achieved_own ON public.milestones_achieved
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((user_id = auth.uid()));

CREATE POLICY milestones_achieved_staff ON public.milestones_achieved
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((tenant_id IN ( SELECT profiles.tenant_id
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = ANY (ARRAY['admin'::user_role, 'manager'::user_role, 'coach'::user_role]))))));

CREATE POLICY news_delete_staff ON public.news
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY news_insert_staff ON public.news
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY news_select_tenant ON public.news
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY news_update_staff ON public.news
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY payment_methods_delete_admin ON public.payment_methods
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY payment_methods_insert_admin ON public.payment_methods
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_admin_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY payment_methods_select_tenant ON public.payment_methods
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY payment_methods_update_admin ON public.payment_methods
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY payments_delete_staff ON public.payments
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY payments_insert_own ON public.payments
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND (user_id = auth.uid())));

CREATE POLICY payments_select_own_or_staff ON public.payments
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY payments_update_staff ON public.payments
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY personal_records_delete ON public.personal_records
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY personal_records_insert ON public.personal_records
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY personal_records_select ON public.personal_records
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY personal_records_update ON public.personal_records
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY pilot_baselines_insert_admin ON public.pilot_baselines
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY pilot_baselines_select_staff ON public.pilot_baselines
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY pilot_baselines_update_admin ON public.pilot_baselines
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY post_comments_delete_own_or_staff ON public.post_comments
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY post_comments_insert_own ON public.post_comments
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND (user_id = auth.uid())));

CREATE POLICY post_comments_select_tenant ON public.post_comments
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY post_comments_update_own_or_staff ON public.post_comments
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY post_likes_delete_own_or_staff ON public.post_likes
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY post_likes_insert ON public.post_likes
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY post_likes_select_tenant ON public.post_likes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY posts_delete_own_or_staff ON public.posts
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY posts_insert_own ON public.posts
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND (user_id = auth.uid())));

CREATE POLICY posts_select_tenant ON public.posts
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY posts_update_own_or_staff ON public.posts
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY pr_movements_delete_staff ON public.pr_movements
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY pr_movements_insert_staff ON public.pr_movements
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY pr_movements_select_tenant ON public.pr_movements
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (same_tenant(tenant_id));

CREATE POLICY pr_movements_update_staff ON public.pr_movements
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY profiles_delete_staff ON public.profiles
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY profiles_insert_own ON public.profiles
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((id = auth.uid()));

CREATE POLICY profiles_select ON public.profiles
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (((id = auth.uid()) OR same_tenant(tenant_id)));

CREATE POLICY profiles_update_own ON public.profiles
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((id = auth.uid()))
  WITH CHECK ((id = auth.uid()));

CREATE POLICY profiles_update_staff ON public.profiles
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (((id <> auth.uid()) AND same_tenant(tenant_id) AND is_tenant_staff()))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY push_tokens_own ON public.push_tokens
  AS PERMISSIVE
  FOR ALL
  TO authenticated
  USING ((user_id = auth.uid()))
  WITH CHECK ((user_id = auth.uid()));

CREATE POLICY tenant_ai_usage_select_staff ON public.tenant_ai_usage
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_staff()));

CREATE POLICY tenant_checkin_codes_select_staff ON public.tenant_checkin_codes
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (((tenant_id = current_tenant_id()) AND is_tenant_staff()));

CREATE POLICY tenant_setup_progress_insert_admin ON public.tenant_setup_progress
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY tenant_setup_progress_select_admin ON public.tenant_setup_progress
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY tenant_setup_progress_update_admin ON public.tenant_setup_progress
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND is_tenant_admin_staff()))
  WITH CHECK ((same_tenant(tenant_id) AND is_tenant_admin_staff()));

CREATE POLICY tenants_select_anon ON public.tenants
  AS PERMISSIVE
  FOR SELECT
  TO anon
  USING (true);

CREATE POLICY tenants_select_authenticated ON public.tenants
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((id = current_tenant_id()));

CREATE POLICY tenants_update_admin ON public.tenants
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (((id = current_tenant_id()) AND is_tenant_admin_staff()))
  WITH CHECK (((id = current_tenant_id()) AND is_tenant_admin_staff()));

CREATE POLICY wod_results_delete ON public.wod_results
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY wod_results_insert ON public.wod_results
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((insert_tenant_allowed(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY wod_results_select ON public.wod_results
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())));

CREATE POLICY wod_results_update ON public.wod_results
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((same_tenant(tenant_id) AND ((user_id = auth.uid()) OR is_tenant_staff())))
  WITH CHECK (insert_tenant_allowed(tenant_id));

CREATE POLICY wods_delete_staff ON public.wods
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING ((is_tenant_staff() AND same_tenant(tenant_id)));

CREATE POLICY wods_insert_staff ON public.wods
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY wods_select_tenant ON public.wods
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((same_tenant(tenant_id) OR (is_tenant_staff() AND (tenant_id IS NOT NULL) AND (tenant_id = current_tenant_id()))));

CREATE POLICY wods_update_staff ON public.wods
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING ((is_tenant_staff() AND same_tenant(tenant_id)))
  WITH CHECK ((is_tenant_staff() AND insert_tenant_allowed(tenant_id)));

CREATE POLICY avatars_delete_own ON storage.objects
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY avatars_read ON storage.objects
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING ((bucket_id = 'avatars'::text));

CREATE POLICY avatars_update_own ON storage.objects
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)))
  WITH CHECK (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY avatars_upload_own ON storage.objects
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

CREATE POLICY community_delete_own_or_staff ON storage.objects
  AS PERMISSIVE
  FOR DELETE
  TO authenticated
  USING (((bucket_id = 'community'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text) AND (((storage.foldername(name))[2] = (auth.uid())::text) OR is_tenant_staff())));

CREATE POLICY community_read_tenant ON storage.objects
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (((bucket_id = 'community'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text)));

CREATE POLICY community_upload_own ON storage.objects
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (((bucket_id = 'community'::text) AND ((storage.foldername(name))[1] = (current_tenant_id())::text) AND ((storage.foldername(name))[2] = (auth.uid())::text)));

CREATE POLICY payment_proofs_insert_own ON storage.objects
  AS PERMISSIVE
  FOR INSERT
  TO authenticated
  WITH CHECK (((bucket_id = 'payment-proofs'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));

CREATE POLICY payment_proofs_select_tenant ON storage.objects
  AS PERMISSIVE
  FOR SELECT
  TO authenticated
  USING (((bucket_id = 'payment-proofs'::text) AND (((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)) OR (is_tenant_staff() AND (EXISTS ( SELECT 1
   FROM profiles proof_owner
  WHERE (((proof_owner.id)::text = (storage.foldername(objects.name))[1]) AND same_tenant(proof_owner.tenant_id))))))));

CREATE POLICY payment_proofs_update_own ON storage.objects
  AS PERMISSIVE
  FOR UPDATE
  TO authenticated
  USING (((bucket_id = 'payment-proofs'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))))
  WITH CHECK (((bucket_id = 'payment-proofs'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));

-- ---------------------------------------------------------------------------
-- Function EXECUTE grants
-- After CREATE FUNCTION, Postgres grants EXECUTE to PUBLIC by default.
-- Each function is revoked from PUBLIC, then granted to the roles that
-- actually have EXECUTE on production (including anon and authenticated).
-- ---------------------------------------------------------------------------

GRANT EXECUTE ON FUNCTION private.add_calendar_months(p_date date, p_months integer) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.autopilot_after_booking_delete() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.autopilot_after_booking_delete() TO postgres;

REVOKE ALL ON FUNCTION private.autopilot_after_capacity_increase() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.autopilot_after_capacity_increase() TO postgres;

REVOKE ALL ON FUNCTION private.book_class(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.book_class(class_row_id uuid) TO authenticated, postgres;

GRANT EXECUTE ON FUNCTION private.caller_can_read_payment_status(p_tenant uuid, p_member uuid) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.cancel_booking(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.cancel_booking(class_row_id uuid) TO authenticated, postgres;

REVOKE ALL ON FUNCTION private.capacity_booking_error(member_id uuid, target_class_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.capacity_booking_error(member_id uuid, target_class_id uuid) TO postgres;

REVOKE ALL ON FUNCTION private.check_streak_milestones() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.check_streak_milestones() TO postgres;

GRANT EXECUTE ON FUNCTION private.class_booking_window_error(class_row_id uuid, kind text) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.enqueue_class_reminders() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.enqueue_class_reminders() TO postgres;

REVOKE ALL ON FUNCTION private.gym_timezone(p_tenant uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.gym_timezone(p_tenant uuid) TO postgres;

REVOKE ALL ON FUNCTION private.initialize_plan_period(member_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.initialize_plan_period(member_id uuid) TO postgres;

REVOKE ALL ON FUNCTION private.join_class_waitlist(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.join_class_waitlist(class_row_id uuid) TO authenticated, postgres;

REVOKE ALL ON FUNCTION private.leave_class_waitlist(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.leave_class_waitlist(class_row_id uuid) TO authenticated, postgres;

GRANT EXECUTE ON FUNCTION private.member_payment_status(p_tenant uuid, p_member uuid) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.milestone_flag(p_tenant uuid, p_key text, p_default boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.milestone_flag(p_tenant uuid, p_key text, p_default boolean) TO postgres;

REVOKE ALL ON FUNCTION private.milestone_int(p_tenant uuid, p_key text, p_default integer, p_min integer, p_max integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.milestone_int(p_tenant uuid, p_key text, p_default integer, p_min integer, p_max integer) TO postgres;

REVOKE ALL ON FUNCTION private.month_streak(p_user uuid, p_tenant uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.month_streak(p_user uuid, p_tenant uuid) TO postgres;

GRANT EXECUTE ON FUNCTION private.next_monthly_renew_start(p_current timestamp with time zone, p_tz text) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.promote_class_waitlist(target_class_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.promote_class_waitlist(target_class_id uuid) TO postgres;

GRANT EXECUTE ON FUNCTION private.read_overdue_settings(p_tenant uuid) TO PUBLIC, postgres;

REVOKE ALL ON FUNCTION private.request_notification_drain() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.request_notification_drain() TO postgres;

REVOKE ALL ON FUNCTION private.streak_target(p_user uuid, p_tenant uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.streak_target(p_user uuid, p_tenant uuid) TO postgres;

REVOKE ALL ON FUNCTION private.validate_tenant_timezone() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.validate_tenant_timezone() TO postgres;

REVOKE ALL ON FUNCTION private.week_streak(p_user uuid, p_tenant uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.week_streak(p_user uuid, p_tenant uuid) TO postgres;

REVOKE ALL ON FUNCTION public.approve_payment(p_payment_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_payment(p_payment_id uuid) TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.are_milestone_pushes_enabled(p_tenant_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.are_milestones_enabled(p_tenant_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.attach_set_tenant_id_trigger(p_table text) TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.auth_email_exists(p_email text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.auth_email_exists(p_email text) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.backfill_class_count_milestones(p_tenant_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.backfill_class_count_milestones(p_tenant_id uuid) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.book_class(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.book_class(class_row_id uuid) TO authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.cancel_booking(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_booking(class_row_id uuid) TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.check_class_count_milestone() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.check_daily_milestones() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_daily_milestones() TO service_role, postgres;

REVOKE ALL ON FUNCTION public.check_in_athlete(qr_payload text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_in_athlete(qr_payload text) TO authenticated, postgres;

REVOKE ALL ON FUNCTION public.class_active_occupancy(p_class_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.class_active_occupancy(p_class_id uuid) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text, p_instagram text, p_guest_athlete_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text, p_instagram text, p_guest_athlete_id uuid) TO anon, authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.coach_add_member_to_class(p_class_id uuid, p_member_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.coach_get_roster(p_class_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.coach_list_class_guests(p_class_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.coach_list_class_guests(p_class_id uuid) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.coach_list_recent_guests(p_limit integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.coach_list_recent_guests(p_limit integer) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid) TO anon, authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.coach_search_members(p_class_id uuid, p_query text, p_limit integer) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text, p_override boolean) TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.consume_tenant_ai_question(p_tenant_id uuid, p_limit integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.consume_tenant_ai_question(p_tenant_id uuid, p_limit integer) TO service_role, postgres;

GRANT EXECUTE ON FUNCTION public.create_tenant_checkin_code_row() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.current_tenant_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.current_tenant_id() TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.current_user_role() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.debug_my_jwt_claims() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.debug_my_jwt_claims() TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.enforce_post_likes_tenant() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.enqueue_streak_nudges() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.enqueue_streak_nudges() TO service_role, postgres;

GRANT EXECUTE ON FUNCTION public.enqueue_waitlist_promotion_notification() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.expire_monthly_memberships(p_tenant_id uuid, p_dry_run boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.expire_monthly_memberships(p_tenant_id uuid, p_dry_run boolean) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.generate_tenant_checkin_code() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.generate_tenant_checkin_code() TO service_role, postgres;

GRANT EXECUTE ON FUNCTION public.get_milestone_thresholds(p_tenant_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.get_my_streak() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_streak() TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.get_tenant_wod(p_tenant_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.handle_new_user() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.handle_post_like_change() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.hq_delete_tenant(p_tenant_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.hq_delete_tenant(p_tenant_id uuid) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.hq_lookup_auth_users_by_email(p_emails text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.hq_lookup_auth_users_by_email(p_emails text[]) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.insert_tenant_allowed(row_tenant_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insert_tenant_allowed(row_tenant_id uuid) TO anon, authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.is_staff() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.is_tenant_admin_staff() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_tenant_admin_staff() TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.is_tenant_staff() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_tenant_staff() TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.join_class_waitlist(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_class_waitlist(class_row_id uuid) TO authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.leave_class_waitlist(class_row_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.leave_class_waitlist(class_row_id uuid) TO authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.maybe_activate_tenant(p_tenant_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.maybe_activate_tenant(p_tenant_id uuid) TO service_role, postgres;

REVOKE ALL ON FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.members_payment_status(p_member_ids uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.members_payment_status(p_member_ids uuid[]) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.overdue_members_today(p_tenant uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.overdue_members_today(p_tenant uuid) TO anon, authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.prevent_staff_trial_readonly() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.profiles_guard_member_update() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.purge_profile_dependents() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.release_tenant_ai_question(p_tenant_id uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.release_tenant_ai_question(p_tenant_id uuid) TO service_role, postgres;

GRANT EXECUTE ON FUNCTION public.rls_auto_enable() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.rotate_checkin_code() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rotate_checkin_code() TO authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.same_tenant(tid uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.same_tenant(tid uuid) TO anon, authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.set_accept_legacy_qr(p_value boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_accept_legacy_qr(p_value boolean) TO authenticated, service_role, postgres;

REVOKE ALL ON FUNCTION public.set_my_weekly_goal(p_goal smallint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_weekly_goal(p_goal smallint) TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.set_pr_record_type_and_unit() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_jwt() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_profile() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.set_updated_at() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.staff_streak_overview() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.staff_streak_overview() TO authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.sync_tenant_id_triggers() TO anon, authenticated, PUBLIC, service_role, postgres;

REVOKE ALL ON FUNCTION public.tenant_feature_on(flag text, fallback boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tenant_feature_on(flag text, fallback boolean) TO anon, authenticated, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.tenant_id() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.tenant_member_bookings_allowed(p_tenant_id uuid) TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.touch_member_intervention() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.touch_pilot_baseline() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_class() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_profile() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.update_post_stats() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION public.validate_intervention_event_tenant() TO anon, authenticated, PUBLIC, service_role, postgres;

GRANT EXECUTE ON FUNCTION storage.allow_any_operation(expected_operations text[]) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.allow_only_operation(expected_operation text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.can_insert_object(bucketid text, name text, owner uuid, metadata jsonb) TO PUBLIC, supabase_storage_admin;

REVOKE ALL ON FUNCTION storage.delete_lifecycle_objects(object_ids uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION storage.delete_lifecycle_objects(object_ids uuid[]) TO service_role, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.enforce_bucket_lifecycle_service_role() TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.enforce_bucket_name_length() TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.enforce_versioning_status_transition() TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.extension(name text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.filename(name text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.foldername(name text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.get_common_prefix(p_key text, p_prefix text, p_delimiter text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.get_size_by_bucket(noncurrent_versions text, delete_markers text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.list_multipart_uploads_with_delimiter(bucket_id text, prefix_param text, delimiter_param text, max_keys integer, next_key_token text, next_upload_token text, raw_prefix_param text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.list_objects_with_delimiter(_bucket_id text, prefix_param text, delimiter_param text, max_keys integer, start_after text, next_token text, sort_order text, noncurrent_versions text, delete_markers text, next_token_archived_at timestamp with time zone, next_token_version text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.operation() TO PUBLIC, supabase_storage_admin;

REVOKE ALL ON FUNCTION storage.protect_active_lifecycle_states() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION storage.protect_active_lifecycle_states() TO supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.protect_bucket_control_columns() TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.protect_delete() TO PUBLIC, supabase_storage_admin;

REVOKE ALL ON FUNCTION storage.reconcile_lifecycle_state(target_bucket_id text, policy_changed boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION storage.reconcile_lifecycle_state(target_bucket_id text, policy_changed boolean) TO service_role, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.search(prefix text, bucketname text, limits integer, levels integer, offsets integer, search text, sortcolumn text, sortorder text, noncurrent_versions text, delete_markers text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.search_by_timestamp(p_prefix text, p_bucket_id text, p_limit integer, p_level integer, p_start_after text, p_sort_order text, p_sort_column text, p_sort_column_after text, noncurrent_versions text, delete_markers text, p_start_after_version text) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.search_v2(prefix text, bucket_name text, limits integer, levels integer, start_after text, sort_order text, sort_column text, sort_column_after text, noncurrent_versions text, delete_markers text, start_after_archived_at timestamp with time zone, start_after_version text, start_after_is_continuation boolean) TO PUBLIC, supabase_storage_admin;

GRANT EXECUTE ON FUNCTION storage.update_updated_at_column() TO PUBLIC, supabase_storage_admin;

REVOKE ALL ON FUNCTION storage.wake_lifecycle_state() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION storage.wake_lifecycle_state() TO supabase_storage_admin;

-- ---------------------------------------------------------------------------
-- Storage buckets (id, name, public flag only; no other bucket metadata)
-- Policies exist for a 'community' bucket, but that bucket is not present
-- in storage.buckets on production.
-- Reference only — do not run these inserts blindly.
-- ---------------------------------------------------------------------------

-- INSERT INTO storage.buckets (id, name, public) VALUES ('avatars', 'avatars', true);
-- INSERT INTO storage.buckets (id, name, public) VALUES ('payment-proofs', 'payment-proofs', false);
