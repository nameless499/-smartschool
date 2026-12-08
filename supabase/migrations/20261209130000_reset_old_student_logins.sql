-- =====================================================================
-- Old sign-up logins become "Not sent" (user's choice 2026-12-09)
-- =====================================================================
-- Students who made their own account with the old sign-up log in with a
-- Gmail or Medina email, not a username. They now count as "Not sent" on
-- the Student Accounts page, so the Registrar can send them a username and
-- temporary password like everyone else. Their old login keeps working
-- until then.
--
-- When the details are sent, the student-accounts Edge Function changes
-- the login to the username and calls move_student_login_email(), which
-- moves the profile, requests and payments to the new login email (the
-- RLS policies match student_email to the login email), so the student
-- still sees their requests.
--
-- Safe to re-run.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. Student Accounts list: only username logins count as logged in
-- ---------------------------------------------------------------------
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
            lower(p.email) as email,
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
            -- Logged in with the username login.
            when l.last_sign_in_at is not null
                 and l.email = lower(s.username) || '@students.medinacollege.edu.ph'
                then 'active'
            when s.login_sent_at is not null then 'sent'
            -- Username login made, but the email did not go out.
            when l.email = lower(s.username) || '@students.medinacollege.edu.ph'
                then 'sent'
            -- No login, or an old sign-up login (Gmail / Medina email).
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
-- 2. Move an old login's profile, requests and payments to the new email
-- ---------------------------------------------------------------------
-- Service role only (the student-accounts Edge Function).
create or replace function public.move_student_login_email(
    p_user_id uuid,
    p_old_emails text[],
    p_new_email text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_old text[];
    v_new text := lower(trim(coalesce(p_new_email, '')));
    v_requests integer := 0;
    v_payments integer := 0;
    v_ids uuid[];
    v_status text[];
    v_updated timestamptz[];
begin
    if v_new !~ '^[a-z0-9]{3,40}@students\.medinacollege\.edu\.ph$' then
        raise exception 'The new login email must be a username login.';
    end if;

    select coalesce(array_agg(distinct lower(trim(e))), '{}')
    into v_old
    from unnest(coalesce(p_old_emails, '{}')) as e
    where nullif(trim(e), '') is not null
      and lower(trim(e)) <> v_new;

    update public.profiles
    set email = v_new,
        updated_at = now()
    where id = p_user_id;

    if coalesce(array_length(v_old, 1), 0) = 0 then
        return jsonb_build_object('requests', 0, 'payments', 0);
    end if;

    -- Changing a payment row makes update_request_payment_status
    -- recalculate the request's payment status. Keep each request's
    -- status as it was.
    select array_agg(r.id), array_agg(r.payment_status), array_agg(r.updated_at)
    into v_ids, v_status, v_updated
    from public.document_requests as r
    where r.id in (
        select p.request_id from public.payments as p
        where lower(p.student_email) = any (v_old)
    );

    update public.document_requests
    set student_email = v_new
    where lower(student_email) = any (v_old);
    get diagnostics v_requests = row_count;

    update public.payments
    set student_email = v_new
    where lower(student_email) = any (v_old);
    get diagnostics v_payments = row_count;

    if v_ids is not null then
        update public.document_requests as r
        set payment_status = x.payment_status,
            updated_at = x.updated_at
        from unnest(v_ids, v_status, v_updated)
            as x (id, payment_status, updated_at)
        where r.id = x.id;
    end if;

    return jsonb_build_object('requests', v_requests, 'payments', v_payments);
end;
$$;

revoke all on function public.move_student_login_email(uuid, text[], text)
    from public, anon, authenticated;
grant execute on function public.move_student_login_email(uuid, text[], text)
    to service_role;

commit;
