-- =====================================================================
-- One requirements list per document, with no circular items
-- =====================================================================
-- 1. A new request got requirements from two places: the app copies the
--    Admin's list (document_types.required_documents, edited in Document
--    Management) and the trigger trigger_auto_create_requirements copied
--    requirement_types. Students were asked for the same thing twice
--    ("Valid Student ID" and "Valid Student ID (front & back)", "Clearance
--    Form" and "Clearance from all departments") and for an Official
--    Receipt that the payment step already collects. The Admin's list is
--    now the only one: the trigger is dropped.
--
-- 2. Some lists asked for the document being requested, or for papers a
--    student would not have:
--      - "Certificate of Good Moral Character" (on Good Moral itself)
--      - "Certificate of Enrollment" (on Certificate of Enrollment itself,
--        and copied onto 15 other documents)
--      - "Proof of Graduation / Completion" (the school's own records show
--        who graduated)
--      - "Authorization Letter" (only needed when someone else claims the
--        document; the Registrar asks for it at the counter)
--    They are removed from every document.
--
-- 3. Open requests that have not uploaded anything get the same cleanup.
--
-- Safe to re-run.
-- =====================================================================

begin;

drop trigger if exists trigger_auto_create_requirements on public.document_requests;

-- Items no document should ask for.
create temporary table _removed_requirement (name text primary key) on commit drop;
insert into _removed_requirement values
    ('Certificate of Good Moral Character'),
    ('Certificate of Enrollment'),
    ('Proof of Graduation / Completion'),
    ('Authorization Letter');

update public.document_types as d
set required_documents = coalesce((
        select jsonb_agg(item order by ord)
        from jsonb_array_elements(d.required_documents) with ordinality as e(item, ord)
        where jsonb_typeof(item) <> 'string'
           or (item #>> '{}' not in (select name from _removed_requirement)
               and lower(item #>> '{}') <> lower(d.name))
    ), '[]'::jsonb),
    updated_at = now()
where jsonb_typeof(d.required_documents) = 'array'
  and exists (
      select 1
      from jsonb_array_elements(d.required_documents) as e(item)
      where jsonb_typeof(item) = 'string'
        and (item #>> '{}' in (select name from _removed_requirement)
             or lower(item #>> '{}') = lower(d.name))
  );

-- Open requests: keep only what the document's list now asks for. Rows
-- with an upload, or already verified, are never touched.
delete from public.request_requirements as rr
using public.document_requests as r
join public.document_types as d on d.id = r.document_type_id
where rr.request_id = r.id
  and r.status = 'Pending'
  and rr.file_url is null
  and coalesce(rr.status, 'Pending') = 'Pending'
  and not exists (
      select 1
      from jsonb_array_elements(coalesce(d.required_documents, '[]'::jsonb)) as e(item)
      where (jsonb_typeof(item) = 'string' and item #>> '{}' = rr.requirement_name)
         or (jsonb_typeof(item) = 'object' and item ->> 'name' = rr.requirement_name)
  );

commit;
