-- =====================================================================
-- Student accounts made by the Registrar (no more sign-up)
-- =====================================================================
-- Students no longer sign up. Every student record has a username:
-- the initials of the first, middle and last name + the Student ID with
-- the full year (Ana Lim Reyes, 23-0418 -> alr20230418). The Registrar
-- selects students on the Student Accounts page and the student-accounts
-- Edge Function creates the login and emails the username and a
-- temporary password to the email on record. The student logs in with
-- the username and changes the password in Profile.
--
-- 1. students: username, login_sent_at, login_sent_count, auth_user_id.
--    Usernames are filled in for every record, now and when a record is
--    saved (scanner, graduates, alumni requests). They never change after
--    that, even if the name is corrected.
-- 2. handle_new_user: a student login is created only by the Edge
--    Function (service role), which names the record in app_metadata.
--    The old self sign-up path is closed. Staff logins are unchanged.
-- 3. student_account_rows(): the Student Accounts page list, with each
--    record's account state (not sent / sent / logged in). Staff only.
-- 4. password_reset_requests: limits Forgot password codes per student.
-- 5. review_alumni_request: an approved graduate's record keeps the
--    email and mobile number from the request, so the Registrar can send
--    the login details there.
--
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. Username columns
-- ---------------------------------------------------------------------
alter table public.students add column if not exists username text;
alter table public.students add column if not exists login_sent_at timestamptz;
alter table public.students add column if not exists login_sent_count integer not null default 0;
alter table public.students add column if not exists auth_user_id uuid;

-- Initials + Student ID with the full year, lower case.
--   'Ana', 'Lim', 'Reyes', '23-0418' -> 'alr20230418'
--   no middle name                   -> 'gl20190045'
--   other ID formats keep their digits ('202304521').
create or replace function public.make_student_username(
    p_first text,
    p_middle text,
    p_last text,
    p_full_name text,
    p_student_id text
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    v_words text[];
    v_word text;
    v_initials text := '';
    v_id text := trim(coalesce(p_student_id, ''));
    v_digits text;
    v_letter text;
begin
    if nullif(trim(coalesce(p_first, '')), '') is not null
       or nullif(trim(coalesce(p_last, '')), '') is not null then
        v_words := array[p_first, p_middle, p_last];
    else
        -- No name parts: first and last word of the full name.
        v_words := regexp_split_to_array(trim(coalesce(p_full_name, '')), '\s+');
        if array_length(v_words, 1) > 1 then
            v_words := array[v_words[1], v_words[array_length(v_words, 1)]];
        end if;
    end if;

    foreach v_word in array coalesce(v_words, array[]::text[]) loop
        v_letter := substring(
            translate(lower(coalesce(v_word, '')), 'ñáàâäéèêëíìîïóòôöúùûü', 'naaaaeeeeiiiioooouuuu')
            from '[a-z]'
        );
        if v_letter is not null then
            v_initials := v_initials || v_letter;
        end if;
    end loop;

    if v_id ~ '^\d{2}-\d+$' then
        v_digits := '20' || replace(v_id, '-', '');
    else
        v_digits := regexp_replace(lower(v_id), '[^a-z0-9]', '', 'g');
    end if;

    if v_digits = '' then
        return null;
    end if;

    return coalesce(nullif(v_initials, ''), 's') || v_digits;
end;
$$;

-- Fills the username once; adds a letter if it is already taken.
create or replace function public.fill_student_username()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_base text;
    v_try text;
    v_n integer := 0;
begin
    if nullif(trim(coalesce(new.username, '')), '') is not null then
        new.username := lower(trim(new.username));
        return new;
    end if;

    v_base := public.make_student_username(
        new.first_name, new.middle_name, new.last_name, new.full_name, new.student_id
    );

    if v_base is null then
        return new;
    end if;

    v_try := v_base;
    while exists (
        select 1 from public.students as s
        where s.username = v_try
          and s.id is distinct from new.id
    ) loop
        v_n := v_n + 1;
        v_try := v_base || chr(96 + v_n);  -- alr20230418a, ...b
    end loop;

    new.username := v_try;
    return new;
end;
$$;

drop trigger if exists fill_student_username on public.students;
create trigger fill_student_username
before insert or update of username, student_id, first_name, last_name, full_name
on public.students
for each row
execute function public.fill_student_username();

-- Backfill existing records one at a time so the trigger sees the
-- usernames already given.
do $$
declare
    r record;
begin
    for r in
        select id from public.students
        where username is null
        order by created_at, student_id
    loop
        update public.students set username = null where id = r.id;
    end loop;
end;
$$;

create unique index if not exists students_username_key
    on public.students (username);

-- Staff edits must not change the account columns by mistake: only the
-- Edge Function (service role) sets them.
create or replace function public.guard_student_account_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if public.is_trusted_session() then
        return new;
    end if;

    if tg_op = 'UPDATE' and (
        new.username is distinct from old.username
        or new.login_sent_at is distinct from old.login_sent_at
        or new.login_sent_count is distinct from old.login_sent_count
        or new.auth_user_id is distinct from old.auth_user_id
    ) then
        raise exception 'Login details can only be changed from the Student Accounts page.';
    end if;

    if tg_op = 'INSERT' then
        new.login_sent_at := null;
        new.login_sent_count := 0;
        new.auth_user_id := null;
    end if;

    return new;
end;
$$;

drop trigger if exists guard_student_account_columns on public.students;
create trigger guard_student_account_columns
before insert or update on public.students
for each row
execute function public.guard_student_account_columns();

-- ---------------------------------------------------------------------
-- 2. Logins: made by the Edge Function only
-- ---------------------------------------------------------------------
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
    -- app_metadata can only be set with the service role, so only the
    -- student-accounts Edge Function can make a student login.
    if nullif(v_app->>'student_row_id', '') is not null then
        v_row_id := (v_app->>'student_row_id')::uuid;

        select s.* into v_student
        from public.students as s
        where s.id = v_row_id
        for update;

        if not found then
            raise exception 'Student record not found.';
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

-- ---------------------------------------------------------------------
-- 3. Student Accounts page list (staff only)
-- ---------------------------------------------------------------------
-- account_state: 'active' = has logged in, 'sent' = details sent but not
-- logged in yet, 'not' = never sent. Accounts made by the old sign-up are
-- 'active' once used.
create or replace function public.student_account_rows()
returns table (
    id uuid,
    student_id text,
    full_name text,
    course text,
    year_level text,
    status text,
    student_category text,
    username text,
    personal_email text,
    login_sent_at timestamptz,
    login_sent_count integer,
    last_sign_in_at timestamptz,
    login_email text,
    account_state text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can view student accounts.';
    end if;

    return query
    with logins as (
        select distinct on (upper(trim(p.student_id)))
            upper(trim(p.student_id)) as sid,
            p.email,
            u.last_sign_in_at
        from public.profiles as p
        join auth.users as u on u.id = p.id
        where p.role = 'student'
          and nullif(trim(coalesce(p.student_id, '')), '') is not null
        order by upper(trim(p.student_id)), u.last_sign_in_at desc nulls last
    )
    select
        s.id,
        s.student_id,
        s.full_name,
        s.course,
        s.year_level,
        s.status,
        s.student_category,
        s.username,
        nullif(lower(trim(coalesce(s.personal_email, ''))), ''),
        s.login_sent_at,
        s.login_sent_count,
        l.last_sign_in_at,
        l.email,
        case
            when l.last_sign_in_at is not null then 'active'
            when s.login_sent_at is not null or l.sid is not null then 'sent'
            else 'not'
        end
    from public.students as s
    left join logins as l on l.sid = upper(trim(s.student_id))
    order by s.full_name;
end;
$$;

revoke all on function public.student_account_rows() from public, anon;
grant execute on function public.student_account_rows() to authenticated;

-- ---------------------------------------------------------------------
-- 4. Forgot password codes: counted per student (Edge Function only)
-- ---------------------------------------------------------------------
create table if not exists public.password_reset_requests (
    id uuid primary key default gen_random_uuid(),
    student_row_id uuid not null references public.students (id) on delete cascade,
    created_at timestamptz not null default now()
);

create index if not exists password_reset_requests_student_idx
    on public.password_reset_requests (student_row_id, created_at desc);

alter table public.password_reset_requests enable row level security;
revoke all on table public.password_reset_requests from anon, authenticated;
grant all on table public.password_reset_requests to service_role;

-- ---------------------------------------------------------------------
-- 5. Approved graduates keep their email and mobile number
-- ---------------------------------------------------------------------
create or replace function public.review_alumni_request(
    p_request_id uuid,
    p_decision text,
    p_student_id text default null,
    p_remarks text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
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

    -- The login details are emailed to the record's email, so keep the
    -- graduate's own email and mobile number from the request (without
    -- overwriting what the Registrar already recorded).
    update public.students
    set contact_number = coalesce(nullif(trim(contact_number), ''), v_request.contact_number),
        personal_email = coalesce(nullif(trim(personal_email), ''), lower(trim(v_request.personal_email))),
        updated_at = now()
    where upper(trim(student_id)) = v_student_id;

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
$function$;

commit;
