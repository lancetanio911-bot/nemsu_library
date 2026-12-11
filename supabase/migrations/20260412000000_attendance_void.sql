-- Allow administrators to void attendance records.
-- Voided visits are excluded from statistical reports and rankings.

-- Expand the attendance status constraint to include 'voided'.
do $$
declare
  v_conname text;
begin
  select conname into v_conname
  from pg_constraint
  where conrelid = 'public.attendance'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) ilike '%attendance_status%';

  if v_conname is not null then
    execute format('alter table public.attendance drop constraint %I', v_conname);
  end if;
end $$;

alter table public.attendance
  add constraint attendance_attendance_status_check
  check (attendance_status in ('inside','completed','voided'));

-- RPC: administrator voids an attendance record.
create or replace function public.void_attendance(
  p_attendance_id bigint,
  p_notes text default null
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  select attendance_status into v_status
  from public.attendance
  where id = p_attendance_id;

  if v_status is null then
    raise exception 'Attendance record not found.';
  end if;
  if v_status = 'voided' then
    return 'voided';
  end if;

  update public.attendance
  set attendance_status = 'voided',
      remarks = coalesce(
        nullif(trim(coalesce(p_notes, '')), ''),
        'Voided by administrator'
      )
  where id = p_attendance_id;

  return 'voided';
end;
$$;

grant execute on function public.void_attendance(bigint, text) to authenticated;
