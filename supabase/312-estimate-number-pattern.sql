-- 312: the number of the next estimate, worked out in the database.
--
-- Two things the browser could not do. It only saw the bids the person may open, so somebody
-- with a private client list would be handed a number that is already in use. And it only knew
-- PREFIX/year/number, while a company moving in from a paper register keeps its own style, for
-- example Q.1042.26, where the running number sits in the middle and carries on over the years.
--
-- The prefix of the Tender / estimate row of Document Numbering may now be a whole pattern:
-- {no} is the running number, {yy} or {yyyy} the year. With a pattern the count carries on from
-- the highest number of that shape, whatever its year. Without {no} nothing changes.
--
-- Undo: drop function public.next_tender_number(uuid);

create or replace function public.next_tender_number(p_company uuid)
returns text
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_prefix text; v_pad int; v_year boolean; v_rx text; v_max bigint; v_no text;
begin
  if p_company is null or not exists (select 1 from public.my_company_ids() c where c = p_company) then
    raise exception 'You do not have access to this company.' using errcode = '42501';
  end if;
  select nullif(btrim(ns.prefix), ''), ns.padding, ns.use_year into v_prefix, v_pad, v_year
    from public.number_sequences ns where ns.company_id = p_company and ns.doc_type = 'TND' limit 1;
  v_prefix := coalesce(v_prefix, 'TND'); v_pad := coalesce(v_pad, 4); v_year := coalesce(v_year, true);
  if position('{no}' in v_prefix) = 0 then
    v_prefix := v_prefix || case when v_year then '/' || to_char(current_date, 'YYYY') else '' end || '/{no}';
    v_rx := '^' || regexp_replace(v_prefix, '([.*+?^$()\[\]|\\{}])', '\\\1', 'g');
    v_rx := replace(v_rx, '\{no\}', '\D*(\d+)\s*$');
  else
    -- an option or a variation keeps the number of its bid and adds /2, /3
    v_rx := '^' || regexp_replace(v_prefix, '([.*+?^$()\[\]|\\{}])', '\\\1', 'g') || '(?:/\d+)?\s*$';
    v_rx := replace(replace(replace(v_rx, '\{no\}', '(\d+)'), '\{yyyy\}', '\d{4}'), '\{yy\}', '\d{2}');
  end if;
  select coalesce(max((regexp_match(t.number, v_rx, 'i'))[1]::bigint), 0) + 1 into v_max
    from public.tenders t where t.company_id = p_company and t.number ~* v_rx and length((regexp_match(t.number, v_rx, 'i'))[1]) < 16;
  v_no := lpad(v_max::text, greatest(v_pad, length(v_max::text)), '0');
  return replace(replace(replace(v_prefix, '{no}', v_no), '{yyyy}', to_char(current_date, 'YYYY')), '{yy}', to_char(current_date, 'YY'));
end $fn$;

revoke all on function public.next_tender_number(uuid) from public, anon;
grant execute on function public.next_tender_number(uuid) to authenticated;
