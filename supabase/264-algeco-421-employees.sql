-- 264: ALGECO S.A.R.L account 421 (Payments due to personnel): the 40 employee auxiliaries
-- from the accountant's Appendix A (Dolphin report, Release 4.3.76), 2026-12-11.
-- Each name becomes a contact of the company (reused when one already has exactly that
-- name) and gets its Dolphin number under 421 in partner_account_aux (249).
with emp(no, name) as (values
('360',$n$A.Hajj Ahmad$n$),
('366',$n$M.Khokan$n$),
('367',$n$M.Shahin$n$),
('369',$n$Anowar Hussein$n$),
('390',$n$A.Saroar$n$),
('399',$n$I.Molla$n$),
('410',$n$Hossein Kabir$n$),
('516',$n$Nawaf Saab$n$),
('672',$n$Lucie Balian$n$),
('1035',$n$M. Souin$n$),
('1271',$n$Ayman Faisal Moussa 35$n$),
('1361',$n$Kevin Gemayel USD cash$n$),
('1448',$n$Fouad Hajji 150$n$),
('1667',$n$Basir Uddin$n$),
('1668',$n$Monir$n$),
('1671',$n$Rakib Hossen$n$),
('1672',$n$Saiful Islam$n$),
('1699',$n$Mounir el Fata$n$),
('1700',$n$Ibrahim Ahmad$n$),
('1720',$n$Abdel Rahman Ma3ach$n$),
('1728',$n$Mohamad Hajji$n$),
('1750',$n$Edy Chaccour$n$),
('1762',$n$Zoe Lahoud$n$),
('1804',$n$Bachar Hassani$n$),
('1811',$n$Ranam Makhlouf$n$),
('1813',$n$Mohamad Ali$n$),
('1826',$n$Anthony Jbeily$n$),
('1829',$n$Joseph Metri$n$),
('1830',$n$Ghinwa Zbib$n$),
('1832',$n$Georges Kassouf$n$),
('1850',$n$Antoun Bu Antoun$n$),
('1864',$n$Ahmad Charaffeddine$n$),
('1866',$n$Hady Zein eddine$n$),
('1909',$n$Noureddine Fata$n$),
('1934',$n$Marwan Masri$n$),
('1947',$n$Hisham Berro$n$),
('1948',$n$MD Alamin$n$),
('1957',$n$Naji Farhat$n$),
('1962',$n$Naser Alhamad$n$),
('1983',$n$Abdallah Teraani$n$)
), co as (select id, org_id from public.companies where id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1'),
acct as (select id from public.accounts where company_id = (select id from co) and code = '421'),
ins as (
  insert into public.partners (org_id, company_id, name, is_company, is_customer, is_vendor, is_active)
  select (select org_id from co), (select id from co), e.name, false, false, false, true
    from emp e
   where not exists (select 1 from public.partners p where p.company_id = (select id from co) and lower(trim(p.name)) = lower(trim(e.name)))
  returning id, name
),
allp as (
  select e.no, coalesce((select i.id from ins i where i.name = e.name),
                        (select p.id from public.partners p where p.company_id = (select id from co) and lower(trim(p.name)) = lower(trim(e.name)) order by p.created_at limit 1)) pid
    from emp e
)
insert into public.partner_account_aux (company_id, account_id, partner_id, aux_no)
select (select id from co), (select id from acct), a.pid, a.no from allp a
on conflict do nothing;
