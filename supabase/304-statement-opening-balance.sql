-- 304: a statement payment can be part of the opening balance
--
-- Money received before the books moved to Orbit has no payment of its own: it sits
-- inside the balance imported for the client. A statement line could only point at a
-- payment, so such a line looked unrecorded, and recording it would have counted it
-- twice. A line can now point at the imported entry that already holds it.

alter table public.project_contract_lines
  add column if not exists opening_entry_id uuid references public.journal_entries(id) on delete set null;
create index if not exists idx_project_contract_lines_opening on public.project_contract_lines(opening_entry_id) where opening_entry_id is not null;

create or replace function public.project_contract_line_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare c public.project_contracts; p public.payments; v_used numeric; e public.journal_entries;
begin
  select * into c from public.project_contracts where id = new.contract_id;
  if c.id is null then raise exception 'Contract not found'; end if;
  if tg_op = 'UPDATE' and c.project_id <> old.project_id then raise exception 'A line cannot move to another project'; end if;
  new.company_id := c.company_id; new.project_id := c.project_id; new.updated_at := now();
  if new.payment_id is not null and (tg_op = 'INSERT' or new.payment_id is distinct from old.payment_id
       or new.amount <> old.amount or new.contract_id <> old.contract_id or new.kind <> old.kind) then
    if new.kind <> 'payment' then raise exception 'Only a payment line can point at a payment'; end if;
    select * into p from public.payments where id = new.payment_id for update;
    if p.id is null or p.company_id <> c.company_id or p.payment_type <> 'inbound' or p.state <> 'posted' then
      raise exception 'That payment cannot be used on this statement';
    end if;
    if p.currency_code = c.currency_code then
      select coalesce(sum(l.amount), 0) into v_used from public.project_contract_lines l where l.payment_id = p.id and l.id <> new.id;
      if v_used + new.amount > p.amount + 0.005 then
        raise exception 'Only % of this payment is left to place', to_char(greatest(p.amount - v_used, 0), 'FM999,999,999,990.00');
      end if;
    end if;
    new.from_books := true;
  end if;
  if new.payment_id is not null then
    new.opening_entry_id := null;   -- a recorded payment is the better link
  elsif new.opening_entry_id is not null and (tg_op = 'INSERT' or new.opening_entry_id is distinct from old.opening_entry_id
       or new.line_date <> old.line_date or new.kind <> old.kind) then
    if new.kind <> 'payment' then raise exception 'Only a payment line can be part of the opening balance'; end if;
    select * into e from public.journal_entries where id = new.opening_entry_id;
    if e.id is null or e.company_id <> c.company_id or e.state <> 'posted' or e.source_type is distinct from 'import'
       or not exists (select 1 from public.journal_lines jl join public.projects pr on pr.partner_id = jl.partner_id
                       where jl.entry_id = e.id and pr.id = c.project_id) then
      raise exception 'That entry does not hold this client''s opening balance';
    end if;
    if new.line_date > e.date then
      raise exception 'This payment is dated after the opening balance of %, so it cannot be part of it', to_char(e.date, 'DD/MM/YYYY');
    end if;
    new.from_books := false;
  end if;
  return new;
end $$;

create or replace function public.project_statement_data(p_company uuid, p_project uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_ids uuid[]; v_pay jsonb := null; v_open jsonb := null; v_partner uuid;
begin
  if p_company is null or not (p_company in (select public.my_company_ids())) or not public.can_see(p_company, 'costs')
     or not public.can_view_app(p_company, '{projects,site,accounting,sales}'::text[]) then
    raise exception 'Your role cannot open client statements';
  end if;
  select coalesce(array_agg(p.id), '{}') into v_ids from public.projects p
   where p.company_id = p_company and (p_project is null or p.id = p_project)
     and public.can_read_project_statement(p_company, p.id);
  if p_project is not null and cardinality(v_ids) = 0 then raise exception 'This project cannot be opened'; end if;

  if p_project is not null and public.can_view_app(p_company, '{accounting,sales}'::text[]) then
    select partner_id into v_partner from public.projects where id = p_project;
    select coalesce(jsonb_agg(to_jsonb(x) order by x.date, x.id), '[]'::jsonb) into v_pay from (
      select p.id, p.date, p.amount, p.currency_code, p.method, p.reference, p.memo, p.receipt_no,
             p.amount - coalesce(u.used, 0) as remaining
        from public.payments p
        left join lateral (
          select sum(case when c.currency_code = p.currency_code then l.amount else p.amount end) as used
            from public.project_contract_lines l join public.project_contracts c on c.id = l.contract_id
           where l.payment_id = p.id) u on true
       where p.company_id = p_company and p.partner_id = v_partner and p.payment_type = 'inbound' and p.state = 'posted'
         and p.amount - coalesce(u.used, 0) > 0.005) x;
    -- the balance brought over from the previous accounting system: the latest import that names the client
    select to_jsonb(o) into v_open from (
      select e.id, e.entry_number, e.date,
             (select coalesce(sum(jl.credit - jl.debit), 0) from public.journal_lines jl join public.journal_entries x on x.id = jl.entry_id
               where jl.partner_id = v_partner and x.company_id = p_company and x.state = 'posted' and x.source_type = 'import' and x.date <= e.date) as credit
        from public.journal_entries e
       where e.company_id = p_company and e.state = 'posted' and e.source_type = 'import'
         and exists (select 1 from public.journal_lines jl where jl.entry_id = e.id and jl.partner_id = v_partner)
       order by e.date desc, e.created_at desc limit 1) o;
  end if;

  return jsonb_build_object(
    'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'code', p.code, 'client', pt.name, 'partner_id', p.partner_id,
                   'is_active', p.is_active, 'date_start', p.date_start, 'client_contract_ref', p.client_contract_ref,
                   'contract_value', p.contract_value, 'original_value', p.original_value) order by p.name), '[]'::jsonb)
                   from public.projects p left join public.partners pt on pt.id = p.partner_id where p.id = any(v_ids)),
    'setups', (select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb) from public.project_statements s where s.project_id = any(v_ids)),
    'contracts', (select coalesce(jsonb_agg(to_jsonb(c) order by c.sequence, c.created_at), '[]'::jsonb) from public.project_contracts c where c.project_id = any(v_ids)),
    'lines', (select coalesce(jsonb_agg(to_jsonb(l) order by l.line_date, l.created_at), '[]'::jsonb) from public.project_contract_lines l where l.project_id = any(v_ids)),
    'variations', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'project_id', v.project_id, 'number', v.number, 'description', v.description,
                     'amount', v.amount, 'vdate', v.vdate, 'contract_id', v.contract_id) order by v.vdate, v.number), '[]'::jsonb)
                     from public.project_variations v where v.project_id = any(v_ids) and v.state = 'approved'),
    'payments', v_pay, 'opening', v_open);
end $$;

notify pgrst, 'reload schema';
