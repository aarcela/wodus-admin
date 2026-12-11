-- Pulled from production supabase_migrations.schema_migrations (version 20260508095444, name remote_schema).
-- Already applied on production; kept here so repo and prod history agree. Do not re-apply.

drop extension if exists "pg_net";

create type "public"."attendance_status" as enum ('booked', 'attended', 'no_show');

create type "public"."class_category" as enum ('CrossFit', 'Halterofilia', 'Gymnastic', 'Open Box', 'Endurance');

create type "public"."currency_type" as enum ('USD', 'EUR', 'VES');

create type "public"."expense_category" as enum ('Staff', 'Rent', 'Utilities', 'Maintenance', 'Services', 'Marketing', 'Taxes', 'Other');

create type "public"."expense_status" as enum ('pending', 'paid', 'due');

create type "public"."inscription_tier" as enum ('standard', 'promo', 're-entry', 'founder');

create type "public"."news_tag" as enum ('ALERT', 'INFO', 'EVENT');

create type "public"."payment_status" as enum ('pending', 'approved', 'rejected');

create type "public"."plan_tier" as enum ('unlimited', '3x_week', '5x_week', 'open_box', '4x_week');

create type "public"."post_type" as enum ('general', 'achievement', 'wod_share', 'announcement');

create type "public"."user_role" as enum ('member', 'coach', 'manager', 'admin');

create type "public"."wod_division" as enum ('RX', 'Scaled', 'Beginner');

create table "public"."bookings" (
    "id" uuid not null default gen_random_uuid(),
    "user_id" uuid not null,
    "class_id" uuid not null,
    "status" public.attendance_status default 'booked'::public.attendance_status,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."bookings" enable row level security;

create table "public"."box_settings" (
    "key" text not null,
    "value" text not null,
    "updated_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."box_settings" enable row level security;

create table "public"."classes" (
    "id" uuid not null default gen_random_uuid(),
    "start_time" timestamp with time zone not null,
    "end_time" timestamp with time zone not null,
    "coach_id" uuid,
    "max_capacity" integer default 12,
    "is_cancelled" boolean default false,
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "class_type" public.class_category default 'CrossFit'::public.class_category
      );

alter table "public"."classes" enable row level security;

create table "public"."coach_feedback" (
    "id" uuid not null default gen_random_uuid(),
    "booking_id" uuid,
    "user_id" uuid,
    "coach_id" uuid,
    "class_id" uuid,
    "rating" integer not null,
    "comment" text,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."coach_feedback" enable row level security;

create table "public"."expenses" (
    "id" uuid not null default gen_random_uuid(),
    "description" text not null,
    "category" public.expense_category not null,
    "amount" numeric(12,2) not null,
    "currency" public.currency_type not null default 'EUR'::public.currency_type,
    "exchange_rate_at_time" numeric(12,4) not null default 1.0,
    "expense_date" date default CURRENT_DATE,
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "created_by" uuid,
    "status" public.expense_status,
    "payment_method" uuid
      );

alter table "public"."expenses" enable row level security;

create table "public"."feedback" (
    "id" uuid not null default gen_random_uuid(),
    "class_id" uuid not null,
    "user_id" uuid not null,
    "rating" integer,
    "comment" text,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."feedback" enable row level security;

create table "public"."membership_plans" (
    "id" text not null,
    "name" text not null,
    "price_usd" numeric(10,2) not null,
    "description" text,
    "is_active" boolean default true,
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "weekly_limit" integer
      );

alter table "public"."membership_plans" enable row level security;

create table "public"."news" (
    "id" uuid not null default gen_random_uuid(),
    "title" text not null,
    "content" text,
    "tag" public.news_tag default 'INFO'::public.news_tag,
    "is_active" boolean default true,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."news" enable row level security;

create table "public"."payment_methods" (
    "id" uuid not null default gen_random_uuid(),
    "label" text not null,
    "currency" public.currency_type not null,
    "details" text not null,
    "is_active" boolean default true,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."payment_methods" enable row level security;

create table "public"."payments" (
    "id" uuid not null default gen_random_uuid(),
    "user_id" uuid not null,
    "amount" numeric(10,2) not null,
    "proof_image_url" text,
    "status" public.payment_status default 'pending'::public.payment_status,
    "admin_note" text,
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "method" text,
    "currency" public.currency_type not null default 'USD'::public.currency_type
      );

alter table "public"."payments" enable row level security;

create table "public"."personal_records" (
    "id" uuid not null default gen_random_uuid(),
    "user_id" uuid not null,
    "movement_slug" text not null,
    "record_type" text not null,
    "value" numeric not null,
    "unit" text not null,
    "performed_at" date not null,
    "created_at" timestamp with time zone not null default now(),
    "updated_at" timestamp with time zone not null default now()
      );

alter table "public"."personal_records" enable row level security;

create table "public"."post_comments" (
    "id" uuid not null default gen_random_uuid(),
    "post_id" uuid,
    "user_id" uuid,
    "comment_text" text not null,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."post_comments" enable row level security;

create table "public"."post_likes" (
    "id" uuid not null default gen_random_uuid(),
    "post_id" uuid,
    "user_id" uuid,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."post_likes" enable row level security;

create table "public"."posts" (
    "id" uuid not null default gen_random_uuid(),
    "user_id" uuid,
    "content" text not null,
    "media_url" text,
    "type" public.post_type default 'general'::public.post_type,
    "metadata" jsonb default '{}'::jsonb,
    "likes_count" integer default 0,
    "comments_count" integer default 0,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."posts" enable row level security;

create table "public"."pr_movements" (
    "slug" text not null,
    "name" text not null,
    "category" text not null,
    "record_type" text not null,
    "sort_order" integer not null default 0,
    "is_active" boolean not null default true,
    "created_at" timestamp with time zone not null default now()
      );

alter table "public"."pr_movements" enable row level security;

create table "public"."profiles" (
    "id" uuid not null,
    "full_name" text,
    "avatar_url" text,
    "role" public.user_role default 'member'::public.user_role,
    "is_solvent" boolean default false,
    "qr_code" uuid default gen_random_uuid(),
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "plan" text default 'unlimited'::public.plan_tier,
    "birth_date" date,
    "sex" text,
    "height_cm" numeric,
    "weight_kg" numeric,
    "phone" text,
    "level" text,
    "crossfit_years" numeric,
    "home_box" text,
    "has_allergies" boolean,
    "allergies_text" text,
    "has_medical_condition" boolean,
    "medical_condition_text" text,
    "has_injury" boolean,
    "injury_text" text,
    "emergency_contact_name" text,
    "emergency_contact_phone" text,
    "onboarding_affidavit_accepted_at" timestamp with time zone,
    "onboarding_affidavit_version" integer not null default 1,
    "onboarding_affidavit_truth" boolean not null default false,
    "onboarding_affidavit_fit" boolean not null default false,
    "onboarding_affidavit_release" boolean not null default false,
    "inscription_plan" public.inscription_tier default 'standard'::public.inscription_tier,
    "inscription_paid" boolean default false,
    "instagram" text,
    "admin_note" text,
    "inscription_cost" real not null default '0'::real,
    "discount" numeric
      );

alter table "public"."profiles" enable row level security;

create table "public"."wod_results" (
    "id" uuid not null default gen_random_uuid(),
    "wod_id" uuid,
    "user_id" uuid,
    "division" public.wod_division not null default 'RX'::public.wod_division,
    "score_value" numeric not null,
    "score_display" text not null,
    "note" text,
    "created_at" timestamp with time zone default timezone('utc'::text, now())
      );

alter table "public"."wod_results" enable row level security;

create table "public"."wods" (
    "id" uuid not null default gen_random_uuid(),
    "date" date not null,
    "title" text,
    "content" text,
    "created_at" timestamp with time zone default timezone('utc'::text, now()),
    "score_type" text default 'none'::text
      );

alter table "public"."wods" enable row level security;

CREATE UNIQUE INDEX bookings_pkey ON public.bookings USING btree (id);

CREATE UNIQUE INDEX bookings_user_id_class_id_key ON public.bookings USING btree (user_id, class_id);

CREATE UNIQUE INDEX box_settings_pkey ON public.box_settings USING btree (key);

CREATE UNIQUE INDEX classes_pkey ON public.classes USING btree (id);

CREATE UNIQUE INDEX coach_feedback_booking_id_key ON public.coach_feedback USING btree (booking_id);

CREATE UNIQUE INDEX coach_feedback_pkey ON public.coach_feedback USING btree (id);

CREATE UNIQUE INDEX expenses_pkey ON public.expenses USING btree (id);

CREATE UNIQUE INDEX feedback_pkey ON public.feedback USING btree (id);

CREATE UNIQUE INDEX membership_plans_pkey ON public.membership_plans USING btree (id);

CREATE UNIQUE INDEX news_pkey ON public.news USING btree (id);

CREATE UNIQUE INDEX payment_methods_pkey ON public.payment_methods USING btree (id);

CREATE UNIQUE INDEX payments_pkey ON public.payments USING btree (id);

CREATE UNIQUE INDEX personal_records_pkey ON public.personal_records USING btree (id);

CREATE INDEX personal_records_user_idx ON public.personal_records USING btree (user_id);

CREATE INDEX personal_records_user_movement_idx ON public.personal_records USING btree (user_id, movement_slug);

CREATE UNIQUE INDEX post_comments_pkey ON public.post_comments USING btree (id);

CREATE UNIQUE INDEX post_likes_pkey ON public.post_likes USING btree (id);

CREATE UNIQUE INDEX post_likes_post_id_user_id_key ON public.post_likes USING btree (post_id, user_id);

CREATE UNIQUE INDEX posts_pkey ON public.posts USING btree (id);

CREATE UNIQUE INDEX pr_movements_pkey ON public.pr_movements USING btree (slug);

CREATE UNIQUE INDEX profiles_pkey ON public.profiles USING btree (id);

CREATE UNIQUE INDEX unique_user_post_like ON public.post_likes USING btree (user_id, post_id);

CREATE UNIQUE INDEX wod_results_pkey ON public.wod_results USING btree (id);

CREATE UNIQUE INDEX wod_results_wod_id_user_id_key ON public.wod_results USING btree (wod_id, user_id);

CREATE UNIQUE INDEX wods_date_key ON public.wods USING btree (date);

CREATE UNIQUE INDEX wods_pkey ON public.wods USING btree (id);

alter table "public"."bookings" add constraint "bookings_pkey" PRIMARY KEY using index "bookings_pkey";

alter table "public"."box_settings" add constraint "box_settings_pkey" PRIMARY KEY using index "box_settings_pkey";

alter table "public"."classes" add constraint "classes_pkey" PRIMARY KEY using index "classes_pkey";

alter table "public"."coach_feedback" add constraint "coach_feedback_pkey" PRIMARY KEY using index "coach_feedback_pkey";

alter table "public"."expenses" add constraint "expenses_pkey" PRIMARY KEY using index "expenses_pkey";

alter table "public"."feedback" add constraint "feedback_pkey" PRIMARY KEY using index "feedback_pkey";

alter table "public"."membership_plans" add constraint "membership_plans_pkey" PRIMARY KEY using index "membership_plans_pkey";

alter table "public"."news" add constraint "news_pkey" PRIMARY KEY using index "news_pkey";

alter table "public"."payment_methods" add constraint "payment_methods_pkey" PRIMARY KEY using index "payment_methods_pkey";

alter table "public"."payments" add constraint "payments_pkey" PRIMARY KEY using index "payments_pkey";

alter table "public"."personal_records" add constraint "personal_records_pkey" PRIMARY KEY using index "personal_records_pkey";

alter table "public"."post_comments" add constraint "post_comments_pkey" PRIMARY KEY using index "post_comments_pkey";

alter table "public"."post_likes" add constraint "post_likes_pkey" PRIMARY KEY using index "post_likes_pkey";

alter table "public"."posts" add constraint "posts_pkey" PRIMARY KEY using index "posts_pkey";

alter table "public"."pr_movements" add constraint "pr_movements_pkey" PRIMARY KEY using index "pr_movements_pkey";

alter table "public"."profiles" add constraint "profiles_pkey" PRIMARY KEY using index "profiles_pkey";

alter table "public"."wod_results" add constraint "wod_results_pkey" PRIMARY KEY using index "wod_results_pkey";

alter table "public"."wods" add constraint "wods_pkey" PRIMARY KEY using index "wods_pkey";

alter table "public"."bookings" add constraint "bookings_class_id_fkey" FOREIGN KEY (class_id) REFERENCES public.classes(id) not valid;

alter table "public"."bookings" validate constraint "bookings_class_id_fkey";

alter table "public"."bookings" add constraint "bookings_user_id_class_id_key" UNIQUE using index "bookings_user_id_class_id_key";

alter table "public"."bookings" add constraint "bookings_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) not valid;

alter table "public"."bookings" validate constraint "bookings_user_id_fkey";

alter table "public"."classes" add constraint "classes_coach_id_fkey" FOREIGN KEY (coach_id) REFERENCES public.profiles(id) not valid;

alter table "public"."classes" validate constraint "classes_coach_id_fkey";

alter table "public"."coach_feedback" add constraint "coach_feedback_booking_id_fkey" FOREIGN KEY (booking_id) REFERENCES public.bookings(id) ON DELETE CASCADE not valid;

alter table "public"."coach_feedback" validate constraint "coach_feedback_booking_id_fkey";

alter table "public"."coach_feedback" add constraint "coach_feedback_booking_id_key" UNIQUE using index "coach_feedback_booking_id_key";

alter table "public"."coach_feedback" add constraint "coach_feedback_class_id_fkey" FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE CASCADE not valid;

alter table "public"."coach_feedback" validate constraint "coach_feedback_class_id_fkey";

alter table "public"."coach_feedback" add constraint "coach_feedback_coach_id_fkey" FOREIGN KEY (coach_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."coach_feedback" validate constraint "coach_feedback_coach_id_fkey";

alter table "public"."coach_feedback" add constraint "coach_feedback_rating_check" CHECK (((rating >= 1) AND (rating <= 5))) not valid;

alter table "public"."coach_feedback" validate constraint "coach_feedback_rating_check";

alter table "public"."coach_feedback" add constraint "coach_feedback_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."coach_feedback" validate constraint "coach_feedback_user_id_fkey";

alter table "public"."expenses" add constraint "expenses_created_by_fkey" FOREIGN KEY (created_by) REFERENCES public.profiles(id) not valid;

alter table "public"."expenses" validate constraint "expenses_created_by_fkey";

alter table "public"."expenses" add constraint "expenses_payment_method_fkey" FOREIGN KEY (payment_method) REFERENCES public.payment_methods(id) not valid;

alter table "public"."expenses" validate constraint "expenses_payment_method_fkey";

alter table "public"."feedback" add constraint "feedback_class_id_fkey" FOREIGN KEY (class_id) REFERENCES public.classes(id) not valid;

alter table "public"."feedback" validate constraint "feedback_class_id_fkey";

alter table "public"."feedback" add constraint "feedback_rating_check" CHECK (((rating >= 1) AND (rating <= 5))) not valid;

alter table "public"."feedback" validate constraint "feedback_rating_check";

alter table "public"."feedback" add constraint "feedback_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) not valid;

alter table "public"."feedback" validate constraint "feedback_user_id_fkey";

alter table "public"."payments" add constraint "payments_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) not valid;

alter table "public"."payments" validate constraint "payments_user_id_fkey";

alter table "public"."personal_records" add constraint "personal_records_integer_check" CHECK (((record_type = 'weight'::text) OR (value = trunc(value)))) not valid;

alter table "public"."personal_records" validate constraint "personal_records_integer_check";

alter table "public"."personal_records" add constraint "personal_records_movement_slug_fkey" FOREIGN KEY (movement_slug) REFERENCES public.pr_movements(slug) not valid;

alter table "public"."personal_records" validate constraint "personal_records_movement_slug_fkey";

alter table "public"."personal_records" add constraint "personal_records_record_type_check" CHECK ((record_type = ANY (ARRAY['weight'::text, 'reps'::text, 'time'::text]))) not valid;

alter table "public"."personal_records" validate constraint "personal_records_record_type_check";

alter table "public"."personal_records" add constraint "personal_records_unit_check" CHECK ((((record_type = 'weight'::text) AND (unit = ANY (ARRAY['kg'::text, 'lb'::text]))) OR ((record_type = 'reps'::text) AND (unit = 'reps'::text)) OR ((record_type = 'time'::text) AND (unit = 's'::text)))) not valid;

alter table "public"."personal_records" validate constraint "personal_records_unit_check";

alter table "public"."personal_records" add constraint "personal_records_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE not valid;

alter table "public"."personal_records" validate constraint "personal_records_user_id_fkey";

alter table "public"."personal_records" add constraint "personal_records_value_check" CHECK ((value > (0)::numeric)) not valid;

alter table "public"."personal_records" validate constraint "personal_records_value_check";

alter table "public"."post_comments" add constraint "post_comments_post_id_fkey" FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE not valid;

alter table "public"."post_comments" validate constraint "post_comments_post_id_fkey";

alter table "public"."post_comments" add constraint "post_comments_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."post_comments" validate constraint "post_comments_user_id_fkey";

alter table "public"."post_likes" add constraint "post_likes_post_id_fkey" FOREIGN KEY (post_id) REFERENCES public.posts(id) ON DELETE CASCADE not valid;

alter table "public"."post_likes" validate constraint "post_likes_post_id_fkey";

alter table "public"."post_likes" add constraint "post_likes_post_id_user_id_key" UNIQUE using index "post_likes_post_id_user_id_key";

alter table "public"."post_likes" add constraint "post_likes_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."post_likes" validate constraint "post_likes_user_id_fkey";

alter table "public"."post_likes" add constraint "unique_user_post_like" UNIQUE using index "unique_user_post_like";

alter table "public"."posts" add constraint "posts_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."posts" validate constraint "posts_user_id_fkey";

alter table "public"."pr_movements" add constraint "pr_movements_category_check" CHECK ((category = ANY (ARRAY['weightlifting'::text, 'gymnastics'::text, 'conditioning'::text, 'benchmark_wods'::text, 'bodyweight'::text]))) not valid;

alter table "public"."pr_movements" validate constraint "pr_movements_category_check";

alter table "public"."pr_movements" add constraint "pr_movements_record_type_check" CHECK ((record_type = ANY (ARRAY['weight'::text, 'reps'::text, 'time'::text]))) not valid;

alter table "public"."pr_movements" validate constraint "pr_movements_record_type_check";

alter table "public"."profiles" add constraint "fk_profile_plan" FOREIGN KEY (plan) REFERENCES public.membership_plans(id) ON UPDATE CASCADE not valid;

alter table "public"."profiles" validate constraint "fk_profile_plan";

alter table "public"."profiles" add constraint "profiles_admin_note_check" CHECK ((length(admin_note) <= 150)) not valid;

alter table "public"."profiles" validate constraint "profiles_admin_note_check";

alter table "public"."profiles" add constraint "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE not valid;

alter table "public"."profiles" validate constraint "profiles_id_fkey";

alter table "public"."profiles" add constraint "profiles_level_check" CHECK (((level IS NULL) OR (level = ANY (ARRAY['Beginner'::text, 'Intermediate'::text, 'Advanced'::text])))) not valid;

alter table "public"."profiles" validate constraint "profiles_level_check";

alter table "public"."wod_results" add constraint "wod_results_user_id_fkey" FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE not valid;

alter table "public"."wod_results" validate constraint "wod_results_user_id_fkey";

alter table "public"."wod_results" add constraint "wod_results_wod_id_fkey" FOREIGN KEY (wod_id) REFERENCES public.wods(id) ON DELETE CASCADE not valid;

alter table "public"."wod_results" validate constraint "wod_results_wod_id_fkey";

alter table "public"."wod_results" add constraint "wod_results_wod_id_user_id_key" UNIQUE using index "wod_results_wod_id_user_id_key";

alter table "public"."wods" add constraint "wods_date_key" UNIQUE using index "wods_date_key";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION public.book_class(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  user_solvency BOOLEAN;
  user_plan_id TEXT;
  plan_limit INT;
  
  target_class_type class_category;
  target_class_time TIMESTAMP WITH TIME ZONE;
  
  week_start TIMESTAMP WITH TIME ZONE;
  week_end TIMESTAMP WITH TIME ZONE;
  weekly_bookings_count INT;
  current_occupancy INT;
  max_cap INT;
BEGIN
  -- 1. Get User Profile and their Plan Properties
  SELECT p.is_solvent, p.plan, m.weekly_limit 
  INTO user_solvency, user_plan_id, plan_limit
  FROM public.profiles p
  LEFT JOIN public.membership_plans m ON p.plan = m.id
  WHERE p.id = auth.uid();
  
  IF user_solvency = false THEN
    RETURN json_build_object('status', 'error', 'message', 'Membership inactive. Please pay to book.');
  END IF;

  -- 2. Get Target Class Details
  SELECT max_capacity, class_type, start_time INTO max_cap, target_class_type, target_class_time
  FROM public.classes 
  WHERE id = class_row_id 
  FOR UPDATE; 

  -- 3. --- DYNAMIC PLAN RESTRICTIONS ---

  -- Open Box Check
  IF user_plan_id = 'open_box' AND target_class_type != 'Open Box' THEN
    RETURN json_build_object('status', 'error', 'message', 'Your plan is restricted to Open Box hours only.');
  END IF;

  -- Weekly Limit Check (Dynamic)
  IF plan_limit IS NOT NULL AND plan_limit > 0 THEN
     week_start := date_trunc('week', target_class_time);
     week_end := week_start + interval '1 week';

     SELECT count(*) INTO weekly_bookings_count
     FROM public.bookings b
     JOIN public.classes c ON b.class_id = c.id
     WHERE b.user_id = auth.uid()
     AND b.status != 'no_show'
     AND c.start_time >= week_start
     AND c.start_time < week_end;

     IF weekly_bookings_count >= plan_limit THEN
        RETURN json_build_object('status', 'error', 'message', 'Weekly limit reached (' || plan_limit || ' sessions).');
     END IF;
  END IF;

  -- 4. Standard Capacity Check
  SELECT count(*) INTO current_occupancy FROM public.bookings WHERE class_id = class_row_id;
  IF current_occupancy >= max_cap THEN
    RETURN json_build_object('status', 'error', 'message', 'Class is full.');
  END IF;

  -- 5. Finalize
  INSERT INTO public.bookings (user_id, class_id) VALUES (auth.uid(), class_row_id);
  RETURN json_build_object('status', 'success', 'message', 'Class booked successfully!');

EXCEPTION WHEN unique_violation THEN
  RETURN json_build_object('status', 'error', 'message', 'Already booked.');
END;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_booking(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  affected_rows INT;
BEGIN
  -- Attempt to delete the booking for this user and class
  DELETE FROM public.bookings
  WHERE class_id = class_row_id
  AND user_id = auth.uid();
  
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  
  -- Check if anything was actually deleted
  IF affected_rows = 0 THEN
     RETURN json_build_object('status', 'error', 'message', 'Booking not found or could not be cancelled.');
  END IF;

  RETURN json_build_object('status', 'success', 'message', 'Booking cancelled successfully.');
END;
$function$;

CREATE OR REPLACE FUNCTION public.check_in_athlete(qr_payload text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  booking_record RECORD;
BEGIN
  -- 1. Validate the QR Code (Simple security check)
  -- You can change 'PITS_LOBBY_ACCESS' to whatever you print on the paper
  IF qr_payload != 'PITS_LOBBY_ACCESS' THEN
    RETURN json_build_object('status', 'error', 'message', 'Invalid QR Code. Please scan the one at reception.');
  END IF;

  -- 2. Find a relevant booking for THIS user at THIS time
  -- We look for a class starting between 30 mins ago and 30 mins from now
  SELECT b.id, c.start_time INTO booking_record
  FROM public.bookings b
  JOIN public.classes c ON b.class_id = c.id
  WHERE b.user_id = auth.uid()
  AND b.status = 'booked' -- Only check in if not already done
  AND c.start_time > (now() - interval '30 minutes')
  AND c.start_time < (now() + interval '30 minutes');

  -- 3. If no booking found
  IF booking_record.id IS NULL THEN
    RETURN json_build_object('status', 'error', 'message', 'No class found for right now. Did you book?');
  END IF;

  -- 4. Update Status
  UPDATE public.bookings
  SET status = 'attended'
  WHERE id = booking_record.id;

  RETURN json_build_object('status', 'success', 'message', 'Welcome to the Pits! You are checked in.');
END;
$function$;

CREATE OR REPLACE FUNCTION public.expire_monthly_memberships()
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  affected_rows INT := 0;
BEGIN
  -- THE ROLLING 31-DAY RULE
  -- This is the most robust way to ensure no athlete trains for free.
  -- It automatically handles anniversary dates, short months, and new users.
  
  UPDATE public.profiles
  SET is_solvent = false
  WHERE role::text = 'member'
  AND is_solvent = true
  -- 1. REGISTRATION GRACE PERIOD
  -- Give new athletes 3 days from their 'created_at' to report their first payment.
  -- If they haven't paid by the 4th day, they are locked.
  AND created_at < (CURRENT_DATE - INTERVAL '3 days')
  
  -- 2. CONTINUOUS SOLVENCY CHECK
  -- A member is marked "unpaid" (false) if they do not have an APPROVED payment 
  -- within a 31-day rolling window of TODAY.
  -- This covers:
  --   a) People who never paid (no rows exist in the payment table).
  --   b) People whose last payment has "expired" (over 31 days old).
  AND NOT EXISTS (
    SELECT 1 FROM public.payments pay
    WHERE pay.user_id = public.profiles.id
    AND pay.status = 'approved'
    AND pay.created_at >= (CURRENT_DATE - INTERVAL '31 days')
  );

  GET DIAGNOSTICS affected_rows = ROW_COUNT;

  RETURN json_build_object(
    'status', 'success', 
    'message', 'Processed expiry for ' || affected_rows || ' members.',
    'count', affected_rows,
    'timestamp', now()
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
BEGIN
  INSERT INTO public.profiles (id, full_name, role)
  VALUES (new.id, new.raw_user_meta_data->>'full_name', 'member');
  RETURN new;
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

CREATE OR REPLACE FUNCTION public.is_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = (SELECT auth.uid())::uuid
      AND role IN ('admin','manager')
  );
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

CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at := now();
  return new;
end;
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

create or replace view "public"."v_personal_records" as  SELECT pr.id,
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
   FROM (public.personal_records pr
     JOIN public.pr_movements m ON ((m.slug = pr.movement_slug)));

create or replace view "public"."v_personal_record_bests" as  WITH ranked AS (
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
            row_number() OVER (PARTITION BY v.user_id, v.movement_slug ORDER BY
                CASE
                    WHEN (v.record_type = 'time'::text) THEN v.value
                    ELSE NULL::numeric
                END,
                CASE
                    WHEN (v.record_type = ANY (ARRAY['weight'::text, 'reps'::text])) THEN v.value
                    ELSE NULL::numeric
                END DESC NULLS LAST, v.performed_at DESC, v.created_at DESC) AS rn
           FROM public.v_personal_records v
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
  WHERE (rn = 1);

grant delete on table "public"."bookings" to "anon";

grant insert on table "public"."bookings" to "anon";

grant references on table "public"."bookings" to "anon";

grant select on table "public"."bookings" to "anon";

grant trigger on table "public"."bookings" to "anon";

grant truncate on table "public"."bookings" to "anon";

grant update on table "public"."bookings" to "anon";

grant delete on table "public"."bookings" to "authenticated";

grant insert on table "public"."bookings" to "authenticated";

grant references on table "public"."bookings" to "authenticated";

grant select on table "public"."bookings" to "authenticated";

grant trigger on table "public"."bookings" to "authenticated";

grant truncate on table "public"."bookings" to "authenticated";

grant update on table "public"."bookings" to "authenticated";

grant delete on table "public"."bookings" to "service_role";

grant insert on table "public"."bookings" to "service_role";

grant references on table "public"."bookings" to "service_role";

grant select on table "public"."bookings" to "service_role";

grant trigger on table "public"."bookings" to "service_role";

grant truncate on table "public"."bookings" to "service_role";

grant update on table "public"."bookings" to "service_role";

grant delete on table "public"."box_settings" to "anon";

grant insert on table "public"."box_settings" to "anon";

grant references on table "public"."box_settings" to "anon";

grant select on table "public"."box_settings" to "anon";

grant trigger on table "public"."box_settings" to "anon";

grant truncate on table "public"."box_settings" to "anon";

grant update on table "public"."box_settings" to "anon";

grant delete on table "public"."box_settings" to "authenticated";

grant insert on table "public"."box_settings" to "authenticated";

grant references on table "public"."box_settings" to "authenticated";

grant select on table "public"."box_settings" to "authenticated";

grant trigger on table "public"."box_settings" to "authenticated";

grant truncate on table "public"."box_settings" to "authenticated";

grant update on table "public"."box_settings" to "authenticated";

grant delete on table "public"."box_settings" to "service_role";

grant insert on table "public"."box_settings" to "service_role";

grant references on table "public"."box_settings" to "service_role";

grant select on table "public"."box_settings" to "service_role";

grant trigger on table "public"."box_settings" to "service_role";

grant truncate on table "public"."box_settings" to "service_role";

grant update on table "public"."box_settings" to "service_role";

grant delete on table "public"."classes" to "anon";

grant insert on table "public"."classes" to "anon";

grant references on table "public"."classes" to "anon";

grant select on table "public"."classes" to "anon";

grant trigger on table "public"."classes" to "anon";

grant truncate on table "public"."classes" to "anon";

grant update on table "public"."classes" to "anon";

grant delete on table "public"."classes" to "authenticated";

grant insert on table "public"."classes" to "authenticated";

grant references on table "public"."classes" to "authenticated";

grant select on table "public"."classes" to "authenticated";

grant trigger on table "public"."classes" to "authenticated";

grant truncate on table "public"."classes" to "authenticated";

grant update on table "public"."classes" to "authenticated";

grant delete on table "public"."classes" to "service_role";

grant insert on table "public"."classes" to "service_role";

grant references on table "public"."classes" to "service_role";

grant select on table "public"."classes" to "service_role";

grant trigger on table "public"."classes" to "service_role";

grant truncate on table "public"."classes" to "service_role";

grant update on table "public"."classes" to "service_role";

grant delete on table "public"."coach_feedback" to "anon";

grant insert on table "public"."coach_feedback" to "anon";

grant references on table "public"."coach_feedback" to "anon";

grant select on table "public"."coach_feedback" to "anon";

grant trigger on table "public"."coach_feedback" to "anon";

grant truncate on table "public"."coach_feedback" to "anon";

grant update on table "public"."coach_feedback" to "anon";

grant delete on table "public"."coach_feedback" to "authenticated";

grant insert on table "public"."coach_feedback" to "authenticated";

grant references on table "public"."coach_feedback" to "authenticated";

grant select on table "public"."coach_feedback" to "authenticated";

grant trigger on table "public"."coach_feedback" to "authenticated";

grant truncate on table "public"."coach_feedback" to "authenticated";

grant update on table "public"."coach_feedback" to "authenticated";

grant delete on table "public"."coach_feedback" to "service_role";

grant insert on table "public"."coach_feedback" to "service_role";

grant references on table "public"."coach_feedback" to "service_role";

grant select on table "public"."coach_feedback" to "service_role";

grant trigger on table "public"."coach_feedback" to "service_role";

grant truncate on table "public"."coach_feedback" to "service_role";

grant update on table "public"."coach_feedback" to "service_role";

grant delete on table "public"."expenses" to "anon";

grant insert on table "public"."expenses" to "anon";

grant references on table "public"."expenses" to "anon";

grant select on table "public"."expenses" to "anon";

grant trigger on table "public"."expenses" to "anon";

grant truncate on table "public"."expenses" to "anon";

grant update on table "public"."expenses" to "anon";

grant delete on table "public"."expenses" to "authenticated";

grant insert on table "public"."expenses" to "authenticated";

grant references on table "public"."expenses" to "authenticated";

grant select on table "public"."expenses" to "authenticated";

grant trigger on table "public"."expenses" to "authenticated";

grant truncate on table "public"."expenses" to "authenticated";

grant update on table "public"."expenses" to "authenticated";

grant delete on table "public"."expenses" to "service_role";

grant insert on table "public"."expenses" to "service_role";

grant references on table "public"."expenses" to "service_role";

grant select on table "public"."expenses" to "service_role";

grant trigger on table "public"."expenses" to "service_role";

grant truncate on table "public"."expenses" to "service_role";

grant update on table "public"."expenses" to "service_role";

grant delete on table "public"."feedback" to "anon";

grant insert on table "public"."feedback" to "anon";

grant references on table "public"."feedback" to "anon";

grant select on table "public"."feedback" to "anon";

grant trigger on table "public"."feedback" to "anon";

grant truncate on table "public"."feedback" to "anon";

grant update on table "public"."feedback" to "anon";

grant delete on table "public"."feedback" to "authenticated";

grant insert on table "public"."feedback" to "authenticated";

grant references on table "public"."feedback" to "authenticated";

grant select on table "public"."feedback" to "authenticated";

grant trigger on table "public"."feedback" to "authenticated";

grant truncate on table "public"."feedback" to "authenticated";

grant update on table "public"."feedback" to "authenticated";

grant delete on table "public"."feedback" to "service_role";

grant insert on table "public"."feedback" to "service_role";

grant references on table "public"."feedback" to "service_role";

grant select on table "public"."feedback" to "service_role";

grant trigger on table "public"."feedback" to "service_role";

grant truncate on table "public"."feedback" to "service_role";

grant update on table "public"."feedback" to "service_role";

grant delete on table "public"."membership_plans" to "anon";

grant insert on table "public"."membership_plans" to "anon";

grant references on table "public"."membership_plans" to "anon";

grant select on table "public"."membership_plans" to "anon";

grant trigger on table "public"."membership_plans" to "anon";

grant truncate on table "public"."membership_plans" to "anon";

grant update on table "public"."membership_plans" to "anon";

grant delete on table "public"."membership_plans" to "authenticated";

grant insert on table "public"."membership_plans" to "authenticated";

grant references on table "public"."membership_plans" to "authenticated";

grant select on table "public"."membership_plans" to "authenticated";

grant trigger on table "public"."membership_plans" to "authenticated";

grant truncate on table "public"."membership_plans" to "authenticated";

grant update on table "public"."membership_plans" to "authenticated";

grant delete on table "public"."membership_plans" to "service_role";

grant insert on table "public"."membership_plans" to "service_role";

grant references on table "public"."membership_plans" to "service_role";

grant select on table "public"."membership_plans" to "service_role";

grant trigger on table "public"."membership_plans" to "service_role";

grant truncate on table "public"."membership_plans" to "service_role";

grant update on table "public"."membership_plans" to "service_role";

grant delete on table "public"."news" to "anon";

grant insert on table "public"."news" to "anon";

grant references on table "public"."news" to "anon";

grant select on table "public"."news" to "anon";

grant trigger on table "public"."news" to "anon";

grant truncate on table "public"."news" to "anon";

grant update on table "public"."news" to "anon";

grant delete on table "public"."news" to "authenticated";

grant insert on table "public"."news" to "authenticated";

grant references on table "public"."news" to "authenticated";

grant select on table "public"."news" to "authenticated";

grant trigger on table "public"."news" to "authenticated";

grant truncate on table "public"."news" to "authenticated";

grant update on table "public"."news" to "authenticated";

grant delete on table "public"."news" to "service_role";

grant insert on table "public"."news" to "service_role";

grant references on table "public"."news" to "service_role";

grant select on table "public"."news" to "service_role";

grant trigger on table "public"."news" to "service_role";

grant truncate on table "public"."news" to "service_role";

grant update on table "public"."news" to "service_role";

grant delete on table "public"."payment_methods" to "anon";

grant insert on table "public"."payment_methods" to "anon";

grant references on table "public"."payment_methods" to "anon";

grant select on table "public"."payment_methods" to "anon";

grant trigger on table "public"."payment_methods" to "anon";

grant truncate on table "public"."payment_methods" to "anon";

grant update on table "public"."payment_methods" to "anon";

grant delete on table "public"."payment_methods" to "authenticated";

grant insert on table "public"."payment_methods" to "authenticated";

grant references on table "public"."payment_methods" to "authenticated";

grant select on table "public"."payment_methods" to "authenticated";

grant trigger on table "public"."payment_methods" to "authenticated";

grant truncate on table "public"."payment_methods" to "authenticated";

grant update on table "public"."payment_methods" to "authenticated";

grant delete on table "public"."payment_methods" to "service_role";

grant insert on table "public"."payment_methods" to "service_role";

grant references on table "public"."payment_methods" to "service_role";

grant select on table "public"."payment_methods" to "service_role";

grant trigger on table "public"."payment_methods" to "service_role";

grant truncate on table "public"."payment_methods" to "service_role";

grant update on table "public"."payment_methods" to "service_role";

grant delete on table "public"."payments" to "anon";

grant insert on table "public"."payments" to "anon";

grant references on table "public"."payments" to "anon";

grant select on table "public"."payments" to "anon";

grant trigger on table "public"."payments" to "anon";

grant truncate on table "public"."payments" to "anon";

grant update on table "public"."payments" to "anon";

grant delete on table "public"."payments" to "authenticated";

grant insert on table "public"."payments" to "authenticated";

grant references on table "public"."payments" to "authenticated";

grant select on table "public"."payments" to "authenticated";

grant trigger on table "public"."payments" to "authenticated";

grant truncate on table "public"."payments" to "authenticated";

grant update on table "public"."payments" to "authenticated";

grant delete on table "public"."payments" to "service_role";

grant insert on table "public"."payments" to "service_role";

grant references on table "public"."payments" to "service_role";

grant select on table "public"."payments" to "service_role";

grant trigger on table "public"."payments" to "service_role";

grant truncate on table "public"."payments" to "service_role";

grant update on table "public"."payments" to "service_role";

grant delete on table "public"."personal_records" to "anon";

grant insert on table "public"."personal_records" to "anon";

grant references on table "public"."personal_records" to "anon";

grant select on table "public"."personal_records" to "anon";

grant trigger on table "public"."personal_records" to "anon";

grant truncate on table "public"."personal_records" to "anon";

grant update on table "public"."personal_records" to "anon";

grant delete on table "public"."personal_records" to "authenticated";

grant insert on table "public"."personal_records" to "authenticated";

grant references on table "public"."personal_records" to "authenticated";

grant select on table "public"."personal_records" to "authenticated";

grant trigger on table "public"."personal_records" to "authenticated";

grant truncate on table "public"."personal_records" to "authenticated";

grant update on table "public"."personal_records" to "authenticated";

grant delete on table "public"."personal_records" to "service_role";

grant insert on table "public"."personal_records" to "service_role";

grant references on table "public"."personal_records" to "service_role";

grant select on table "public"."personal_records" to "service_role";

grant trigger on table "public"."personal_records" to "service_role";

grant truncate on table "public"."personal_records" to "service_role";

grant update on table "public"."personal_records" to "service_role";

grant delete on table "public"."post_comments" to "anon";

grant insert on table "public"."post_comments" to "anon";

grant references on table "public"."post_comments" to "anon";

grant select on table "public"."post_comments" to "anon";

grant trigger on table "public"."post_comments" to "anon";

grant truncate on table "public"."post_comments" to "anon";

grant update on table "public"."post_comments" to "anon";

grant delete on table "public"."post_comments" to "authenticated";

grant insert on table "public"."post_comments" to "authenticated";

grant references on table "public"."post_comments" to "authenticated";

grant select on table "public"."post_comments" to "authenticated";

grant trigger on table "public"."post_comments" to "authenticated";

grant truncate on table "public"."post_comments" to "authenticated";

grant update on table "public"."post_comments" to "authenticated";

grant delete on table "public"."post_comments" to "service_role";

grant insert on table "public"."post_comments" to "service_role";

grant references on table "public"."post_comments" to "service_role";

grant select on table "public"."post_comments" to "service_role";

grant trigger on table "public"."post_comments" to "service_role";

grant truncate on table "public"."post_comments" to "service_role";

grant update on table "public"."post_comments" to "service_role";

grant delete on table "public"."post_likes" to "anon";

grant insert on table "public"."post_likes" to "anon";

grant references on table "public"."post_likes" to "anon";

grant select on table "public"."post_likes" to "anon";

grant trigger on table "public"."post_likes" to "anon";

grant truncate on table "public"."post_likes" to "anon";

grant update on table "public"."post_likes" to "anon";

grant delete on table "public"."post_likes" to "authenticated";

grant insert on table "public"."post_likes" to "authenticated";

grant references on table "public"."post_likes" to "authenticated";

grant select on table "public"."post_likes" to "authenticated";

grant trigger on table "public"."post_likes" to "authenticated";

grant truncate on table "public"."post_likes" to "authenticated";

grant update on table "public"."post_likes" to "authenticated";

grant delete on table "public"."post_likes" to "service_role";

grant insert on table "public"."post_likes" to "service_role";

grant references on table "public"."post_likes" to "service_role";

grant select on table "public"."post_likes" to "service_role";

grant trigger on table "public"."post_likes" to "service_role";

grant truncate on table "public"."post_likes" to "service_role";

grant update on table "public"."post_likes" to "service_role";

grant delete on table "public"."posts" to "anon";

grant insert on table "public"."posts" to "anon";

grant references on table "public"."posts" to "anon";

grant select on table "public"."posts" to "anon";

grant trigger on table "public"."posts" to "anon";

grant truncate on table "public"."posts" to "anon";

grant update on table "public"."posts" to "anon";

grant delete on table "public"."posts" to "authenticated";

grant insert on table "public"."posts" to "authenticated";

grant references on table "public"."posts" to "authenticated";

grant select on table "public"."posts" to "authenticated";

grant trigger on table "public"."posts" to "authenticated";

grant truncate on table "public"."posts" to "authenticated";

grant update on table "public"."posts" to "authenticated";

grant delete on table "public"."posts" to "service_role";

grant insert on table "public"."posts" to "service_role";

grant references on table "public"."posts" to "service_role";

grant select on table "public"."posts" to "service_role";

grant trigger on table "public"."posts" to "service_role";

grant truncate on table "public"."posts" to "service_role";

grant update on table "public"."posts" to "service_role";

grant delete on table "public"."pr_movements" to "anon";

grant insert on table "public"."pr_movements" to "anon";

grant references on table "public"."pr_movements" to "anon";

grant select on table "public"."pr_movements" to "anon";

grant trigger on table "public"."pr_movements" to "anon";

grant truncate on table "public"."pr_movements" to "anon";

grant update on table "public"."pr_movements" to "anon";

grant delete on table "public"."pr_movements" to "authenticated";

grant insert on table "public"."pr_movements" to "authenticated";

grant references on table "public"."pr_movements" to "authenticated";

grant select on table "public"."pr_movements" to "authenticated";

grant trigger on table "public"."pr_movements" to "authenticated";

grant truncate on table "public"."pr_movements" to "authenticated";

grant update on table "public"."pr_movements" to "authenticated";

grant delete on table "public"."pr_movements" to "service_role";

grant insert on table "public"."pr_movements" to "service_role";

grant references on table "public"."pr_movements" to "service_role";

grant select on table "public"."pr_movements" to "service_role";

grant trigger on table "public"."pr_movements" to "service_role";

grant truncate on table "public"."pr_movements" to "service_role";

grant update on table "public"."pr_movements" to "service_role";

grant delete on table "public"."profiles" to "anon";

grant insert on table "public"."profiles" to "anon";

grant references on table "public"."profiles" to "anon";

grant select on table "public"."profiles" to "anon";

grant trigger on table "public"."profiles" to "anon";

grant truncate on table "public"."profiles" to "anon";

grant update on table "public"."profiles" to "anon";

grant delete on table "public"."profiles" to "authenticated";

grant insert on table "public"."profiles" to "authenticated";

grant references on table "public"."profiles" to "authenticated";

grant select on table "public"."profiles" to "authenticated";

grant trigger on table "public"."profiles" to "authenticated";

grant truncate on table "public"."profiles" to "authenticated";

grant update on table "public"."profiles" to "authenticated";

grant delete on table "public"."profiles" to "service_role";

grant insert on table "public"."profiles" to "service_role";

grant references on table "public"."profiles" to "service_role";

grant select on table "public"."profiles" to "service_role";

grant trigger on table "public"."profiles" to "service_role";

grant truncate on table "public"."profiles" to "service_role";

grant update on table "public"."profiles" to "service_role";

grant delete on table "public"."wod_results" to "anon";

grant insert on table "public"."wod_results" to "anon";

grant references on table "public"."wod_results" to "anon";

grant select on table "public"."wod_results" to "anon";

grant trigger on table "public"."wod_results" to "anon";

grant truncate on table "public"."wod_results" to "anon";

grant update on table "public"."wod_results" to "anon";

grant delete on table "public"."wod_results" to "authenticated";

grant insert on table "public"."wod_results" to "authenticated";

grant references on table "public"."wod_results" to "authenticated";

grant select on table "public"."wod_results" to "authenticated";

grant trigger on table "public"."wod_results" to "authenticated";

grant truncate on table "public"."wod_results" to "authenticated";

grant update on table "public"."wod_results" to "authenticated";

grant delete on table "public"."wod_results" to "service_role";

grant insert on table "public"."wod_results" to "service_role";

grant references on table "public"."wod_results" to "service_role";

grant select on table "public"."wod_results" to "service_role";

grant trigger on table "public"."wod_results" to "service_role";

grant truncate on table "public"."wod_results" to "service_role";

grant update on table "public"."wod_results" to "service_role";

grant delete on table "public"."wods" to "anon";

grant insert on table "public"."wods" to "anon";

grant references on table "public"."wods" to "anon";

grant select on table "public"."wods" to "anon";

grant trigger on table "public"."wods" to "anon";

grant truncate on table "public"."wods" to "anon";

grant update on table "public"."wods" to "anon";

grant delete on table "public"."wods" to "authenticated";

grant insert on table "public"."wods" to "authenticated";

grant references on table "public"."wods" to "authenticated";

grant select on table "public"."wods" to "authenticated";

grant trigger on table "public"."wods" to "authenticated";

grant truncate on table "public"."wods" to "authenticated";

grant update on table "public"."wods" to "authenticated";

grant delete on table "public"."wods" to "service_role";

grant insert on table "public"."wods" to "service_role";

grant references on table "public"."wods" to "service_role";

grant select on table "public"."wods" to "service_role";

grant trigger on table "public"."wods" to "service_role";

grant truncate on table "public"."wods" to "service_role";

grant update on table "public"."wods" to "service_role";

create policy "Staff see all bookings"
  on "public"."bookings"
  as permissive
  for select
  to public
using (public.is_staff());

create policy "Users see own bookings"
  on "public"."bookings"
  as permissive
  for select
  to public
using ((auth.uid() = user_id));

create policy "Public view settings"
  on "public"."box_settings"
  as permissive
  for select
  to public
using (true);

create policy "Staff manage settings"
  on "public"."box_settings"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "Classes/WODs viewable by everyone"
  on "public"."classes"
  as permissive
  for select
  to public
using (true);

create policy "Staff can manage Classes"
  on "public"."classes"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "Athletes can insert own feedback"
  on "public"."coach_feedback"
  as permissive
  for insert
  to public
with check ((auth.uid() = user_id));

create policy "Athletes can view own feedback"
  on "public"."coach_feedback"
  as permissive
  for select
  to public
using ((auth.uid() = user_id));

create policy "Staff can view all feedback"
  on "public"."coach_feedback"
  as permissive
  for select
  to public
using ((EXISTS ( SELECT 1
   FROM public.profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = ANY (ARRAY['manager'::public.user_role, 'admin'::public.user_role]))))));

create policy "Staff can manage expenses"
  on "public"."expenses"
  as permissive
  for all
  to public
using ((EXISTS ( SELECT 1
   FROM public.profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = ANY (ARRAY['manager'::public.user_role, 'admin'::public.user_role]))))));

create policy "Staff read all feedback"
  on "public"."feedback"
  as permissive
  for select
  to public
using (public.is_staff());

create policy "Users can submit feedback"
  on "public"."feedback"
  as permissive
  for insert
  to public
with check ((auth.uid() = user_id));

create policy "Public view active plans"
  on "public"."membership_plans"
  as permissive
  for select
  to public
using ((is_active = true));

create policy "Staff manage plans"
  on "public"."membership_plans"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "Everyone reads active news"
  on "public"."news"
  as permissive
  for select
  to public
using ((is_active = true));

create policy "Staff manages news"
  on "public"."news"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "Public can view active payment methods"
  on "public"."payment_methods"
  as permissive
  for select
  to public
using ((is_active = true));

create policy "Staff can manage payment methods"
  on "public"."payment_methods"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "Staff can approve/reject payments"
  on "public"."payments"
  as permissive
  for update
  to public
using (public.is_staff());

create policy "Staff can update payments"
  on "public"."payments"
  as permissive
  for update
  to public
using (public.is_staff());

create policy "Staff see all payments"
  on "public"."payments"
  as permissive
  for select
  to public
using (true);

create policy "Users can upload payment proof"
  on "public"."payments"
  as permissive
  for insert
  to public
with check ((auth.uid() = user_id));

create policy "Users see own payments"
  on "public"."payments"
  as permissive
  for select
  to public
using ((auth.uid() = user_id));

create policy "personal_records_delete_own"
  on "public"."personal_records"
  as permissive
  for delete
  to authenticated
using ((auth.uid() = user_id));

create policy "personal_records_insert_own"
  on "public"."personal_records"
  as permissive
  for insert
  to authenticated
with check ((auth.uid() = user_id));

create policy "personal_records_select_own"
  on "public"."personal_records"
  as permissive
  for select
  to authenticated
using ((auth.uid() = user_id));

create policy "personal_records_update_own"
  on "public"."personal_records"
  as permissive
  for update
  to authenticated
using ((auth.uid() = user_id))
with check ((auth.uid() = user_id));

create policy "Anyone can view comments"
  on "public"."post_comments"
  as permissive
  for select
  to public
using (true);

create policy "Users can comment"
  on "public"."post_comments"
  as permissive
  for insert
  to public
with check ((auth.uid() = user_id));

create policy "Likes are viewable by everyone authenticated"
  on "public"."post_likes"
  as permissive
  for select
  to authenticated
using (true);

create policy "Users can delete their own likes"
  on "public"."post_likes"
  as permissive
  for delete
  to authenticated
using ((auth.uid() = user_id));

create policy "Users can insert their own likes"
  on "public"."post_likes"
  as permissive
  for insert
  to authenticated
with check ((auth.uid() = user_id));

create policy "Enable delete for users based on user_id"
  on "public"."posts"
  as permissive
  for delete
  to public
using ((( SELECT auth.uid() AS uid) = user_id));

create policy "Enable read access for all users"
  on "public"."posts"
  as permissive
  for select
  to public
using (true);

create policy "Users can create posts"
  on "public"."posts"
  as permissive
  for insert
  to public
with check ((auth.uid() = user_id));

create policy "Users can edit own posts"
  on "public"."posts"
  as permissive
  for update
  to public
using (true);

create policy "pr_movements_select"
  on "public"."pr_movements"
  as permissive
  for select
  to authenticated
using (true);

create policy "Enable read access for all admins"
  on "public"."profiles"
  as permissive
  for select
  to public
using (public.is_staff());

create policy "Public profiles are viewable by everyone"
  on "public"."profiles"
  as permissive
  for select
  to public
using (true);

create policy "Staff can update any profile (Solvency/Roles)"
  on "public"."profiles"
  as permissive
  for update
  to public
using (public.is_staff());

create policy "Staff can view all profiles"
  on "public"."profiles"
  as permissive
  for select
  to public
using (public.is_staff());

create policy "Users can update own profile"
  on "public"."profiles"
  as permissive
  for update
  to public
using ((auth.uid() = id));

create policy "profiles_insert_own"
  on "public"."profiles"
  as permissive
  for insert
  to authenticated
with check ((auth.uid() = id));

create policy "profiles_select_own"
  on "public"."profiles"
  as permissive
  for select
  to authenticated
using ((auth.uid() = id));

create policy "profiles_update_own"
  on "public"."profiles"
  as permissive
  for update
  to authenticated
using ((auth.uid() = id))
with check ((auth.uid() = id));

create policy "Everyone can view results"
  on "public"."wod_results"
  as permissive
  for select
  to public
using (true);

create policy "Users can manage own results"
  on "public"."wod_results"
  as permissive
  for all
  to public
using ((auth.uid() = user_id));

create policy "Staff can manage WODs"
  on "public"."wods"
  as permissive
  for all
  to public
using (public.is_staff());

create policy "WODs viewable by everyone"
  on "public"."wods"
  as permissive
  for select
  to public
using (true);

CREATE TRIGGER tr_personal_records_set_type BEFORE INSERT OR UPDATE OF movement_slug, unit, value ON public.personal_records FOR EACH ROW EXECUTE FUNCTION public.set_pr_record_type_and_unit();

CREATE TRIGGER tr_personal_records_updated_at BEFORE UPDATE ON public.personal_records FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER tr_post_comments_stats AFTER INSERT OR DELETE ON public.post_comments FOR EACH ROW EXECUTE FUNCTION public.update_post_stats();

CREATE TRIGGER on_post_like_change AFTER INSERT OR DELETE ON public.post_likes FOR EACH ROW EXECUTE FUNCTION public.handle_post_like_change();

CREATE TRIGGER tr_post_likes_stats AFTER INSERT OR DELETE ON public.post_likes FOR EACH ROW EXECUTE FUNCTION public.update_post_stats();

CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

create policy "Users can upload payment proofs"
  on "storage"."objects"
  as permissive
  for insert
  to authenticated
with check ((bucket_id = 'payment-proofs'::text));

create policy "Users view proofs"
  on "storage"."objects"
  as permissive
  for select
  to authenticated
using ((bucket_id = 'payment-proofs'::text));

create policy "avatars_auth_insert"
  on "storage"."objects"
  as permissive
  for insert
  to authenticated
with check ((bucket_id = 'avatars'::text));

create policy "avatars_auth_update"
  on "storage"."objects"
  as permissive
  for update
  to authenticated
using ((bucket_id = 'avatars'::text));

create policy "avatars_public_read"
  on "storage"."objects"
  as permissive
  for select
  to public
using ((bucket_id = 'avatars'::text));

create policy "payment_proofs_auth_insert"
  on "storage"."objects"
  as permissive
  for insert
  to authenticated
with check ((bucket_id = 'payment-proofs'::text));

create policy "payment_proofs_auth_update"
  on "storage"."objects"
  as permissive
  for update
  to authenticated
using ((bucket_id = 'payment-proofs'::text));

create policy "payment_proofs_public_read"
  on "storage"."objects"
  as permissive
  for select
  to public
using ((bucket_id = 'payment-proofs'::text));
