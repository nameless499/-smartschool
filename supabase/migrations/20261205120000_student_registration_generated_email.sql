-- =====================================================================
-- SmartSchool: student registration with the generated Medina email
-- =====================================================================
-- What this migration does
--   1. Copies the existing @medina.edu.ph addresses from students.email
--      into students.generated_email (only where generated_email is empty).
--   2. Adds profiles.personal_email and profiles.contact_number so the
--      student's Gmail and phone are kept as contact details only.
--   3. Adds name / phone normalisation helpers that fix the old bug where
--      uppercase letters were removed before lowercasing ("Bianca" -> "ianca").
--   4. Adds get_student_registration_email(): the registration screen sends
--      the student's details and receives the Medina login email only when
--      every detail matches the registrar's record.
--   5. Replaces handle_new_user(): the Auth email must equal
--      students.generated_email (not personal_email), the identity is
--      re-checked, the record is locked against double sign-up, and the
--      profile is always created with role 'student'.
--   6. Stops anonymous visitors from calling verify_student_id (it returned
--      any student's name and course) and verify_student_registration
--      (no longer used by the app).
--
-- Safe to re-run: every step is idempotent.
-- Matching rule: Student ID + first name + surname must match;
--   middle name must match when the registrar recorded one;
--   contact number must match when the registrar recorded one.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. Fill generated_email from the existing Medina addresses
-- ---------------------------------------------------------------------
update public.students as s
set generated_email = lower(trim(s.email))
where nullif(trim(s.generated_email), '') is null
  and lower(trim(s.email)) like '%@medina.edu.ph'
  and not exists (
      select 1
      from public.students as other
      where other.id <> s.id
        and lower(other.generated_email) = lower(trim(s.email))
  );

-- ---------------------------------------------------------------------
-- 2. Contact details on the profile (not used for login)
-- ---------------------------------------------------------------------
alter table public.profiles
    add column if not exists personal_email text,
    add column if not exists contact_number text;

-- ---------------------------------------------------------------------
-- 3. Normalisation helpers
-- ---------------------------------------------------------------------
-- Lowercase first, convert common accented letters, then keep a-z / 0-9.
-- "Dela Cruz" -> "delacruz", "Peña" -> "pena", "BIANCA" -> "bianca".
create or replace function public.normalize_person_name(p_value text)
returns text
language sql
immutable
set search_path = ''
as $$
    select regexp_replace(
        translate(
            lower(coalesce(p_value, '')),
            'ñáàâäãéèêëíìîïóòôöõúùûü',
            'naaaaaeeeeiiiiooooouuuu'
        ),
        '[^a-z0-9]', '', 'g'
    );
$$;

-- Digits only; +63 / 63 prefix becomes 0 ("+63 917 123 4567" -> "09171234567").
create or replace function public.normalize_ph_mobile(p_value text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when left(d, 2) = '63' then '0' || substring(d from 3)
        else d
    end
    from (select regexp_replace(coalesce(p_value, ''), '[^0-9]', '', 'g') as d) as x;
$$;

-- ---------------------------------------------------------------------
-- 4. Shared matching logic (internal: not callable by app users)
-- ---------------------------------------------------------------------
-- Returns the students.id of the one record that matches, or NULL.
create or replace function public.match_student_for_registration(
    p_student_id text,
    p_first_name text,
    p_middle_name text,
    p_last_name text,
    p_contact_number text
)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_student_id text := upper(trim(coalesce(p_student_id, '')));
    v_first text := public.normalize_person_name(p_first_name);
    v_middle text := public.normalize_person_name(p_middle_name);
    v_last text := public.normalize_person_name(p_last_name);
    v_contact text := public.normalize_ph_mobile(p_contact_number);
    v_id uuid;
begin
    if v_student_id = '' or v_first = '' or v_last = '' then
        return null;
    end if;

    if v_contact !~ '^09[0-9]{9}$' then
        return null;
    end if;

    select s.id
    into v_id
    from public.students as s
    where upper(trim(s.student_id)) = v_student_id
      and nullif(trim(s.generated_email), '') is not null
      and public.normalize_person_name(s.first_name) = v_first
      and public.normalize_person_name(s.last_name) = v_last
      and (
          public.normalize_person_name(s.middle_name) = ''
          or public.normalize_person_name(s.middle_name) = v_middle
      )
      and (
          public.normalize_ph_mobile(s.contact_number) = ''
          or public.normalize_ph_mobile(s.contact_number) = v_contact
      );

    return v_id;
end;
$$;

revoke all on function public.match_student_for_registration(text, text, text, text, text)
    from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5. Registration lookup used by the register screen
-- ---------------------------------------------------------------------
-- Gives back the Medina login email only when every detail matches.
-- A wrong ID and a wrong name produce the same message, so the function
-- does not reveal which student IDs exist.
create or replace function public.get_student_registration_email(
    p_student_id text,
    p_first_name text,
    p_middle_name text,
    p_last_name text,
    p_contact_number text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
    v_student_id text;
    v_generated_email text;
begin
    v_id := public.match_student_for_registration(
        p_student_id, p_first_name, p_middle_name, p_last_name, p_contact_number
    );

    if v_id is null then
        raise exception 'Student information could not be verified. Please check your details or contact the Registrar.';
    end if;

    select s.student_id, lower(trim(s.generated_email))
    into v_student_id, v_generated_email
    from public.students as s
    where s.id = v_id;

    if exists (
        select 1
        from public.profiles as p
        where upper(trim(p.student_id)) = upper(trim(v_student_id))
           or lower(trim(p.email)) = v_generated_email
    ) then
        raise exception 'This student record is already linked to an account. Please sign in or contact the Registrar.';
    end if;

    return jsonb_build_object(
        'success', true,
        'student_id', v_student_id,
        'generated_email', v_generated_email
    );
end;
$$;

revoke all on function public.get_student_registration_email(text, text, text, text, text)
    from public;
grant execute on function public.get_student_registration_email(text, text, text, text, text)
    to anon, authenticated;

-- ---------------------------------------------------------------------
-- 6. Auth trigger: verify again on the server, then create the profile
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
    v_id uuid;
    v_student public.students%rowtype;
    v_personal_email text :=
        nullif(lower(trim(coalesce(v_meta->>'personal_email', ''))), '');
    v_contact text := public.normalize_ph_mobile(v_meta->>'contact_number');
begin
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

    -- Lock the record so two sign-ups for the same student cannot race.
    select s.*
    into v_student
    from public.students as s
    where s.id = v_id
    for update;

    -- The Auth (login) email must be the student's generated Medina email.
    if lower(trim(coalesce(new.email, ''))) <> lower(trim(v_student.generated_email)) then
        raise exception 'Student information could not be verified. Please check your details or contact the Registrar.';
    end if;

    if v_personal_email is not null
       and v_personal_email !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' then
        raise exception 'Invalid registration information. Please check your personal email address.';
    end if;

    if exists (
        select 1
        from public.profiles as p
        where upper(trim(p.student_id)) = upper(trim(v_student.student_id))
    ) then
        raise exception 'This student record is already linked to an account. Please sign in or contact the Registrar.';
    end if;

    -- Role is always 'student'; any role sent by the app is ignored.
    -- The display name comes from the registrar's record, not from the form.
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
    if v_personal_email is not null then
        update public.students
        set personal_email = v_personal_email
        where id = v_student.id
          and nullif(trim(personal_email), '') is null;
    end if;

    return new;

exception
    when unique_violation then
        raise exception 'This student record is already linked to an account. Please sign in or contact the Registrar.';
end;
$$;

-- ---------------------------------------------------------------------
-- 7. Close RPCs that leaked student data to anonymous visitors
-- ---------------------------------------------------------------------
-- verify_student_id is still used after login, so signed-in users keep it.
revoke execute on function public.verify_student_id(text) from public, anon;
grant execute on function public.verify_student_id(text) to authenticated;

-- verify_student_registration is no longer used by the app.
revoke execute on function public.verify_student_registration(text, text, text)
    from public, anon, authenticated;

commit;
