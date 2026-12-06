-- =====================================================================
-- Close security loopholes found in the review (2026-12-07)
-- =====================================================================
-- Row-level policies decided WHICH rows a user may change but not WHICH
-- columns. With the public app key, a student could make themselves an
-- admin, mark their own request Paid/Released, set the price to 0, add a
-- "Verified" payment, read other students' files, or send fake
-- notifications. This migration:
--   1. Locks sensitive columns with BEFORE triggers (role, status,
--      payment status, prices, release fields, verification fields).
--   2. Sets prices and request numbers on the server.
--   3. Limits storage so students reach only their own files, and makes
--      the payment receipts bucket private.
--   4. Lets only the system create notifications.
--   5. Restricts lookups (student by ID, staff by employee ID, staff list).
--
-- Trusted callers (Edge Functions with the service role, and SECURITY
-- DEFINER functions such as the auth trigger and payment triggers) run as
-- another database role and are not limited by these checks.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Helper: is this statement coming from the app user directly?
-- ---------------------------------------------------------------------
create or replace function public.is_trusted_session()
returns boolean
language sql
stable
set search_path = ''
as $$
    select current_user not in ('authenticated', 'anon');
$$;

-- ---------------------------------------------------------------------
-- 1. Profiles: users cannot change their own role, email, name or ID
-- ---------------------------------------------------------------------
create or replace function public.guard_profile_changes()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if public.is_trusted_session() or public.get_user_role() = 'admin' then
        return new;
    end if;

    if tg_op = 'INSERT' then
        raise exception 'Accounts can only be created through registration.';
    end if;

    if new.id is distinct from old.id
       or new.role is distinct from old.role
       or lower(coalesce(new.email, '')) is distinct from lower(coalesce(old.email, ''))
       or new.student_id is distinct from old.student_id
       or new.full_name is distinct from old.full_name then
        raise exception 'You cannot change your role, email, name or Student ID. Please contact the Registrar.';
    end if;

    return new;
end;
$$;

drop trigger if exists guard_profile_changes on public.profiles;
create trigger guard_profile_changes
before insert or update on public.profiles
for each row execute function public.guard_profile_changes();

-- Profiles are created by the auth trigger (handle_new_user) only.
drop policy if exists "Users can insert own profile" on public.profiles;

-- ---------------------------------------------------------------------
-- 2. Document requests: server-side price, number and status
-- ---------------------------------------------------------------------
create sequence if not exists public.document_request_number_seq;
-- The trigger runs as the app user, which needs to draw numbers.
grant usage on sequence public.document_request_number_seq to authenticated;

create or replace function public.guard_document_request()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_type record;
    v_profile record;
    -- Columns a student may change on their own request.
    v_student_columns text[] := array[
        'payment_method', 'payment_receipt_path', 'payment_receipt_name',
        'payment_submitted_at', 'payment_reference', 'payment_status',
        'requirement_files', 'requirements_submitted_at', 'updated_at'
    ];
begin
    if public.is_trusted_session() then
        return new;
    end if;

    -- Request numbers come from the server so they never collide.
    if tg_op = 'INSERT' then
        new.request_number := 'REQ-' || to_char(now(), 'YYYYMM') || '-' ||
            lpad(nextval('public.document_request_number_seq')::text, 5, '0');
    end if;

    if public.is_staff() then
        return new;
    end if;

    if tg_op = 'INSERT' then
        select p.student_id, p.full_name
        into v_profile
        from public.profiles as p
        where p.id = auth.uid();

        select d.name, d.base_price, d.is_active
        into v_type
        from public.document_types as d
        where d.id = new.document_type_id;

        if new.document_type_id is null or v_type.name is null
           or not coalesce(v_type.is_active, false) then
            raise exception 'Please choose an available document.';
        end if;

        if coalesce(new.quantity, 0) < 1 or new.quantity > 50 then
            raise exception 'Quantity must be between 1 and 50.';
        end if;

        -- Identity and price come from the records, not from the app.
        new.student_id := coalesce(v_profile.student_id, new.student_id);
        new.student_name := coalesce(v_profile.full_name, new.student_name);
        new.document_name := v_type.name;
        new.unit_price := v_type.base_price;
        new.total_amount := v_type.base_price * new.quantity;

        -- Every new request starts at the beginning of the process.
        new.status := 'Pending';
        new.payment_status := 'Unpaid';
        new.payment_reference := null;
        new.reference_number := null;
        new.payment_method := null;
        new.payment_receipt_path := null;
        new.payment_receipt_name := null;
        new.payment_submitted_at := null;
        new.paid_at := null;
        new.processed_by := null;
        new.processed_at := null;
        new.released_at := null;
        new.released_file_path := null;
        new.released_file_name := null;
        new.released_file_size := null;
        new.released_notes := null;
        new.verification_code := null;
        new.qr_code := null;
        new.notes := null;
        new.requirements_passed := false;
        new.requirement_files := '[]'::jsonb;
        new.requirements_submitted_at := null;
        return new;
    end if;

    -- UPDATE by the student: only the payment receipt and requirement
    -- upload fields may change.
    if (to_jsonb(new) - v_student_columns) is distinct from
       (to_jsonb(old) - v_student_columns) then
        raise exception 'Only the Registrar can change the status, price or release details of a request.';
    end if;

    if new.payment_status is distinct from old.payment_status then
        if new.payment_status <> 'Pending Verification'
           or old.payment_status not in ('Unpaid', 'Rejected', 'Pending Verification') then
            raise exception 'Only the Registrar can confirm a payment.';
        end if;
    end if;

    -- A receipt must be stored under this request's own folder.
    if new.payment_receipt_path is distinct from old.payment_receipt_path
       and new.payment_receipt_path is not null
       and new.payment_receipt_path not like new.id::text || '/%' then
        raise exception 'Invalid receipt file.';
    end if;

    return new;
end;
$$;

drop trigger if exists guard_document_request on public.document_requests;
create trigger guard_document_request
before insert or update on public.document_requests
for each row execute function public.guard_document_request();

-- ---------------------------------------------------------------------
-- 3. Requirements: students upload; only the Registrar verifies
-- ---------------------------------------------------------------------
create or replace function public.guard_request_requirement()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_student_columns text[] := array[
        'file_url', 'status', 'submitted_at', 'is_submitted', 'updated_at'
    ];
begin
    if public.is_trusted_session() or public.is_staff() then
        return new;
    end if;

    if tg_op = 'INSERT' then
        new.status := 'Pending';
        new.is_submitted := false;
        new.submitted_at := null;
        new.file_url := null;
        new.verified_by := null;
        new.verified_at := null;
        new.rejection_reason := null;
        return new;
    end if;

    if (to_jsonb(new) - v_student_columns) is distinct from
       (to_jsonb(old) - v_student_columns) then
        raise exception 'Only the Registrar can verify or reject requirements.';
    end if;

    if new.status is distinct from old.status
       and (new.status <> 'Submitted' or old.status = 'Verified') then
        raise exception 'Only the Registrar can verify or reject requirements.';
    end if;

    if new.file_url is distinct from old.file_url
       and new.file_url is not null
       and new.file_url not like new.request_id::text || '/%' then
        raise exception 'Invalid requirement file.';
    end if;

    return new;
end;
$$;

drop trigger if exists guard_request_requirement on public.request_requirements;
create trigger guard_request_requirement
before insert or update on public.request_requirements
for each row execute function public.guard_request_requirement();

-- ---------------------------------------------------------------------
-- 4. Payments: a student's payment always starts as Pending
-- ---------------------------------------------------------------------
create or replace function public.guard_payment()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if public.is_trusted_session() or public.is_staff() then
        return new;
    end if;

    if not exists (
        select 1 from public.document_requests as dr
        where dr.id = new.request_id
          and lower(dr.student_email) = lower(auth.email())
    ) then
        raise exception 'You can only pay for your own requests.';
    end if;

    if coalesce(new.amount, 0) <= 0 then
        raise exception 'Enter a valid amount.';
    end if;

    new.status := 'Pending';
    new.verified_by := null;
    new.verified_at := null;
    new.rejection_reason := null;
    return new;
end;
$$;

drop trigger if exists guard_payment on public.payments;
create trigger guard_payment
before insert on public.payments
for each row execute function public.guard_payment();

-- ---------------------------------------------------------------------
-- 5. Notifications: only the system creates them
-- ---------------------------------------------------------------------
-- The notification triggers ran as the user, which is why inserts had to
-- be open to everyone. Run them as the system instead.
alter function public.notify_registrar_new_request()
    security definer set search_path = public;
alter function public.notify_registrar_requirements_passed()
    security definer set search_path = public;
alter function public.notify_student_status_change()
    security definer set search_path = public;

drop policy if exists "Allow insert for triggers" on public.notifications;

-- ---------------------------------------------------------------------
-- 6. Storage: students reach only their own files
-- ---------------------------------------------------------------------
-- Files are stored as <request id>/<file>. The owner of the request (or
-- staff) may use them.
create or replace function public.can_use_request_files(p_object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_staff() or exists (
        select 1
        from public.document_requests as dr
        where dr.id::text = (storage.foldername(p_object_name))[1]
          and lower(dr.student_email) = lower(coalesce(auth.email(), ''))
    );
$$;

revoke all on function public.can_use_request_files(text) from public, anon;
grant execute on function public.can_use_request_files(text) to authenticated;

drop policy if exists "Students can delete own requirements" on storage.objects;
drop policy if exists "Authenticated can delete requirements" on storage.objects;
drop policy if exists "Authenticated can upload requirements" on storage.objects;
drop policy if exists "Students can upload requirements" on storage.objects;
drop policy if exists "Students can upload own requirements" on storage.objects;
drop policy if exists "Authenticated can read requirements" on storage.objects;
drop policy if exists "Anyone can view requirements" on storage.objects;
drop policy if exists "Authenticated can delete receipts" on storage.objects;
drop policy if exists "Authenticated can upload receipts" on storage.objects;
drop policy if exists "Authenticated can read receipts" on storage.objects;
drop policy if exists "Users can upload avatars" on storage.objects;
drop policy if exists "Users can upload own avatar" on storage.objects;
drop policy if exists "Users can update avatars" on storage.objects;
drop policy if exists "Users can update own avatar" on storage.objects;

create policy "Request files: read"
on storage.objects for select to authenticated
using (bucket_id in ('requirements', 'payment_receipts')
       and public.can_use_request_files(name));

create policy "Request files: upload"
on storage.objects for insert to authenticated
with check (bucket_id in ('requirements', 'payment_receipts')
            and public.can_use_request_files(name));

create policy "Request files: replace"
on storage.objects for update to authenticated
using (bucket_id in ('requirements', 'payment_receipts')
       and public.can_use_request_files(name))
with check (bucket_id in ('requirements', 'payment_receipts')
            and public.can_use_request_files(name));

create policy "Request files: delete"
on storage.objects for delete to authenticated
using (bucket_id in ('requirements', 'payment_receipts')
       and public.can_use_request_files(name));

-- Avatars are stored as <user id>/avatar.<ext>; anyone may view them
-- (existing "Public can view avatars"), only the owner may change them.
create policy "Avatars: owner upload"
on storage.objects for insert to authenticated
with check (bucket_id = 'avatars'
            and (storage.foldername(name))[1] = auth.uid()::text);

create policy "Avatars: owner update"
on storage.objects for update to authenticated
using (bucket_id = 'avatars'
       and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'avatars'
            and (storage.foldername(name))[1] = auth.uid()::text);

-- Receipts are opened with short-lived signed links, never public URLs.
update storage.buckets set public = false where id = 'payment_receipts';

-- ---------------------------------------------------------------------
-- 7. Lookups
-- ---------------------------------------------------------------------
-- Student by ID: staff, or the student's own linked ID. Older accounts
-- with no linked ID may look up a record only if the name matches.
create or replace function public.verify_student_id(p_student_id text)
returns table(student_id text, full_name text, course text, year_level text)
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_profile record;
begin
    select p.role, p.student_id, p.full_name
    into v_profile
    from public.profiles as p
    where p.id = auth.uid();

    if v_profile.role is null then
        return;
    end if;

    return query
    select s.student_id, s.full_name, s.course, s.year_level
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(p_student_id))
      and (
          v_profile.role in ('registrar', 'admin')
          or upper(trim(coalesce(v_profile.student_id, ''))) = upper(trim(s.student_id))
          or (
              nullif(trim(coalesce(v_profile.student_id, '')), '') is null
              and public.normalize_person_name(split_part(trim(v_profile.full_name), ' ', 1))
                  = public.normalize_person_name(s.first_name)
              and public.normalize_person_name(regexp_replace(trim(v_profile.full_name), '^.*\s', ''))
                  = public.normalize_person_name(s.last_name)
          )
      )
    limit 1;
end;
$$;

revoke all on function public.verify_student_id(text) from public, anon;
grant execute on function public.verify_student_id(text) to authenticated;

-- Staff by employee ID: only for the signed-in staff member's own record.
create or replace function public.verify_staff(p_employee_id text, p_role text)
returns table(employee_id text, full_name text, job_position text, email text, role text)
language plpgsql
security definer
set search_path = ''
as $$
begin
    return query
    select s.employee_id, s.full_name, s.job_position, s.email, s.role
    from public.staff as s
    where upper(trim(s.employee_id)) = upper(trim(p_employee_id))
      and s.role = p_role
      and s.status = 'Active'
      and lower(trim(s.email)) = lower(coalesce(auth.email(), ''))
    limit 1;
end;
$$;

revoke all on function public.verify_staff(text, text) from public, anon;
grant execute on function public.verify_staff(text, text) to authenticated;

-- The staff list is for staff only.
drop policy if exists "Authenticated users can lookup staff" on public.staff;
create policy "Staff can view staff list"
on public.staff for select to authenticated
using (public.is_staff());

-- Payment totals: the request's owner or staff.
create or replace function public.get_payment_summary(p_request_id uuid)
returns table(total_amount numeric, total_verified numeric, total_pending numeric, balance numeric)
language plpgsql
security definer
set search_path = public
as $$
begin
    if not (
        public.is_staff() or exists (
            select 1 from document_requests as dr
            where dr.id = p_request_id
              and lower(dr.student_email) = lower(coalesce(auth.email(), ''))
        )
    ) then
        return;
    end if;

    return query
    select
        dr.total_amount,
        coalesce(sum(case when p.status = 'Verified' then p.amount else 0 end), 0),
        coalesce(sum(case when p.status = 'Pending' then p.amount else 0 end), 0),
        dr.total_amount - coalesce(sum(case when p.status = 'Verified' then p.amount else 0 end), 0)
    from document_requests as dr
    left join payments as p on p.request_id = dr.id
    where dr.id = p_request_id
    group by dr.id, dr.total_amount;
end;
$$;

revoke all on function public.get_payment_summary(uuid) from public, anon;
grant execute on function public.get_payment_summary(uuid) to authenticated;
revoke all on function public.get_request_total_paid(uuid) from public, anon;
grant execute on function public.get_request_total_paid(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 8. Data Privacy Act consent on alumni requests
-- ---------------------------------------------------------------------
-- (Student sign-ups record it in the account's metadata.)
alter table public.alumni_verification_requests
    add column if not exists privacy_consent_at timestamptz;
