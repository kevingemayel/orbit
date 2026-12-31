-- 333: a knowledge article can be a booklet, read page by page
--
-- A long guide (a course, a catalogue, an onboarding book) is made of designed pages with
-- pictures, not of one long text. Its pages are rows here, fetched one at a time when they
-- are turned to. A page has no rights of its own: whoever can open the article can read its
-- pages, and nobody else, so a limited article (313) keeps its booklet to the same people.
-- There is no company_id on purpose: the backup then reaches the pages through their
-- article, and leaves out those of an article its taker may not read.
-- Pages are written by the database owner only. The app shows them in a frame that cannot
-- run scripts.
--
-- Undo: drop table article_pages;

create table if not exists public.article_pages (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.articles(id) on delete cascade,
  n integer not null,
  kind text not null default 'page' check (kind in ('page', 'style')),
  chapter text,
  title text,
  html text not null default '',
  txt text not null default '',
  updated_at timestamptz not null default now(),
  unique (article_id, n)
);
alter table public.article_pages enable row level security;
revoke all on public.article_pages from anon, authenticated;
grant select on public.article_pages to authenticated;

drop policy if exists article_pages_r on public.article_pages;
create policy article_pages_r on public.article_pages for select to authenticated
  using (article_id in (select a.id from public.articles a));   -- the policies of articles apply
