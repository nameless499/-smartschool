-- =====================================================================
-- Graduates: no Complete/Incomplete, and a final check before graduating
-- =====================================================================
-- 1. mark_students_graduating: any enrolled 4th-year student with an
--    enrollment form for the current term can be added (the Regular /
--    "Complete" rule is gone). Students with no form for this term are
--    left out: they may have stopped.
-- 2. mark_students_graduated: now also checks on the server that each
--    student is still enrolled and on the Graduating list.
-- 3. finish_graduation: the final check. In one step it marks the
--    graduates, marks students who stopped as Dropped (Former), and puts
--    students who are not graduating this year back to 4th Year.
-- 4. keep_graduating_year_level: lets finish_graduation put a student
--    back to 4th Year (a re-scanned form still cannot).
--
-- Safe to re-run.
-- =====================================================================

begin;

-- Has this student an enrollment form for the current term? True when no
-- current term is set (nothing to check against).
create or replace function public.has_current_term_form(p_student_row_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when not exists (select 1 from public.academic_terms where is_current) then true
        else exists (
            select 1
            from public.enrollments as e
            join public.academic_terms as t
              on t.is_current
             and t.school_year = e.school_year
             and t.semester = e.semester
            where e.student_row_id = p_student_row_id
        )
    end;
$$;

-- ---------------------------------------------------------------------
-- 1. Add to Graduating
-- ---------------------------------------------------------------------
create or replace function public.mark_students_graduating(p_student_ids text[])
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_count integer;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can update graduating students.';
    end if;

    -- Enrolled 4th-year students with a form for this term.
    update public.students as s
    set year_level = 'Graduating',
        updated_at = now()
    where upper(trim(s.student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and s.enrollment_status = 'Enrolled'
      and s.year_level = '4th Year'
      and public.has_current_term_form(s.id);

    get diagnostics v_count = row_count;

    return jsonb_build_object('success', true, 'graduating_count', v_count);
end;
$function$;

-- ---------------------------------------------------------------------
-- 2. Mark as Graduated (with the server check)
-- ---------------------------------------------------------------------
create or replace function public.mark_students_graduated(
    p_student_ids text[],
    p_year_graduated text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_count integer;
    v_year text := coalesce(
        nullif(trim(coalesce(p_year_graduated, '')), ''),
        public.current_graduation_year()
    );
    v_today date := (now() at time zone 'Asia/Manila')::date;
    v_skipped text[];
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

    -- Only students still enrolled and on the Graduating list.
    select coalesce(array_agg(s.full_name order by s.full_name), '{}')
    into v_skipped
    from public.students as s
    where upper(trim(s.student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and s.enrollment_status <> 'Graduated'
      and not (s.enrollment_status = 'Enrolled' and s.year_level = 'Graduating');

    update public.students as s
    set enrollment_status = 'Graduated',
        status = 'Graduated',
        year_graduated = v_year,
        graduated_at = coalesce(graduated_at, now()),
        updated_at = now()
    where upper(trim(s.student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_student_ids, '{}')) as x
    )
      and s.enrollment_status = 'Enrolled'
      and s.year_level = 'Graduating';

    get diagnostics v_count = row_count;

    return jsonb_build_object(
        'success', true,
        'graduated_count', v_count,
        'year_graduated', v_year,
        'skipped', to_jsonb(v_skipped)
    );
end;
$function$;

-- ---------------------------------------------------------------------
-- 4. Allow finish_graduation to put a student back to 4th Year
-- ---------------------------------------------------------------------
create or replace function public.keep_graduating_year_level()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
    if coalesce(current_setting('smartschool.reset_graduating', true), '') = 'on' then
        return new;
    end if;

    if old.year_level = 'Graduating'
       and new.year_level = '4th Year'
       and new.school_year is not distinct from old.school_year then
        new.year_level := 'Graduating';
    end if;
    return new;
end;
$function$;

-- ---------------------------------------------------------------------
-- 3. The final check
-- ---------------------------------------------------------------------
-- p_graduated: become Alumni. p_dropped: stopped studying -> Dropped
-- (Former). p_keep: not graduating this year -> back to 4th Year.
create or replace function public.finish_graduation(
    p_graduated text[],
    p_dropped text[] default '{}',
    p_keep text[] default '{}',
    p_year_graduated text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_result jsonb := jsonb_build_object('success', true, 'graduated_count', 0);
    v_dropped integer := 0;
    v_kept integer := 0;
begin
    if not public.is_staff() then
        raise exception 'Only registrar staff and administrators can mark graduates.';
    end if;

    -- Graduates first: this also checks the date, so nothing is saved
    -- before April 1.
    if coalesce(array_length(p_graduated, 1), 0) > 0 then
        v_result := public.mark_students_graduated(p_graduated, p_year_graduated);
    end if;

    perform set_config('smartschool.reset_graduating', 'on', true);

    update public.students as s
    set enrollment_status = 'Dropped',
        status = 'Dropped',
        year_level = '4th Year',
        updated_at = now()
    where upper(trim(s.student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_dropped, '{}')) as x
    )
      and s.year_level = 'Graduating'
      and s.enrollment_status = 'Enrolled';
    get diagnostics v_dropped = row_count;

    update public.students as s
    set year_level = '4th Year',
        updated_at = now()
    where upper(trim(s.student_id)) in (
        select upper(trim(x)) from unnest(coalesce(p_keep, '{}')) as x
    )
      and s.year_level = 'Graduating'
      and s.enrollment_status = 'Enrolled';
    get diagnostics v_kept = row_count;

    perform set_config('smartschool.reset_graduating', '', true);

    return v_result || jsonb_build_object(
        'dropped_count', v_dropped,
        'kept_count', v_kept
    );
end;
$function$;

revoke all on function public.finish_graduation(text[], text[], text[], text) from public, anon;
grant execute on function public.finish_graduation(text[], text[], text[], text) to authenticated;

revoke all on function public.has_current_term_form(uuid) from public, anon;
grant execute on function public.has_current_term_form(uuid) to authenticated;

commit;
