-- =====================================================================
-- Student logins: read student_row_id from user_metadata too
-- =====================================================================
-- Found in the live test on 2026-12-09: Auth inserts the new user first
-- and saves app_metadata afterwards, so handle_new_user never saw
-- app_metadata.student_row_id and refused every student login with
-- "Sign-up is closed". The Edge Function now also sends student_row_id in
-- user_metadata, and the trigger checks that the login email is exactly
-- the student's username on the internal domain.
--
-- Safe to re-run.
-- =====================================================================

begin;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_app jsonb := coalesce(new.raw_app_meta_data, '{}'::jsonb);
    v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
    v_student public.students%rowtype;
    v_staff record;
    v_row_id uuid;
begin
    -- STUDENT ACCOUNTS ------------------------------------------------------
    -- Auth saves app_metadata only after this insert, so the
    -- student-accounts Edge Function also puts student_row_id in
    -- user_metadata. Public sign-up is off (only the service role can make
    -- logins), and the login email must be exactly that student's
    -- username on the internal domain.
    v_row_id := nullif(coalesce(
        nullif(v_app->>'student_row_id', ''),
        nullif(v_meta->>'student_row_id', '')
    ), '')::uuid;

    if v_row_id is not null then

        select s.* into v_student
        from public.students as s
        where s.id = v_row_id
        for update;

        if not found then
            raise exception 'Student record not found.';
        end if;

        if v_student.username is null
           or lower(trim(coalesce(new.email, ''))) <>
              lower(v_student.username) || '@students.medinacollege.edu.ph' then
            raise exception 'The login email does not match this student''s username.';
        end if;

        if exists (
            select 1 from public.profiles as p
            where upper(trim(p.student_id)) = upper(trim(v_student.student_id))
        ) then
            raise exception 'This student record already has an account.';
        end if;

        insert into public.profiles (
            id, email, full_name, role, student_id, personal_email, contact_number
        )
        values (
            new.id,
            lower(trim(new.email)),
            v_student.full_name,
            'student',
            v_student.student_id,
            nullif(lower(trim(coalesce(v_student.personal_email, ''))), ''),
            nullif(public.normalize_ph_mobile(v_student.contact_number), '')
        );

        return new;
    end if;

    -- STAFF ACCOUNTS ----------------------------------------------------------
    select st.full_name, lower(trim(st.role)) as role
    into v_staff
    from public.staff as st
    where lower(trim(st.email)) = lower(trim(coalesce(new.email, '')))
      and st.status = 'Active'
      and lower(trim(st.role)) in ('registrar', 'admin')
    limit 1;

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

    -- Self sign-up is closed: the Registrar sends the login details.
    raise exception 'Sign-up is closed. Ask the Registrar''s Office to send your login details.';
end;
$function$;

commit;
