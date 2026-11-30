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
