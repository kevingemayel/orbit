-- email_attachments_reuse looks for an already stored twin (same name and size)
-- of every waiting file. Without an index that is a full scan per file, so the
-- file job (email_attachments_pending) hit the statement timeout and stored
-- nothing after 20 Dec 2026.
create index if not exists email_attachments_stored_twin_idx
  on public.email_attachments (name, bytes) where media_id is not null;
