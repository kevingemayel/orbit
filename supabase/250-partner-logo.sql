-- 250: a logo for a contact (shown on the contact form and in the contacts list)
alter table public.partners add column if not exists logo_url text;
