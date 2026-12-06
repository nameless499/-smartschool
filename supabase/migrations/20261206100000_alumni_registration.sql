-- =====================================================================
-- Alumni registration
-- =====================================================================
-- 1. Sign-up type check: the person says "current student" or "alumni".
--    The choice must agree with the registrar's record, and alumni must
--    also match their course and year graduated. The category itself is
--    always read from the record (students.student_category).
-- 2. Course list for the sign-up form (public).
-- 3. Graduate import: the registrar uploads the official list of
--    graduates; existing records become 'Graduated', missing ones are
--    created as alumni records.
-- 4. Alumni verification requests: graduates with no record submit their
--    diploma or TOR; the registrar approves (creates the alumni record)
--    or rejects it.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Registration type check
-- ---------------------------------------------------------------------
-- Returns null when the choice agrees with the record, otherwise the
-- message to show. Used by the Edge Function and by handle_new_user().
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
begin
    select s.* into v_student
    from public.students as s
    where s.id = p_student_row_id;

    if not found then
        return 'Your information could not be verified against the Medina student records. Please check your details or contact the Registrar.';
    end if;

    if v_type not in ('student', 'alumni') then
        return 'Please choose whether you are a current student or an alumnus/alumna.';
    end if;

    if v_type = 'student' then
        if v_student.student_category = 'Alumni' then
            return 'Our records show you have already graduated. Please choose "Alumni" and enter your course and year graduated.';
        end if;

        return null;
    end if;

    -- Alumni
    if v_student.student_category <> 'Alumni' then
        return 'Our records do not show you as a graduate yet. Please choose "Current student". If you have already graduated, please ask the Registrar to update your record.';
    end if;

    if public.normalize_person_name(p_course) <> public.normalize_person_name(v_student.course)
       or trim(coalesce(p_year_graduated, '')) <> trim(coalesce(v_student.year_graduated, '')) then
        return 'Your course or year graduated does not match the graduate records. Please check your details or contact the Registrar.';
    end if;

    return null;
end;
$$;

revoke all on function public.registration_type_error(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.registration_type_error(uuid, text, text, text) to service_role;

-- ---------------------------------------------------------------------
-- 2. Course list for the sign-up form
-- ---------------------------------------------------------------------
create or replace function public.get_registration_courses()
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
    select distinct trim(s.course)
    from public.students as s
    where nullif(trim(s.course), '') is not null
    order by 1;
$$;

revoke all on function public.get_registration_courses() from public;
grant execute on function public.get_registration_courses() to anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. Graduate records
-- ---------------------------------------------------------------------
-- Internal: create or update one graduate record. Raises an exception
-- with a readable reason when the row cannot be used.
create or replace function public.upsert_graduate_record(
    p_student_id text,
    p_first_name text,
    p_middle_name text,
    p_last_name text,
    p_course text,
    p_year_graduated text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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
        || replace(v_student_id, '-', '') || '@medina.edu.ph';

    if exists (
        select 1 from public.students as s
        where lower(trim(coalesce(s.generated_email, ''))) = v_email
           or lower(trim(coalesce(s.email, ''))) = v_email
    ) then
        raise exception 'Generated Medina email already belongs to another student.';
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
$$;

revoke all on function public.upsert_graduate_record(text, text, text, text, text, text) from public, anon, authenticated;

-- Registrar: import a list of graduates.
-- p_rows: [{student_id, first_name, middle_name, last_name, course, year_graduated}, ...]
create or replace function public.import_graduates(p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_row jsonb;
    v_index integer := 0;
    v_result text;
    v_created integer := 0;
    v_updated integer := 0;
    v_already integer := 0;
    v_errors jsonb := '[]'::jsonb;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can import graduates.';
    end if;

    if jsonb_typeof(p_rows) <> 'array' then
        raise exception 'Expected a list of graduates.';
    end if;

    if jsonb_array_length(p_rows) > 2000 then
        raise exception 'Import at most 2000 graduates at a time.';
    end if;

    for v_row in select * from jsonb_array_elements(p_rows)
    loop
        v_index := v_index + 1;

        begin
            v_result := public.upsert_graduate_record(
                v_row->>'student_id',
                v_row->>'first_name',
                v_row->>'middle_name',
                v_row->>'last_name',
                v_row->>'course',
                v_row->>'year_graduated'
            );

            if v_result = 'created' then
                v_created := v_created + 1;
            elsif v_result = 'updated' then
                v_updated := v_updated + 1;
            else
                v_already := v_already + 1;
            end if;
        exception when others then
            v_errors := v_errors || jsonb_build_object(
                'row', v_index,
                'student_id', v_row->>'student_id',
                'reason', sqlerrm
            );
        end;
    end loop;

    return jsonb_build_object(
        'success', true,
        'created', v_created,
        'updated', v_updated,
        'already', v_already,
        'errors', v_errors
    );
end;
$$;

revoke all on function public.import_graduates(jsonb) from public, anon;
grant execute on function public.import_graduates(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4. Alumni verification requests
-- ---------------------------------------------------------------------
create table if not exists public.alumni_verification_requests (
    id uuid primary key default gen_random_uuid(),
    student_id text,
    first_name text not null,
    middle_name text,
    last_name text not null,
    course text not null,
    year_graduated text not null,
    contact_number text,
    personal_email text not null,
    proof_path text not null,
    proof_type text not null,
    status text not null default 'Pending'
        check (status in ('Pending', 'Approved', 'Rejected')),
    approved_student_id text,
    remarks text,
    reviewed_by uuid references auth.users (id) on delete set null,
    reviewed_at timestamptz,
    created_at timestamptz not null default now()
);

create index if not exists alumni_verification_requests_status_idx
    on public.alumni_verification_requests (status, created_at desc);
create index if not exists alumni_verification_requests_email_idx
    on public.alumni_verification_requests (lower(personal_email), created_at desc);

alter table public.alumni_verification_requests enable row level security;

-- Requests are submitted through the student-registration Edge Function
-- (service role). Staff can read them; changes go through the RPC below.
drop policy if exists "Staff can view alumni requests" on public.alumni_verification_requests;
create policy "Staff can view alumni requests"
on public.alumni_verification_requests
for select
to authenticated
using (public.is_staff());

-- Private bucket for the diploma / TOR photos.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'alumni_proofs', 'alumni_proofs', false, 5242880,
    array['image/jpeg', 'image/png', 'application/pdf']
)
on conflict (id) do nothing;

drop policy if exists "Staff can read alumni proofs" on storage.objects;
create policy "Staff can read alumni proofs"
on storage.objects
for select
to authenticated
using (bucket_id = 'alumni_proofs' and public.is_staff());

-- Registrar decision. Approving creates or updates the graduate record,
-- so the alumnus can then sign up as alumni.
create or replace function public.review_alumni_request(
    p_request_id uuid,
    p_decision text,
    p_student_id text default null,
    p_remarks text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_request public.alumni_verification_requests%rowtype;
    v_decision text := lower(trim(coalesce(p_decision, '')));
    v_student_id text := upper(trim(coalesce(p_student_id, '')));
    v_result text;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can review alumni requests.';
    end if;

    select r.* into v_request
    from public.alumni_verification_requests as r
    where r.id = p_request_id
    for update;

    if not found then
        raise exception 'Request not found.';
    end if;

    if v_request.status <> 'Pending' then
        raise exception 'This request was already %.', lower(v_request.status);
    end if;

    if v_decision = 'reject' then
        if nullif(trim(coalesce(p_remarks, '')), '') is null then
            raise exception 'Please give the reason for rejecting the request.';
        end if;

        update public.alumni_verification_requests
        set status = 'Rejected',
            remarks = trim(p_remarks),
            reviewed_by = auth.uid(),
            reviewed_at = now()
        where id = v_request.id;

        return jsonb_build_object('success', true, 'status', 'Rejected');
    end if;

    if v_decision <> 'approve' then
        raise exception 'Decision must be approve or reject.';
    end if;

    if v_student_id = '' then
        v_student_id := upper(trim(coalesce(v_request.student_id, '')));
    end if;

    if v_student_id = '' then
        raise exception 'Enter the Student ID from the school archive before approving.';
    end if;

    v_result := public.upsert_graduate_record(
        v_student_id,
        v_request.first_name,
        v_request.middle_name,
        v_request.last_name,
        v_request.course,
        v_request.year_graduated
    );

    update public.alumni_verification_requests
    set status = 'Approved',
        approved_student_id = v_student_id,
        remarks = nullif(trim(coalesce(p_remarks, '')), ''),
        reviewed_by = auth.uid(),
        reviewed_at = now()
    where id = v_request.id;

    return jsonb_build_object(
        'success', true,
        'status', 'Approved',
        'student_id', v_student_id,
        'record', v_result
    );
end;
$$;

revoke all on function public.review_alumni_request(uuid, text, text, text) from public, anon;
grant execute on function public.review_alumni_request(uuid, text, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 5. Enforce the type check when the account is created
-- ---------------------------------------------------------------------
-- Same function as before, plus registration_type_error() after the match.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
    v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
    v_id uuid;
    v_student public.students%rowtype;
    v_staff record;
    v_personal_email text :=
        nullif(lower(trim(coalesce(v_meta->>'personal_email', ''))), '');
    v_contact text := public.normalize_ph_mobile(v_meta->>'contact_number');
    v_verification_id uuid;
    v_type_error text;
begin
    -- STAFF ACCOUNTS ------------------------------------------------------
    select st.full_name, lower(trim(st.role)) as role
    into v_staff
    from public.staff as st
    where lower(trim(st.email)) = lower(trim(coalesce(new.email, '')))
      and st.status = 'Active'
      and lower(trim(st.role)) in ('registrar', 'admin')
    limit 1;

    -- Only for accounts created without student details (dashboard).
    if found and nullif(trim(coalesce(v_meta->>'student_id', '')), '') is null then
        insert into public.profiles (id, email, full_name, role)
        values (
            new.id,
            lower(trim(new.email)),
            coalesce(nullif(trim(v_staff.full_name), ''), lower(trim(new.email))),
            v_staff.role
        );

        return new;
    end if;

    -- STUDENT / ALUMNI ACCOUNTS ---------------------------------------------
    v_id := public.match_student_for_registration(
        v_meta->>'student_id',
        v_meta->>'first_name',
        v_meta->>'middle_name',
        v_meta->>'last_name',
        v_meta->>'contact_number'
    );

    if v_id is null then
        raise exception 'Student information could not be verified. Please check your details or contact the Registrar.';
    end if;

    -- Current student vs alumni must agree with the registrar's record.
    v_type_error := public.registration_type_error(
        v_id,
        coalesce(v_meta->>'registrant_type', 'student'),
        v_meta->>'course',
        v_meta->>'year_graduated'
    );

    if v_type_error is not null then
        raise exception '%', v_type_error;
    end if;

    -- Lock the record so two sign-ups for the same student cannot race.
    select s.*
    into v_student
    from public.students as s
    where s.id = v_id
    for update;

    if v_personal_email is null
       or v_personal_email !~ '^[a-z0-9._%+-]+@gmail\.com$' then
        raise exception 'Invalid registration information. Please use a valid Gmail address.';
    end if;

    -- The Auth (login) email must be the Gmail verified with the code.
    if lower(trim(coalesce(new.email, ''))) <> v_personal_email then
        raise exception 'Student information could not be verified. Please check your details or contact the Registrar.';
    end if;

    -- The personal Gmail must have been verified with a code in the last
    -- 15 minutes, and each code can create only one account.
    select v.id
    into v_verification_id
    from public.registration_verifications as v
    where v.student_row_id = v_student.id
      and v.personal_email = v_personal_email
      and v.verified_at is not null
      and v.consumed_at is null
      and v.verified_at > now() - interval '15 minutes'
    order by v.verified_at desc
    limit 1
    for update;

    if v_verification_id is null then
        raise exception 'Your personal email has not been verified. Please request a new verification code.';
    end if;

    update public.registration_verifications
    set consumed_at = now()
    where id = v_verification_id;

    if exists (
        select 1
        from public.profiles as p
        where upper(trim(p.student_id)) = upper(trim(v_student.student_id))
    ) then
        raise exception 'This student record is already linked to an account. Please sign in or contact the Registrar.';
    end if;

    -- Role is always 'student' (alumni are students whose record is
    -- 'Graduated'); any role sent by the app is ignored.
    insert into public.profiles (
        id, email, full_name, role, student_id, personal_email, contact_number
    )
    values (
        new.id,
        lower(trim(new.email)),
        v_student.full_name,
        'student',
        v_student.student_id,
        v_personal_email,
        nullif(v_contact, '')
    );

    -- Keep the registrar's data: only fill the personal email if it is empty.
    update public.students
    set personal_email = v_personal_email
    where id = v_student.id
      and nullif(trim(personal_email), '') is null;

    return new;

exception
    when unique_violation then
        raise exception 'This account already exists. Please sign in or contact the Registrar.';
end;
$function$;
