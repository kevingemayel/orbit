-- 286: an email can be linked to a service ticket (one-tap "New ticket" from the Inbox).
alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity = any (array[
  'partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment','shipment',
  'certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting','guarantee','transfer',
  'statement','trip','ticket']));
