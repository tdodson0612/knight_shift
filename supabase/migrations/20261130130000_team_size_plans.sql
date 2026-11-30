-- Knight Shift — plans by team size (Nov 30, 2026)
--
-- Small (starter) up to 10 people, Team (professional) up to 30,
-- Business (enterprise) up to 75. Free trials get 75.
-- Joining a team past the limit is blocked with a clear message.
-- Safe to run more than once.

create or replace function public.company_people_limit(p_company_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when c.subscription_status = 'trialing' then 75
    when c.subscription_tier = 'professional' then 30
    when c.subscription_tier = 'enterprise' then 75
    else 10
  end
  from public.companies c
  where c.id = p_company_id;
$$;

create or replace function public.enforce_team_size()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_limit integer;
  v_count integer;
begin
  v_limit := coalesce(public.company_people_limit(new.company_id), 10);
  select count(*) into v_count
  from public.company_members
  where company_id = new.company_id;

  if v_count >= v_limit then
    raise exception 'This team is full for its plan (% people). A manager can upgrade in Billing.', v_limit;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_enforce_team_size on public.company_members;
create trigger trg_enforce_team_size
  before insert on public.company_members
  for each row execute function public.enforce_team_size();

revoke all on function public.company_people_limit(uuid) from public, anon;
grant execute on function public.company_people_limit(uuid) to authenticated;

select 'check: team size limit installed (want yes)' as check,
       case when exists (select 1 from pg_trigger where tgname = 'trg_enforce_team_size')
            then 'yes' else 'no' end as result;
