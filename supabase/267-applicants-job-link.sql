-- 267: applicants.job_id points at hr_jobs
-- ---------------------------------------------------------------------------
-- The Applicants list reads each applicant's position with select("*, hr_jobs(name)").
-- PostgREST can only follow that when a foreign key exists, and applicants.job_id
-- never had one, so the whole list request failed and showed as empty.
-- No existing applicant points at a missing job (checked before adding).
-- Deleting a job position keeps its applicants and clears their link.
-- ---------------------------------------------------------------------------
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'applicants_job_id_fkey' and conrelid = 'public.applicants'::regclass) then
    update public.applicants a set job_id = null where job_id is not null and not exists (select 1 from public.hr_jobs j where j.id = a.job_id);
    alter table public.applicants add constraint applicants_job_id_fkey foreign key (job_id) references public.hr_jobs(id) on delete set null;
  end if;
end $$;
create index if not exists applicants_job_idx on public.applicants(job_id);
notify pgrst, 'reload schema';
