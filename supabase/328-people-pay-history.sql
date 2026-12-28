-- A person's pay is a history with dates, not one record somebody types over.
--   pay_change: from this day the person earns this. The terms in force end the day before
--   and a copy with the new pay starts, in one step, so a month in the middle of which the
--   pay changed is paid on both and last year's payslips still explain themselves.
-- The hours a person follows are also kept on the person, so a screen about attendance does
-- not have to read what they are paid.
alter table public.hr_contracts add column if not exists note text;
comment on column public.hr_contracts.note is 'Why these terms began: a raise, a move, a promotion.';

create or replace function public.pay_change(p_contract uuid, p_from date, p_wage numeric, p_basis text default null, p_shift uuid default null, p_note text default null)
returns uuid language plpgsql security invoker set search_path to 'public' as $function$
declare c hr_contracts; v_id uuid := gen_random_uuid();
begin
  select * into c from hr_contracts where id = p_contract for update;
  if c.id is null then raise exception 'These pay terms no longer exist, or your role cannot see salaries.'; end if;
  if c.state <> 'running' then raise exception 'These terms are not running any more. Change the ones that are.'; end if;
  if p_from is null then raise exception 'Say from which day the new pay counts.'; end if;
  if not (coalesce(p_wage, 0) > 0) then raise exception 'The new pay must be above 0.'; end if;
  if c.date_start is not null and p_from <= c.date_start then raise exception 'The new pay must start after the present terms did, on %. To correct those terms, edit them instead.', to_char(c.date_start, 'DD Mon YYYY'); end if;
  if c.date_end is not null and p_from > c.date_end then raise exception 'The present terms end on %, before the new pay would start.', to_char(c.date_end, 'DD Mon YYYY'); end if;
  if p_shift is not null and not exists (select 1 from hr_shifts where id = p_shift and company_id = c.company_id) then raise exception 'Those working hours belong to another company.'; end if;
  if exists (select 1 from hr_payslips s where s.contract_id = c.id and s.state in ('confirmed', 'paid') and s.date_to >= p_from) then
    raise exception 'A payslip that covers this day is already posted. Start the new pay after it, and put the difference on the next payslip.'; end if;
  update hr_contracts set date_end = p_from - 1 where id = c.id;
  if not found then raise exception 'Your role cannot change pay.'; end if;
  c.id := v_id; c.date_start := p_from; c.wage := p_wage; c.note := nullif(btrim(p_note), '');
  if p_basis in ('monthly', 'daily') then c.wage_basis := p_basis; end if;
  if p_shift is not null then c.shift_id := p_shift; end if;
  insert into hr_contracts select c.*;
  -- a draft month that contains the change is worked out again when it is next opened
  update hr_payslip_runs r set times_at = null where r.company_id = c.company_id and r.state = 'draft' and r.date_to >= p_from;
  return v_id;
end $function$;
revoke all on function public.pay_change(uuid, date, numeric, text, uuid, text) from public, anon;
grant execute on function public.pay_change(uuid, date, numeric, text, uuid, text) to authenticated;

create or replace function public.contract_shift_to_person() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.state = 'running' and new.shift_id is not null
     and (new.date_start is null or new.date_start <= current_date) and (new.date_end is null or new.date_end >= current_date) then
    update hr_employees set shift_id = new.shift_id where id = new.employee_id and shift_id is distinct from new.shift_id;
  end if;
  return new;
end $function$;
revoke all on function public.contract_shift_to_person() from public, anon, authenticated;
drop trigger if exists trg_contract_shift on public.hr_contracts;
create trigger trg_contract_shift after insert or update of shift_id, state, date_start, date_end on public.hr_contracts
  for each row execute function public.contract_shift_to_person();

update public.hr_employees e set shift_id = c.shift_id
  from public.hr_contracts c
 where c.employee_id = e.id and c.state = 'running' and c.shift_id is not null and e.shift_id is distinct from c.shift_id
   and (c.date_start is null or c.date_start <= current_date) and (c.date_end is null or c.date_end >= current_date);
