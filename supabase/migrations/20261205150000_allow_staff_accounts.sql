-- Allow registrar and admin accounts to be created again.
--
-- The previous version of handle_new_user() rejected every account that did
-- not match a student record, so staff accounts could not be created from the
-- Supabase dashboard.
--
-- Staff path: the new account's email must match an Active row in
-- public.staff. The profile role and name come from that row, never from
-- anything the client sends. Only 'registrar' and 'admin' are accepted.
--
-- IMPORTANT: public sign-ups must be disabled in Supabase Auth
-- (Authentication > Sign In / Providers > "Allow new users to sign up" off).
-- Otherwise anyone who knows a staff email could create that staff account.
-- Students are still created by the student-registration Edge Function,
-- which uses the admin API and is not affected by that setting.
--
-- Student path: unchanged.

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
begin
    -- STAFF ACCOUNTS ------------------------------------------------------
    select st.full_name, lower(trim(st.role)) as role
    into v_staff
    from public.staff as st
    where lower(trim(st.email)) = lower(trim(coalesce(new.email, '')))
      and st.status = 'Active'
      and lower(trim(st.role)) in ('registrar', 'admin')
    limit 1;

    if found then
        insert into public.profiles (id, email, full_name, role)
        values (
            new.id,
            lower(trim(new.email)),
            coalesce(nullif(trim(v_staff.full_name), ''), lower(trim(new.email))),
            v_staff.role
        );

        return new;
    end if;

    -- STUDENT ACCOUNTS (unchanged) -------------------------------------------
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

    if v_personal_email is null
       or v_personal_email !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' then
        raise exception 'Invalid registration information. Please check your personal email address.';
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
