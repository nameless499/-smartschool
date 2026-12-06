-- SmartSchool: graduation workflow (replaces the "Import Graduates" upload)
--
-- The registrar opens "Import graduates":
--   4th Year tab   -> enrolled 4th-year students, split into Complete
--                     (Regular) and Incomplete (Irregular). "Add to
--                     Graduating" sets year_level = 'Graduating'.
--   Graduating tab -> "Mark as Graduated" makes them Graduated, which is
--                     the Alumni category.
--
-- 1. current_graduation_year(): a school year runs mid-June to April, so
--    2026-2027 graduates are the Class of 2027 (the end year).
-- 2. mark_students_graduated() defaults to that year instead of today's
--    calendar year.
-- 3. mark_students_graduating(): Complete 4th-year students -> Graduating.
-- 4. keep_graduating_year_level trigger: enrolling a Graduating student for
--    another semester of the same school year with "4th Year" on the form
--    keeps them Graduating.
-- 5. The old upload RPC import_graduates() is removed. upsert_graduate_record
--    stays: approving an alumni verification request still uses it.

-- ------------------------------------------------------------
-- 1. Graduation year of the current school year
-- ------------------------------------------------------------
create or replace function public.current_graduation_year()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (
            select right(t.school_year, 4)
            from public.academic_terms as t
            where t.is_current
              and t.school_year ~ '^[0-9]{4}-[0-9]{4}$'
            limit 1
        ),
        -- No current term: June onwards belongs to the school year that
        -- ends next year.
        case
            when extract(month from now()) >= 6
                then (extract(year from now())::integer + 1)::text
            else extract(year from now())::integer::text
        end
    );
$$;

revoke all on function public.current_graduation_year() from public, anon;
grant execute on function public.current_graduation_year() to authenticated;

-- ------------------------------------------------------------
-- 2. Mark as Graduated (Alumni) with the right default year
-- ------------------------------------------------------------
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
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can mark graduates.';
    end if;

    if v_year !~ '^[0-9]{4}$' then
        raise exception 'Year graduated must be a 4-digit year.';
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

-- ------------------------------------------------------------
-- 3. Add Complete 4th-year students to Graduating
-- ------------------------------------------------------------
create or replace function public.mark_students_graduating(
    p_student_ids text[]
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_count integer;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can update graduating students.';
    end if;

    -- Only enrolled, Regular (Complete) 4th-year students qualify.
    update public.students
    set year_level = 'Graduating',
        updated_at = now()
    where upper(trim(student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and enrollment_status = 'Enrolled'
      and year_level = '4th Year'
      and academic_standing = 'Regular';

    get diagnostics v_count = row_count;

    return jsonb_build_object('success', true, 'graduating_count', v_count);
end;
$$;

revoke all on function public.mark_students_graduating(text[]) from public, anon;
grant execute on function public.mark_students_graduating(text[]) to authenticated;

-- ------------------------------------------------------------
-- 4. Enrolling for the next semester keeps Graduating
-- ------------------------------------------------------------
create or replace function public.keep_graduating_year_level()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if old.year_level = 'Graduating'
       and new.year_level = '4th Year'
       and new.school_year is not distinct from old.school_year then
        new.year_level := 'Graduating';
    end if;
    return new;
end;
$$;

drop trigger if exists keep_graduating_year_level on public.students;
create trigger keep_graduating_year_level
    before update of year_level on public.students
    for each row
    execute function public.keep_graduating_year_level();

-- ------------------------------------------------------------
-- 5. Remove the old upload
-- ------------------------------------------------------------
drop function if exists public.import_graduates(jsonb);
