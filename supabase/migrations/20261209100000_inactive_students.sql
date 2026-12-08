-- =====================================================================
-- Inactive students, and requests grouped by student type
-- =====================================================================
-- 1. students.student_category gets a fourth type, 'Inactive': students
--    who were enrolled but have no enrollment form for the current term
--    (enrollment_status 'Not Enrolled', set by start_new_term). Scanning
--    their form makes them 'Student' (current) again.
--      Enrolled / Graduating     -> Student   (shown as "Current")
--      Not Enrolled              -> Inactive
--      Graduated                 -> Alumni
--      Transferred Out / Dropped -> Former
-- 2. Inactive students may request the same documents as former
--    students (no Certificate of Enrollment): every document offered to
--    former students is offered to inactive students too.
-- 3. document_requests.student_category: the student's type when the
--    request was filed, so the Registrar can work on one group at a time.
--
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. The Inactive type
-- ---------------------------------------------------------------------
alter table public.students
    alter column student_category set expression as (
        case
            when enrollment_status = 'Graduated' then 'Alumni'
            when enrollment_status in ('Transferred Out', 'Dropped') then 'Former'
            when enrollment_status = 'Not Enrolled' then 'Inactive'
            else 'Student'
        end
    );

-- ---------------------------------------------------------------------
-- 2. Documents for inactive students
-- ---------------------------------------------------------------------
alter table public.document_types
    drop constraint if exists document_types_available_to_check;

alter table public.document_types
    add constraint document_types_available_to_check
    check (
        available_to = 'All'
        or (
            available_to <> ''
            and string_to_array(available_to, ',')
                <@ array['Student', 'Inactive', 'Alumni', 'Former']
        )
    );

-- 'Student,Former' -> 'Student,Inactive,Former' (kept in this order).
update public.document_types as d
set available_to = (
        select string_agg(c, ',' order by array_position(
            array['Student', 'Inactive', 'Alumni', 'Former'], c))
        from unnest(string_to_array(d.available_to, ',') || array['Inactive']) as c
    ),
    updated_at = now()
where d.available_to <> 'All'
  and 'Former' = any(string_to_array(d.available_to, ','))
  and not 'Inactive' = any(string_to_array(d.available_to, ','));

create or replace function public.document_audience_label(p_available text)
returns text
language sql
immutable
set search_path = ''
as $$
    select coalesce(string_agg(
        case c
            when 'Student' then 'current students'
            when 'Inactive' then 'inactive students'
            when 'Alumni' then 'alumni (graduates)'
            when 'Former' then 'former students'
            else c
        end, ' and ' order by array_position(
            array['Student', 'Inactive', 'Alumni', 'Former'], c)), 'everyone')
    from unnest(string_to_array(nullif(p_available, 'All'), ',')) as c;
$$;

-- ---------------------------------------------------------------------
-- 3. The student's type on each request
-- ---------------------------------------------------------------------
alter table public.document_requests
    add column if not exists student_category text;

-- Runs after guard_document_request (triggers run in name order), which
-- has already set student_id from the student's profile.
create or replace function public.set_request_student_category()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_category text;
begin
    select s.student_category into v_category
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(coalesce(new.student_id, '')))
    limit 1;

    new.student_category := coalesce(v_category, new.student_category);
    return new;
end;
$$;

drop trigger if exists set_request_student_category on public.document_requests;
create trigger set_request_student_category
before insert on public.document_requests
for each row
execute function public.set_request_student_category();

-- Requests filed before this: the student's type now.
update public.document_requests as r
set student_category = s.student_category
from public.students as s
where r.student_category is null
  and upper(trim(s.student_id)) = upper(trim(coalesce(r.student_id, '')));

create index if not exists document_requests_student_category_idx
    on public.document_requests (student_category);

commit;
