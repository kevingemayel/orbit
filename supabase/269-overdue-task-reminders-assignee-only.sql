-- Overdue-task reminders go to the task's assignee only (Ask inbox, Georges, 2026-12-16).
-- Before: a task with no assignee made a notification with no user and no
-- employee, which every member of the company sees. ALGECO had 33 old
-- unassigned tasks (ActiveCollab imports, due months ago), so everyone got the
-- same 33 "Task overdue" notifications every morning at 08:00 Beirut.
-- Now an unassigned task makes no reminder (it still shows as overdue in its
-- project), and the broadcast ones already sent are marked read.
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
         'Due ' || to_char(t.date_deadline, 'DD Mon'), 'task', t.id, 'Orbit'
  from public.project_tasks t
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

-- the unassigned-task reminders already sent to everyone: mark read (nothing deleted)
update public.notifications
   set is_read = true
 where kind = 'reminder' and title like 'Task overdue: %'
   and user_id is null and employee_id is null and is_read = false;
