-- Checking a printed e-copy.
--
-- When the Registrar releases an e-copy, the app adds a strip with a QR
-- code and a check code to the bottom of the document. Anyone holding the
-- printout (the Registrar, an employer) scans it or types the code on the
-- website's "Verify a document" page, and sees the original kept in
-- SmartSchool. The verify-document function looks codes up with the
-- service role; nobody else reads this table except staff.
--
-- Also: the document types' category is set to the two groups students
-- choose from, "Transcript of Records" and "Other Certificates".

create table if not exists public.document_verifications (
    code text primary key
        check (code ~ '^[23456789ABCDEFGHJKMNPQRSTWXYZ]{10}$'),
    request_id uuid not null
        references public.document_requests (id) on delete cascade,
    -- The stamped file in the released_documents bucket.
    file_path text not null,
    created_at timestamptz not null default now(),
    created_by uuid default auth.uid(),
    -- Set when the Registrar replaces or removes the released file: the
    -- printout is then an old copy.
    replaced_at timestamptz
);

create index if not exists document_verifications_request_idx
    on public.document_verifications (request_id);

alter table public.document_verifications enable row level security;

drop policy if exists "Staff manage document verifications"
    on public.document_verifications;
create policy "Staff manage document verifications"
    on public.document_verifications
    for all
    using (public.get_user_role() = any (array['registrar', 'admin']))
    with check (public.get_user_role() = any (array['registrar', 'admin']));

-- When a request's released file changes or is removed, the codes printed
-- on its older copies stop being current.
create or replace function public.retire_document_verifications()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
    update public.document_verifications
    set replaced_at = now()
    where request_id = new.id
      and replaced_at is null
      and file_path is distinct from new.released_file_path;
    return new;
end;
$function$;

drop trigger if exists retire_document_verifications on public.document_requests;
create trigger retire_document_verifications
    after update of released_file_path on public.document_requests
    for each row
    when (old.released_file_path is distinct from new.released_file_path)
    execute function public.retire_document_verifications();

-- The two groups on the request page.
update public.document_types
set category = case
        when name like 'Transcript of Records%' then 'Transcript of Records'
        else 'Other Certificates'
    end,
    updated_at = now()
where is_active;
