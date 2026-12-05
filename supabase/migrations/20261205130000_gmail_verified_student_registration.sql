-- =====================================================================
-- SmartSchool: Gmail-verified, auto-approved student registration
-- =====================================================================
-- Builds on 20261205120000_student_registration_generated_email.sql.
--
-- New flow (driven by the `student-registration` Edge Function):
--   1. The student enters first name, middle name, surname, contact
--      number, Student ID, personal Gmail and a password.
--   2. The Edge Function matches those details against public.students
--      (match_student_for_registration). No registrar approval is needed.
--   3. On a match it emails a 6-digit code to the student's Gmail and
--      stores only a hash of that code in registration_verifications.
--   4. When the student enters the right code, the Edge Function creates
--      the Auth account with the generated Medina email as the login,
--      already confirmed.
--   5. handle_new_user() re-checks everything AND requires a verified,
--      unused Gmail code. A direct supabase.auth.signUp() call from a
--      client therefore cannot skip the Gmail step.
--
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. Gmail verification codes (service role only)
-- ---------------------------------------------------------------------
create table if not exists public.registration_verifications (
    id uuid primary key default gen_random_uuid(),
    student_row_id uuid not null references public.students (id) on delete cascade,
    personal_email text not null,
    code_hash text not null,
    attempts integer not null default 0,
    expires_at timestamptz not null,
    verified_at timestamptz,
    consumed_at timestamptz,
    created_at timestamptz not null default now()
);

create index if not exists registration_verifications_student_idx
    on public.registration_verifications (student_row_id, created_at desc);

-- RLS on with no policies: app users can never read or write this table.
-- Only the Edge Function (service role) and the auth trigger touch it.
alter table public.registration_verifications enable row level security;
revoke all on table public.registration_verifications from anon, authenticated;
grant all on table public.registration_verifications to service_role;

-- The Edge Function calls the matcher with the service role.
grant execute on function public.match_student_for_registration(text, text, text, text, text)
    to service_role;

-- ---------------------------------------------------------------------
-- 2. The old lookup RPC is no longer used by the app
-- ---------------------------------------------------------------------
-- It handed the Medina email to anonymous callers; registration now goes
-- through the Edge Function instead.
revoke execute on function public.get_student_registration_email(text, text, text, text, text)
    from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. Auth trigger: details must match AND the Gmail must be verified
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
    v_verification_id uuid;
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
        raise exception 'This student record is already linked to an account. Please sign in or contact the Registrar.';
end;
$$;

commit;
