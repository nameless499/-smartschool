-- SmartSchool hands out e-copies, so it only offers documents a student
-- can open and use themselves. Sealed papers (only the receiving school or
-- office may open them), originals and stamped copies are requested in
-- person at the Registrar's Office.
--
-- 1. Hide the 15 document types that can't be an e-copy. They are switched
--    off, not deleted: old requests keep their document, and a request
--    already open (one Honorable Dismissal) can still be finished.
--    "Certification - Certificate of Graduate" is the same document as
--    "Certificate of Graduation", which stays.
-- 2. New requests for a switched-off document are refused by the database,
--    not only hidden in the app. Staff may still file one.
-- 3. The chatbot's knowledge answers stop offering those documents.

-- ------------------------------------------------------------
-- 1. Hide the documents that can't be an e-copy
-- ------------------------------------------------------------
update public.document_types
set is_active = false,
    updated_at = now()
where name in (
    'Transcript of Records - Evaluation',
    'Transcript of Records - PRC (First Request)',
    'Transcript of Records - PRC (Second Request)',
    'Transcript of Records - Others',
    'Honorable Dismissal',
    'Certification - Honorable Dismissal',
    'Form 137',
    'Diploma',
    'Authentication (CAV)',
    'Certification - CAV',
    'Certified True Copy',
    'Photocopy',
    'Others',
    'Certification - Others',
    'Certification - Certificate of Graduate'
);

-- ------------------------------------------------------------
-- 2. Refuse new requests for a switched-off document
-- ------------------------------------------------------------
create or replace function public.enforce_document_audience()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_available text;
    v_document text;
    v_active boolean;
    v_role text;
    v_profile_student_id text;
    v_category text;
begin
    -- Only check when the document type is set or changed, so a request
    -- made before a status change can still be paid for and processed.
    if tg_op = 'UPDATE' and new.document_type_id is not distinct from old.document_type_id then
        return new;
    end if;

    select d.available_to, d.name, d.is_active
    into v_available, v_document, v_active
    from public.document_types as d
    where d.id = new.document_type_id;

    select p.role, p.student_id
    into v_role, v_profile_student_id
    from public.profiles as p
    where p.id = auth.uid();

    -- Staff may file or correct requests on a student's behalf.
    if v_role in ('registrar', 'admin') then
        return new;
    end if;

    if v_active is false then
        raise exception '% is requested at the Registrar''s Office, not in SmartSchool.',
            v_document;
    end if;

    if coalesce(v_available, 'All') = 'All' then
        return new;
    end if;

    select s.student_category
    into v_category
    from public.students as s
    where upper(trim(s.student_id)) = upper(trim(coalesce(v_profile_student_id, new.student_id, '')))
       or lower(trim(coalesce(s.email, ''))) = lower(trim(coalesce(new.student_email, '')))
    order by (upper(trim(s.student_id)) = upper(trim(coalesce(v_profile_student_id, '')))) desc
    limit 1;

    if not (coalesce(v_category, '') = any(string_to_array(v_available, ','))) then
        raise exception '% is only available to %.',
            v_document, public.document_audience_label(v_available);
    end if;

    return new;
end;
$function$;

-- ------------------------------------------------------------
-- 3. Chatbot knowledge answers
-- ------------------------------------------------------------
update public.chatbot_knowledge as k
set answer = v.answer,
    updated_at = now()
from (values
    ('e6ca0e70-8ba2-4e89-b397-a08f78b80586'::uuid,
     $$In SmartSchool you can request e-copies of: Transcript of Records for employment (alumni only), Certificate of Enrollment, Certificate of Graduation, Certificate of Medium of Instruction, Certificate of Recognition, Good Moral Certificate, RLE Summary and Special Order. Sealed or original documents (TOR for evaluation, transfer or PRC, Diploma, Honorable Dismissal, Form 137, CAV, Certified True Copy) are requested in person at the Registrar's Office.$$),
    ('001b423e-2c44-43de-abeb-ba9b7fcd188a'::uuid,
     $$In SmartSchool you can request e-copies of: Transcript of Records for employment (alumni only), Certificate of Enrollment, Certificate of Graduation, Certificate of Medium of Instruction, Certificate of Recognition, Good Moral Certificate, RLE Summary and Special Order. Sealed or original documents (TOR for evaluation, transfer or PRC, Diploma, Honorable Dismissal, Form 137, CAV, Certified True Copy) are requested in person at the Registrar's Office.$$),
    ('3636f281-3441-42dc-8a21-6f2031e6bfd4'::uuid,
     $$Alumni can request a Transcript of Records for employment in SmartSchool: 1) Request it in the app, 2) Upload the requirements, 3) Pay the fee, 4) Download the e-copy once the Registrar releases it. A sealed TOR for evaluation, transfer or PRC is requested in person at the Registrar's Office.$$),
    ('09422941-30c4-49cf-b71f-dc9b2e2f7793'::uuid,
     $$A TOR is an official document listing all academic courses, grades, and units. A Diploma is the official certificate proving you completed your degree. Only the original Diploma counts, so it is requested at the Registrar's Office, not in SmartSchool.$$),
    ('9bf75737-7663-4186-a351-394a26098705'::uuid,
     $$A document issued to a student leaving the college without disciplinary issues, allowing them to transfer to another school. It is sent sealed to the new school, so request it in person at the Registrar's Office; it is not available in SmartSchool. Processing: 3-5 working days.$$),
    ('ce857725-f79f-4fd0-a787-20f819ce535d'::uuid,
     $$Same as Honorable Dismissal. It is sent sealed to the new school, so request it in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Clearance from all offices, 2) Request form, 3) Valid ID, 4) Payment. Processing: 3-5 days.$$),
    ('091b0f9f-fb72-4f99-9778-b96a7a28c06b'::uuid,
     $$Honorable Dismissal is requested in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Clearance from all offices, 2) Request form, 3) Valid ID, 4) Payment. Processing: 3-5 working days.$$),
    ('ead2d0ca-28e9-4334-8910-9ae14c8a63f4'::uuid,
     $$The Diploma is requested in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Certificate of Graduation, 2) Clearance from all departments, 3) Request form, 4) Payment. Processing: 5-7 working days.$$),
    ('ffe2fa3e-ca7a-4fc0-86ce-f50ea278cfb3'::uuid,
     $$A Transcript of Records for employment (alumni only) costs ₱600 per copy in SmartSchool. A sealed TOR for evaluation, transfer or PRC is requested and priced at the Registrar's Office.$$),
    ('a60d7685-b53a-422d-88f8-7fbada36c84e'::uuid,
     $$First-copy fees in SmartSchool: Certificate of Enrollment ₱80, Good Moral ₱80, RLE Summary ₱80, Certificate of Recognition ₱100, Certificate of Graduation ₱150, Certificate of Medium of Instruction ₱150, Special Order ₱300, TOR for employment ₱600. The app shows the extra-copy price before you submit. Fees for documents handled at the Registrar's Office are given there.$$),
    ('a689a866-78ee-4b61-8ee9-cf00201336a4'::uuid,
     $$Each extra copy has its own price, which the app shows before you submit. A Transcript of Records for employment is ₱600 for each copy.$$),
    ('2cd60b13-eb10-4169-9767-27d567ff5392'::uuid,
     $$Transcript of Records for employment (alumni only): valid student ID (front & back), clearance from all departments, a recent 2x2 ID picture, and payment of ₱600 per copy. A sealed TOR for evaluation, transfer or PRC is requested at the Registrar's Office.$$),
    ('9a571f05-08a5-4455-a3e3-cc4c475aeed9'::uuid,
     $$Transcript of Records for employment (alumni only): valid student ID (front & back), clearance from all departments, a recent 2x2 ID picture, and payment of ₱600 per copy. A sealed TOR for evaluation, transfer or PRC is requested at the Registrar's Office.$$),
    ('5bb6e0a2-efee-446e-9cf4-34264886faee'::uuid,
     $$Yes. Alumni can request a Transcript of Records for employment in SmartSchool and download the e-copy once the Registrar releases it. It is marked "For Employment Purposes". Fee: ₱600 per copy.$$),
    ('8da45762-1075-48b2-a7e8-c519205cbc36'::uuid,
     $$A document attached to the Diploma or TOR to authenticate it, often required for PRC. It bears the school's dry seal and authorized signatures, so it is requested in person at the Registrar's Office, not in SmartSchool.$$),
    ('918843f2-522b-4586-8bbd-68186f4e9331'::uuid,
     $$For PRC: 1) TOR with "For PRC purposes only", 2) Certificate of Graduation, 3) Diploma, 4) Special Order (if applicable), 5) Honorable Dismissal (some cases). The TOR, Diploma and Honorable Dismissal are sealed or original papers, so get them at the Registrar's Office.$$),
    ('9c1aaa56-afea-45c7-a496-2affd1757fb4'::uuid,
     $$A TOR for PRC is not requested in SmartSchool. Go to the Registrar's Office, say it is "For PRC purposes", pay the fee, and wait 5-7 days. You claim it sealed, with the proper remarks and dry seal.$$)
) as v(id, answer)
where k.id = v.id;
