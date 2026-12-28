-- One attendance record. The day a person worked lives in hr_time_days, whether the clock, a
-- foreman or the office wrote it. hr_attendances (one row per check in) was never filled by
-- any company, yet the tip pool still took its hours from it, so a pool could never fill
-- itself in. It reads the day record now. The old table is left alone, empty.
CREATE OR REPLACE FUNCTION public.tip_pool_allocate(p_pool uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.tip_pools; v_total numeric; v_base numeric; v_n int; v_seeded int := 0;
begin
  select * into v_p from public.tip_pools where id = p_pool;
  if v_p.id is null then raise exception 'That tip pool no longer exists.'; end if;
  if auth.uid() is not null and not public.can_write_app(v_p.company_id, '{employees,kitchen,pos,counter}'::text[]) then
    raise exception 'Your role cannot work on a tip pool. It needs Work in People, Kitchen or the till.';
  end if;
  if coalesce(v_p.status, '') = 'paid' then raise exception 'This pool has been paid out and cannot be split again.'; end if;

  v_total := round(coalesce(v_p.card_tips, 0) + coalesce(v_p.cash_tips_declared, 0)
                   + case when coalesce(v_p.share_service_charge, true) then coalesce(v_p.service_charge, 0) else 0 end, 2);
  if v_total <= 0 then raise exception 'There is nothing in this pool yet. Pull the takings, or declare the cash tips.'; end if;

  select count(*) into v_n from public.tip_allocations where pool_id = p_pool;
  if v_n = 0 then
    insert into public.tip_allocations (company_id, pool_id, employee_id, hours, points, amount)
    select v_p.company_id, p_pool, a.employee_id, round(sum(a.h), 2), 1, 0
      from (select d.employee_id,
                   extract(epoch from (d.time_out - d.time_in + case when d.time_out < d.time_in then interval '24 hours' else interval '0' end)) / 3600 as h
              from public.hr_time_days d join public.hr_employees e on e.id = d.employee_id
             where d.company_id = v_p.company_id
               and (v_p.store_id is null or e.store_id = v_p.store_id)
               and d.work_date between v_p.period_start and v_p.period_end
               and d.kind not in ('absent', 'leave', 'holiday')
               and d.time_in is not null and d.time_out is not null) a
     group by a.employee_id
    having round(sum(a.h), 2) > 0;
    v_seeded := (select count(*) from public.tip_allocations where pool_id = p_pool);
    if v_seeded = 0 then
      raise exception 'Nobody has hours clocked in this period. Add the people who worked it, with their hours, and split again.';
    end if;
  end if;

  if coalesce(v_p.method, 'hours') = 'points' then
    select coalesce(sum(coalesce(points, 0)), 0) into v_base from public.tip_allocations where pool_id = p_pool;
    if v_base <= 0 then raise exception 'This pool splits by points and nobody has any. Give each person their points, or split by hours.'; end if;
    update public.tip_allocations set amount = round(v_total * coalesce(points, 0) / v_base, 2) where pool_id = p_pool;
  elsif coalesce(v_p.method, 'hours') = 'equal' then
    select count(*) into v_n from public.tip_allocations where pool_id = p_pool;
    update public.tip_allocations set amount = round(v_total / v_n, 2) where pool_id = p_pool;
  else
    select coalesce(sum(coalesce(hours, 0)), 0) into v_base from public.tip_allocations where pool_id = p_pool;
    if v_base <= 0 then raise exception 'This pool splits by hours and nobody has any. Enter the hours each person worked, or split evenly.'; end if;
    update public.tip_allocations set amount = round(v_total * coalesce(hours, 0) / v_base, 2) where pool_id = p_pool;
  end if;

  -- rounding has to land somewhere, and the honest place is the largest share
  update public.tip_allocations t
     set amount = t.amount + (v_total - (select sum(amount) from public.tip_allocations where pool_id = p_pool))
   where t.id = (select id from public.tip_allocations where pool_id = p_pool order by amount desc, id limit 1)
     and abs(v_total - (select sum(amount) from public.tip_allocations where pool_id = p_pool)) > 0.004;

  update public.tip_pools set status = 'allocated' where id = p_pool;
  return jsonb_build_object('ok', true, 'total', v_total, 'people', (select count(*) from public.tip_allocations where pool_id = p_pool),
                            'seeded', v_seeded, 'method', coalesce(v_p.method, 'hours'));
end $function$;
