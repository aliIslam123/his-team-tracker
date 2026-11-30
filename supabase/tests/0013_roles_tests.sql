-- HIS Team Tracker — role / permission tests for 0013_roles_cleanup.sql.
-- Run in the Supabase SQL Editor (as postgres) on a TEST project. One transaction, always rolls back.

begin;

create schema if not exists tests;

create or replace function tests.assert(cond boolean, msg text) returns void
language plpgsql as $$
begin
  if coalesce(cond, false) then raise notice 'PASS: %', msg;
  else raise exception 'FAIL: %', msg; end if;
end $$;

create or replace function tests.expect_error(stmt text, msg text) returns void
language plpgsql as $$
begin
  execute stmt;
  raise exception 'FAIL (no error raised): %', msg;
exception
  when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    raise notice 'PASS (blocked): % — %', msg, sqlerrm;
end $$;

-- ---------------------------------------------------------------------------
-- Fixtures: 1 hospital, super / admin / supervisor / two members
-- ---------------------------------------------------------------------------
do $$
declare
  v_h uuid; v_h2 uuid;
begin
  delete from auth.users where email like '%@role-test.local';
  insert into public.hospitals (name, slug) values ('Roles Test A', 'roles-test-a') returning id into v_h;
  insert into public.hospitals (name, slug) values ('Roles Test B', 'roles-test-b') returning id into v_h2;

  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          created_at, updated_at, raw_user_meta_data, raw_app_meta_data)
  select '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
         u || '@role-test.local', crypt('x', gen_salt('bf')), now(), now(), now(),
         jsonb_build_object('full_name', u, 'username', u, 'role', r), '{"provider":"email"}'
    from (values ('rsuper','super_admin'),('radmin','hospital_admin'),('rsup','supervisor'),
                 ('rmem1','member'),('rmem2','member')) as x(u, r);

  update public.profiles set hospital_id = v_h
   where email in ('radmin@role-test.local','rsup@role-test.local','rmem1@role-test.local','rmem2@role-test.local');
end $$;

create or replace function tests.uid(p_user text) returns uuid language sql stable security definer as $$
  select id from auth.users where email = p_user || '@role-test.local' $$;

-- the checks below run as the `authenticated` role, so it must be allowed to call the helpers
grant usage on schema tests to authenticated;
grant execute on all functions in schema tests to authenticated;

-- ---------------------------------------------------------------------------
-- 1) has_permission matrix (defaults)
-- ---------------------------------------------------------------------------
do $$
begin
  perform tests.assert(public.has_permission(tests.uid('rsuper'), 'hospitals.manage'), 'super: hospitals.manage');
  perform tests.assert(not public.has_permission(tests.uid('radmin'), 'hospitals.manage'), 'admin: no hospitals.manage');
  perform tests.assert(not public.has_permission(tests.uid('radmin'), 'comparison.view'), 'admin: no comparison.view');
  perform tests.assert(public.has_permission(tests.uid('radmin'), 'activity.view'), 'admin: activity.view by default');
  perform tests.assert(not public.has_permission(tests.uid('rsup'), 'activity.view'), 'supervisor: no activity.view by default');
  perform tests.assert(public.has_permission(tests.uid('rsup'), 'staff.manage'), 'supervisor: staff.manage');
  perform tests.assert(not public.has_permission(tests.uid('rsup'), 'data.sensitive'), 'supervisor: no data.sensitive by default');
  perform tests.assert(public.has_permission(tests.uid('radmin'), 'data.sensitive'), 'admin: data.sensitive by default');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'data.sensitive'), 'member: no data.sensitive');
  perform tests.assert(public.has_permission(tests.uid('rsup'), 'users.manage'), 'supervisor: users.manage (members only, enforced by API)');
  perform tests.assert(not public.has_permission(tests.uid('rsup'), 'staff.import'), 'removed key staff.import is never granted');
  perform tests.assert(not public.has_permission(tests.uid('rsup'), 'analytics.view'), 'removed key analytics.view is never granted');
  perform tests.assert(public.has_permission(tests.uid('rmem1'), 'beds.assigned'), 'member: beds.assigned');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'staff.manage'), 'member: no staff.manage');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'users.manage'), 'member: no users.manage');
end $$;

-- ---------------------------------------------------------------------------
-- 2) overrides: honoured only for the keys a role may toggle
-- ---------------------------------------------------------------------------
do $$
begin
  update public.profiles set permissions = '{"activity.view": true, "followups.manage": false}' where id = tests.uid('rsup');
  perform tests.assert(public.has_permission(tests.uid('rsup'), 'activity.view'), 'override can switch activity.view ON for a supervisor');
  perform tests.assert(not public.has_permission(tests.uid('rsup'), 'followups.manage'), 'override can switch followups.manage OFF for a supervisor');

  update public.profiles set permissions = '{"staff.manage": true, "users.manage": true, "hospitals.manage": true, "beds.assigned": false}' where id = tests.uid('rmem1');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'staff.manage'), 'override cannot lift a member to staff.manage');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'users.manage'), 'override cannot grant users.manage');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'hospitals.manage'), 'override cannot grant hospitals.manage');
  perform tests.assert(not public.has_permission(tests.uid('rmem1'), 'beds.assigned'), 'override can switch beds.assigned OFF for a member');

  update public.profiles set permissions = '{}' where id in (tests.uid('rsup'), tests.uid('rmem1'));
end $$;

-- ---------------------------------------------------------------------------
-- 3) data: staff, evaluation + follow-up of member 1, an escalation draft
-- ---------------------------------------------------------------------------
do $$
declare
  v_h uuid := (select id from public.hospitals where slug = 'roles-test-a');
  v_s1 uuid; v_s2 uuid; v_i uuid;
begin
  insert into public.staff_members (full_name, job_type, hospital_id) values ('Role Staff 1', 'Nurse', v_h) returning id into v_s1;
  insert into public.staff_members (full_name, job_type, hospital_id) values ('Role Staff 2', 'Nurse', v_h) returning id into v_s2;
  update public.staff_members set assigned_to = tests.uid('rmem2') where id = v_s2;

  insert into public.interactions (hospital_id, staff_member_id, reporter_name, reporter_phone, recorded_by, interaction_type, outcome)
    values (v_h, v_s1, 'R', '01000000000', tests.uid('rmem1'), 'evaluation', 'registered') returning id into v_i;

  insert into public.follow_ups (hospital_id, staff_member_id, interaction_id, due_date, status, created_by)
    values (v_h, v_s1, v_i, current_date + 1, 'scheduled', tests.uid('rsup'));   -- belongs to member 1 (his evaluation)
  insert into public.follow_ups (hospital_id, staff_member_id, due_date, status, created_by)
    values (v_h, v_s2, current_date + 1, 'scheduled', tests.uid('rsup'));        -- staff assigned to member 2

  insert into public.escalation_drafts (hospital_id, staff_member_id, total_points, status, draft_text)
    values (v_h, v_s1, -3, 'draft', 'x');
end $$;

set role authenticated;

-- ---------------------------------------------------------------------------
-- 4) member 1: own follow-up only, no escalations, cannot write managers' things
-- ---------------------------------------------------------------------------
do $$
declare v_fu uuid; v_n int;
begin
  perform set_config('request.jwt.claim.sub', tests.uid('rmem1')::text, true);

  select count(*) into v_n from public.follow_ups where hospital_id = (select id from public.hospitals where slug = 'roles-test-a');
  perform tests.assert(v_n = 1, 'member 1 sees exactly his own follow-up (got ' || v_n || ')');

  select id into v_fu from public.follow_ups limit 1;
  update public.follow_ups set status = 'completed' where id = v_fu;
  perform tests.assert((select status from public.follow_ups where id = v_fu) = 'completed', 'member 1 can complete his own follow-up');

  select count(*) into v_n from public.escalation_drafts;
  perform tests.assert(v_n = 0, 'member cannot read escalation drafts');

  perform tests.expect_error(
    $q$ insert into public.escalation_drafts (hospital_id, staff_member_id, total_points, status, draft_text)
        select hospital_id, id, -3, 'draft', 'x' from public.staff_members limit 1 $q$,
    'member cannot create an escalation');
  perform tests.expect_error(
    $q$ insert into public.follow_ups (hospital_id, staff_member_id, due_date, status, created_by)
        select hospital_id, id, current_date, 'scheduled', auth.uid() from public.staff_members limit 1 $q$,
    'member cannot create a follow-up');
  perform tests.expect_error($q$ select public.reset_staff_score((select id from public.staff_members limit 1)) $q$, 'member cannot reset a score');
end $$;

-- member 2 sees only the follow-up of his assigned staff
do $$
declare v_n int;
begin
  perform set_config('request.jwt.claim.sub', tests.uid('rmem2')::text, true);
  select count(*) into v_n from public.follow_ups;
  perform tests.assert(v_n = 1, 'member 2 sees only the follow-up of his assigned staff (got ' || v_n || ')');
  update public.follow_ups set status = 'cancelled';
  perform tests.assert((select count(*) from public.follow_ups where status = 'cancelled') = 1, 'member 2 updates only what he can see');
end $$;

-- ---------------------------------------------------------------------------
-- 5) supervisor: sees everything; followups.manage / staff.manage switches really bite
-- ---------------------------------------------------------------------------
reset role;
select set_config('request.jwt.claim.sub', '', true);   -- act as the SQL editor (no signed-in user)
update public.profiles set permissions = '{}' where id = tests.uid('rsup');
set role authenticated;

do $$
declare v_n int; v_s uuid;
begin
  perform set_config('request.jwt.claim.sub', tests.uid('rsup')::text, true);

  select count(*) into v_n from public.follow_ups;
  perform tests.assert(v_n = 2, 'supervisor sees both follow-ups');
  select count(*) into v_n from public.escalation_drafts;
  perform tests.assert(v_n = 1, 'supervisor reads escalation drafts');
  select count(*) into v_n from public.audit_logs;
  perform tests.assert(v_n = 0, 'supervisor reads no audit rows by default (activity.view off)');

  select id into v_s from public.staff_members where full_name = 'Role Staff 1';
  perform tests.expect_error(format('select public.reset_staff_score(%L)', v_s), 'supervisor cannot reset a score by default');
  perform tests.expect_error(format('select public.clear_staff_evaluations(%L)', v_s), 'supervisor cannot clear evaluations by default');
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
update public.profiles set permissions = '{"staff.manage": false, "activity.view": true, "data.sensitive": true}' where id = tests.uid('rsup');
set role authenticated;

do $$
declare v_s uuid; v_n int;
begin
  perform set_config('request.jwt.claim.sub', tests.uid('rsup')::text, true);
  select id into v_s from public.staff_members where full_name = 'Role Staff 1';
  perform public.reset_staff_score(v_s, 'test');
  perform tests.assert(true, 'data.sensitive ON lets a supervisor reset a score');
  perform tests.expect_error(
    $q$ insert into public.staff_members (full_name, job_type, hospital_id)
        values ('Blocked', 'Nurse', (select id from public.hospitals where slug = 'roles-test-a')) $q$,
    'staff.manage OFF blocks creating staff');
  select count(*) into v_n from public.audit_logs;
  perform tests.assert(v_n >= 1, 'activity.view ON lets the supervisor read the audit log (got ' || v_n || ')');
end $$;

-- ---------------------------------------------------------------------------
-- 6) hospital admin: full hospital, activity log by default
-- ---------------------------------------------------------------------------
do $$
declare v_n int;
begin
  perform set_config('request.jwt.claim.sub', tests.uid('radmin')::text, true);
  select count(*) into v_n from public.audit_logs;
  perform tests.assert(v_n >= 1, 'hospital admin reads the audit log by default');
  select count(*) into v_n from public.follow_ups;
  perform tests.assert(v_n = 2, 'hospital admin sees all follow-ups');
end $$;

reset role;
rollback;
