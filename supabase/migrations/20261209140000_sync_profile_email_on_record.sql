-- =====================================================================
-- Keep the student's profile email in step with the email on record
-- =====================================================================
-- The Registrar can now edit a student's email on record (students.
-- personal_email) on the student details page. The student's own Profile
-- page shows profiles.personal_email, so copy each change there.
--
-- Safe to re-run.
-- =====================================================================

begin;

create or replace function public.sync_profile_email_on_record()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.profiles as p
    set personal_email = nullif(lower(trim(coalesce(new.personal_email, ''))), ''),
        updated_at = now()
    where p.role = 'student'
      and upper(trim(p.student_id)) = upper(trim(new.student_id))
      and p.personal_email is distinct from
          nullif(lower(trim(coalesce(new.personal_email, ''))), '');
    return new;
end;
$$;

drop trigger if exists sync_profile_email_on_record on public.students;
create trigger sync_profile_email_on_record
after update of personal_email on public.students
for each row
when (old.personal_email is distinct from new.personal_email)
execute function public.sync_profile_email_on_record();

-- Profiles that are already out of step.
update public.profiles as p
set personal_email = nullif(lower(trim(coalesce(s.personal_email, ''))), ''),
    updated_at = now()
from public.students as s
where p.role = 'student'
  and upper(trim(p.student_id)) = upper(trim(s.student_id))
  and p.personal_email is distinct from
      nullif(lower(trim(coalesce(s.personal_email, ''))), '');

commit;
