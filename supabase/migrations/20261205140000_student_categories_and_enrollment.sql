-- =====================================================================
-- SmartSchool: student vs alumni, enrollment status, academic standing,
-- new/old enrollee detection, and document audience rules
-- =====================================================================
-- 1. students gets:
--      enrollment_status  Enrolled | Not Enrolled | Graduated
--      academic_standing  Regular  | Irregular
--      enrollee_type      New | Old | Transferee | Returnee (latest term)
--      year_graduated, graduated_at
--      student_category   Student | Alumni  (generated: Graduated = Alumni)
-- 2. academic_terms: the current school year + semester.
-- 3. enrollments: one row per student per term (enrollment history).
-- 4. classify_enrollee(): decides New / Old / Transferee / Returnee.
-- 5. save_ocr_student(): one corrected version (the old versions wrote to
--    columns that do not exist, stripped capital letters from generated
--    emails, replaced existing students' login emails, and dropped the
--    parents / emergency / last-school fields).
-- 6. Registrar RPCs: update_student_academic_status, mark_students_graduated,
--    start_new_term.
-- 7. document_types.available_to (All | Student | Alumni), enforced by a
--    trigger on document_requests.
-- 8. get_my_student_status(): the signed-in student's category for the app.
--
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 0. Small helpers
-- ---------------------------------------------------------------------
create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select p.role in ('registrar', 'admin')
         from public.profiles as p
         where p.id = auth.uid()),
        false
    );
$$;

-- '1', '1st', 'First Semester' -> '1st Semester'; 'summer' -> 'Summer'
create or replace function public.normalize_semester(p_value text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when v ~ '^(1|1st|first)' then '1st Semester'
        when v ~ '^(2|2nd|second)' then '2nd Semester'
        when v ~ '^(3|3rd|third|sum)' then 'Summer'
        else nullif(trim(coalesce(p_value, '')), '')
    end
    from (select lower(trim(coalesce(p_value, ''))) as v) as x;
$$;

-- '1', 'first year', '1st yr' -> '1st Year'; 'Graduating' stays.
create or replace function public.normalize_year_level(p_value text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when v ~ '^(1|1st|first)' then '1st Year'
        when v ~ '^(2|2nd|second)' then '2nd Year'
        when v ~ '^(3|3rd|third)' then '3rd Year'
        when v ~ '^(4|4th|fourth)' then '4th Year'
        when v ~ '^(5|5th|fifth)' then '5th Year'
        when v like 'grad%' then 'Graduating'
        else nullif(trim(coalesce(p_value, '')), '')
    end
    from (select lower(trim(coalesce(p_value, ''))) as v) as x;
$$;

-- Sortable rank of a term: 2026-2027 1st Semester -> 20261.
create or replace function public.term_rank(p_school_year text, p_semester text)
returns integer
language sql
immutable
set search_path = ''
as $$
    select case
        when p_school_year ~ '^[0-9]{4}-[0-9]{4}$' then
            left(p_school_year, 4)::integer * 10 +
            case public.normalize_semester(p_semester)
                when '1st Semester' then 1
                when '2nd Semester' then 2
                when 'Summer' then 3
                else 0
            end
        else null
    end;
$$;

-- The regular semester just before a term (Summer is optional, so it is
-- skipped): 1st Sem 2026-2027 -> 2nd Sem 2025-2026.
create or replace function public.previous_regular_term_rank(
    p_school_year text,
    p_semester text
)
returns integer
language sql
immutable
set search_path = ''
as $$
    select case public.normalize_semester(p_semester)
        when '1st Semester' then (left(p_school_year, 4)::integer - 1) * 10 + 2
        when '2nd Semester' then left(p_school_year, 4)::integer * 10 + 1
        when 'Summer' then left(p_school_year, 4)::integer * 10 + 2
        else null
    end
    where p_school_year ~ '^[0-9]{4}-[0-9]{4}$';
$$;

-- ---------------------------------------------------------------------
-- 1. Student columns
-- ---------------------------------------------------------------------
alter table public.students
    add column if not exists enrollment_status text,
    add column if not exists academic_standing text,
    add column if not exists enrollee_type text,
    add column if not exists year_graduated text,
    add column if not exists graduated_at timestamptz;

-- Clean the few non-standard values.
update public.students
set semester = public.normalize_semester(semester)
where semester is distinct from public.normalize_semester(semester);

update public.students
set year_level = public.normalize_year_level(year_level)
where year_level is distinct from public.normalize_year_level(year_level);

-- Everyone currently in the table is enrolled ('Graduating' students are
-- still enrolled until the registrar marks them as graduated).
update public.students
set enrollment_status = case
        when lower(coalesce(status, '')) in ('graduated', 'alumni') then 'Graduated'
        when lower(coalesce(status, '')) in ('not enrolled', 'inactive') then 'Not Enrolled'
        else 'Enrolled'
    end
where enrollment_status is null;

update public.students
set academic_standing = 'Regular'
where academic_standing is null;

-- Freshmen: 1st year whose ID prefix is the start year of their school
-- year (26-xxxx in 2026-2027). Everyone else is a continuing student.
update public.students
set enrollee_type = case
        when year_level = '1st Year'
         and left(student_id, 2) = substring(school_year from 3 for 2)
        then 'New'
        else 'Old'
    end
where enrollee_type is null;

alter table public.students
    alter column enrollment_status set default 'Enrolled',
    alter column enrollment_status set not null,
    alter column academic_standing set default 'Regular',
    alter column academic_standing set not null;

alter table public.students
    drop constraint if exists students_enrollment_status_check,
    drop constraint if exists students_academic_standing_check,
    drop constraint if exists students_enrollee_type_check;

alter table public.students
    add constraint students_enrollment_status_check
        check (enrollment_status in ('Enrolled', 'Not Enrolled', 'Graduated')),
    add constraint students_academic_standing_check
        check (academic_standing in ('Regular', 'Irregular')),
    add constraint students_enrollee_type_check
        check (enrollee_type is null
               or enrollee_type in ('New', 'Old', 'Transferee', 'Returnee'));

alter table public.students
    add column if not exists student_category text
    generated always as (
        case when enrollment_status = 'Graduated' then 'Alumni' else 'Student' end
    ) stored;

create index if not exists students_category_idx
    on public.students (student_category, enrollment_status);

-- ---------------------------------------------------------------------
-- 2. Academic terms
-- ---------------------------------------------------------------------
create table if not exists public.academic_terms (
    id uuid primary key default gen_random_uuid(),
    school_year text not null check (school_year ~ '^[0-9]{4}-[0-9]{4}$'),
    semester text not null check (semester in ('1st Semester', '2nd Semester', 'Summer')),
    is_current boolean not null default false,
    started_at timestamptz not null default now(),
    started_by uuid references auth.users (id) on delete set null,
    unique (school_year, semester)
);

create unique index if not exists academic_terms_one_current
    on public.academic_terms (is_current) where is_current;

alter table public.academic_terms enable row level security;

drop policy if exists "Signed-in users can read terms" on public.academic_terms;
create policy "Signed-in users can read terms"
    on public.academic_terms for select
    to authenticated
    using (true);

-- Writes go through start_new_term() only.
revoke insert, update, delete on table public.academic_terms from anon, authenticated;

insert into public.academic_terms (school_year, semester, is_current)
select '2026-2027', '1st Semester', true
where not exists (select 1 from public.academic_terms);

-- ---------------------------------------------------------------------
-- 3. Enrollment history
-- ---------------------------------------------------------------------
create table if not exists public.enrollments (
    id uuid primary key default gen_random_uuid(),
    student_row_id uuid not null references public.students (id) on delete cascade,
    school_year text not null,
    semester text not null,
    course text,
    year_level text,
    academic_standing text not null default 'Regular'
        check (academic_standing in ('Regular', 'Irregular')),
    enrollee_type text not null
        check (enrollee_type in ('New', 'Old', 'Transferee', 'Returnee')),
    recorded_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (student_row_id, school_year, semester)
);

create index if not exists enrollments_term_idx
    on public.enrollments (school_year, semester);

alter table public.enrollments enable row level security;

drop policy if exists "Staff can read enrollments" on public.enrollments;
create policy "Staff can read enrollments"
    on public.enrollments for select
    to authenticated
    using (public.is_staff());

-- Writes go through save_ocr_student() only.
revoke insert, update, delete on table public.enrollments from anon, authenticated;

-- Seed one history row per student from their current record.
insert into public.enrollments (
    student_row_id, school_year, semester, course, year_level,
    academic_standing, enrollee_type
)
select s.id, s.school_year, s.semester, s.course, s.year_level,
       s.academic_standing, coalesce(s.enrollee_type, 'Old')
from public.students as s
where s.school_year ~ '^[0-9]{4}-[0-9]{4}$'
  and s.semester in ('1st Semester', '2nd Semester', 'Summer')
on conflict (student_row_id, school_year, semester) do nothing;

-- ---------------------------------------------------------------------
-- 4. New / Old / Transferee / Returnee
-- ---------------------------------------------------------------------
-- New        : Student ID not on record, 1st year, no previous college.
-- Transferee : Student ID not on record, and a previous college was given
--              or the year level is above 1st year.
-- Old        : on record and enrolled in the previous regular semester
--              (or already enrolled this school year).
-- Returnee   : on record but skipped at least one semester, or graduated
--              and enrolling again.
create or replace function public.classify_enrollee(
    p_student_id text,
    p_school_year text,
    p_semester text,
    p_year_level text,
    p_last_school_attended text default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_student public.students%rowtype;
    v_semester text := public.normalize_semester(p_semester);
    v_year_level text := public.normalize_year_level(p_year_level);
    v_rank integer := public.term_rank(p_school_year, p_semester);
    v_prev_rank integer := public.previous_regular_term_rank(p_school_year, p_semester);
    v_same_term_type text;
    v_last_rank integer;
    v_type text;
    v_reason text;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can classify enrollees.';
    end if;

    select s.*
    into v_student
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(coalesce(p_student_id, '')))
    limit 1;

    if v_student.id is null then
        if nullif(trim(coalesce(p_last_school_attended, '')), '') is not null
           or coalesce(v_year_level, '1st Year') <> '1st Year' then
            v_type := 'Transferee';
            v_reason := 'Student ID is not on record and the student '
                || 'comes from another school or is above 1st year.';
        else
            v_type := 'New';
            v_reason := 'Student ID is not on record and the student '
                || 'is entering 1st year (freshman).';
        end if;

        return jsonb_build_object(
            'enrollee_type', v_type,
            'reason', v_reason,
            'on_record', false
        );
    end if;

    -- Saving the same term again keeps the original classification.
    select e.enrollee_type
    into v_same_term_type
    from public.enrollments as e
    where e.student_row_id = v_student.id
      and e.school_year = p_school_year
      and e.semester = v_semester;

    if v_same_term_type is not null then
        return jsonb_build_object(
            'enrollee_type', v_same_term_type,
            'reason', 'Already enrolled for this term; classification kept.',
            'on_record', true,
            'enrollment_status', v_student.enrollment_status
        );
    end if;

    select max(public.term_rank(e.school_year, e.semester))
    into v_last_rank
    from public.enrollments as e
    where e.student_row_id = v_student.id
      and public.term_rank(e.school_year, e.semester) < coalesce(v_rank, 2147483647);

    if v_student.enrollment_status = 'Graduated' then
        v_type := 'Returnee';
        v_reason := 'Student already graduated and is enrolling again.';
    elsif v_last_rank is not null and v_prev_rank is not null then
        if v_last_rank >= v_prev_rank then
            v_type := 'Old';
            v_reason := 'Enrolled in the previous semester (continuing student).';
        else
            v_type := 'Returnee';
            v_reason := 'Student ID is on record but the student skipped '
                || 'at least one semester.';
        end if;
    elsif v_student.enrollment_status = 'Not Enrolled' then
        v_type := 'Returnee';
        v_reason := 'Student ID is on record but the student is not '
            || 'currently enrolled.';
    else
        v_type := 'Old';
        v_reason := 'Student ID is already on record (continuing student).';
    end if;

    return jsonb_build_object(
        'enrollee_type', v_type,
        'reason', v_reason,
        'on_record', true,
        'enrollment_status', v_student.enrollment_status
    );
end;
$$;

revoke all on function public.classify_enrollee(text, text, text, text, text) from public, anon;
grant execute on function public.classify_enrollee(text, text, text, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 5. save_ocr_student: one corrected version
-- ---------------------------------------------------------------------
drop function if exists public.save_ocr_student(text, text, text, text, text, text);
drop function if exists public.save_ocr_student(text, text, text, text, text, text, text, text, text, text);
drop function if exists public.save_ocr_student(
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text);
drop function if exists public.save_ocr_student(
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, jsonb);

-- p_form_data carries the extra form fields (parents, emergency contact,
-- last school) plus 'academic_standing' and an optional 'enrollee_type'
-- override chosen by the registrar.
create function public.save_ocr_student(
    p_student_id text,
    p_full_name text,
    p_course text,
    p_year_level text,
    p_semester text,
    p_school_year text,
    p_first_name text,
    p_middle_name text,
    p_last_name text,
    p_date_of_birth text,
    p_sex text,
    p_civil_status text,
    p_religion text,
    p_place_of_birth text,
    p_contact_number text,
    p_personal_email text,
    p_spouse_name text,
    p_date_enrolled text,
    p_financier_name text,
    p_financier_contact text,
    p_elementary_school text,
    p_elementary_address text,
    p_elementary_year text,
    p_junior_high_school text,
    p_junior_high_address text,
    p_junior_high_year text,
    p_senior_high_school text,
    p_senior_high_address text,
    p_senior_high_year text,
    p_form_data jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_form jsonb := coalesce(p_form_data, '{}'::jsonb);
    v_student_id text := upper(trim(coalesce(p_student_id, '')));
    v_personal_email text := lower(trim(coalesce(p_personal_email, '')));
    v_first_key text := public.normalize_person_name(p_first_name);
    v_last_key text := public.normalize_person_name(p_last_name);
    v_semester text := public.normalize_semester(p_semester);
    v_year_level text := public.normalize_year_level(p_year_level);
    v_school_year text := trim(coalesce(p_school_year, ''));
    v_existing public.students%rowtype;
    v_generated_email text;
    v_student_uuid uuid;
    v_classification jsonb;
    v_enrollee_type text;
    v_standing text;
    v_profile_id uuid;
    v_profile_student_id text;
    v_profile_count integer;
    v_profile_linked boolean := false;
    v_message text;
begin
    if auth.uid() is null then
        raise exception 'Authentication required.';
    end if;

    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can save OCR student records.';
    end if;

    if jsonb_typeof(v_form) <> 'object' then
        raise exception 'Additional form data must be a JSON object.';
    end if;

    if v_student_id !~ '^[0-9]{2}-[0-9]{4}$' then
        raise exception 'Invalid Student ID. Expected format: YY-NNNN (example: 26-0199).';
    end if;

    if trim(coalesce(p_full_name, '')) = ''
       or trim(coalesce(p_course, '')) = ''
       or coalesce(v_year_level, '') = ''
       or coalesce(v_semester, '') = ''
       or v_school_year = ''
       or v_first_key = ''
       or v_last_key = ''
       or v_personal_email = '' then
        raise exception 'Please complete all required student fields.';
    end if;

    if v_school_year !~ '^[0-9]{4}-[0-9]{4}$' then
        raise exception 'School year must look like 2026-2027.';
    end if;

    if v_semester not in ('1st Semester', '2nd Semester', 'Summer') then
        raise exception 'Semester must be 1st Semester, 2nd Semester, or Summer.';
    end if;

    if v_personal_email !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' then
        raise exception 'Invalid personal email address.';
    end if;

    select s.*
    into v_existing
    from public.students as s
    where upper(trim(s.student_id)) = v_student_id
    for update;

    if (select count(*) from public.students as s
        where upper(trim(s.student_id)) = v_student_id) > 1 then
        raise exception 'Multiple student records have this Student ID. Manual review is required.';
    end if;

    -- Keep an existing login email: changing it would lock the student out
    -- of their requests and payments.
    v_generated_email := coalesce(
        nullif(lower(trim(v_existing.generated_email)), ''),
        v_first_key || '.' || v_last_key || replace(v_student_id, '-', '')
            || '@medina.edu.ph'
    );

    if exists (
        select 1
        from public.students as s
        where (lower(trim(coalesce(s.generated_email, ''))) = v_generated_email
               or lower(trim(coalesce(s.email, ''))) = v_generated_email)
          and upper(trim(s.student_id)) <> v_student_id
    ) then
        raise exception 'Generated Medina email already belongs to another student.';
    end if;

    -- Classification (the registrar may override it on the review screen).
    v_classification := public.classify_enrollee(
        v_student_id, v_school_year, v_semester, v_year_level,
        v_form->>'last_school_attended'
    );

    v_enrollee_type := case
        when v_form->>'enrollee_type' in ('New', 'Old', 'Transferee', 'Returnee')
            then v_form->>'enrollee_type'
        else v_classification->>'enrollee_type'
    end;

    v_standing := case
        when v_form->>'academic_standing' in ('Regular', 'Irregular')
            then v_form->>'academic_standing'
        else coalesce(v_existing.academic_standing, 'Regular')
    end;

    if v_existing.id is not null then
        update public.students
        set
            full_name = trim(p_full_name),
            first_name = trim(p_first_name),
            middle_name = coalesce(nullif(trim(coalesce(p_middle_name, '')), ''), middle_name),
            last_name = trim(p_last_name),
            date_of_birth = coalesce(nullif(trim(coalesce(p_date_of_birth, '')), ''), date_of_birth),
            sex = coalesce(nullif(trim(coalesce(p_sex, '')), ''), sex),
            civil_status = coalesce(nullif(trim(coalesce(p_civil_status, '')), ''), civil_status),
            religion = coalesce(nullif(trim(coalesce(p_religion, '')), ''), religion),
            place_of_birth = coalesce(nullif(trim(coalesce(p_place_of_birth, '')), ''), place_of_birth),
            contact_number = coalesce(nullif(trim(coalesce(p_contact_number, '')), ''), contact_number),
            personal_email = v_personal_email,
            spouse_name = coalesce(nullif(trim(coalesce(p_spouse_name, '')), ''), spouse_name),
            date_enrolled = coalesce(nullif(trim(coalesce(p_date_enrolled, '')), ''), date_enrolled),
            financier_name = coalesce(nullif(trim(coalesce(p_financier_name, '')), ''), financier_name),
            financier_contact = coalesce(nullif(trim(coalesce(p_financier_contact, '')), ''), financier_contact),
            elementary_school = coalesce(nullif(trim(coalesce(p_elementary_school, '')), ''), elementary_school),
            elementary_address = coalesce(nullif(trim(coalesce(p_elementary_address, '')), ''), elementary_address),
            elementary_graduate = coalesce(nullif(trim(coalesce(p_elementary_year, '')), ''), elementary_graduate),
            junior_high_school = coalesce(nullif(trim(coalesce(p_junior_high_school, '')), ''), junior_high_school),
            junior_high_address = coalesce(nullif(trim(coalesce(p_junior_high_address, '')), ''), junior_high_address),
            junior_high_graduate = coalesce(nullif(trim(coalesce(p_junior_high_year, '')), ''), junior_high_graduate),
            senior_high_school = coalesce(nullif(trim(coalesce(p_senior_high_school, '')), ''), senior_high_school),
            senior_high_address = coalesce(nullif(trim(coalesce(p_senior_high_address, '')), ''), senior_high_address),
            senior_high_graduate = coalesce(nullif(trim(coalesce(p_senior_high_year, '')), ''), senior_high_graduate),
            father_name = coalesce(nullif(trim(v_form->>'father_name'), ''), father_name),
            father_occupation = coalesce(nullif(trim(v_form->>'father_occupation'), ''), father_occupation),
            mother_name = coalesce(nullif(trim(v_form->>'mother_name'), ''), mother_name),
            mother_occupation = coalesce(nullif(trim(v_form->>'mother_occupation'), ''), mother_occupation),
            parents_street = coalesce(nullif(trim(v_form->>'parents_street'), ''), parents_street),
            parents_purok = coalesce(nullif(trim(v_form->>'parents_purok'), ''), parents_purok),
            parents_barangay = coalesce(nullif(trim(v_form->>'parents_barangay'), ''), parents_barangay),
            parents_town = coalesce(nullif(trim(v_form->>'parents_town'), ''), parents_town),
            parents_province = coalesce(nullif(trim(v_form->>'parents_province'), ''), parents_province),
            parents_contact_number = coalesce(nullif(trim(v_form->>'parents_contact_number'), ''), parents_contact_number),
            emergency_contact_name = coalesce(nullif(trim(v_form->>'emergency_contact_name'), ''), emergency_contact_name),
            emergency_relationship = coalesce(nullif(trim(v_form->>'emergency_relationship'), ''), emergency_relationship),
            emergency_street = coalesce(nullif(trim(v_form->>'emergency_street'), ''), emergency_street),
            emergency_purok = coalesce(nullif(trim(v_form->>'emergency_purok'), ''), emergency_purok),
            emergency_barangay = coalesce(nullif(trim(v_form->>'emergency_barangay'), ''), emergency_barangay),
            emergency_town = coalesce(nullif(trim(v_form->>'emergency_town'), ''), emergency_town),
            emergency_province = coalesce(nullif(trim(v_form->>'emergency_province'), ''), emergency_province),
            emergency_contact_number = coalesce(nullif(trim(v_form->>'emergency_contact_number'), ''), emergency_contact_number),
            last_school_attended = coalesce(nullif(trim(v_form->>'last_school_attended'), ''), last_school_attended),
            last_school_address = coalesce(nullif(trim(v_form->>'last_school_address'), ''), last_school_address),
            last_school_year = coalesce(nullif(trim(v_form->>'last_school_year'), ''), last_school_year),
            email = v_generated_email,
            generated_email = v_generated_email,
            course = trim(p_course),
            year_level = v_year_level,
            semester = v_semester,
            school_year = v_school_year,
            status = 'Enrolled',
            enrollment_status = 'Enrolled',
            academic_standing = v_standing,
            enrollee_type = v_enrollee_type,
            updated_at = now()
        where id = v_existing.id;

        v_student_uuid := v_existing.id;
        v_message := 'Existing student record updated.';
    else
        insert into public.students (
            student_id, full_name, first_name, middle_name, last_name,
            date_of_birth, sex, civil_status, religion, place_of_birth,
            contact_number, email, personal_email, spouse_name, date_enrolled,
            financier_name, financier_contact,
            elementary_school, elementary_address, elementary_graduate,
            junior_high_school, junior_high_address, junior_high_graduate,
            senior_high_school, senior_high_address, senior_high_graduate,
            father_name, father_occupation, mother_name, mother_occupation,
            parents_street, parents_purok, parents_barangay, parents_town,
            parents_province, parents_contact_number,
            emergency_contact_name, emergency_relationship, emergency_street,
            emergency_purok, emergency_barangay, emergency_town,
            emergency_province, emergency_contact_number,
            last_school_attended, last_school_address, last_school_year,
            generated_email, course, year_level, semester, school_year,
            status, enrollment_status, academic_standing, enrollee_type,
            created_at, updated_at
        )
        values (
            v_student_id, trim(p_full_name), trim(p_first_name),
            nullif(trim(coalesce(p_middle_name, '')), ''), trim(p_last_name),
            nullif(trim(coalesce(p_date_of_birth, '')), ''),
            nullif(trim(coalesce(p_sex, '')), ''),
            nullif(trim(coalesce(p_civil_status, '')), ''),
            nullif(trim(coalesce(p_religion, '')), ''),
            nullif(trim(coalesce(p_place_of_birth, '')), ''),
            nullif(trim(coalesce(p_contact_number, '')), ''),
            v_generated_email, v_personal_email,
            nullif(trim(coalesce(p_spouse_name, '')), ''),
            nullif(trim(coalesce(p_date_enrolled, '')), ''),
            nullif(trim(coalesce(p_financier_name, '')), ''),
            nullif(trim(coalesce(p_financier_contact, '')), ''),
            nullif(trim(coalesce(p_elementary_school, '')), ''),
            nullif(trim(coalesce(p_elementary_address, '')), ''),
            nullif(trim(coalesce(p_elementary_year, '')), ''),
            nullif(trim(coalesce(p_junior_high_school, '')), ''),
            nullif(trim(coalesce(p_junior_high_address, '')), ''),
            nullif(trim(coalesce(p_junior_high_year, '')), ''),
            nullif(trim(coalesce(p_senior_high_school, '')), ''),
            nullif(trim(coalesce(p_senior_high_address, '')), ''),
            nullif(trim(coalesce(p_senior_high_year, '')), ''),
            nullif(trim(v_form->>'father_name'), ''),
            nullif(trim(v_form->>'father_occupation'), ''),
            nullif(trim(v_form->>'mother_name'), ''),
            nullif(trim(v_form->>'mother_occupation'), ''),
            nullif(trim(v_form->>'parents_street'), ''),
            nullif(trim(v_form->>'parents_purok'), ''),
            nullif(trim(v_form->>'parents_barangay'), ''),
            nullif(trim(v_form->>'parents_town'), ''),
            nullif(trim(v_form->>'parents_province'), ''),
            nullif(trim(v_form->>'parents_contact_number'), ''),
            nullif(trim(v_form->>'emergency_contact_name'), ''),
            nullif(trim(v_form->>'emergency_relationship'), ''),
            nullif(trim(v_form->>'emergency_street'), ''),
            nullif(trim(v_form->>'emergency_purok'), ''),
            nullif(trim(v_form->>'emergency_barangay'), ''),
            nullif(trim(v_form->>'emergency_town'), ''),
            nullif(trim(v_form->>'emergency_province'), ''),
            nullif(trim(v_form->>'emergency_contact_number'), ''),
            nullif(trim(v_form->>'last_school_attended'), ''),
            nullif(trim(v_form->>'last_school_address'), ''),
            nullif(trim(v_form->>'last_school_year'), ''),
            v_generated_email, trim(p_course), v_year_level, v_semester,
            v_school_year,
            'Enrolled', 'Enrolled', v_standing, v_enrollee_type,
            now(), now()
        )
        returning id into v_student_uuid;

        v_message := 'New student record created.';
    end if;

    -- Enrollment history for this term.
    insert into public.enrollments (
        student_row_id, school_year, semester, course, year_level,
        academic_standing, enrollee_type, recorded_by
    )
    values (
        v_student_uuid, v_school_year, v_semester, trim(p_course),
        v_year_level, v_standing, v_enrollee_type, auth.uid()
    )
    on conflict (student_row_id, school_year, semester) do update
    set course = excluded.course,
        year_level = excluded.year_level,
        academic_standing = excluded.academic_standing,
        enrollee_type = excluded.enrollee_type,
        recorded_by = excluded.recorded_by,
        updated_at = now();

    -- Older accounts registered with a personal email: link them.
    select count(*)
    into v_profile_count
    from public.profiles as p
    where lower(trim(p.email)) = v_personal_email
      and p.role = 'student';

    if v_profile_count = 1 then
        select p.id, p.student_id
        into v_profile_id, v_profile_student_id
        from public.profiles as p
        where lower(trim(p.email)) = v_personal_email
          and p.role = 'student';

        if v_profile_student_id is null
           or upper(trim(v_profile_student_id)) = v_student_id then
            update public.profiles
            set student_id = v_student_id, updated_at = now()
            where id = v_profile_id;

            v_profile_linked := found;
        end if;
    end if;

    v_profile_linked := v_profile_linked or exists (
        select 1 from public.profiles as p
        where upper(trim(p.student_id)) = v_student_id
    );

    return jsonb_build_object(
        'success', true,
        'student_id', v_student_id,
        'personal_email', v_personal_email,
        'generated_email', v_generated_email,
        'profile_linked', v_profile_linked,
        'enrollee_type', v_enrollee_type,
        'enrollee_reason', v_classification->>'reason',
        'academic_standing', v_standing,
        'enrollment_status', 'Enrolled',
        'message', v_message
    );
end;
$$;

revoke all on function public.save_ocr_student(
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, jsonb)
    from public, anon;
grant execute on function public.save_ocr_student(
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, text,
    text, text, text, text, text, text, text, text, text, jsonb)
    to authenticated;

-- ---------------------------------------------------------------------
-- 6. Registrar tools
-- ---------------------------------------------------------------------
create or replace function public.update_student_academic_status(
    p_student_id text,
    p_enrollment_status text,
    p_academic_standing text,
    p_year_graduated text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can update student status.';
    end if;

    if p_enrollment_status not in ('Enrolled', 'Not Enrolled', 'Graduated') then
        raise exception 'Enrollment status must be Enrolled, Not Enrolled, or Graduated.';
    end if;

    if p_academic_standing not in ('Regular', 'Irregular') then
        raise exception 'Academic standing must be Regular or Irregular.';
    end if;

    update public.students
    set enrollment_status = p_enrollment_status,
        status = p_enrollment_status,
        academic_standing = p_academic_standing,
        year_graduated = case
            when p_enrollment_status = 'Graduated'
                then coalesce(nullif(trim(coalesce(p_year_graduated, '')), ''),
                              year_graduated,
                              extract(year from now())::text)
            else null
        end,
        graduated_at = case
            when p_enrollment_status = 'Graduated' then coalesce(graduated_at, now())
            else null
        end,
        updated_at = now()
    where upper(trim(student_id)) = upper(trim(coalesce(p_student_id, '')))
    returning id into v_id;

    if v_id is null then
        raise exception 'Student record not found.';
    end if;

    return jsonb_build_object('success', true);
end;
$$;

revoke all on function public.update_student_academic_status(text, text, text, text) from public, anon;
grant execute on function public.update_student_academic_status(text, text, text, text) to authenticated;

create or replace function public.mark_students_graduated(
    p_student_ids text[],
    p_year_graduated text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_count integer;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can mark graduates.';
    end if;

    update public.students
    set enrollment_status = 'Graduated',
        status = 'Graduated',
        year_graduated = coalesce(nullif(trim(coalesce(p_year_graduated, '')), ''),
                                  extract(year from now())::text),
        graduated_at = coalesce(graduated_at, now()),
        updated_at = now()
    where upper(trim(student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and enrollment_status <> 'Graduated';

    get diagnostics v_count = row_count;

    return jsonb_build_object('success', true, 'graduated_count', v_count);
end;
$$;

revoke all on function public.mark_students_graduated(text[], text) from public, anon;
grant execute on function public.mark_students_graduated(text[], text) to authenticated;

-- Starts a new term: students without an enrollment for that term become
-- 'Not Enrolled'. Graduates are not touched.
create or replace function public.start_new_term(
    p_school_year text,
    p_semester text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_semester text := public.normalize_semester(p_semester);
    v_count integer;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can start a new term.';
    end if;

    if p_school_year !~ '^[0-9]{4}-[0-9]{4}$'
       or right(p_school_year, 4)::integer <> left(p_school_year, 4)::integer + 1 then
        raise exception 'School year must look like 2026-2027.';
    end if;

    if v_semester not in ('1st Semester', '2nd Semester', 'Summer') then
        raise exception 'Semester must be 1st Semester, 2nd Semester, or Summer.';
    end if;

    update public.academic_terms set is_current = false where is_current;

    insert into public.academic_terms (school_year, semester, is_current, started_by)
    values (p_school_year, v_semester, true, auth.uid())
    on conflict (school_year, semester) do update
    set is_current = true;

    update public.students as s
    set enrollment_status = 'Not Enrolled',
        status = 'Not Enrolled',
        updated_at = now()
    where s.enrollment_status = 'Enrolled'
      and not exists (
          select 1
          from public.enrollments as e
          where e.student_row_id = s.id
            and e.school_year = p_school_year
            and e.semester = v_semester
      );

    get diagnostics v_count = row_count;

    return jsonb_build_object(
        'success', true,
        'school_year', p_school_year,
        'semester', v_semester,
        'not_enrolled_count', v_count
    );
end;
$$;

revoke all on function public.start_new_term(text, text) from public, anon;
grant execute on function public.start_new_term(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 7. Which documents students and alumni can request
-- ---------------------------------------------------------------------
alter table public.document_types
    add column if not exists available_to text not null default 'All';

alter table public.document_types
    drop constraint if exists document_types_available_to_check;

alter table public.document_types
    add constraint document_types_available_to_check
    check (available_to in ('All', 'Student', 'Alumni'));

-- Starting point; admins can change it on the Document Management screen.
update public.document_types
set available_to = 'Alumni'
where available_to = 'All'
  and name in (
      'Diploma',
      'Certificate of Graduation',
      'Certification - Certificate of Graduate',
      'Special Order',
      'Transcript of Records - PRC (First Request)',
      'Transcript of Records - PRC (Second Request)',
      'Transcript of Records - Employment',
      'Authentication (CAV)',
      'Certification - CAV',
      'Certification - RLE Summary'
  );

update public.document_types
set available_to = 'Student'
where available_to = 'All'
  and name in (
      'Certificate of Enrollment',
      'Honorable Dismissal',
      'Certification - Honorable Dismissal'
  );

create or replace function public.enforce_document_audience()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_available text;
    v_document text;
    v_role text;
    v_profile_student_id text;
    v_category text;
begin
    -- Only check when the document type is set or changed, so a request
    -- made before graduation can still be paid for and processed.
    if tg_op = 'UPDATE' and new.document_type_id is not distinct from old.document_type_id then
        return new;
    end if;

    select d.available_to, d.name
    into v_available, v_document
    from public.document_types as d
    where d.id = new.document_type_id;

    if coalesce(v_available, 'All') = 'All' then
        return new;
    end if;

    select p.role, p.student_id
    into v_role, v_profile_student_id
    from public.profiles as p
    where p.id = auth.uid();

    -- Staff may file or correct requests on a student's behalf.
    if v_role in ('registrar', 'admin') then
        return new;
    end if;

    select s.student_category
    into v_category
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(coalesce(v_profile_student_id, new.student_id, '')))
       or lower(trim(coalesce(s.email, ''))) = lower(trim(coalesce(new.student_email, '')))
    order by (upper(trim(s.student_id)) = upper(trim(coalesce(v_profile_student_id, '')))) desc
    limit 1;

    if v_available = 'Alumni' and coalesce(v_category, '') <> 'Alumni' then
        raise exception '% is only available to alumni (graduates).', v_document;
    end if;

    if v_available = 'Student' and coalesce(v_category, '') <> 'Student' then
        raise exception '% is only available to current students, not alumni.', v_document;
    end if;

    return new;
end;
$$;

drop trigger if exists enforce_document_audience on public.document_requests;
create trigger enforce_document_audience
    before insert or update of document_type_id on public.document_requests
    for each row execute function public.enforce_document_audience();

-- ---------------------------------------------------------------------
-- 8. The signed-in student's category (used by the app)
-- ---------------------------------------------------------------------
create or replace function public.get_my_student_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_student_id text;
    v_result jsonb;
begin
    select p.student_id into v_student_id
    from public.profiles as p
    where p.id = auth.uid();

    select jsonb_build_object(
        'student_id', s.student_id,
        'full_name', s.full_name,
        'course', s.course,
        'year_level', s.year_level,
        'semester', s.semester,
        'school_year', s.school_year,
        'student_category', s.student_category,
        'enrollment_status', s.enrollment_status,
        'academic_standing', s.academic_standing,
        'enrollee_type', s.enrollee_type,
        'year_graduated', s.year_graduated
    )
    into v_result
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(coalesce(v_student_id, '')))
       or lower(trim(coalesce(s.email, ''))) = lower(trim(coalesce(auth.email(), '')))
    order by (upper(trim(s.student_id)) = upper(trim(coalesce(v_student_id, '')))) desc
    limit 1;

    return v_result;
end;
$$;

revoke all on function public.get_my_student_status() from public, anon;
grant execute on function public.get_my_student_status() to authenticated;

commit;
