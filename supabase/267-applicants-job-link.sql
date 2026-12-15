-- 267: the Applicants list can read each applicant's job again
-- The list asks for "*, hr_jobs(name)". applicants.job_id never had a foreign
-- key to hr_jobs, so the API refused the request (400) and the screen showed
-- "No applicants yet" while website applications were being saved correctly.
-- Undo: alter table public.applicants drop constraint applicants_job_id_fkey;
-- Safe to re-run.
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.applicants'::regclass and conname = 'applicants_job_id_fkey') then
    alter table public.applicants
      add constraint applicants_job_id_fkey foreign key (job_id) references public.hr_jobs(id) on delete set null;
  end if;
end $$;
create index if not exists applicants_job_idx on public.applicants(job_id);
notify pgrst, 'reload schema';
