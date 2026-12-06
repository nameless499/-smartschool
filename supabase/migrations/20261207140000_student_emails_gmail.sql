-- =====================================================================
-- SmartSchool: generated student emails use @gmail.com
-- =====================================================================
-- Requested 2026-12-06: the email stored on student records is
-- firstname.lastnameYYNNNN@gmail.com instead of ...@medina.edu.ph.
--
-- These addresses are generated, not owned by the students, so nothing
-- may treat them as proof of identity. Students log in with their own
-- verified Gmail (see 20261206090000_students_login_with_gmail.sql).
--
--   1. Links any older student login that has no student_id to its record
--      by its login email (so it keeps access after step 2).
--   2. "Students can read own record" now matches only by the linked
--      Student ID. Matching by email would let someone who registers the
--      Gmail named in another student's record read that record.
--   3. Changes the domain of students.email and students.generated_email.
--   4. save_ocr_student and upsert_graduate_record generate @gmail.com.
--
-- Staff emails, login emails, profiles and document requests are not
-- changed.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. Link older student logins to their record
-- ---------------------------------------------------------------------
update public.profiles as p
set student_id = s.student_id
from public.students as s
where p.role = 'student'
  and nullif(trim(p.student_id), '') is null
  and lower(trim(p.email)) in (lower(trim(s.email)), lower(trim(s.generated_email)))
  and not exists (
      select 1 from public.profiles as other
      where upper(trim(other.student_id)) = upper(trim(s.student_id))
  );

-- ---------------------------------------------------------------------
-- 2. Students read their own record by linked Student ID only
-- ---------------------------------------------------------------------
drop policy if exists "Students can read own record" on public.students;
create policy "Students can read own record"
on public.students
for select
to authenticated
using (
    public.get_user_role() = 'student'
    and exists (
        select 1
        from public.profiles as p
        where p.id = auth.uid()
          and upper(trim(p.student_id)) = upper(trim(students.student_id))
    )
);

-- ---------------------------------------------------------------------
-- 3. Switch stored addresses to @gmail.com
-- ---------------------------------------------------------------------
update public.students
set email = regexp_replace(email, '@medina\.edu\.ph\s*$', '@gmail.com', 'i'),
    generated_email = regexp_replace(generated_email, '@medina\.edu\.ph\s*$', '@gmail.com', 'i'),
    updated_at = now()
where lower(trim(coalesce(email, ''))) like '%@medina.edu.ph'
   or lower(trim(coalesce(generated_email, ''))) like '%@medina.edu.ph';

-- ---------------------------------------------------------------------
-- 4. New records get @gmail.com
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.save_ocr_student(p_student_id text, p_full_name text, p_course text, p_year_level text, p_semester text, p_school_year text, p_first_name text, p_middle_name text, p_last_name text, p_date_of_birth text, p_sex text, p_civil_status text, p_religion text, p_place_of_birth text, p_contact_number text, p_personal_email text, p_spouse_name text, p_date_enrolled text, p_financier_name text, p_financier_contact text, p_elementary_school text, p_elementary_address text, p_elementary_year text, p_junior_high_school text, p_junior_high_address text, p_junior_high_year text, p_senior_high_school text, p_senior_high_address text, p_senior_high_year text, p_form_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

    -- Keep an existing generated email so the record does not change on re-save.
    v_generated_email := coalesce(
        nullif(lower(trim(v_existing.generated_email)), ''),
        v_first_key || '.' || v_last_key || replace(v_student_id, '-', '')
            || '@gmail.com'
    );

    if exists (
        select 1
        from public.students as s
        where (lower(trim(coalesce(s.generated_email, ''))) = v_generated_email
               or lower(trim(coalesce(s.email, ''))) = v_generated_email)
          and upper(trim(s.student_id)) <> v_student_id
    ) then
        raise exception 'Generated student email already belongs to another student.';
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
$function$;

CREATE OR REPLACE FUNCTION public.upsert_graduate_record(p_student_id text, p_first_name text, p_middle_name text, p_last_name text, p_course text, p_year_graduated text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_student_id text := upper(trim(coalesce(p_student_id, '')));
    v_first text := trim(coalesce(p_first_name, ''));
    v_middle text := trim(coalesce(p_middle_name, ''));
    v_last text := trim(coalesce(p_last_name, ''));
    v_course text := trim(coalesce(p_course, ''));
    v_year text := trim(coalesce(p_year_graduated, ''));
    v_existing public.students%rowtype;
    v_email text;
begin
    if v_student_id = '' or v_first = '' or v_last = '' or v_course = '' then
        raise exception 'Student ID, first name, last name and course are required.';
    end if;

    if v_year !~ '^(19|20)[0-9]{2}$'
       or v_year::integer > extract(year from now())::integer then
        raise exception 'Year graduated must be a 4-digit year, not in the future.';
    end if;

    select s.* into v_existing
    from public.students as s
    where upper(trim(s.student_id)) = v_student_id
    for update;

    if found then
        if public.normalize_person_name(v_existing.first_name) <> public.normalize_person_name(v_first)
           or public.normalize_person_name(v_existing.last_name) <> public.normalize_person_name(v_last) then
            raise exception 'The name does not match the existing record for this Student ID (% %).',
                v_existing.first_name, v_existing.last_name;
        end if;

        if v_existing.enrollment_status = 'Graduated'
           and coalesce(v_existing.year_graduated, '') = v_year then
            return 'already';
        end if;

        update public.students
        set enrollment_status = 'Graduated',
            status = 'Graduated',
            year_graduated = v_year,
            graduated_at = coalesce(graduated_at, now()),
            middle_name = coalesce(nullif(trim(middle_name), ''), nullif(v_middle, '')),
            updated_at = now()
        where id = v_existing.id;

        return 'updated';
    end if;

    v_email := public.normalize_person_name(v_first) || '.'
        || public.normalize_person_name(v_last)
        || replace(v_student_id, '-', '') || '@gmail.com';

    if exists (
        select 1 from public.students as s
        where lower(trim(coalesce(s.generated_email, ''))) = v_email
           or lower(trim(coalesce(s.email, ''))) = v_email
    ) then
        raise exception 'Generated student email already belongs to another student.';
    end if;

    insert into public.students (
        student_id, full_name, first_name, middle_name, last_name,
        course, year_level, semester, school_year,
        status, enrollment_status, academic_standing,
        year_graduated, graduated_at, generated_email, email
    )
    values (
        v_student_id,
        concat_ws(' ', v_first, nullif(v_middle, ''), v_last),
        v_first, nullif(v_middle, ''), v_last,
        v_course, '4th Year', '2nd Semester',
        (v_year::integer - 1)::text || '-' || v_year,
        'Graduated', 'Graduated', 'Regular',
        v_year, now(), v_email, v_email
    );

    return 'created';
end;
$function$;

commit;
