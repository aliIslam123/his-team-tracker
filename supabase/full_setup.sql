
-- ============================================================
-- FILE: supabase\migrations\0001_init.sql
-- ============================================================

-- HIS Team Tracker initial schema

create extension if not exists "uuid-ossp";

-- profiles
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text not null,
  role text not null check (role in ('admin','supervisor','team_member')) default 'team_member',
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- departments
create table if not exists public.departments (
  id uuid primary key default uuid_generate_v4(),
  name_ar text not null,
  name_en text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- staff_members
create table if not exists public.staff_members (
  id uuid primary key default uuid_generate_v4(),
  full_name text not null,
  job_type text not null check (job_type in ('Doctor','Specialist Doctor','Head Nurse','Nurse','Administration')),
  department_id uuid references public.departments(id) on delete set null,
  his_user_id text,
  legacy_status text,
  legacy_status_reviewed boolean not null default false,
  is_active boolean not null default true,
  registration_status text not null default 'not_started' check (registration_status in ('registered','pending','not_started','needs_followup')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  updated_by uuid references public.profiles(id)
);
create unique index if not exists staff_his_user_id_unique on public.staff_members(his_user_id) where his_user_id is not null;

-- interactions
create table if not exists public.interactions (
  id uuid primary key default uuid_generate_v4(),
  staff_member_id uuid not null references public.staff_members(id) on delete cascade,
  reporter_name text not null,
  reporter_phone text not null,
  recorded_by uuid references public.profiles(id),
  interaction_type text not null default 'visit',
  outcome text not null,
  reason_category text,
  reason_detail text,
  notes text,
  had_laptop boolean not null default false,
  had_internet boolean not null default false,
  explanation_provided boolean not null default false,
  explicit_refusal boolean not null default false,
  followup_scheduled boolean not null default false,
  eligible_points integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- interaction_support
create table if not exists public.interaction_support (
  id uuid primary key default uuid_generate_v4(),
  interaction_id uuid not null references public.interactions(id) on delete cascade,
  support_type text not null
);

-- follow_ups
create table if not exists public.follow_ups (
  id uuid primary key default uuid_generate_v4(),
  staff_member_id uuid not null references public.staff_members(id) on delete cascade,
  interaction_id uuid references public.interactions(id) on delete set null,
  assigned_to uuid references public.profiles(id),
  due_date date not null,
  notes text,
  priority text not null default 'medium' check (priority in ('low','medium','high')),
  status text not null default 'scheduled' check (status in ('pending','scheduled','in_progress','completed','cancelled','overdue')),
  outcome text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

-- escalation_drafts
create table if not exists public.escalation_drafts (
  id uuid primary key default uuid_generate_v4(),
  staff_member_id uuid not null references public.staff_members(id) on delete cascade,
  total_points integer not null default 0,
  status text not null default 'pending_review' check (status in ('draft','pending_review','approved','rejected','returned')),
  draft_text text,
  supervisor_notes text,
  created_at timestamptz not null default now(),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz
);

-- escalation_reviews
create table if not exists public.escalation_reviews (
  id uuid primary key default uuid_generate_v4(),
  escalation_draft_id uuid not null references public.escalation_drafts(id) on delete cascade,
  reviewer_id uuid references public.profiles(id),
  action text not null check (action in ('approve','reject','return')),
  notes text,
  created_at timestamptz not null default now()
);

-- notifications
create table if not exists public.notifications (
  id uuid primary key default uuid_generate_v4(),
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text,
  type text,
  link text,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

-- audit_logs
create table if not exists public.audit_logs (
  id uuid primary key default uuid_generate_v4(),
  actor_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  previous_values jsonb,
  new_values jsonb,
  reason text,
  created_at timestamptz not null default now()
);

-- import_jobs
create table if not exists public.import_jobs (
  id uuid primary key default uuid_generate_v4(),
  created_by uuid references public.profiles(id),
  file_name text,
  status text not null default 'pending',
  total_rows integer not null default 0,
  imported_count integer not null default 0,
  duplicate_count integer not null default 0,
  invalid_count integer not null default 0,
  review_count integer not null default 0,
  created_at timestamptz not null default now()
);

-- import_rows
create table if not exists public.import_rows (
  id uuid primary key default uuid_generate_v4(),
  import_job_id uuid not null references public.import_jobs(id) on delete cascade,
  raw_data jsonb,
  mapped_data jsonb,
  status text,
  matched_staff_id uuid references public.staff_members(id),
  resolution text,
  created_at timestamptz not null default now()
);

-- scoring_rules
create table if not exists public.scoring_rules (
  id uuid primary key default uuid_generate_v4(),
  key text not null unique,
  label_ar text not null,
  label_en text not null,
  points integer not null default 0,
  description_ar text,
  description_en text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- RLS
alter table public.profiles enable row level security;
alter table public.departments enable row level security;
alter table public.staff_members enable row level security;
alter table public.interactions enable row level security;
alter table public.interaction_support enable row level security;
alter table public.follow_ups enable row level security;
alter table public.escalation_drafts enable row level security;
alter table public.escalation_reviews enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_logs enable row level security;
alter table public.import_jobs enable row level security;
alter table public.import_rows enable row level security;
alter table public.scoring_rules enable row level security;

-- helper: is admin/supervisor
create or replace function public.current_role() returns text as $$
  select role from public.profiles where id = auth.uid();
$$ language sql stable security definer;

-- policies
-- profiles
create policy "profiles_select" on public.profiles for select using (auth.uid() is not null);
create policy "profiles_update_self" on public.profiles for update using (auth.uid() = id);
create policy "profiles_admin_all" on public.profiles for all using (public.current_role() = 'admin');

-- departments
create policy "departments_select" on public.departments for select using (auth.uid() is not null);
create policy "departments_admin_write" on public.departments for all using (public.current_role() = 'admin');

-- staff_members
create policy "staff_select" on public.staff_members for select using (auth.uid() is not null);
create policy "staff_insert" on public.staff_members for insert with check (auth.uid() is not null);
create policy "staff_update" on public.staff_members for update using (auth.uid() is not null);
create policy "staff_delete_admin" on public.staff_members for delete using (public.current_role() = 'admin');

-- interactions
create policy "interactions_select" on public.interactions for select using (auth.uid() is not null);
create policy "interactions_insert" on public.interactions for insert with check (auth.uid() is not null);
create policy "interactions_update" on public.interactions for update using (recorded_by = auth.uid() or public.current_role() in ('admin','supervisor'));

-- interaction_support
create policy "is_select" on public.interaction_support for select using (auth.uid() is not null);
create policy "is_insert" on public.interaction_support for insert with check (auth.uid() is not null);

-- follow_ups
create policy "fu_select" on public.follow_ups for select using (auth.uid() is not null);
create policy "fu_insert" on public.follow_ups for insert with check (auth.uid() is not null);
create policy "fu_update" on public.follow_ups for update using (auth.uid() is not null);

-- escalation_drafts
create policy "esc_select" on public.escalation_drafts for select using (auth.uid() is not null);
create policy "esc_insert" on public.escalation_drafts for insert with check (auth.uid() is not null);
create policy "esc_update_supervisor" on public.escalation_drafts for update using (public.current_role() in ('admin','supervisor'));

-- escalation_reviews
create policy "er_select" on public.escalation_reviews for select using (auth.uid() is not null);
create policy "er_insert_supervisor" on public.escalation_reviews for insert with check (public.current_role() in ('admin','supervisor'));

-- notifications
create policy "notif_select" on public.notifications for select using (recipient_id = auth.uid());
create policy "notif_update" on public.notifications for update using (recipient_id = auth.uid());
create policy "notif_insert" on public.notifications for insert with check (auth.uid() is not null);

-- audit_logs (immutable: select only; no update/delete)
create policy "audit_select" on public.audit_logs for select using (auth.uid() is not null);
create policy "audit_insert" on public.audit_logs for insert with check (auth.uid() is not null);

-- import_jobs
create policy "import_jobs_select" on public.import_jobs for select using (public.current_role() = 'admin');
create policy "import_jobs_insert" on public.import_jobs for insert with check (public.current_role() = 'admin');
create policy "import_jobs_update" on public.import_jobs for update using (public.current_role() = 'admin');

-- import_rows
create policy "import_rows_select" on public.import_rows for select using (public.current_role() = 'admin');
create policy "import_rows_insert" on public.import_rows for insert with check (public.current_role() = 'admin');

-- scoring_rules
create policy "sr_select" on public.scoring_rules for select using (auth.uid() is not null);
create policy "sr_admin" on public.scoring_rules for all using (public.current_role() = 'admin');

-- trigger to create profile on signup
create or replace function public.handle_new_user() returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, role)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name', new.email), 'team_member')
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- updated_at trigger
create or replace function public.touch_updated_at() returns trigger as $$
begin new.updated_at = now(); return new; end;
$$ language plpgsql;

create trigger staff_touch before update on public.staff_members for each row execute function public.touch_updated_at();
create trigger interactions_touch before update on public.interactions for each row execute function public.touch_updated_at();
create trigger profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();

-- manual score adjustments
alter table public.staff_members add column if not exists manual_score integer not null default 0;


-- ============================================================
-- FILE: supabase\migrations\0002_integration.sql
-- ============================================================

-- HIS Team Tracker — 0002: integration, security fixes and server-side evaluation logic.
-- Run AFTER 0001_init.sql and BEFORE seed.sql / seed_staff.sql.
-- Safe to re-run (idempotent).

-- ---------------------------------------------------------------------------
-- 1) Schema additions
-- ---------------------------------------------------------------------------
alter table public.staff_members add column if not exists manual_score integer not null default 0;
alter table public.staff_members add column if not exists needs_review boolean not null default false;

create index if not exists interactions_staff_idx on public.interactions (staff_member_id, created_at desc);
create index if not exists follow_ups_due_idx on public.follow_ups (status, due_date);
create index if not exists escalation_staff_idx on public.escalation_drafts (staff_member_id, status);
create index if not exists audit_entity_idx on public.audit_logs (entity_type, entity_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 2) Role helper (NULL-safe, avoids the reserved word "current_role")
-- ---------------------------------------------------------------------------
create or replace function public.app_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;

-- ---------------------------------------------------------------------------
-- 3) Security fixes to RLS
-- ---------------------------------------------------------------------------
-- (a) A user could previously update their own profile row INCLUDING the role column
--     (privilege escalation to admin). Users may now only change their own non-role fields.
drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id and role = public.app_role());

-- (b) Only admins/supervisors may edit staff records (scores are changed through SQL functions only).
drop policy if exists "staff_update" on public.staff_members;
create policy "staff_update" on public.staff_members for update
  using (public.app_role() in ('admin', 'supervisor'));

-- (c) Follow-ups: any signed-in team member may update, but not delete (no delete policy exists).
-- (d) Audit logs stay append-only: there is deliberately no update/delete policy.

-- ---------------------------------------------------------------------------
-- 4) Public (anonymous) functions used by the evaluation form
--    SECURITY DEFINER + strict validation: the form never gets direct table access.
-- ---------------------------------------------------------------------------

-- Search by name (Arabic-normalised) or HIS id. Returns at most 10 rows, only safe fields.
create or replace function public.search_staff(p_query text) returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(r), '[]'::json) from (
    select id, full_name, job_type, his_user_id
    from public.staff_members
    where is_active
      and length(trim(coalesce(p_query, ''))) >= 2
      and (
        translate(lower(full_name), 'أإآىةؤئ', 'ااايهوي')
          like '%' || translate(lower(replace(replace(trim(p_query), '%', ''), '_', '')), 'أإآىةؤئ', 'ااايهوي') || '%'
        or coalesce(his_user_id, '') ilike '%' || replace(replace(trim(p_query), '%', ''), '_', '') || '%'
      )
    order by full_name
    limit 10
  ) r;
$$;

-- Add a person from the public form (flagged needs_review so an admin can verify).
create or replace function public.add_staff_public(p_full_name text, p_job_type text, p_his_user_id text default null)
returns json
language plpgsql security definer set search_path = public as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_his text := nullif(trim(coalesce(p_his_user_id, '')), '');
  v_row public.staff_members%rowtype;
begin
  if length(v_name) < 3 then raise exception 'invalid_name'; end if;
  if p_job_type not in ('Doctor','Specialist Doctor','Head Nurse','Nurse','Administration') then
    raise exception 'invalid_job_type';
  end if;

  select * into v_row from public.staff_members
   where (v_his is not null and his_user_id = v_his)
      or translate(lower(full_name), 'أإآىةؤئ', 'ااايهوي') = translate(lower(v_name), 'أإآىةؤئ', 'ااايهوي')
   limit 1;

  if not found then
    insert into public.staff_members (full_name, job_type, his_user_id, is_active, registration_status, needs_review)
    values (v_name, p_job_type, v_his, true, 'not_started', true)
    returning * into v_row;

    insert into public.audit_logs (actor_id, action, entity_type, entity_id, new_values)
    values (auth.uid(), 'staff_added_from_form', 'staff_member', v_row.id, jsonb_build_object('full_name', v_name));
  end if;

  return json_build_object('id', v_row.id, 'full_name', v_row.full_name, 'job_type', v_row.job_type, 'his_user_id', v_row.his_user_id);
end;
$$;

-- Aggregate counts only (no personal data) for the form's summary block.
create or replace function public.public_stats() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'total',      count(*) filter (where is_active),
    'registered', count(*) filter (where is_active and registration_status = 'registered'),
    'pending',    count(*) filter (where is_active and registration_status <> 'registered'),
    'review',     count(*) filter (where is_active and manual_score <= -3)
  ) from public.staff_members;
$$;

-- The evaluation itself. Points are computed HERE, so a client can never forge a score.
-- Also: updates registration status, schedules the follow-up, writes the audit trail and,
-- when the net score reaches -3 (see ESCALATION_THRESHOLD in src/lib/evaluation.ts),
-- opens an escalation draft and notifies every admin/supervisor.
create or replace function public.submit_evaluation(
  p_staff_id uuid,
  p_reporter_name text,
  p_reporter_phone text,
  p_result text,
  p_notes text default null,
  p_followup_date date default null,
  p_followup_note text default null
) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_phone text := regexp_replace(coalesce(p_reporter_phone, ''), '\s', '', 'g');
  v_name text := trim(coalesce(p_reporter_name, ''));
  v_points int;
  v_staff public.staff_members%rowtype;
  v_score int;
  v_eval_id uuid;
  v_escalated boolean := false;
  v_esc_id uuid;
begin
  if length(v_name) < 2 then raise exception 'invalid_reporter_name'; end if;
  if v_phone !~ '^01[0125][0-9]{8}$' then raise exception 'invalid_phone'; end if;

  v_points := case
    when p_result in ('registered','cooperated','accepted_training','completed_steps') then 1
    when p_result in ('refused','busy_refused','postponed','refused_assistance','left_incomplete') then -1
    when p_result in ('busy_medical','emergency','not_available','system_problem','requested_appointment','admin_delay','other') then 0
    else null end;
  if v_points is null then raise exception 'invalid_result'; end if;

  select * into v_staff from public.staff_members where id = p_staff_id and is_active for update;
  if not found then raise exception 'staff_not_found'; end if;

  insert into public.interactions (
    staff_member_id, reporter_name, reporter_phone, recorded_by, interaction_type,
    outcome, notes, followup_scheduled, eligible_points
  ) values (
    p_staff_id, v_name, v_phone, auth.uid(), 'evaluation',
    p_result, nullif(trim(coalesce(p_notes, '')), ''), p_followup_date is not null, v_points
  ) returning id into v_eval_id;

  update public.staff_members set
    manual_score = manual_score + v_points,
    registration_status = case
      when p_result = 'registered' then 'registered'
      when registration_status = 'registered' then 'registered'
      when p_followup_date is not null then 'needs_followup'
      when registration_status = 'not_started' then 'pending'
      else registration_status end
  where id = p_staff_id
  returning manual_score into v_score;

  if p_followup_date is not null then
    insert into public.follow_ups (staff_member_id, interaction_id, due_date, notes, priority, status, created_by)
    values (p_staff_id, v_eval_id, p_followup_date, nullif(trim(coalesce(p_followup_note, '')), ''), 'medium', 'scheduled', auth.uid());
  end if;

  insert into public.audit_logs (actor_id, action, entity_type, entity_id, new_values)
  values (auth.uid(), 'evaluation', 'staff_member', p_staff_id,
          jsonb_build_object('result', p_result, 'points', v_points, 'evaluator', v_name,
                             'notes', nullif(trim(coalesce(p_notes, '')), '')));

  if v_score <= -3 and not exists (
    select 1 from public.escalation_drafts
     where staff_member_id = p_staff_id and status in ('draft', 'pending_review', 'returned')
  ) then
    insert into public.escalation_drafts (staff_member_id, total_points, status, draft_text)
    values (p_staff_id, v_score, 'pending_review', '')
    returning id into v_esc_id;
    v_escalated := true;

    insert into public.notifications (recipient_id, title, body, type, link)
    select id, 'Escalation needs review / تصعيد بانتظار المراجعة',
           v_staff.full_name || ' (' || v_score || ')', 'escalation', '/escalations/' || v_esc_id
      from public.profiles where role in ('admin', 'supervisor');
  end if;

  return json_build_object('points', v_points, 'new_score', v_score, 'escalated', v_escalated);
end;
$$;

-- Reset a score WITHOUT deleting history (the old UI deleted audit rows, which RLS also blocked).
create or replace function public.reset_staff_score(p_staff_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_prev int;
begin
  if coalesce(public.app_role(), '') not in ('admin', 'supervisor') then raise exception 'not_allowed'; end if;
  select manual_score into v_prev from public.staff_members where id = p_staff_id for update;
  if not found then raise exception 'staff_not_found'; end if;
  update public.staff_members set manual_score = 0 where id = p_staff_id;
  insert into public.audit_logs (actor_id, action, entity_type, entity_id, previous_values, new_values, reason)
  values (auth.uid(), 'score_reset', 'staff_member', p_staff_id,
          jsonb_build_object('manual_score', v_prev), jsonb_build_object('manual_score', 0), p_reason);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5) Function privileges
-- ---------------------------------------------------------------------------
revoke all on function public.search_staff(text) from public;
revoke all on function public.add_staff_public(text, text, text) from public;
revoke all on function public.public_stats() from public;
revoke all on function public.submit_evaluation(uuid, text, text, text, text, date, text) from public;
revoke all on function public.reset_staff_score(uuid, text) from public;

grant execute on function public.search_staff(text) to anon, authenticated;
grant execute on function public.add_staff_public(text, text, text) to anon, authenticated;
grant execute on function public.public_stats() to anon, authenticated;
grant execute on function public.submit_evaluation(uuid, text, text, text, text, date, text) to anon, authenticated;
grant execute on function public.reset_staff_score(uuid, text) to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0004_bed_followups.sql
-- ============================================================

-- HIS Team Tracker — 0004: bed follow-up board (replaces the Google/Excel "follow up" sheet).
-- Run AFTER 0001_init.sql and 0002_integration.sql.
-- Safe to re-run (idempotent).

-- One row per bed. The list of tasks (diagnosis, vitals, ...) and which group they belong to
-- (doctors / nurses) lives in src/lib/beds.ts, NOT here: `tasks` is a free jsonb map of
-- { task_key: true|false }, so adding / renaming / moving a task never needs a migration.
create table if not exists public.bed_followups (
  id uuid primary key default uuid_generate_v4(),
  location text not null default '',          -- "Hall 1", "Room 4", ...
  bed_no integer not null check (bed_no > 0),
  owner_name text not null default '',        -- team member responsible for following this bed up
  patient_name text not null default '',
  notes text not null default '',
  dr_edit_date date,                          -- last date a doctor edited the patient file in the HIS
  nurse_edit_date date,                       -- last date a nurse edited the patient file in the HIS
  tasks jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  updated_by uuid references public.profiles(id),
  constraint bed_followups_location_bed_unique unique (location, bed_no),
  constraint bed_followups_tasks_is_object check (jsonb_typeof(tasks) = 'object')
);

create index if not exists bed_followups_owner_idx on public.bed_followups (owner_name);

drop trigger if exists bed_followups_touch on public.bed_followups;
create trigger bed_followups_touch before update on public.bed_followups
  for each row execute function public.touch_updated_at();

-- RLS: every signed-in team member can read and tick things off (that is the whole point);
-- only admin/supervisor can delete a bed row.
alter table public.bed_followups enable row level security;

drop policy if exists "bed_select" on public.bed_followups;
drop policy if exists "bed_insert" on public.bed_followups;
drop policy if exists "bed_update" on public.bed_followups;
drop policy if exists "bed_delete" on public.bed_followups;

create policy "bed_select" on public.bed_followups for select using (auth.uid() is not null);
create policy "bed_insert" on public.bed_followups for insert with check (auth.uid() is not null);
create policy "bed_update" on public.bed_followups for update using (auth.uid() is not null);
create policy "bed_delete" on public.bed_followups for delete using (public.app_role() in ('admin', 'supervisor'));

-- Atomic tick / untick. Two people ticking different tasks on the same bed at the same moment must
-- not overwrite each other, so the merge happens inside one UPDATE (a plain read-modify-write from
-- the browser could lose a tick). SECURITY INVOKER: RLS above still applies to the caller.
create or replace function public.patch_bed_tasks(p_bed_id uuid, p_patch jsonb) returns void
language plpgsql security invoker set search_path = public as $$
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then raise exception 'invalid_tasks'; end if;
  if exists (select 1 from jsonb_each(p_patch) e where jsonb_typeof(e.value) <> 'boolean') then raise exception 'invalid_tasks'; end if;
  if exists (select 1 from jsonb_object_keys(p_patch) k where k !~ '^[a-z_]{1,32}$') then raise exception 'invalid_tasks'; end if;

  update public.bed_followups
     set tasks = tasks || p_patch,
         updated_by = auth.uid()
   where id = p_bed_id;

  if not found then raise exception 'bed_not_found'; end if;
end;
$$;

revoke all on function public.patch_bed_tasks(uuid, jsonb) from public;
grant execute on function public.patch_bed_tasks(uuid, jsonb) to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0005_hospitals.sql
-- ============================================================

-- HIS Team Tracker — 0005: multi-hospital + admin-managed accounts + hospital-scoped RLS.
-- Run AFTER 0001_init.sql, 0002_integration.sql, 0003_clear_evaluations.sql and 0004_bed_followups.sql.
-- Safe to re-run (idempotent).
--
-- Design:
--  * public.hospitals (name, slug, is_active) — the existing single-hospital data is migrated into
--    the first row "عين شمس" (slug: ain-shams).
--  * Every data table gets hospital_id. Members can only ever touch rows of their own hospital,
--    enforced here by RLS (not just the UI).
--  * Roles become: super_admin (all hospitals, hospital_id NULL) · hospital_admin · supervisor · member.
--    The old 'admin' role maps to super_admin, 'team_member' maps to 'member'.
--  * Accounts are created ONLY by an admin through the service-role API (Route Handler).
--    There is deliberately no INSERT policy on profiles, so self-signup cannot create one.
--  * The old anon functions (search_staff, add_staff_public, submit_evaluation, public_stats) are
--    revoked; new slug-scoped variants (*_h) serve the public form at /h/<slug>/.

-- ---------------------------------------------------------------------------
-- 1) hospitals
-- ---------------------------------------------------------------------------
create table if not exists public.hospitals (
  id uuid primary key default uuid_generate_v4(),
  name text not null,
  slug text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.hospitals drop constraint if exists hospitals_slug_check;
alter table public.hospitals add constraint hospitals_slug_check
  check (slug ~ '^[a-z0-9][a-z0-9-]{1,48}$');

-- The existing (single-hospital) data lives here from now on.
insert into public.hospitals (name, slug, is_active)
values ('عين شمس', 'ain-shams', true)
on conflict (slug) do nothing;

drop trigger if exists hospitals_touch on public.hospitals;
create trigger hospitals_touch before update on public.hospitals
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- 2) profiles: username, hospital, permissions, forced password change
-- ---------------------------------------------------------------------------
alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists hospital_id uuid references public.hospitals(id) on delete set null;
alter table public.profiles add column if not exists permissions jsonb not null default '{}'::jsonb;
alter table public.profiles add column if not exists must_change_password boolean not null default false;
alter table public.profiles add column if not exists is_active boolean not null default true;
alter table public.profiles add column if not exists job_title text;

alter table public.profiles drop constraint if exists profiles_role_check;
-- migrate old role names BEFORE re-adding the check
update public.profiles set role = 'super_admin' where role = 'admin';
update public.profiles set role = 'member' where role = 'team_member';
alter table public.profiles add constraint profiles_role_check
  check (role in ('super_admin','hospital_admin','supervisor','member'));

alter table public.profiles drop constraint if exists profiles_username_check;
alter table public.profiles add constraint profiles_username_check
  check (username is null or username ~ '^[a-z0-9][a-z0-9._-]{2,31}$');

create unique index if not exists profiles_username_unique on public.profiles (lower(username)) where username is not null;

-- every pre-existing non-super account belongs to the first hospital
update public.profiles p
   set hospital_id = h.id
  from public.hospitals h
 where h.slug = 'ain-shams'
   and p.hospital_id is null
   and p.role <> 'super_admin';

-- ---------------------------------------------------------------------------
-- 3) hospital_id on every data table (+ backfill + index)
-- ---------------------------------------------------------------------------
alter table public.staff_members      add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.interactions       add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.interaction_support add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.follow_ups         add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.escalation_drafts  add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.escalation_reviews add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.notifications      add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.audit_logs         add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.import_jobs        add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.import_rows        add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;
alter table public.bed_followups      add column if not exists hospital_id uuid references public.hospitals(id) on delete cascade;

do $$
declare
  v_first uuid;
begin
  select id into v_first from public.hospitals where slug = 'ain-shams';

  update public.staff_members       set hospital_id = v_first where hospital_id is null;
  update public.interactions i      set hospital_id = s.hospital_id
    from public.staff_members s where i.staff_member_id = s.id and i.hospital_id is null;
  update public.interaction_support isup set hospital_id = i.hospital_id
    from public.interactions i where isup.interaction_id = i.id and isup.hospital_id is null;
  update public.follow_ups f        set hospital_id = s.hospital_id
    from public.staff_members s where f.staff_member_id = s.id and f.hospital_id is null;
  update public.escalation_drafts e set hospital_id = s.hospital_id
    from public.staff_members s where e.staff_member_id = s.id and e.hospital_id is null;
  update public.escalation_reviews r set hospital_id = d.hospital_id
    from public.escalation_drafts d where r.escalation_draft_id = d.id and r.hospital_id is null;
  update public.notifications n     set hospital_id = p.hospital_id
    from public.profiles p where n.recipient_id = p.id and n.hospital_id is null;
  update public.audit_logs          set hospital_id = v_first where hospital_id is null;
  update public.import_jobs j       set hospital_id = coalesce(p.hospital_id, v_first)
    from public.profiles p where j.created_by = p.id and j.hospital_id is null;
  update public.import_rows r       set hospital_id = j.hospital_id
    from public.import_jobs j where r.import_job_id = j.id and r.hospital_id is null;
  update public.bed_followups       set hospital_id = v_first where hospital_id is null;
end $$;

create index if not exists staff_members_hospital_idx      on public.staff_members (hospital_id);
create index if not exists interactions_hospital_idx       on public.interactions (hospital_id, created_at desc);
create index if not exists interaction_support_hospital_idx on public.interaction_support (hospital_id);
create index if not exists follow_ups_hospital_idx         on public.follow_ups (hospital_id);
create index if not exists escalation_drafts_hospital_idx  on public.escalation_drafts (hospital_id);
create index if not exists escalation_reviews_hospital_idx on public.escalation_reviews (hospital_id);
create index if not exists notifications_hospital_idx      on public.notifications (hospital_id);
create index if not exists audit_logs_hospital_idx         on public.audit_logs (hospital_id, created_at desc);
create index if not exists import_jobs_hospital_idx        on public.import_jobs (hospital_id);
create index if not exists import_rows_hospital_idx        on public.import_rows (hospital_id);
create index if not exists bed_followups_hospital_idx      on public.bed_followups (hospital_id);

-- ---------------------------------------------------------------------------
-- 4) helpers
-- ---------------------------------------------------------------------------
create or replace function public.app_hospital_id() returns uuid
language sql stable security definer set search_path = public as $$
  select hospital_id from public.profiles where id = auth.uid();
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role from public.profiles where id = auth.uid()), '') = 'super_admin';
$$;

-- hospital of a public-form slug; NULL when the slug is unknown or the hospital is off
create or replace function public.hospital_for_slug(p_slug text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.hospitals
   where slug = lower(trim(coalesce(p_slug, ''))) and is_active;
$$;

-- ---------------------------------------------------------------------------
-- 5) profile trigger: created by the service-role API only
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user() returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, role, username, hospital_id, must_change_password)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', new.email),
    case when new.raw_user_meta_data->>'role' in ('super_admin','hospital_admin','supervisor','member')
         then new.raw_user_meta_data->>'role' else 'member' end,
    nullif(trim(coalesce(new.raw_user_meta_data->>'username', '')), ''),
    case when coalesce(new.raw_user_meta_data->>'hospital_id', '') ~ '^[0-9a-fA-F-]{36}$'
         then (new.raw_user_meta_data->>'hospital_id')::uuid else null end,
    coalesce((new.raw_user_meta_data->>'must_change_password')::boolean, false)
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Nobody (except super_admin / service role) may change role, hospital, username,
-- permissions or active flag from the client — this is the DB half of "المستخدم
-- مايقدرش يغيّر دوره أو مستشفاه أو صلاحياته بنفسه".
create or replace function public.protect_profile_columns() returns trigger as $$
declare
  v_actor_role text;
begin
  if auth.uid() is null then return new; end if; -- service role / SQL editor
  select role into v_actor_role from public.profiles where id = auth.uid();
  if v_actor_role = 'super_admin' then return new; end if;

  if new.role is distinct from old.role
     or new.hospital_id is distinct from old.hospital_id
     or new.permissions is distinct from old.permissions
     or new.username is distinct from old.username
     or new.is_active is distinct from old.is_active
     or new.job_title is distinct from old.job_title then
    raise exception 'protected_column';
  end if;

  -- must_change_password may only be CLEARED (true -> false) by the user, after a real password change
  if new.must_change_password is distinct from old.must_change_password
     and not (coalesce(old.must_change_password, false) and not coalesce(new.must_change_password, false)) then
    raise exception 'protected_column';
  end if;

  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists profiles_protect on public.profiles;
create trigger profiles_protect before update on public.profiles
  for each row execute function public.protect_profile_columns();

-- ---------------------------------------------------------------------------
-- 6) RLS: drop every existing policy on the managed tables, then recreate scoped
-- ---------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in
    select schemaname, tablename, policyname from pg_policies
     where schemaname = 'public'
       and tablename in ('hospitals','profiles','departments','staff_members','interactions',
                         'interaction_support','follow_ups','escalation_drafts','escalation_reviews',
                         'notifications','audit_logs','import_jobs','import_rows','scoring_rules','bed_followups')
  loop
    execute format('drop policy if exists %I on %I.%I', r.policyname, r.schemaname, r.tablename);
  end loop;
end $$;

alter table public.hospitals enable row level security;

-- hospitals: a member reads ONLY their own hospital row; super_admin sees/edits everything
create policy "hospitals_select" on public.hospitals for select
  using (auth.uid() is not null and (public.is_super_admin() or id = public.app_hospital_id()));
create policy "hospitals_super_admin_all" on public.hospitals for all
  using (public.is_super_admin()) with check (public.is_super_admin());

-- profiles: see yourself + your hospital's colleagues (names); super_admin sees all.
-- NO insert policy on purpose: accounts are created via the service-role API only.
create policy "profiles_select" on public.profiles for select
  using (auth.uid() = id or public.is_super_admin()
         or (hospital_id is not null and hospital_id = public.app_hospital_id()));
create policy "profiles_update_self" on public.profiles for update
  using (auth.uid() = id) with check (auth.uid() = id and role = public.app_role());
create policy "profiles_super_admin_all" on public.profiles for all
  using (public.is_super_admin()) with check (public.is_super_admin());

-- departments stay global (generic, non-sensitive labels)
create policy "departments_select" on public.departments for select using (auth.uid() is not null);
create policy "departments_admin_write" on public.departments for all
  using (public.app_role() in ('super_admin','hospital_admin'))
  with check (public.app_role() in ('super_admin','hospital_admin'));

-- staff_members (قائمة الأسماء) — per hospital
create policy "staff_select" on public.staff_members for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "staff_insert" on public.staff_members for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "staff_update" on public.staff_members for update
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "staff_delete_admin" on public.staff_members for delete
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() = 'hospital_admin')));

-- interactions (التقييمات) — per hospital
create policy "interactions_select" on public.interactions for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "interactions_insert" on public.interactions for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "interactions_update" on public.interactions for update
  using (auth.uid() is not null and (recorded_by = auth.uid() or public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

create policy "is_select" on public.interaction_support for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "is_insert" on public.interaction_support for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

-- follow_ups — per hospital
create policy "fu_select" on public.follow_ups for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "fu_insert" on public.follow_ups for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "fu_update" on public.follow_ups for update
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

-- escalation_drafts — per hospital; review is supervisor+
create policy "esc_select" on public.escalation_drafts for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "esc_insert" on public.escalation_drafts for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "esc_update_supervisor" on public.escalation_drafts for update
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

create policy "er_select" on public.escalation_reviews for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "er_insert_supervisor" on public.escalation_reviews for insert
  with check (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

-- notifications: private to the recipient
create policy "notif_select" on public.notifications for select using (recipient_id = auth.uid());
create policy "notif_update" on public.notifications for update using (recipient_id = auth.uid());
create policy "notif_insert" on public.notifications for insert with check (auth.uid() is not null);

-- audit_logs: append-only; supervisors+ read their hospital's log
create policy "audit_insert" on public.audit_logs for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id() or hospital_id is null));
create policy "audit_select" on public.audit_logs for select
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

-- import jobs — supervisor+ of the hospital
create policy "import_jobs_select" on public.import_jobs for select
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));
create policy "import_jobs_insert" on public.import_jobs for insert
  with check (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));
create policy "import_jobs_update" on public.import_jobs for update
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));
create policy "import_rows_select" on public.import_rows for select
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));
create policy "import_rows_insert" on public.import_rows for insert
  with check (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

create policy "sr_select" on public.scoring_rules for select using (auth.uid() is not null);
create policy "sr_admin" on public.scoring_rules for all
  using (public.app_role() in ('super_admin','hospital_admin'))
  with check (public.app_role() in ('super_admin','hospital_admin'));

-- bed_followups — per hospital (ownership enforcement arrives in migration 0007)
create policy "bed_select" on public.bed_followups for select
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "bed_insert" on public.bed_followups for insert
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "bed_update" on public.bed_followups for update
  using (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));
create policy "bed_delete" on public.bed_followups for delete
  using (auth.uid() is not null and (public.is_super_admin()
         or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

-- ---------------------------------------------------------------------------
-- 7) server-side evaluation logic: keep, but scope to the caller's hospital
-- ---------------------------------------------------------------------------
create or replace function public.reset_staff_score(p_staff_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_prev int;
begin
  if not exists (
    select 1
      from public.staff_members s
      join public.profiles p on p.id = auth.uid()
     where s.id = p_staff_id
       and (p.role = 'super_admin'
            or (s.hospital_id = p.hospital_id and p.role in ('hospital_admin','supervisor')))
  ) then raise exception 'not_allowed'; end if;

  select manual_score into v_prev from public.staff_members where id = p_staff_id for update;
  if not found then raise exception 'staff_not_found'; end if;

  update public.staff_members set manual_score = 0 where id = p_staff_id;
  insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, previous_values, new_values, reason)
  select auth.uid(), s.hospital_id, 'score_reset', 'staff_member', p_staff_id,
         jsonb_build_object('manual_score', v_prev), jsonb_build_object('manual_score', 0), p_reason
    from public.staff_members s where s.id = p_staff_id;
end;
$$;

create or replace function public.clear_staff_evaluations(p_staff_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_prev int;
begin
  if not exists (
    select 1
      from public.staff_members s
      join public.profiles p on p.id = auth.uid()
     where s.id = p_staff_id
       and (p.role = 'super_admin'
            or (s.hospital_id = p.hospital_id and p.role in ('hospital_admin','supervisor')))
  ) then raise exception 'not_allowed'; end if;

  select manual_score into v_prev from public.staff_members where id = p_staff_id for update;
  if not found then raise exception 'staff_not_found'; end if;

  delete from public.interactions
   where staff_member_id = p_staff_id
     and interaction_type = 'evaluation';

  update public.staff_members set manual_score = 0 where id = p_staff_id;

  insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, previous_values, new_values, reason)
  select auth.uid(), s.hospital_id, 'evaluations_cleared', 'staff_member', p_staff_id,
         jsonb_build_object('manual_score', v_prev), jsonb_build_object('manual_score', 0), p_reason
    from public.staff_members s where s.id = p_staff_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8) public form: old anon functions are closed, new slug-scoped ones open
-- ---------------------------------------------------------------------------
revoke all on function public.search_staff(text) from public, anon, authenticated;
revoke all on function public.add_staff_public(text, text, text) from public, anon, authenticated;
revoke all on function public.public_stats() from public, anon, authenticated;
revoke all on function public.submit_evaluation(uuid, text, text, text, text, date, text) from public, anon, authenticated;
revoke all on function public.reset_staff_score(uuid, text) from public;
revoke all on function public.clear_staff_evaluations(uuid, text) from public;
revoke all on function public.patch_bed_tasks(uuid, jsonb) from public;

grant execute on function public.reset_staff_score(uuid, text) to authenticated;
grant execute on function public.clear_staff_evaluations(uuid, text) to authenticated;
grant execute on function public.patch_bed_tasks(uuid, jsonb) to authenticated;

-- Search the staff directory of ONE hospital by its public slug (max 10 rows, safe fields only).
create or replace function public.search_staff_h(p_slug text, p_query text) returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(r), '[]'::json) from (
    select s.id, s.full_name, s.job_type, s.his_user_id
      from public.staff_members s
     where s.hospital_id = public.hospital_for_slug(p_slug)
       and s.is_active
       and length(trim(coalesce(p_query, ''))) >= 2
       and (
         translate(lower(s.full_name), 'أإآىةؤئ', 'ااايهوي')
           like '%' || translate(lower(replace(replace(trim(p_query), '%', ''), '_', '')), 'أإآىةؤئ', 'ااايهوي') || '%'
         or coalesce(s.his_user_id, '') ilike '%' || replace(replace(trim(p_query), '%', ''), '_', '') || '%'
       )
     order by s.full_name
     limit 10
  ) r;
$$;

-- Aggregate counts only, for one hospital's public form summary block.
create or replace function public.public_stats_h(p_slug text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'total',      count(*) filter (where is_active),
    'registered', count(*) filter (where is_active and registration_status = 'registered'),
    'pending',    count(*) filter (where is_active and registration_status <> 'registered'),
    'review',     count(*) filter (where is_active and manual_score <= -3)
  ) from public.staff_members
   where hospital_id = public.hospital_for_slug(p_slug);
$$;

-- Add a person from the public form (flagged needs_review so an admin can verify).
create or replace function public.add_staff_public_h(
  p_slug text, p_full_name text, p_job_type text, p_his_user_id text default null
) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_hospital uuid := public.hospital_for_slug(p_slug);
  v_name text := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_his text := nullif(trim(coalesce(p_his_user_id, '')), '');
  v_row public.staff_members%rowtype;
begin
  if v_hospital is null then raise exception 'invalid_hospital'; end if;
  if length(v_name) < 3 then raise exception 'invalid_name'; end if;
  if p_job_type not in ('Doctor','Specialist Doctor','Head Nurse','Nurse','Administration') then
    raise exception 'invalid_job_type';
  end if;

  select * into v_row from public.staff_members
   where hospital_id = v_hospital
     and ((v_his is not null and his_user_id = v_his)
          or translate(lower(full_name), 'أإآىةؤئ', 'ااايهوي') = translate(lower(v_name), 'أإآىةؤئ', 'ااايهوي'))
   limit 1;

  if not found then
    insert into public.staff_members (hospital_id, full_name, job_type, his_user_id, is_active, registration_status, needs_review)
    values (v_hospital, v_name, p_job_type, v_his, true, 'not_started', true)
    returning * into v_row;

    insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, new_values)
    values (auth.uid(), v_hospital, 'staff_added_from_form', 'staff_member', v_row.id, jsonb_build_object('full_name', v_name));
  end if;

  return json_build_object('id', v_row.id, 'full_name', v_row.full_name, 'job_type', v_row.job_type, 'his_user_id', v_row.his_user_id);
end;
$$;

-- The evaluation itself for ONE hospital: points are computed HERE (never in the browser),
-- registration status / follow-up / audit / escalation / notifications all scoped to that hospital.
create or replace function public.submit_evaluation_h(
  p_slug text, p_staff_id uuid, p_reporter_name text, p_reporter_phone text,
  p_result text, p_notes text default null,
  p_followup_date date default null, p_followup_note text default null
) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_hospital uuid := public.hospital_for_slug(p_slug);
  v_phone text := regexp_replace(coalesce(p_reporter_phone, ''), '\s', '', 'g');
  v_name text := trim(coalesce(p_reporter_name, ''));
  v_points int;
  v_staff public.staff_members%rowtype;
  v_score int;
  v_eval_id uuid;
  v_escalated boolean := false;
  v_esc_id uuid;
begin
  if v_hospital is null then raise exception 'invalid_hospital'; end if;
  if length(v_name) < 2 then raise exception 'invalid_reporter_name'; end if;
  if v_phone !~ '^01[0125][0-9]{8}$' then raise exception 'invalid_phone'; end if;

  v_points := case
    when p_result in ('registered','cooperated','accepted_training','completed_steps') then 1
    when p_result in ('refused','busy_refused','postponed','refused_assistance','left_incomplete') then -1
    when p_result in ('busy_medical','emergency','not_available','system_problem','requested_appointment','admin_delay','other') then 0
    else null end;
  if v_points is null then raise exception 'invalid_result'; end if;

  select * into v_staff from public.staff_members
   where id = p_staff_id and hospital_id = v_hospital and is_active for update;
  if not found then raise exception 'staff_not_found'; end if;

  insert into public.interactions (
    hospital_id, staff_member_id, reporter_name, reporter_phone, recorded_by, interaction_type,
    outcome, notes, followup_scheduled, eligible_points
  ) values (
    v_hospital, p_staff_id, v_name, v_phone, auth.uid(), 'evaluation',
    p_result, nullif(trim(coalesce(p_notes, '')), ''), p_followup_date is not null, v_points
  ) returning id into v_eval_id;

  update public.staff_members set
    manual_score = manual_score + v_points,
    registration_status = case
      when p_result = 'registered' then 'registered'
      when registration_status = 'registered' then 'registered'
      when p_followup_date is not null then 'needs_followup'
      when registration_status = 'not_started' then 'pending'
      else registration_status end
  where id = p_staff_id
  returning manual_score into v_score;

  if p_followup_date is not null then
    insert into public.follow_ups (hospital_id, staff_member_id, interaction_id, due_date, notes, priority, status, created_by)
    values (v_hospital, p_staff_id, v_eval_id, p_followup_date, nullif(trim(coalesce(p_followup_note, '')), ''), 'medium', 'scheduled', auth.uid());
  end if;

  insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, new_values)
  values (auth.uid(), v_hospital, 'evaluation', 'staff_member', p_staff_id,
          jsonb_build_object('result', p_result, 'points', v_points, 'evaluator', v_name,
                             'notes', nullif(trim(coalesce(p_notes, '')), '')));

  if v_score <= -3 and not exists (
    select 1 from public.escalation_drafts
     where staff_member_id = p_staff_id and status in ('draft', 'pending_review', 'returned')
  ) then
    insert into public.escalation_drafts (hospital_id, staff_member_id, total_points, status, draft_text)
    values (v_hospital, p_staff_id, v_score, 'pending_review', '')
    returning id into v_esc_id;
    v_escalated := true;

    insert into public.notifications (hospital_id, recipient_id, title, body, type, link)
    select v_hospital, p.id, 'Escalation needs review / تصعيد بانتظار المراجعة',
           v_staff.full_name || ' (' || v_score || ')', 'escalation', '/escalations/' || v_esc_id
      from public.profiles p
     where p.is_active
       and (p.role = 'super_admin' or (p.hospital_id = v_hospital and p.role in ('hospital_admin','supervisor')));
  end if;

  return json_build_object('points', v_points, 'new_score', v_score, 'escalated', v_escalated);
end;
$$;

revoke all on function public.search_staff_h(text, text) from public;
revoke all on function public.public_stats_h(text) from public;
revoke all on function public.add_staff_public_h(text, text, text, text) from public;
revoke all on function public.submit_evaluation_h(text, uuid, text, text, text, text, date, text) from public;

grant execute on function public.search_staff_h(text, text) to anon, authenticated;
grant execute on function public.public_stats_h(text) to anon, authenticated;
grant execute on function public.add_staff_public_h(text, text, text, text) to anon, authenticated;
grant execute on function public.submit_evaluation_h(text, uuid, text, text, text, text, date, text) to anon, authenticated;


-- ============================================================
-- FILE: supabase\migrations\0006_permissions.sql
-- ============================================================

-- HIS Team Tracker — 0006: permissions single source + member record scoping + comparison dashboard.
-- Run AFTER 0005_hospitals.sql. Safe to re-run (idempotent).
--
-- Design:
--  * Permission keys live in ONE place: src/lib/permissions.ts (UI) and public.has_permission()
--    (database). The two lists must stay identical; both default by role and both honour the
--    per-user overrides in profiles.permissions ({"staff.manage": false, ...}).
--  * hospital_admin / super_admin-only screens are forced keys: hospitals.manage and
--    comparison.view can never be granted to a lower role by a JSON override.
--  * A member now sees ONLY the evaluations he recorded (interactions.recorded_by) plus the
--    evaluations of staff members assigned to him (staff_members.assigned_to).
--  * Sensitive policies additionally require the matching permission, so a supervisor whose
--    admin turned a permission off loses the ability in the database too — not just the UI.
--  * compare_hospitals() feeds the super_admin comparison dashboard (per-hospital aggregates).

-- ---------------------------------------------------------------------------
-- 1) staff assignment: the member responsible for a staff member
-- ---------------------------------------------------------------------------
alter table public.staff_members add column if not exists assigned_to uuid references public.profiles(id);

create index if not exists staff_members_assigned_idx on public.staff_members (assigned_to)
  where assigned_to is not null;

-- An assignee must be an active 'member' profile of the SAME hospital (service role included).
create or replace function public.validate_staff_assignee() returns trigger as $$
declare
  v_user public.profiles%rowtype;
begin
  if TG_OP = 'UPDATE' and new.assigned_to is not distinct from old.assigned_to then
    return new;
  end if;
  if new.assigned_to is null then return new; end if;

  select * into v_user from public.profiles where id = new.assigned_to;
  if not found then raise exception 'user_not_found'; end if;
  if not coalesce(v_user.is_active, true) then raise exception 'not_allowed'; end if;
  if v_user.hospital_id is null or v_user.hospital_id <> new.hospital_id then
    raise exception 'invalid_hospital';
  end if;
  if v_user.role <> 'member' then raise exception 'not_allowed'; end if;
  return new;
end;
$$ language plpgsql;

drop trigger if exists staff_assignee_check on public.staff_members;
create trigger staff_assignee_check before insert or update on public.staff_members
  for each row execute function public.validate_staff_assignee();

-- ---------------------------------------------------------------------------
-- 2) has_permission(): role defaults + profiles.permissions overrides (ONE place in SQL)
-- ---------------------------------------------------------------------------
-- Keys (keep in sync with src/lib/permissions.ts):
--   staff.manage · staff.import · staff.assign · users.manage · hospitals.manage
--   activity.view · escalations.review · followups.manage · analytics.view
--   comparison.view · beds.manage · beds.assigned · notifications.send
create or replace function public.has_permission(p_user_id uuid, p_permission text)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
           nullif(u.permissions ->> p_permission, '')::boolean,
           case u.role
             when 'super_admin'    then true
             when 'hospital_admin' then p_permission in (
               'staff.manage','staff.import','staff.assign','users.manage',
               'activity.view','escalations.review','followups.manage','analytics.view','beds.manage','notifications.send')
             when 'supervisor'     then p_permission in (
               'staff.manage','staff.import','activity.view',
               'escalations.review','followups.manage','analytics.view','beds.manage','users.manage','notifications.send')
             when 'member'         then p_permission in ('analytics.view','beds.assigned')
             else false
           end
         ) = true
    from public.profiles u
   where u.id = p_user_id;
$$;

-- Authenticated-user flavour used inside RLS policies.
-- 'hospitals.manage' and 'comparison.view' are forced super_admin keys: a JSON override
-- can never hand them to a lower role.
create or replace function public.has_permission(p_permission text)
returns boolean
language sql stable security definer set search_path = public as $$
  select case
           when p_permission in ('hospitals.manage','comparison.view') then public.is_super_admin()
           else public.has_permission(auth.uid(), p_permission)
         end;
$$;

-- ---------------------------------------------------------------------------
-- 3) RLS updates: member record scoping + permission checks inside the policies
-- ---------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in
    select policyname, tablename from pg_policies
     where schemaname = 'public'
       and tablename in ('staff_members','interactions','follow_ups','escalation_drafts',
                         'escalation_reviews','audit_logs','import_jobs','import_rows')
       and policyname in ('staff_insert','staff_update','staff_delete_admin',
                          'interactions_select','fu_update','esc_update_supervisor',
                          'er_insert_supervisor','audit_select',
                          'import_jobs_select','import_jobs_insert','import_jobs_update',
                          'import_rows_select','import_rows_insert')
  loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- staff_members: manage (create/edit/delete) additionally needs the staff.manage permission
create policy "staff_insert" on public.staff_members for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.manage'))));

create policy "staff_update" on public.staff_members for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.manage'))))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

create policy "staff_delete_admin" on public.staff_members for delete
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() = 'hospital_admin'
        and public.has_permission('staff.manage'))));

-- interactions: a member sees ONLY what he recorded + evaluations of his assigned staff;
-- every other role keeps seeing its whole hospital.
create policy "interactions_select" on public.interactions for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and (public.app_role() <> 'member'
             or recorded_by = auth.uid()
             or exists (select 1 from public.staff_members s
                         where s.id = staff_member_id and s.assigned_to = auth.uid())))));

-- follow_ups: admins/supervisors manage them; a member may only update follow-ups assigned to him
create policy "fu_update" on public.follow_ups for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('followups.manage'))
    or (hospital_id = public.app_hospital_id() and assigned_to = auth.uid())))
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('followups.manage'))
    or (hospital_id = public.app_hospital_id() and assigned_to = auth.uid())));

-- escalation review needs the escalations.review permission
create policy "esc_update_supervisor" on public.escalation_drafts for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('escalations.review'))))
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('escalations.review'))));

create policy "er_insert_supervisor" on public.escalation_reviews for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('escalations.review'))));

-- activity log readers need activity.view
create policy "audit_select" on public.audit_logs for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('activity.view'))));

-- staff import needs the staff.import permission
create policy "import_jobs_select" on public.import_jobs for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.import'))));

create policy "import_jobs_insert" on public.import_jobs for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.import'))));

create policy "import_jobs_update" on public.import_jobs for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.import'))));

create policy "import_rows_select" on public.import_rows for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.import'))));

create policy "import_rows_insert" on public.import_rows for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('staff.import'))));

-- ---------------------------------------------------------------------------
-- 4) comparison dashboard RPC (super_admin only)
-- ---------------------------------------------------------------------------
create or replace function public.compare_hospitals()
returns table (
  hospital_id uuid, hospital_name text, hospital_slug text, hospital_active boolean,
  staff_total bigint, staff_registered bigint, staff_pending bigint,
  evaluations_total bigint, evaluations_7d bigint,
  followups_open bigint, followups_overdue bigint, escalations_pending bigint,
  beds_total bigint, beds_open bigint
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_super_admin() then raise exception 'not_allowed'; end if;
  return query
    select h.id, h.name, h.slug, h.is_active,
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status = 'registered'),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status <> 'registered'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'
          and i.created_at > now() - interval '7 days'),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')
          and f.due_date < current_date),
      (select count(*) from public.escalation_drafts e
        where e.hospital_id = h.id and e.status in ('draft','pending_review','returned')),
      (select count(*) from public.bed_followups b where b.hospital_id = h.id),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id
          and not (coalesce(b.tasks, '{}'::jsonb) @> '{"diagnosis":true,"complaints":true,"procedures":true,"medicine":true,"oxygen_chest":true,"feeding":true,"apache":true,"lab":true,"vitals":true,"initial":true,"daily":true,"fluid":true,"turning":true,"invasive":true}'::jsonb))
    from public.hospitals h
    order by h.name;
end;
$$;

revoke all on function public.compare_hospitals() from public, anon;
grant execute on function public.compare_hospitals() to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0008_notifications.sql
-- ============================================================

-- HIS Team Tracker — 0008: managers can send notifications / messages to their team.
-- Run AFTER 0006_permissions.sql. Safe to re-run (idempotent).
--
-- Permission keys stay in ONE place: src/lib/permissions.ts (UI) and
-- public.has_permission() (database). Keep both lists identical.

create or replace function public.has_permission(p_user_id uuid, p_permission text)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
           nullif(u.permissions ->> p_permission, '')::boolean,
           case u.role
             when 'super_admin'    then true
             when 'hospital_admin' then p_permission in (
               'staff.manage','staff.import','staff.assign','users.manage',
               'activity.view','escalations.review','followups.manage','analytics.view',
               'beds.manage','notifications.send')
             when 'supervisor'     then p_permission in (
               'staff.manage','staff.import','activity.view',
               'escalations.review','followups.manage','analytics.view',
               'beds.manage','users.manage','notifications.send')
             when 'member'         then p_permission in ('analytics.view','beds.assigned')
             else false
           end
         ) = true
    from public.profiles u
   where u.id = p_user_id;
$$;

-- Only a manager may send a message, and only to somebody in their own hospital.
-- System-generated notifications are written by SECURITY DEFINER functions,
-- so this policy does not affect them.
drop policy if exists notif_insert on public.notifications;
create policy "notif_insert" on public.notifications for insert
  with check (
    auth.uid() is not null
    and public.has_permission('notifications.send')
    and (public.is_super_admin() or hospital_id = public.app_hospital_id())
    and exists (
      select 1 from public.profiles p
      where p.id = recipient_id
        and (public.is_super_admin() or p.hospital_id = public.app_hospital_id())
    )
  );


-- ============================================================
-- FILE: supabase\migrations\0009_production_hardening.sql
-- ============================================================

-- Holool His — 0009: production hardening.
-- Run AFTER 0008_notifications.sql. Safe to re-run (idempotent).
-- (There is intentionally no 0007: bed OWNERSHIP by user account is a planned phase; this file
--  only closes the gaps that block a safe go-live.)
--
--  1) Bed numbers are unique PER HOSPITAL (they were unique across the whole system, so a second
--     hospital could not use "Hall 1 / bed 1", and an import could collide with another hospital).
--  2) Bed write access follows permissions (beds.manage / beds.assigned) instead of "any signed-in user".
--  3) Anti-abuse for the public /h/<slug> form (anon): rate limits + length caps.
--  4) Staff rows can no longer be left without a hospital by accident.

-- ---------------------------------------------------------------------------
-- 1) per-hospital bed uniqueness
-- ---------------------------------------------------------------------------
alter table public.bed_followups drop constraint if exists bed_followups_location_bed_unique;
drop index if exists public.bed_followups_location_bed_unique;

-- PostgREST upsert (onConflict "hospital_id,location,bed_no") needs a real unique constraint
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'bed_followups_hospital_location_bed_key' and conrelid = 'public.bed_followups'::regclass
  ) then
    alter table public.bed_followups
      add constraint bed_followups_hospital_location_bed_key unique (hospital_id, location, bed_no);
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2) bed policies by permission (patient data!)
-- ---------------------------------------------------------------------------
drop policy if exists "bed_insert" on public.bed_followups;
drop policy if exists "bed_update" on public.bed_followups;
drop policy if exists "bed_delete" on public.bed_followups;

create policy "bed_insert" on public.bed_followups for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id() and public.has_permission('beds.manage'))));

create policy "bed_update" on public.bed_followups for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and (public.has_permission('beds.manage') or public.has_permission('beds.assigned')))))
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and (public.has_permission('beds.manage') or public.has_permission('beds.assigned')))));

create policy "bed_delete" on public.bed_followups for delete
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id() and public.has_permission('beds.manage'))));

-- ---------------------------------------------------------------------------
-- 3) public form: length caps (NOT VALID = applies to new/changed rows only, old data untouched)
-- ---------------------------------------------------------------------------
alter table public.interactions drop constraint if exists interactions_len_chk;
alter table public.interactions add constraint interactions_len_chk check (
  char_length(reporter_name) <= 120
  and char_length(reporter_phone) <= 20
  and (notes is null or char_length(notes) <= 2000)
) not valid;

alter table public.staff_members drop constraint if exists staff_members_len_chk;
alter table public.staff_members add constraint staff_members_len_chk check (
  char_length(full_name) <= 200
  and (his_user_id is null or char_length(his_user_id) <= 40)
) not valid;

-- Rate limits apply ONLY to the anonymous public form (auth.role() = 'anon').
-- Signed-in staff, imports, the SQL editor and the service role are never throttled.
create or replace function public.throttle_public_inserts() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_count int;
begin
  if coalesce(auth.role(), '') <> 'anon' then return new; end if;

  if TG_TABLE_NAME = 'interactions' then
    select count(*) into v_count from public.interactions
     where hospital_id = new.hospital_id and recorded_by is null
       and created_at > now() - interval '5 minutes';
    if v_count >= 200 then raise exception 'rate_limited'; end if;

  elsif TG_TABLE_NAME = 'staff_members' then
    select count(*) into v_count from public.staff_members
     where hospital_id = new.hospital_id and needs_review
       and created_at > now() - interval '10 minutes';
    if v_count >= 40 then raise exception 'rate_limited'; end if;
  end if;
  return new;
end;
$$;

drop trigger if exists interactions_throttle on public.interactions;
create trigger interactions_throttle before insert on public.interactions
  for each row execute function public.throttle_public_inserts();

drop trigger if exists staff_members_throttle on public.staff_members;
create trigger staff_members_throttle before insert on public.staff_members
  for each row execute function public.throttle_public_inserts();

-- ---------------------------------------------------------------------------
-- 4) orphan guard: rows without a hospital are invisible to everyone but super_admin.
--    Report them instead of silently hiding them (run this query manually after seeding):
--      select count(*) from public.staff_members where hospital_id is null;
-- ---------------------------------------------------------------------------
do $$
declare v_first uuid; v_orphans int;
begin
  select id into v_first from public.hospitals where slug = 'ain-shams';
  if v_first is not null then
    update public.staff_members set hospital_id = v_first where hospital_id is null;
  end if;
  select count(*) into v_orphans from public.staff_members where hospital_id is null;
  if v_orphans > 0 then
    raise notice 'WARNING: % staff_members rows still have no hospital_id', v_orphans;
  end if;
end $$;


-- ============================================================
-- FILE: supabase\migrations\0010_comparison_beds.sql
-- ============================================================

-- Holool His — 0010: include bed follow-ups in the hospital comparison.
-- Run AFTER 0009_production_hardening.sql. Safe to re-run (idempotent).
-- Beds are the patient follow-up board, so a hospital comparison must show
-- how many bed records it has and how many still need work.
--
-- The task keys below mirror BED_TASKS in src/lib/beds.ts — keep them in sync.

create or replace function public.compare_hospitals()
returns table (
  hospital_id uuid, hospital_name text, hospital_slug text, hospital_active boolean,
  staff_total bigint, staff_registered bigint, staff_pending bigint,
  evaluations_total bigint, evaluations_7d bigint,
  followups_open bigint, followups_overdue bigint, escalations_pending bigint,
  beds_total bigint, beds_open bigint
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_super_admin() then raise exception 'not_allowed'; end if;
  return query
    select h.id, h.name, h.slug, h.is_active,
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status = 'registered'),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status <> 'registered'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'
          and i.created_at > now() - interval '7 days'),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')
          and f.due_date < current_date),
      (select count(*) from public.escalation_drafts e
        where e.hospital_id = h.id and e.status in ('draft','pending_review','returned')),
      (select count(*) from public.bed_followups b where b.hospital_id = h.id),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id
          and not (coalesce(b.tasks, '{}'::jsonb) @> '{"diagnosis":true,"complaints":true,"procedures":true,"medicine":true,"oxygen_chest":true,"feeding":true,"apache":true,"lab":true,"vitals":true,"initial":true,"daily":true,"fluid":true,"turning":true,"invasive":true}'::jsonb))
    from public.hospitals h
    order by h.name;
end;
$$;

revoke all on function public.compare_hospitals() from public, anon;
grant execute on function public.compare_hospitals() to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0011_comparison_team.sql
-- ============================================================

-- Holool His — 0011: comparison numbers come from accounts and bed follow-ups.
-- Run AFTER 0010_comparison_beds.sql. Safe to re-run (idempotent).
--  * team_total = number of created user accounts (profiles) in that hospital.
--  * beds_total = number of registered bed follow-up rows (the /beds board).
--  * beds_open  = beds with at least one unfinished doctor/nurse task.
-- The task keys mirror BED_TASKS in src/lib/beds.ts — keep them in sync.

-- the return columns changed, so the old version must be dropped first
drop function if exists public.compare_hospitals();
create or replace function public.compare_hospitals()
returns table (
  hospital_id uuid, hospital_name text, hospital_slug text, hospital_active boolean,
  staff_total bigint, staff_registered bigint, staff_pending bigint,
  evaluations_total bigint, evaluations_7d bigint,
  followups_open bigint, followups_overdue bigint, escalations_pending bigint,
  beds_total bigint, beds_open bigint, team_total bigint
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_super_admin() then raise exception 'not_allowed'; end if;
  return query
    select h.id, h.name, h.slug, h.is_active,
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status = 'registered'),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status <> 'registered'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'
          and i.created_at > now() - interval '7 days'),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')
          and f.due_date < current_date),
      (select count(*) from public.escalation_drafts e
        where e.hospital_id = h.id and e.status in ('draft','pending_review','returned')),
      (select count(*) from public.bed_followups b where b.hospital_id = h.id),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id
          and not (coalesce(b.tasks, '{}'::jsonb) @> '{"diagnosis":true,"complaints":true,"procedures":true,"medicine":true,"oxygen_chest":true,"feeding":true,"apache":true,"lab":true,"vitals":true,"initial":true,"daily":true,"fluid":true,"turning":true,"invasive":true}'::jsonb)),
      (select count(*) from public.profiles p where p.hospital_id = h.id)
    from public.hospitals h
    order by h.name;
end;
$$;

revoke all on function public.compare_hospitals() from public, anon;
grant execute on function public.compare_hospitals() to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0012_comparison_patients.sql
-- ============================================================

-- Holool His — 0012: "registered" and "pending" in the comparison mean patients
-- on the bed board, not staff registrations.
-- Run AFTER 0011_comparison_team.sql. Safe to re-run (idempotent).
--   registered_beds = beds with a patient name recorded
--   pending_beds    = beds still waiting for a patient name

-- the return columns changed, so the old version must be dropped first
drop function if exists public.compare_hospitals();
create or replace function public.compare_hospitals()
returns table (
  hospital_id uuid, hospital_name text, hospital_slug text, hospital_active boolean,
  staff_total bigint, staff_registered bigint, staff_pending bigint,
  evaluations_total bigint, evaluations_7d bigint,
  followups_open bigint, followups_overdue bigint, escalations_pending bigint,
  beds_total bigint, beds_open bigint, team_total bigint,
  registered_beds bigint, pending_beds bigint
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_super_admin() then raise exception 'not_allowed'; end if;
  return query
    select h.id, h.name, h.slug, h.is_active,
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status = 'registered'),
      (select count(*) from public.staff_members s
        where s.hospital_id = h.id and s.is_active and s.registration_status <> 'registered'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'),
      (select count(*) from public.interactions i
        where i.hospital_id = h.id and i.interaction_type = 'evaluation'
          and i.created_at > now() - interval '7 days'),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')),
      (select count(*) from public.follow_ups f
        where f.hospital_id = h.id and f.status not in ('completed','cancelled')
          and f.due_date < current_date),
      (select count(*) from public.escalation_drafts e
        where e.hospital_id = h.id and e.status in ('draft','pending_review','returned')),
      (select count(*) from public.bed_followups b where b.hospital_id = h.id),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id
          and not (coalesce(b.tasks, '{}'::jsonb) @> '{"diagnosis":true,"complaints":true,"procedures":true,"medicine":true,"oxygen_chest":true,"feeding":true,"apache":true,"lab":true,"vitals":true,"initial":true,"daily":true,"fluid":true,"turning":true,"invasive":true}'::jsonb)),
      (select count(*) from public.profiles p where p.hospital_id = h.id),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id and nullif(btrim(b.patient_name), '') is not null),
      (select count(*) from public.bed_followups b
        where b.hospital_id = h.id and nullif(btrim(b.patient_name), '') is null)
    from public.hospitals h
    order by h.name;
end;
$$;

revoke all on function public.compare_hospitals() from public, anon;
grant execute on function public.compare_hospitals() to authenticated;


-- ============================================================
-- FILE: supabase\migrations\0013_roles_cleanup.sql
-- ============================================================

-- HIS Team Tracker — 0013: reasonable roles + one permission model shared by the UI and the database.
-- Run AFTER 0012. Safe to re-run (idempotent).
--
-- What changes (mirrors src/lib/permissions.ts — keep both identical):
--  * Removed dead / duplicate keys: staff.import and staff.assign (folded into staff.manage / data.sensitive)
--    and analytics.view (every role always had it).
--  * New key data.sensitive = the hard-to-undo actions (reset score, clear evaluations, bulk staff import,
--    delete beds). hospital_admin has it by default, supervisor does not (an admin can switch it on).
--  * Overrides in profiles.permissions only count for the keys a role may actually toggle:
--      hospital_admin / supervisor → staff.manage, data.sensitive, escalations.review, followups.manage,
--                                    beds.manage, notifications.send, activity.view
--      member                      → beds.assigned
--    users.manage is fixed by role; hospitals.manage and comparison.view stay super_admin only.
--  * supervisor no longer sees the activity log by default (an admin can switch it on per user).
--  * A member no longer reads escalation letters and only sees / works the follow-ups of his own
--    evaluations and of the staff assigned to him.
--  * Creating escalations and follow-ups from the client needs a manager role + the matching permission.
--  * reset_staff_score / clear_staff_evaluations / staff import / bed delete require data.sensitive.

-- ---------------------------------------------------------------------------
-- 1) has_permission(): role defaults + the overrides each role may actually use
-- ---------------------------------------------------------------------------
create or replace function public.has_permission(p_user_id uuid, p_permission text)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when u.role = 'super_admin' then true
      when p_permission in ('hospitals.manage', 'comparison.view') then false
      when u.role = 'member' then
        case p_permission
          when 'beds.assigned' then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          else false
        end
      when u.role in ('hospital_admin', 'supervisor') then
        case p_permission
          when 'users.manage' then true
          when 'staff.manage'       then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          when 'data.sensitive'     then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, u.role = 'hospital_admin')
          when 'escalations.review' then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          when 'followups.manage'   then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          when 'beds.manage'        then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          when 'notifications.send' then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, true)
          when 'activity.view'      then coalesce(nullif(u.permissions ->> p_permission, '')::boolean, u.role = 'hospital_admin')
          else false
        end
      else false
    end
    from public.profiles u
    where u.id = p_user_id
  ), false);
$$;

-- tidy the stored overrides: drop the removed keys everywhere
update public.profiles
   set permissions = permissions - 'staff.import' - 'staff.assign' - 'analytics.view'
 where permissions ?| array['staff.import', 'staff.assign', 'analytics.view'];

-- ---------------------------------------------------------------------------
-- 2) staff import needs data.sensitive
-- ---------------------------------------------------------------------------
drop policy if exists "import_jobs_select" on public.import_jobs;
drop policy if exists "import_jobs_insert" on public.import_jobs;
drop policy if exists "import_jobs_update" on public.import_jobs;
drop policy if exists "import_rows_select" on public.import_rows;
drop policy if exists "import_rows_insert" on public.import_rows;

create policy "import_jobs_select" on public.import_jobs for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('data.sensitive'))));

create policy "import_jobs_insert" on public.import_jobs for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('data.sensitive'))));

create policy "import_jobs_update" on public.import_jobs for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('data.sensitive'))));

create policy "import_rows_select" on public.import_rows for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('data.sensitive'))));

create policy "import_rows_insert" on public.import_rows for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('data.sensitive'))));

-- ---------------------------------------------------------------------------
-- 3) escalations: managers only (read) + escalations.review (create)
-- ---------------------------------------------------------------------------
drop policy if exists "esc_select" on public.escalation_drafts;
drop policy if exists "esc_insert" on public.escalation_drafts;
drop policy if exists "er_select" on public.escalation_reviews;

create policy "esc_select" on public.escalation_drafts for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

create policy "esc_insert" on public.escalation_drafts for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('escalations.review'))));

create policy "er_select" on public.escalation_reviews for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id() and public.app_role() in ('hospital_admin','supervisor'))));

-- ---------------------------------------------------------------------------
-- 4) follow-ups: a member works only the follow-ups of his own evaluations / assigned staff
-- ---------------------------------------------------------------------------
drop policy if exists "fu_select" on public.follow_ups;
drop policy if exists "fu_insert" on public.follow_ups;
drop policy if exists "fu_update" on public.follow_ups;

create policy "fu_select" on public.follow_ups for select
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and (public.app_role() <> 'member'
             or assigned_to = auth.uid()
             or exists (select 1 from public.staff_members s
                         where s.id = staff_member_id and s.assigned_to = auth.uid())
             or exists (select 1 from public.interactions i
                         where i.id = interaction_id and i.recorded_by = auth.uid())))));

create policy "fu_insert" on public.follow_ups for insert
  with check (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and public.app_role() in ('hospital_admin','supervisor')
        and public.has_permission('followups.manage'))));

create policy "fu_update" on public.follow_ups for update
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id()
        and ((public.app_role() in ('hospital_admin','supervisor') and public.has_permission('followups.manage'))
             or (public.app_role() = 'member'
                 and (assigned_to = auth.uid()
                      or exists (select 1 from public.staff_members s
                                  where s.id = staff_member_id and s.assigned_to = auth.uid())
                      or exists (select 1 from public.interactions i
                                  where i.id = interaction_id and i.recorded_by = auth.uid())))))))
  with check (auth.uid() is not null and (public.is_super_admin() or hospital_id = public.app_hospital_id()));

-- ---------------------------------------------------------------------------
-- 5) resetting scores / clearing evaluations needs staff.manage as well
-- ---------------------------------------------------------------------------
create or replace function public.reset_staff_score(p_staff_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_prev int;
begin
  if not exists (
    select 1
      from public.staff_members s
      join public.profiles p on p.id = auth.uid()
     where s.id = p_staff_id
       and (p.role = 'super_admin'
            or (s.hospital_id = p.hospital_id and p.role in ('hospital_admin','supervisor')
                and public.has_permission(p.id, 'data.sensitive')))
  ) then raise exception 'not_allowed'; end if;

  select manual_score into v_prev from public.staff_members where id = p_staff_id for update;
  if not found then raise exception 'staff_not_found'; end if;

  update public.staff_members set manual_score = 0 where id = p_staff_id;
  insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, previous_values, new_values, reason)
  select auth.uid(), s.hospital_id, 'score_reset', 'staff_member', p_staff_id,
         jsonb_build_object('manual_score', v_prev), jsonb_build_object('manual_score', 0), p_reason
    from public.staff_members s where s.id = p_staff_id;
end;
$$;

create or replace function public.clear_staff_evaluations(p_staff_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_prev int;
begin
  if not exists (
    select 1
      from public.staff_members s
      join public.profiles p on p.id = auth.uid()
     where s.id = p_staff_id
       and (p.role = 'super_admin'
            or (s.hospital_id = p.hospital_id and p.role in ('hospital_admin','supervisor')
                and public.has_permission(p.id, 'data.sensitive')))
  ) then raise exception 'not_allowed'; end if;

  select manual_score into v_prev from public.staff_members where id = p_staff_id for update;
  if not found then raise exception 'staff_not_found'; end if;

  delete from public.interactions
   where staff_member_id = p_staff_id
     and interaction_type = 'evaluation';

  update public.staff_members set manual_score = 0 where id = p_staff_id;

  insert into public.audit_logs (actor_id, hospital_id, action, entity_type, entity_id, previous_values, new_values, reason)
  select auth.uid(), s.hospital_id, 'evaluations_cleared', 'staff_member', p_staff_id,
         jsonb_build_object('manual_score', v_prev), jsonb_build_object('manual_score', 0), p_reason
    from public.staff_members s where s.id = p_staff_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6) deleting a bed needs data.sensitive (adding / editing stays with beds.manage)
-- ---------------------------------------------------------------------------
drop policy if exists "bed_delete" on public.bed_followups;
create policy "bed_delete" on public.bed_followups for delete
  using (auth.uid() is not null and (public.is_super_admin()
    or (hospital_id = public.app_hospital_id() and public.has_permission('data.sensitive'))));


-- ============================================================
-- FILE: supabase\seed.sql
-- ============================================================

-- Seed departments
insert into public.departments (name_ar, name_en) values
('الباطنة','Internal Medicine'),
('الجراحة','Surgery'),
('الطوارئ','Emergency'),
('التمريض','Nursing'),
('الإدارة','Administration')
on conflict do nothing;

-- Seed scoring rules
insert into public.scoring_rules (key,label_ar,label_en,points,description_ar,description_en) values
('registered','تم التسجيل بنجاح','Successfully Registered',0,'لا نقاط','No points'),
('clinical_workload','عبء سريري','Genuine clinical workload',0,'لا نقاط','No points'),
('emergency','حالة طارئة','Emergency or patient-care',0,'لا نقاط','No points'),
('technical','مشكلة تقنية','Genuine technical problem',0,'لا نقاط','No points'),
('training','تدريب مطلوب','Training required',0,'لا نقاط','No points'),
('reasonable_postponement','تأجيل معقول','Reasonable postponement',0,'لا نقاط','No points'),
('started_not_completed','بدأ ولم يكتمل','Started but not completed',1,'نقطة واحدة','1 point'),
('repeated_postponement','تأجيل متكرر','Repeated postponement',1,'نقطة واحدة','1 point'),
('repeated_unavailability','عدم توفر متكرر','Repeated unavailability',1,'نقطة واحدة','1 point'),
('avoided_followup','تجنب متابعة','Avoiding scheduled follow-up',2,'نقطتين','2 points'),
('explicit_refusal','رفض صريح','Explicit refusal',3,'3 نقاط','3 points')
on conflict (key) do nothing;


-- ============================================================
-- FILE: supabase\seed_staff.sql
-- ============================================================

-- Seed staff members (safe fields only). Run AFTER migrations 0001 and 0002.
-- Rows sharing an HIS id with an earlier row were imported without the id and flagged needs_review.
insert into public.staff_members (full_name, job_type, his_user_id, legacy_status, legacy_status_reviewed, is_active, registration_status, needs_review) values
  ('احمد عمار عصام الدين احمد', 'Doctor', '70012', null, false, true, 'not_started', false),
  ('احمد عمران محمود', 'Doctor', '70013', 'not wrk', false, true, 'not_started', false),
  ('احمد محمد معوض', 'Doctor', '70014', null, false, true, 'not_started', false),
  ('اسراء محمد السعيد الدسوقي', 'Doctor', '70015', null, false, true, 'not_started', false),
  ('اسلام احمد محمد الطاهر', 'Doctor', '70016', null, false, true, 'not_started', false),
  ('اسلام اشرف عبدالحليم', 'Doctor', '70017', null, false, true, 'not_started', false),
  ('سيد مدحت سيد ابراهيم سلام', 'Doctor', '70018', null, false, true, 'not_started', false),
  ('شعبان ربيع محمد ابو الفتوح', 'Doctor', '70019', null, false, true, 'not_started', false),
  ('عبدالرحيم مجدي عبدالرحيم السيد', 'Doctor', '70020', null, false, true, 'not_started', false),
  ('عبدالعزيز السيد عبدالعزيز', 'Doctor', '70021', null, false, true, 'not_started', false),
  ('علاء اسماعيل عبدالحميد الشنديدي', 'Doctor', '70022', null, false, true, 'not_started', false),
  ('علي احمد علي شرف', 'Doctor', '70023', null, false, true, 'not_started', false),
  ('محمد ابراهيم محمد عرفان', 'Doctor', '70025', null, false, true, 'not_started', false),
  ('محمد الشحات معوض', 'Doctor', '70026', null, false, true, 'not_started', false),
  ('محمد المحمدي محمد عبدالحي', 'Doctor', '70027', null, false, true, 'not_started', false),
  ('محمد ين محمد', 'Doctor', '70028', 'done', false, true, 'not_started', false),
  ('محمد رمضان عبدالباقي', 'Doctor', '70029', null, false, true, 'not_started', false),
  ('محمد عبدالله السيد شبل', 'Doctor', '70030', null, false, true, 'not_started', false),
  ('محمد عبده اسماعيل', 'Doctor', '70031', null, false, true, 'not_started', false),
  ('محمد علي محمد ابراهيم', 'Doctor', '70032', null, false, true, 'not_started', false),
  ('محمد عوض محمد احمد', 'Doctor', '70033', null, false, true, 'not_started', false),
  ('محمد ناصف اسماعيل ناصف', 'Doctor', '70034', null, false, true, 'not_started', false),
  ('محمود اشرف هاشم', 'Doctor', '70035', null, false, true, 'not_started', false),
  ('محمود سعيد عبدالغفار', 'Doctor', '70036', null, false, true, 'not_started', false),
  ('محمود طارق محمد محمد', 'Doctor', '70037', null, false, true, 'not_started', false),
  ('مينا عادل سليمان', 'Doctor', '70038', null, false, true, 'not_started', false),
  ('احمد سمير صلاح', 'Specialist Doctor', '70039', null, false, true, 'not_started', false),
  ('احمد فضل الله يونس', 'Specialist Doctor', '70040', null, false, true, 'not_started', false),
  ('حازم محمد عبدالسلام احمد', 'Specialist Doctor', '70041', null, false, true, 'not_started', false),
  ('محمد عصام يحي عبدالعزيز', 'Specialist Doctor', '70042', null, false, true, 'not_started', false),
  ('ابراهيم محمد ابراهيم الحفني', 'Head Nurse', '70043', null, false, true, 'not_started', false),
  ('احمد الرفاعي احمد', 'Head Nurse', '70044', null, false, true, 'not_started', false),
  ('احمد السعيد عبدالفتاح', 'Head Nurse', '70045', null, false, true, 'not_started', false),
  ('احمد مجدي محمد', 'Head Nurse', '70046', null, false, true, 'not_started', false),
  ('احمد نصر مصطفى', 'Head Nurse', '70047', null, false, true, 'not_started', false),
  ('اماني عبدالهادي محمد', 'Head Nurse', '70048', null, false, true, 'not_started', false),
  ('رضا محمد ن عطية', 'Head Nurse', '70049', null, false, true, 'not_started', false),
  ('ريمون رأفت ميخائيل', 'Head Nurse', '70050', null, false, true, 'not_started', false),
  ('سيد محمد مصطفى', 'Head Nurse', '70051', null, false, true, 'not_started', false),
  ('عصام عبداللطيف عبد المبدي', 'Head Nurse', '70052', null, false, true, 'not_started', false),
  ('عمر حفني داهش', 'Head Nurse', '70053', null, false, true, 'not_started', false),
  ('عمر منار ابوالعز', 'Head Nurse', '70054', null, false, true, 'not_started', false),
  ('محمود عزت عبد الظاهر علوش', 'Head Nurse', '70055', null, false, true, 'not_started', false),
  ('مكرم نظير عوضين', 'Head Nurse', '70056', null, false, true, 'not_started', false),
  ('وسيم طلعت ميخائيل', 'Head Nurse', '70057', null, false, true, 'not_started', false),
  ('إيهاب خالد خلف الله', 'Nurse', '70058', null, false, true, 'not_started', false),
  ('ابراهيم ابو القاسم ابو خليل', 'Nurse', '70059', null, false, true, 'not_started', false),
  ('احمد امير مصطفى', 'Nurse', '70060', null, false, true, 'not_started', false),
  ('احمد خالد السيد', 'Nurse', '70061', null, false, true, 'not_started', false),
  ('احمد رجب رمضان', 'Nurse', '70062', 'wrong user', false, true, 'not_started', false),
  ('احمد رجب علي', 'Nurse', '70063', 'wrong user', false, true, 'not_started', false),
  ('احمد سعيد عبدالله', 'Nurse', '70064', null, false, true, 'not_started', false),
  ('احمد شوقي صلاح النجار', 'Nurse', '70065', null, false, true, 'not_started', false),
  ('احمد عاطف ابراهيم رجب مجاهد', 'Nurse', '70066', null, false, true, 'not_started', false),
  ('احمد عبدالسلام عبدالعال', 'Nurse', '70067', null, false, true, 'not_started', false),
  ('احمد عبدالله جوده', 'Nurse', '70068', null, false, true, 'not_started', false),
  ('احمد فرحات رمضان', 'Nurse', '70069', null, false, true, 'not_started', false),
  ('احمد محمد وجدي السيد', 'Nurse', '70070', null, false, true, 'not_started', false),
  ('احمد محمود منير', 'Nurse', '70071', null, false, true, 'not_started', false),
  ('اسراء نصار بدر', 'Nurse', '70072', null, false, true, 'not_started', false),
  ('اسلام خالد كمال محمود', 'Nurse', '70073', null, false, true, 'not_started', false),
  ('اسماء السيد كمال', 'Nurse', '70074', null, false, true, 'not_started', false),
  ('اسماء ن كامل', 'Nurse', '70075', null, false, true, 'not_started', false),
  ('اسماء محمد ين', 'Nurse', '70076', null, false, true, 'not_started', false),
  ('الاء جمال محمد سليمان', 'Nurse', '70077', null, false, true, 'not_started', false),
  ('انس اسماعيل سعد كامل', 'Nurse', '70078', null, false, true, 'not_started', false),
  ('انس عماد محمود', 'Nurse', '70079', null, false, true, 'not_started', false),
  ('اية محمود ن', 'Nurse', '70080', null, false, true, 'not_started', false),
  ('ايمان فرغل عبدالجابر', 'Nurse', '70081', null, false, true, 'not_started', false),
  ('بهاء محمود فؤاد', 'Nurse', '70082', null, false, true, 'not_started', false),
  ('ام محمود سعيد', 'Nurse', '70083', null, false, true, 'not_started', false),
  ('خالد عبدالجواد عبداللطيف', 'Nurse', '70084', null, false, true, 'not_started', false),
  ('خالد ناصر محمد صالح', 'Nurse', '70085', null, false, true, 'not_started', false),
  ('رحمة اشرف سعد', 'Nurse', '70086', null, false, true, 'not_started', false),
  ('رمضان علي محمد خليفه', 'Nurse', '70087', null, false, true, 'not_started', false),
  ('رنا صلاح فولي', 'Nurse', '70088', null, false, true, 'not_started', false),
  ('زينب ايمن شعيب', 'Nurse', '70089', null, false, true, 'not_started', false),
  ('سارة جابر علي', 'Nurse', '70090', null, false, true, 'not_started', false),
  ('سامح شحته احمد السيد احمد', 'Nurse', '70091', null, false, true, 'not_started', false),
  ('سعد هلال علي شعبان', 'Nurse', '70092', null, false, true, 'not_started', false),
  ('سعيد عادل سعيد سليمان', 'Nurse', '70093', null, false, true, 'not_started', false),
  ('سما ايهاب محمد', 'Nurse', '70094', null, false, true, 'not_started', false),
  ('سماح محمد اسماعيل', 'Nurse', '70095', null, false, true, 'not_started', false),
  ('سوسن سلامة السيد', 'Nurse', '70096', null, false, true, 'not_started', false),
  ('شيماء صبحي عبدالعال', 'Nurse', '70097', null, false, true, 'not_started', false),
  ('صفاء سيد بهجت', 'Nurse', '70098', null, false, true, 'not_started', false),
  ('عبدالرحمن ابراهيم ضحاوي', 'Nurse', '70099', null, false, true, 'not_started', false),
  ('عبدالرحمن رضوان الاعصر', 'Nurse', '70100', null, false, true, 'not_started', false),
  ('عبدالرحمن محمد العارف', 'Nurse', '70101', null, false, true, 'not_started', false),
  ('عبدالرحمن محمد فتحي', 'Nurse', '70102', null, false, true, 'not_started', false),
  ('عبدالله فتحي ن موسى', 'Nurse', '70103', null, false, true, 'not_started', false),
  ('عبدالله محمود صديق الشافعي', 'Nurse', '70104', null, false, true, 'not_started', false),
  ('عبدالله يوسف عبدالسلام جبريل', 'Nurse', '70105', null, false, true, 'not_started', false),
  ('علي عبدالونيس السعيد علي', 'Nurse', '70106', null, false, true, 'not_started', false),
  ('عمر المامون عبدالعزيز', 'Nurse', '70107', null, false, true, 'not_started', false),
  ('عمرو محمد احمد محمد انين', 'Nurse', '70108', null, false, true, 'not_started', false),
  ('غادة احمد محمد', 'Nurse', '70109', null, false, true, 'not_started', false),
  ('غادة احمد ن', 'Nurse', '70110', null, false, true, 'not_started', false),
  ('غادة البيلي عبدالحي', 'Nurse', '70111', null, false, true, 'not_started', false),
  ('فادي زكريا شوقي', 'Nurse', '70112', null, false, true, 'not_started', false)
on conflict do nothing;

insert into public.staff_members (full_name, job_type, his_user_id, legacy_status, legacy_status_reviewed, is_active, registration_status, needs_review) values
  ('فارس فهمي ين', 'Nurse', '70113', null, false, true, 'not_started', false),
  ('فاطمة الزهراء محمد احمد', 'Nurse', '70114', null, false, true, 'not_started', false),
  ('كريم مصطفى عبدالمنعم', 'Nurse', '70115', null, false, true, 'not_started', false),
  ('ماجد سعيد عبدالله', 'Nurse', '70116', null, false, true, 'not_started', false),
  ('ماجدة محمد عثمان', 'Nurse', '70117', null, false, true, 'not_started', false),
  ('محمد احمد عباس', 'Nurse', '70118', null, false, true, 'not_started', false),
  ('محمد حمادة خليفه', 'Nurse', '70119', null, false, true, 'not_started', false),
  ('محمد عبد اللطيف جاب الله', 'Nurse', '70120', null, false, true, 'not_started', false),
  ('محمد فارس علي فارس', 'Nurse', '70121', null, false, true, 'not_started', false),
  ('محمد فاروق مصطفى', 'Nurse', '70122', null, false, true, 'not_started', false),
  ('محمد فاضل سليمان غمري', 'Nurse', '70123', null, false, true, 'not_started', false),
  ('محمد مختار محمد', 'Nurse', '70124', null, false, true, 'not_started', false),
  ('محمد مصطفى رزق', 'Nurse', '70125', null, false, true, 'not_started', false),
  ('محمد نصر مشحوت سويلم', 'Nurse', '70126', null, false, true, 'not_started', false),
  ('محمود احمد محمد الهميسي', 'Nurse', '70127', null, false, true, 'not_started', false),
  ('محمود بدر محمود', 'Nurse', '70128', null, false, true, 'not_started', false),
  ('محمود ن محمد', 'Nurse', '70129', null, false, true, 'not_started', false),
  ('محمود خالد عبدالمنعم النوتي', 'Nurse', '70130', null, false, true, 'not_started', false),
  ('محمود صلاح عبدالحميد', 'Nurse', '70131', null, false, true, 'not_started', false),
  ('محمود عطية مصطفى', 'Nurse', '70132', null, false, true, 'not_started', false),
  ('محمود فرحات منصور', 'Nurse', '70133', null, false, true, 'not_started', false),
  ('محمود محمد البدري', 'Nurse', '70134', null, false, true, 'not_started', false),
  ('مروان سليمان محمد', 'Nurse', '70135', null, false, true, 'not_started', false),
  ('مريم سيدهم فوزي', 'Nurse', '70136', null, false, true, 'not_started', false),
  ('مصطفى احمد همام', 'Nurse', '70137', null, false, true, 'not_started', false),
  ('مصطفى امين عبدالمقصود', 'Nurse', '70138', null, false, true, 'not_started', false),
  ('مصطفى صبحي فتحي', 'Nurse', '70139', null, false, true, 'not_started', false),
  ('مصطفى عبدالعزيز مصطفى', 'Nurse', '70140', null, false, true, 'not_started', false),
  ('مصطفى محمد صالح', 'Nurse', '70141', null, false, true, 'not_started', false),
  ('ملاك اشرف داؤود', 'Nurse', '70142', null, false, true, 'not_started', false),
  ('منار احمد طه', 'Nurse', '70143', null, false, true, 'not_started', false),
  ('مينا ملاك شحاته', 'Nurse', '70144', null, false, true, 'not_started', false),
  ('نسمة يسري عبد النبي', 'Nurse', '70145', null, false, true, 'not_started', false),
  ('نورهان احمد شوقي', 'Nurse', '70146', null, false, true, 'not_started', false),
  ('نورهان اشرف جابر', 'Nurse', '70147', null, false, true, 'not_started', false),
  ('نورهان مسعود صلاح', 'Nurse', '70148', null, false, true, 'not_started', false),
  ('هاجر احمد انور', 'Nurse', '70149', null, false, true, 'not_started', false),
  ('هاني رمضان فتحي', 'Nurse', '70150', null, false, true, 'not_started', false),
  ('هبة عبد العاطى عبد الفتاح', 'Nurse', '70151', null, false, true, 'not_started', false),
  ('هند احمد محمد', 'Nurse', '70152', null, false, true, 'not_started', false),
  ('ياسمين ماهر ابراهيم', 'Nurse', '70153', null, false, true, 'not_started', false),
  ('يوسف رافت ميخائيل', 'Nurse', '70154', null, false, true, 'not_started', false),
  ('يوسف عطية عبدالخالق', 'Nurse', '70155', null, false, true, 'not_started', false),
  ('يوسف محمد عطا', 'Nurse', '70156', null, false, true, 'not_started', false),
  ('احمد السيد ابراهيم', 'Administration', '70157', null, false, true, 'not_started', false),
  ('سعد السيد ن', 'Administration', '70158', null, false, true, 'not_started', false),
  ('كريم محمد الهامي مطر', 'Administration', '70159', null, false, true, 'not_started', false),
  ('نورهان من محمود', 'Administration', '70160', null, false, true, 'not_started', false),
  ('اسلام احمد عبد الرحمن', 'Nurse', '70161', null, false, true, 'not_started', false),
  ('منار محمد عيد', 'Nurse', '80000', null, false, true, 'not_started', false),
  ('محمد عمر احمد عثمان', 'Nurse', '80001', null, false, true, 'not_started', false),
  ('منار ناجي محمد', 'Nurse', '80002', null, false, true, 'not_started', false),
  ('زياد نادي محمد', 'Nurse', '80003', null, false, true, 'not_started', false),
  ('عمرو رأفت احمد', 'Nurse', '80004', null, false, true, 'not_started', false),
  ('مصطفى مجدى فاروق غيط', 'Doctor', '80005/1234', null, false, true, 'not_started', false),
  ('محمود اسامه ابو العلا', 'Doctor', '80006/1234', null, false, true, 'not_started', false),
  ('ياسمين علاء قناوى', 'Nurse', '80036/1234', null, false, true, 'not_started', false),
  ('احمد عبدالله رجب', 'Doctor', '80007/1234', null, false, true, 'not_started', false),
  ('احمد السقطى احمد', 'Nurse', '80037/1234', null, false, true, 'not_started', false),
  ('محمد هدية زهران', 'Nurse', '80008/1234', null, false, true, 'not_started', false),
  ('مصطفى طلعت محمود', 'Nurse', null, null, false, true, 'not_started', true),
  ('زينب فرحات ياسين', 'Nurse', '80010/1234', null, false, true, 'not_started', false),
  ('احمد حمدى احمد احمد', 'Nurse', '80011/1234', null, false, true, 'not_started', false),
  ('محمد نبيل حامد', 'Nurse', '80012/1234', null, false, true, 'not_started', false),
  ('احمد جمعه فتحى', 'Doctor', '80013/1234', null, false, true, 'not_started', false),
  ('احمد محمد عبد الحميد الشرع', 'Doctor', '80014/1234', null, false, true, 'not_started', false),
  ('محمد الغزالى غريب سعد', 'Doctor', '80015/1234', null, false, true, 'not_started', false),
  ('عبدالله ناصر احمد حميد', 'Nurse', '80016/1234', null, false, true, 'not_started', false),
  ('فهد ين مرزوق ن', 'Nurse', '80017/1234', null, false, true, 'not_started', false),
  ('محمود عماد الدين ابراهيم حواس', 'Nurse', '80018/1234', null, false, true, 'not_started', false),
  ('فوزي كمال كمال عبدالهادي', 'Doctor', '70001/1234', null, false, true, 'not_started', false),
  ('احمد محمد احمد السيد', 'Nurse', '80019/1234', null, false, true, 'not_started', false),
  ('وليد نصر الدين', 'Nurse', '80020/1234', null, false, true, 'not_started', false),
  ('اسلام محمد عبدالعزيز علي', 'Nurse', '80021/1234', null, false, true, 'not_started', false),
  ('احمد كمال سيد علي', 'Nurse', '80022/1234', null, false, true, 'not_started', false),
  ('احمد علي عبدالحكم', 'Nurse', '80023/1234', null, false, true, 'not_started', false),
  ('ملاك اشرف داود', 'Nurse', '80024/1234', null, false, true, 'not_started', false),
  ('احمد سمير عبدالحميد', 'Nurse', '80025/1234', null, false, true, 'not_started', false),
  ('وسام محمد محمد', 'Nurse', '80026/1234', null, false, true, 'not_started', false),
  ('هيثم ماجد احمد', 'Nurse', '80035/1234', null, false, true, 'not_started', false),
  ('احمد رجب رمضان', 'Nurse', '80027/1234', null, false, true, 'not_started', false),
  ('احمد محمد عبد الفتاح', 'Doctor', '80028/1234', null, false, true, 'not_started', false),
  ('احمد عمران محمود', 'Doctor', '80029/1234', null, false, true, 'not_started', false),
  ('محمد على محمد', 'Doctor', '80030/1234', null, false, true, 'not_started', false),
  ('احمد رمضان هجان', 'Nurse', '80031/1234', null, false, true, 'not_started', false),
  ('محمد مجدي نين', 'Nurse', '80032/1234', null, false, true, 'not_started', false),
  ('اميرة محمد احمد', 'Nurse', '80034/1234', null, false, true, 'not_started', false),
  ('احمد رجب رمضان', 'Nurse', '80027', null, false, true, 'not_started', false),
  ('احمد رجب علي', 'Nurse', '9136', null, false, true, 'not_started', false),
  ('محمد السيد عبدالله منصور', 'Nurse', '9147', null, false, true, 'not_started', false),
  ('محمد نجيب عبد الحميد', 'Nurse', '9137', null, false, true, 'not_started', false),
  ('احمد سعد شفيق', 'Doctor', '9138', null, false, true, 'not_started', false),
  ('خنساء عبدالله احمد', 'Nurse', '9139', null, false, true, 'not_started', false),
  ('محمد عبدالحميد عبدالعزيز', 'Doctor', '9140', null, false, true, 'not_started', false),
  ('محمد جمال سيد', 'Nurse', '9141', null, false, true, 'not_started', false),
  ('عبد الرحمن محمد رشدي', 'Nurse', '9142', null, false, true, 'not_started', false),
  ('عبدالرحمن ابراهيم ضحاوي', 'Nurse', '9143', null, false, true, 'not_started', false),
  ('محمود احمد العسوي', 'Doctor', '9148', null, false, true, 'not_started', false),
  ('احمد منصور قبيصي', 'Nurse', '9149', null, false, true, 'not_started', false),
  ('ياسمين عاطف سعيد', 'Nurse', '9150', null, false, true, 'not_started', false)
on conflict do nothing;

insert into public.staff_members (full_name, job_type, his_user_id, legacy_status, legacy_status_reviewed, is_active, registration_status, needs_review) values
  ('احمد حمد فتح محمد', 'Nurse', '9145', null, false, true, 'not_started', false),
  ('احمد عبد الباسط حمزه', 'Nurse', '9151', null, false, true, 'not_started', false),
  ('عبدالله ثروت فتوح محمد', 'Nurse', '9146', null, false, true, 'not_started', false),
  ('لمياء ابراهيم على', 'Nurse', '9156', null, false, true, 'not_started', false),
  ('فاطمة عبدالرحمن عبدالحميد', 'Nurse', '9157', null, false, true, 'not_started', false),
  ('احمد محمد كساب', 'Doctor', '9166', null, false, true, 'not_started', false),
  ('محمد راجح عبد الحميد ابو الوفا', 'Nurse', '9158', null, false, true, 'not_started', false),
  ('احمد عبد الحميد محمد اسماعيل', 'Nurse', '9159', null, false, true, 'not_started', false),
  ('محمد رمضان البسطويسى النبراوى', 'Nurse', '9160', null, false, true, 'not_started', false),
  ('محمد مصباح كمال', 'Nurse', '9152', null, false, true, 'not_started', false),
  ('خالد عبد الباسط احمد عثمان', 'Nurse', '9161', null, false, true, 'not_started', false),
  ('عبد الرحمن محمد فتحي شحاته', 'Nurse', '9162', null, false, true, 'not_started', false),
  ('هشام حسين سمير دراز', 'Nurse', '9163', null, false, true, 'not_started', false),
  ('سعيد يسرى سعيد محمود', 'Nurse', '9164', null, false, true, 'not_started', false),
  ('شروق محمد فوزى', 'Nurse', '9165', null, false, true, 'not_started', false),
  ('محمد نمر هاشم', 'Nurse', '9167', null, false, true, 'not_started', false),
  ('ابراهيم خيرى جمعه', 'Nurse', '9153', null, false, true, 'not_started', false),
  ('ممدوح عصام محروس', 'Nurse', '9168', null, false, true, 'not_started', false),
  ('علاء طلعت محمد', 'Nurse', '9154', null, false, true, 'not_started', false),
  ('مياده ايمن بيومي مصلحي', 'Nurse', '9169', null, false, true, 'not_started', false),
  ('عمر محمد خلف', 'Nurse', '9155', null, false, true, 'not_started', false),
  ('ابراهيم محمد نبوى محمود', 'Nurse', '70169', null, false, true, 'not_started', false),
  ('محمد عبدالنبي محمد', 'Nurse', '9179', null, false, true, 'not_started', false),
  ('محمود السيد العيسوى المتولى', 'Doctor', '9173', null, false, true, 'not_started', false),
  ('احمد خالد ابراهيم سلمان', 'Doctor', '9170', null, false, true, 'not_started', false),
  ('عماد محب ابراهيم', 'Nurse', '9171', null, false, true, 'not_started', false),
  ('محمود صبرى عباس هاشم', 'Nurse', '9172', null, false, true, 'not_started', false),
  ('احمد عبد المعطى احمد', 'Doctor', '9174', null, false, true, 'not_started', false),
  ('رحاب عبدالله ابو المجد عبد الحى', 'Nurse', '9175', null, false, true, 'not_started', false),
  ('ايمن السيد عوض', 'Nurse', '9176', null, false, true, 'not_started', false),
  ('عبده شعبان شحاته', 'Nurse', '9177', null, false, true, 'not_started', false),
  ('احمد شعبان عبد القوى جمعه', 'Nurse', '9178', null, false, true, 'not_started', false),
  ('حسام احمد', 'Nurse', '9180', null, false, true, 'not_started', false),
  ('احمد عماد السيد', 'Doctor', '9181', null, false, true, 'not_started', false),
  ('ممدوح جورج زاخر', 'Nurse', '9182', null, false, true, 'not_started', false),
  ('احمد عبد العال محمد', 'Nurse', '9183', null, false, true, 'not_started', false),
  ('مصطفى جلال محمد', 'Nurse', '9184', null, false, true, 'not_started', false),
  ('احمد محمود محرز', 'Nurse', '9185', null, false, true, 'not_started', false),
  ('عمرو عماد فرعلى', 'Nurse', '9187', null, false, true, 'not_started', false),
  ('احمد رمضان احمد السيد', 'Nurse', null, null, false, true, 'not_started', true),
  ('عمرو عماد فرعلى', 'Nurse', '9186', null, false, true, 'not_started', false),
  ('محمد السيد فراج', 'Nurse', null, null, false, true, 'not_started', false),
  ('مارك ميخائيل حسان', 'Nurse', null, null, false, true, 'not_started', false),
  ('دعاء ابراهيم السيد', 'Nurse', null, null, false, true, 'not_started', false),
  ('حبيبيه محمد عبد القادر', 'Nurse', null, null, false, true, 'not_started', false),
  ('احمد خالد عبد المنعم', 'Nurse', null, null, false, true, 'not_started', false),
  ('محمد عابد الغريب', 'Nurse', null, null, false, true, 'not_started', false),
  ('ماجده محمد عثمان', 'Nurse', null, null, false, true, 'not_started', false),
  ('محمد خاطر عيد خاطر', 'Nurse', null, null, false, true, 'not_started', false),
  ('احمد رضا محمد صالح', 'Nurse', null, null, false, true, 'not_started', false),
  ('زياد نبيل محمد موسى', 'Nurse', null, null, false, true, 'not_started', false)
on conflict do nothing;

-- If 0005 (multi-hospital) is already applied, attach the seeded staff to the first hospital
-- (otherwise they would have no hospital and stay hidden from every hospital user).
do $$
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'staff_members' and column_name = 'hospital_id') then
    update public.staff_members
       set hospital_id = (select id from public.hospitals where slug = 'ain-shams')
     where hospital_id is null;
  end if;
end $$;

