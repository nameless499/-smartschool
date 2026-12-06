-- SmartSchool: students cannot be marked Graduated before their school
-- year ends.
--
-- A school year runs mid-June to April, so the Class of 2027 (S.Y.
-- 2026-2027) can be marked Graduated from April 1, 2027 (Philippine
-- time). Past years (e.g. recording a 2024 graduate) are not affected.

create or replace function public.mark_students_graduated(
    p_student_ids text[],
    p_year_graduated text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_count integer;
    v_year text := coalesce(
        nullif(trim(coalesce(p_year_graduated, '')), ''),
        public.current_graduation_year()
    );
    v_today date := (now() at time zone 'Asia/Manila')::date;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can mark graduates.';
    end if;

    if v_year !~ '^[0-9]{4}$' then
        raise exception 'Year graduated must be a 4-digit year.';
    end if;

    if v_today < make_date(v_year::integer, 4, 1) then
        raise exception 'School year %-% is still ongoing. Students can be marked as Graduated from April 1, %.',
            v_year::integer - 1, v_year, v_year;
    end if;

    update public.students
    set enrollment_status = 'Graduated',
        status = 'Graduated',
        year_graduated = v_year,
        graduated_at = coalesce(graduated_at, now()),
        updated_at = now()
    where upper(trim(student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and enrollment_status <> 'Graduated';

    get diagnostics v_count = row_count;

    return jsonb_build_object(
        'success', true,
        'graduated_count', v_count,
        'year_graduated', v_year
    );
end;
$$;

revoke all on function public.mark_students_graduated(text[], text) from public, anon;
grant execute on function public.mark_students_graduated(text[], text) to authenticated;
