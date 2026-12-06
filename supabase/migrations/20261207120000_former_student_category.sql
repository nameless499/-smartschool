-- =====================================================================
-- Former Student category (students who left without graduating)
-- =====================================================================
-- Categories now come from the enrollment status:
--   Enrolled, Not Enrolled           -> 'Student'  (current student)
--   Transferred Out, Dropped         -> 'Former'   (left without graduating)
--   Graduated                        -> 'Alumni'
-- "Not Enrolled" stays a current student (e.g. skipped a semester); the
-- Registrar marks a student Transferred Out or Dropped when they leave.
--
-- Document types may now be offered to any combination of the three
-- categories (stored as a comma list, e.g. 'Student,Former'), or 'All'.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. New enrollment statuses and the category formula
-- ---------------------------------------------------------------------
do $$
declare v_name text;
begin
    for v_name in
        select conname from pg_constraint
        where conrelid = 'public.students'::regclass and contype = 'c'
          and pg_get_constraintdef(oid) like '%enrollment_status%'
    loop
        execute format('alter table public.students drop constraint %I', v_name);
    end loop;
end $$;

alter table public.students
    add constraint students_enrollment_status_check
    check (enrollment_status in
        ('Enrolled', 'Not Enrolled', 'Graduated', 'Transferred Out', 'Dropped'));

alter table public.students
    alter column student_category set expression as (
        case
            when enrollment_status = 'Graduated' then 'Alumni'
            when enrollment_status in ('Transferred Out', 'Dropped') then 'Former'
            else 'Student'
        end
    );

-- ---------------------------------------------------------------------
-- 2. Who may request each document: any combination of categories
-- ---------------------------------------------------------------------
do $$
declare v_name text;
begin
    for v_name in
        select conname from pg_constraint
        where conrelid = 'public.document_types'::regclass and contype = 'c'
          and pg_get_constraintdef(oid) like '%available_to%'
    loop
        execute format('alter table public.document_types drop constraint %I', v_name);
    end loop;
end $$;

alter table public.document_types
    add constraint document_types_available_to_check
    check (
        available_to = 'All'
        or (
            available_to <> ''
            and string_to_array(available_to, ',') <@ array['Student', 'Alumni', 'Former']
        )
    );

-- Students who transfer out, and former students, both need these.
update public.document_types
set available_to = 'Student,Former', updated_at = now()
where available_to = 'Student'
  and name ilike '%honorable dismissal%';

-- 'Student,Former' -> 'current students and former students'
create or replace function public.document_audience_label(p_available text)
returns text
language sql
immutable
set search_path = ''
as $$
    select coalesce(string_agg(
        case c
            when 'Student' then 'current students'
            when 'Alumni' then 'alumni (graduates)'
            when 'Former' then 'former students'
            else c
        end, ' and ' order by array_position(array['Student', 'Alumni', 'Former'], c)), 'everyone')
    from unnest(string_to_array(nullif(p_available, 'All'), ',')) as c;
$$;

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
    -- made before a status change can still be paid for and processed.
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

    if not (coalesce(v_category, '') = any(string_to_array(v_available, ','))) then
        raise exception '% is only available to %.',
            v_document, public.document_audience_label(v_available);
    end if;

    return new;
end;
$$;

-- ---------------------------------------------------------------------
-- 3. Sign-up: current student / alumni / former student
-- ---------------------------------------------------------------------
create or replace function public.registration_type_error(
    p_student_row_id uuid,
    p_registrant_type text,
    p_course text,
    p_year_graduated text
)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_type text := lower(trim(coalesce(p_registrant_type, 'student')));
    v_student public.students%rowtype;
    v_expected text;
begin
    select s.* into v_student
    from public.students as s
    where s.id = p_student_row_id;

    if not found then
        return 'Your information could not be verified against the Medina student records. Please check your details or contact the Registrar.';
    end if;

    if v_type not in ('student', 'alumni', 'former') then
        return 'Please choose whether you are a current student, an alumnus/alumna, or a former student.';
    end if;

    -- The record decides the category, not the person signing up.
    v_expected := case v_student.student_category
        when 'Alumni' then 'alumni'
        when 'Former' then 'former'
        else 'student'
    end;

    if v_type <> v_expected then
        return case v_expected
            when 'alumni' then
                'Our records show you have already graduated. Please choose "Alumni" and enter your course and year graduated.'
            when 'former' then
                'Our records show you are a former student (transferred or no longer studying at Medina). Please choose "Former student".'
            else case v_type
                when 'alumni' then
                    'Our records do not show you as a graduate yet. Please choose "Current student". If you have already graduated, please ask the Registrar to update your record.'
                else
                    'Our records show you as a current Medina student. Please choose "Current student". If you have left the school, please ask the Registrar to update your record.'
            end
        end;
    end if;

    if v_type = 'alumni'
       and (public.normalize_person_name(p_course) <> public.normalize_person_name(v_student.course)
            or trim(coalesce(p_year_graduated, '')) <> trim(coalesce(v_student.year_graduated, ''))) then
        return 'Your course or year graduated does not match the graduate records. Please check your details or contact the Registrar.';
    end if;

    return null;
end;
$$;

revoke all on function public.registration_type_error(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.registration_type_error(uuid, text, text, text) to service_role;

-- ---------------------------------------------------------------------
-- 4. Registrar: set the new statuses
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

    if p_enrollment_status not in
        ('Enrolled', 'Not Enrolled', 'Graduated', 'Transferred Out', 'Dropped') then
        raise exception 'Enrollment status must be Enrolled, Not Enrolled, Graduated, Transferred Out, or Dropped.';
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

-- Several students at once (e.g. the list of students who transferred).
create or replace function public.mark_students_left(
    p_student_ids text[],
    p_status text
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
        raise exception 'Only registrar staff and administrators can update student status.';
    end if;

    if p_status not in ('Transferred Out', 'Dropped') then
        raise exception 'Status must be Transferred Out or Dropped.';
    end if;

    update public.students
    set enrollment_status = p_status,
        status = p_status,
        updated_at = now()
    where upper(trim(student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      -- Graduates stay alumni.
      and enrollment_status <> 'Graduated';

    get diagnostics v_count = row_count;

    return jsonb_build_object('success', true, 'updated_count', v_count);
end;
$$;

revoke all on function public.mark_students_left(text[], text) from public, anon;
grant execute on function public.mark_students_left(text[], text) to authenticated;

-- ---------------------------------------------------------------------
-- 5. A former student who enrolls again is a Returnee
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.classify_enrollee(p_student_id text, p_school_year text, p_semester text, p_year_level text, p_last_school_attended text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    elsif v_student.enrollment_status in ('Transferred Out', 'Dropped') then
        v_type := 'Returnee';
        v_reason := 'Former student (' || lower(v_student.enrollment_status)
            || ') is enrolling again.';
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
$function$;
