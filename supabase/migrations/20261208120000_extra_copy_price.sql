-- Extra copies are charged at the document's extra-copy price.
--
-- Before this, every copy was charged at the full base price
-- (3 Diplomas: 3 x 350 = 1,050 instead of 350 + 100 + 100 = 550).
-- The function is the live definition with only the price lines changed.
-- Requests already filed keep the amount they were filed with.

CREATE OR REPLACE FUNCTION public.guard_document_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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

        select d.name, d.base_price, d.additional_copy_price, d.is_active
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
        -- First copy at the base price, each extra copy at the extra-copy
        -- price (the app shows the same total).
        new.total_amount := v_type.base_price
            + coalesce(v_type.additional_copy_price, 0) * (new.quantity - 1);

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
$function$;
