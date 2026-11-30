-- Knight Shift — Chunks 4–9 database changes (Nov 30, 2026)
--
-- 1. Shift overlap check: only shifts that actually hold a time slot
--    (approved / pending / swap in progress, with a person assigned)
--    can clash. Rejected, cancelled and open shifts no longer block.
-- 2. Shift swaps move to server steps (request_swap, respond_to_swap),
--    so employees can no longer edit shift rows directly for swaps.
-- 3. delete_my_account(): lets a signed-in person delete their own
--    login (required by Apple and Google for apps with sign-up).
--
-- Safe to run more than once.

-- ---------- 1. Overlap check ----------
create or replace function public.prevent_shift_overlap()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.user_id is null
     or new.status not in ('approved', 'pending', 'swap_requested', 'swap_pending') then
    return new;
  end if;

  if exists (
    select 1
    from public.shifts s
    where s.user_id = new.user_id
      and s.company_id = new.company_id
      and s.id <> new.id
      and s.status in ('approved', 'pending', 'swap_requested', 'swap_pending')
      and tsrange(s.start_time, s.end_time) && tsrange(new.start_time, new.end_time)
  ) then
    raise exception 'This person already has a shift at that time';
  end if;

  return new;
end;
$$;

-- ---------- 2. Swaps ----------
-- Employees could previously edit shift rows for swaps; that path is
-- replaced by the two functions below. Claiming an open shift still
-- works directly (open -> pending, assigned to yourself).
drop policy if exists shifts_update on public.shifts;
create policy shifts_update on public.shifts for update to authenticated
  using (
    public.is_company_manager(company_id)
    or (status = 'open' and user_id is null and public.is_company_member(company_id))
  )
  with check (
    public.is_company_manager(company_id)
    or (user_id = auth.uid() and status = 'pending' and public.is_company_member(company_id))
  );

create or replace function public.request_swap(p_shift_id uuid, p_target_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shift public.shifts%rowtype;
  v_now timestamp;
begin
  select * into v_shift from public.shifts where id = p_shift_id for update;
  if not found then
    raise exception 'Shift not found';
  end if;
  if v_shift.user_id is distinct from auth.uid() then
    raise exception 'You can only offer your own shifts';
  end if;
  if v_shift.status <> 'approved' then
    raise exception 'Only approved shifts can be swapped';
  end if;
  select now() at time zone coalesce(c.time_zone, 'America/Los_Angeles')
    into v_now from public.companies c where c.id = v_shift.company_id;
  if v_shift.start_time <= v_now then
    raise exception 'This shift has already started';
  end if;
  if p_target_user_id is null or p_target_user_id = auth.uid() then
    raise exception 'Choose a coworker to swap with';
  end if;
  if not exists (
    select 1 from public.company_members
    where company_id = v_shift.company_id and user_id = p_target_user_id
  ) then
    raise exception 'That person is not on this team';
  end if;

  update public.shifts
     set status = 'swap_requested',
         swap_target_user_id = p_target_user_id,
         status_changed_at = now(),
         status_changed_by = auth.uid()
   where id = p_shift_id;
end;
$$;

create or replace function public.respond_to_swap(p_shift_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shift public.shifts%rowtype;
begin
  select * into v_shift from public.shifts where id = p_shift_id for update;
  if not found
     or v_shift.status <> 'swap_requested'
     or v_shift.swap_target_user_id is distinct from auth.uid() then
    raise exception 'This swap request is no longer available';
  end if;

  if p_accept then
    if exists (
      select 1 from public.shifts s
      where s.user_id = auth.uid()
        and s.company_id = v_shift.company_id
        and s.status in ('approved', 'pending', 'swap_requested', 'swap_pending')
        and tsrange(s.start_time, s.end_time) && tsrange(v_shift.start_time, v_shift.end_time)
    ) then
      raise exception 'You already have a shift at that time';
    end if;
    update public.shifts
       set status = 'swap_pending',
           status_changed_at = now(),
           status_changed_by = auth.uid()
     where id = p_shift_id;
  else
    update public.shifts
       set status = 'approved',
           swap_target_user_id = null,
           status_changed_at = now(),
           status_changed_by = auth.uid()
     where id = p_shift_id;
  end if;
end;
$$;

revoke all on function public.request_swap(uuid, uuid) from public, anon;
revoke all on function public.respond_to_swap(uuid, boolean) from public, anon;
grant execute on function public.request_swap(uuid, uuid) to authenticated;
grant execute on function public.respond_to_swap(uuid, boolean) to authenticated;

-- ---------- 3. Delete my account ----------
-- Work history (punches, payroll, past shifts) stays with the company
-- as a business record; the login, profile, memberships and comments
-- are removed. Future shifts go back to the team as open shifts.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_company record;
begin
  if v_me is null then
    raise exception 'Please sign in again';
  end if;

  -- Don't leave a team without a manager.
  for v_company in
    select c.id, c.name
    from public.companies c
    join public.company_members m on m.company_id = c.id and m.user_id = v_me
    where m.role in ('manager', 'admin')
      and exists (select 1 from public.company_members o
                  where o.company_id = c.id and o.user_id <> v_me)
      and not exists (select 1 from public.company_members o
                      where o.company_id = c.id and o.user_id <> v_me
                        and o.role in ('manager', 'admin'))
  loop
    raise exception 'You are the only manager of "%". Make someone else a manager first.', v_company.name;
  end loop;

  -- Future shifts go back to the team.
  update public.shifts s
     set user_id = null, status = 'open', swap_target_user_id = null
    from public.companies c
   where s.company_id = c.id
     and s.user_id = v_me
     and s.start_time > (now() at time zone coalesce(c.time_zone, 'America/Los_Angeles'))
     and s.status in ('approved', 'swap_requested', 'swap_pending');
  delete from public.shifts s
   using public.companies c
   where s.company_id = c.id
     and s.user_id = v_me
     and s.status = 'pending'
     and s.start_time > (now() at time zone coalesce(c.time_zone, 'America/Los_Angeles'));
  update public.shifts
     set status = 'approved', swap_target_user_id = null
   where swap_target_user_id = v_me and status in ('swap_requested', 'swap_pending');

  -- Clear references that would block removing the login.
  update public.shifts set status_changed_by = null where status_changed_by = v_me;
  update public.time_off_requests set status_changed_by = null where status_changed_by = v_me;
  update public.incident_reports set submitted_by_user_id = null where submitted_by_user_id = v_me;
  update public.incident_reports set reported_user_id = null where reported_user_id = v_me;
  update public.incident_reports set resolved_by = null where resolved_by = v_me;
  update public.shift_checklist_completions set completed_by = null where completed_by = v_me;
  update public.time_entry_audit_log set changed_by = null where changed_by = v_me;
  delete from public.shift_comments where user_id = v_me;
  begin
    update storage.objects set owner = null where owner = v_me;
  exception when others then
    null; -- older/newer storage layouts; not needed to delete the login
  end;

  delete from public.company_members where user_id = v_me;
  delete from public.company_invites where invited_by = v_me and status = 'pending';
  delete from auth.users where id = v_me;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- ---------- Report ----------
select 'check: swap steps installed (want 2)' as check,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname in ('request_swap', 'respond_to_swap'))::text as result
union all
select 'check: delete account step installed (want 1)',
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname = 'delete_my_account')::text
union all
select 'check: overlap ignores rejected shifts (want yes)',
       case when pg_get_functiondef('public.prevent_shift_overlap'::regproc) like '%swap_pending%'
            then 'yes' else 'no' end;
