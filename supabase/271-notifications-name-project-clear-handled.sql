-- Overdue-task reminders name the project (Kevin, 2026-12-16): "in the task
-- overdue notification shouldnt i know wich project were talking about ?"
-- Body was "Due 18 Jul"; now "<Project> · due 18 Jul". Only the task block of
-- run_orbit_automations() changes; the invoice block is copied as it is live.
create or replace function public.run_orbit_automations()
 returns void
 language plpgsql
 security definer
 SET search_path TO 'public'
AS $function$
begin
  -- overdue execution tasks (not done), one reminder per task per ~day, to the assignee only
  insert into public.notifications (company_id, employee_id, kind, title, body, link_action, link_id, actor_name)
  select t.company_id, t.assignee_id, 'reminder', 'Task overdue: ' || t.name,
         coalesce(nullif(p.name, '') || ' · due ', 'Due ') || to_char(t.date_deadline, 'DD Mon'), 'task', t.id, 'Orbit'
  from public.project_tasks t
  left join public.projects p on p.id = t.project_id
  where t.is_agile = true and coalesce(t.board_stage,'') <> 'done'
    and t.assignee_id is not null
    and t.date_deadline is not null and t.date_deadline < current_date
    and not exists (select 1 from public.notifications n
                    where n.link_id = t.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');

  -- overdue customer invoices with a balance
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select i.company_id, 'reminder', 'Invoice overdue: ' || coalesce(i.number,''),
         'Balance ' || coalesce(i.currency_code,'') || ' ' || to_char(coalesce(i.amount_residual,0),'FM999G999G990D00'),
         'inv.out', i.id, 'Orbit'
  from public.invoices i
  where i.move_type = 'out_invoice' and coalesce(i.state,'') = 'posted'
    and coalesce(i.amount_residual,0) > 0
    and i.due_date is not null and i.due_date < current_date
    and not exists (select 1 from public.notifications n
                    where n.link_id = i.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');
end $function$;

-- reminders already sent and still unread get the project name too (text only)
update public.notifications n
   set body = p.name || ' · due ' || substr(n.body, 5)
  from public.project_tasks t
  join public.projects p on p.id = t.project_id
 where n.kind = 'reminder' and n.link_action = 'task' and n.link_id = t.id
   and n.is_read = false and n.body like 'Due %' and coalesce(p.name, '') <> '';

-- Ask alerts the reader already handled: mark read once. An alert to an admin
-- is handled when that admin (or Claude for them) replied after it; any alert
-- on a request marked done is handled. A requester's alert about an open reply
-- stays unread. From now on the app clears them when the chat is opened
-- (notifSeen in js/app.js).
update public.notifications n
   set is_read = true
  from public.ask_requests r
 where n.kind = 'ask' and n.link_action = 'ask.inbox' and n.link_id = r.id and n.is_read = false
   and (r.status = 'done'
        or (n.user_id is distinct from r.requester_id
            and exists (select 1 from public.ask_messages m
                         where m.request_id = r.id and m.created_at > n.created_at
                           and m.author_kind in ('admin', 'assistant'))));
