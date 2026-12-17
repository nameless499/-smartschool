-- The school does not issue a clearance: the chatbot's answers about
-- graduation, shifting, the Diploma, Honorable Dismissal, Transfer
-- Credentials and Good Moral no longer ask for one. (The scholarship
-- answer keeps "Barangay clearance", which comes from the barangay.)

update public.chatbot_knowledge as k
set answer = v.answer,
    updated_at = now()
from (values
    ('eef74dae-3ee0-4332-a0bf-e12ea5bff70d'::uuid,
     $$Requirements: 1) Request form, 2) Valid ID, 3) Payment, 4) No pending disciplinary case.$$),
    ('fe90160d-3e9b-4e1d-a7f2-59caa6b6667d'::uuid,
     $$Yes. Requirements: 1) Shifting form at Registrar, 2) Approval from new Dean, 3) Pay applicable fees. Done before semester starts. Some units may not be credited.$$),
    ('d969e5d5-554b-4e81-92ba-64c4cfd70864'::uuid,
     $$Steps: 1) Accomplish graduation form at Registrar, 2) Submit before deadline, 3) Pay graduation fee, 4) Attend rehearsals and ceremony.$$),
    ('0b82ce5f-8fe4-4e57-a724-17eafc05a236'::uuid,
     $$Requirements: 1) Completion of all academic units, 2) No failing/incomplete grades, 3) Settlement of financial obligations, 4) Attendance at rehearsals, 5) Payment of graduation fees.$$),
    ('ce857725-f79f-4fd0-a787-20f819ce535d'::uuid,
     $$Same as Honorable Dismissal. It is sent sealed to the new school, so request it in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Request form, 2) Valid ID, 3) Payment. Processing: 3-5 days.$$),
    ('ead2d0ca-28e9-4334-8910-9ae14c8a63f4'::uuid,
     $$The Diploma is requested in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Certificate of Graduation, 2) Request form, 3) Payment. Processing: 5-7 working days.$$),
    ('091b0f9f-fb72-4f99-9778-b96a7a28c06b'::uuid,
     $$Honorable Dismissal is requested in person at the Registrar's Office, not in SmartSchool. Requirements: 1) Request form, 2) Valid ID, 3) Payment. Processing: 3-5 working days.$$)
) as v(id, answer)
where k.id = v.id;
