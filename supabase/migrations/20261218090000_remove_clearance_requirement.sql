-- The school does not issue a clearance, so the Transcript of Records no
-- longer asks for "Clearance from all departments". Checking that a
-- student has no unpaid balance stays with the Registrar and Accounting,
-- outside SmartSchool.
--
-- Removed from every TOR type (only "Transcript of Records - Employment"
-- is still offered), and from the chatbot's answers about TOR
-- requirements. No open request had a clearance item.

update public.document_types
set required_documents = (
        select coalesce(jsonb_agg(item), '[]'::jsonb)
        from jsonb_array_elements(required_documents) as item
        where item #>> '{}' not ilike '%clearance%'
    ),
    updated_at = now()
where required_documents::text ilike '%clearance%';

update public.chatbot_knowledge
set answer = $$Transcript of Records for employment (alumni only): valid student ID (front & back), a recent 2x2 ID picture, and payment of ₱600 per copy. A sealed TOR for evaluation, transfer or PRC is requested at the Registrar's Office.$$,
    updated_at = now()
where id in (
    '2cd60b13-eb10-4169-9767-27d567ff5392',
    '9a571f05-08a5-4455-a3e3-cc4c475aeed9'
);
