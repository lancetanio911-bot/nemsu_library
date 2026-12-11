-- Registrar/Admin-managed patrons (no auth password per student/faculty)
-- + Live scan confirmation queue for Mobile Scanner -> Admin Dashboard (PC).

-- 1. Decouple user_profiles.id from auth.users FK so registrar/admin can add
--    patrons directly from the paper Library Patron Information Form (FM-LIBS-001)
--    without creating Supabase Auth login accounts for each student/faculty.
do $$
declare
  v_fk_name text;
begin
  select conname into v_fk_name
  from pg_constraint
  where conrelid = 'public.user_profiles'::regclass
    and contype = 'f'
    and confrelid = 'auth.users'::regclass;

  if v_fk_name is not null then
    execute format('alter table public.user_profiles drop constraint %I', v_fk_name);
  end if;
end $$;

alter table public.user_profiles
  alter column id set default gen_random_uuid();

-- Ensure attendance status allows 'voided' even when applied after base schema.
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

-- 2. RPC: Admin/Registrar creates a student patron directly (FM-LIBS-001 fields).
create or replace function public.admin_create_student_patron(
  p_student_number text,
  p_last_name text,
  p_first_name text,
  p_program text,
  p_year_level integer default 1,
  p_department_id bigint default null,
  p_middle_name text default null,
  p_nickname text default null,
  p_gender text default null,
  p_home_address text default null,
  p_contact_number text default null,
  p_date_of_birth date default null,
  p_emergency_contact_name text default null,
  p_emergency_contact_number text default null,
  p_email text default null,
  p_username text default null,
  p_profile_photo_url text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := gen_random_uuid();
  v_student_no text := trim(coalesce(p_student_number, ''));
  v_last text := trim(coalesce(p_last_name, ''));
  v_first text := trim(coalesce(p_first_name, ''));
  v_program text := trim(coalesce(p_program, ''));
  v_dept_id bigint := p_department_id;
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_username text := nullif(trim(coalesce(p_username, '')), '');
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  if v_student_no = '' then
    raise exception 'Student ID is required.';
  end if;
  if v_last = '' or v_first = '' then
    raise exception 'First name and last name are required.';
  end if;
  if v_program = '' then
    raise exception 'Course / program is required.';
  end if;

  -- Auto-resolve department_id from programs table if omitted.
  if v_dept_id is null then
    select college_id into v_dept_id
    from public.programs
    where lower(program_name) = lower(v_program)
    limit 1;
  end if;

  insert into public.user_profiles (
    id,
    email,
    first_name,
    middle_name,
    last_name,
    username,
    role,
    account_status,
    contact_number,
    profile_photo_url,
    department_id
  )
  values (
    v_uid,
    v_email,
    v_first,
    nullif(trim(coalesce(p_middle_name, '')), ''),
    v_last,
    v_username,
    'student',
    'active',
    nullif(trim(coalesce(p_contact_number, '')), ''),
    nullif(trim(coalesce(p_profile_photo_url, '')), ''),
    v_dept_id
  );

  insert into public.student_profiles (
    user_id,
    student_number,
    program,
    year_level,
    nickname,
    gender,
    date_of_birth,
    home_address,
    emergency_contact_name,
    emergency_contact_number
  )
  values (
    v_uid,
    v_student_no,
    v_program,
    coalesce(p_year_level, 1),
    nullif(trim(coalesce(p_nickname, '')), ''),
    nullif(trim(coalesce(p_gender, '')), ''),
    p_date_of_birth,
    nullif(trim(coalesce(p_home_address, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_name, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_number, '')), '')
  );

  return v_uid;
end;
$$;

grant execute on function public.admin_create_student_patron(
  text, text, text, text, integer, bigint, text, text, text, text, text, date, text, text, text, text, text
) to authenticated;

-- 3. RPC: Admin/Registrar updates an existing student patron.
create or replace function public.admin_update_student_patron(
  p_user_id uuid,
  p_student_number text,
  p_last_name text,
  p_first_name text,
  p_program text,
  p_year_level integer default 1,
  p_department_id bigint default null,
  p_middle_name text default null,
  p_nickname text default null,
  p_gender text default null,
  p_home_address text default null,
  p_contact_number text default null,
  p_date_of_birth date default null,
  p_emergency_contact_name text default null,
  p_emergency_contact_number text default null,
  p_email text default null,
  p_username text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_dept_id bigint := p_department_id;
  v_program text := trim(coalesce(p_program, ''));
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  if v_dept_id is null and v_program <> '' then
    select college_id into v_dept_id
    from public.programs
    where lower(program_name) = lower(v_program)
    limit 1;
  end if;

  update public.user_profiles
  set email = nullif(lower(trim(coalesce(p_email, ''))), ''),
      first_name = trim(p_first_name),
      middle_name = nullif(trim(coalesce(p_middle_name, '')), ''),
      last_name = trim(p_last_name),
      username = nullif(trim(coalesce(p_username, '')), ''),
      contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
      department_id = v_dept_id,
      updated_at = now()
  where id = p_user_id;

  if not found then
    raise exception 'Patron not found.';
  end if;

  insert into public.student_profiles (
    user_id,
    student_number,
    program,
    year_level,
    nickname,
    gender,
    date_of_birth,
    home_address,
    emergency_contact_name,
    emergency_contact_number
  )
  values (
    p_user_id,
    trim(p_student_number),
    v_program,
    coalesce(p_year_level, 1),
    nullif(trim(coalesce(p_nickname, '')), ''),
    nullif(trim(coalesce(p_gender, '')), ''),
    p_date_of_birth,
    nullif(trim(coalesce(p_home_address, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_name, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_number, '')), '')
  )
  on conflict (user_id) do update set
    student_number = excluded.student_number,
    program = excluded.program,
    year_level = excluded.year_level,
    nickname = excluded.nickname,
    gender = excluded.gender,
    date_of_birth = excluded.date_of_birth,
    home_address = excluded.home_address,
    emergency_contact_name = excluded.emergency_contact_name,
    emergency_contact_number = excluded.emergency_contact_number,
    updated_at = now();
end;
$$;

grant execute on function public.admin_update_student_patron(
  uuid, text, text, text, text, integer, bigint, text, text, text, text, text, date, text, text, text, text
) to authenticated;

-- 4. RPC: Admin/Registrar creates a faculty patron directly.
create or replace function public.admin_create_faculty_patron(
  p_employee_number text,
  p_last_name text,
  p_first_name text,
  p_middle_name text default null,
  p_position text default null,
  p_department_id bigint default null,
  p_contact_number text default null,
  p_email text default null,
  p_username text default null,
  p_profile_photo_url text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := gen_random_uuid();
  v_emp_no text := trim(coalesce(p_employee_number, ''));
  v_last text := trim(coalesce(p_last_name, ''));
  v_first text := trim(coalesce(p_first_name, ''));
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  if v_emp_no = '' then
    raise exception 'Employee ID is required.';
  end if;
  if v_last = '' or v_first = '' then
    raise exception 'First name and last name are required.';
  end if;

  insert into public.user_profiles (
    id,
    email,
    first_name,
    middle_name,
    last_name,
    username,
    role,
    account_status,
    contact_number,
    profile_photo_url,
    department_id
  )
  values (
    v_uid,
    nullif(lower(trim(coalesce(p_email, ''))), ''),
    v_first,
    nullif(trim(coalesce(p_middle_name, '')), ''),
    v_last,
    nullif(trim(coalesce(p_username, '')), ''),
    'faculty',
    'active',
    nullif(trim(coalesce(p_contact_number, '')), ''),
    nullif(trim(coalesce(p_profile_photo_url, '')), ''),
    p_department_id
  );

  insert into public.faculty_profiles (
    user_id,
    employee_number,
    position,
    department_id
  )
  values (
    v_uid,
    v_emp_no,
    nullif(trim(coalesce(p_position, '')), ''),
    p_department_id
  );

  return v_uid;
end;
$$;

grant execute on function public.admin_create_faculty_patron(
  text, text, text, text, text, bigint, text, text, text, text
) to authenticated;

-- 5. RPC: Admin/Registrar updates a faculty patron.
create or replace function public.admin_update_faculty_patron(
  p_user_id uuid,
  p_employee_number text,
  p_last_name text,
  p_first_name text,
  p_middle_name text default null,
  p_position text default null,
  p_department_id bigint default null,
  p_contact_number text default null,
  p_email text default null,
  p_username text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  update public.user_profiles
  set email = nullif(lower(trim(coalesce(p_email, ''))), ''),
      first_name = trim(p_first_name),
      middle_name = nullif(trim(coalesce(p_middle_name, '')), ''),
      last_name = trim(p_last_name),
      username = nullif(trim(coalesce(p_username, '')), ''),
      contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
      department_id = p_department_id,
      updated_at = now()
  where id = p_user_id;

  if not found then
    raise exception 'Patron not found.';
  end if;

  insert into public.faculty_profiles (
    user_id,
    employee_number,
    position,
    department_id
  )
  values (
    p_user_id,
    trim(p_employee_number),
    nullif(trim(coalesce(p_position, '')), ''),
    p_department_id
  )
  on conflict (user_id) do update set
    employee_number = excluded.employee_number,
    position = excluded.position,
    department_id = excluded.department_id,
    updated_at = now();
end;
$$;

grant execute on function public.admin_update_faculty_patron(
  uuid, text, text, text, text, text, bigint, text, text, text
) to authenticated;

-- 6. Live Scan Confirmation Queue (Mobile Scanner -> PC Admin Dashboard).
create table if not exists public.attendance_scan_queue (
  id bigserial primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  scanned_code text not null,
  requested_action text not null check (requested_action in ('time_in','time_out')),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  scanned_by uuid references public.user_profiles(id),
  resolved_by uuid references public.user_profiles(id),
  attendance_id bigint references public.attendance(id) on delete set null,
  notes text,
  scanned_at timestamptz not null default now(),
  resolved_at timestamptz
);

create index if not exists idx_scan_queue_status_time
  on public.attendance_scan_queue(status, scanned_at desc);

alter table public.attendance_scan_queue enable row level security;

drop policy if exists "Admins manage scan queue" on public.attendance_scan_queue;
create policy "Admins manage scan queue"
  on public.attendance_scan_queue
  for all
  to authenticated
  using (public.is_active_admin())
  with check (public.is_active_admin());

-- Enable Realtime on attendance_scan_queue and attendance if publication exists.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.attendance_scan_queue;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.attendance;
    exception when duplicate_object then null;
    end;
  end if;
end $$;

-- 7. RPC: Mobile scanner submits a scanned Student ID / Faculty QR for PC confirmation.
create or replace function public.submit_attendance_scan(
  p_scanned_code text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text := trim(coalesce(p_scanned_code, ''));
  v_clean_faculty text;
  v_uid uuid;
  v_role text;
  v_status text;
  v_first text;
  v_last text;
  v_id_num text;
  v_open_id bigint;
  v_action text;
  v_existing_qid bigint;
  v_qid bigint;
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  if v_code = '' then
    return jsonb_build_object('success', false, 'action', 'invalid', 'message', 'Scanned code is empty.');
  end if;

  -- 1) Match Student ID barcode directly.
  select up.id, up.role, up.account_status, up.first_name, up.last_name, sp.student_number
    into v_uid, v_role, v_status, v_first, v_last, v_id_num
  from public.student_profiles sp
  join public.user_profiles up on up.id = sp.user_id
  where lower(sp.student_number) = lower(v_code)
  limit 1;

  -- 2) Match Faculty Employee ID QR (accepts raw employee_number or FAC:<employee_number>).
  if v_uid is null then
    v_clean_faculty := regexp_replace(v_code, '^(FAC:|FACULTY:)', '', 'i');
    select up.id, up.role, up.account_status, up.first_name, up.last_name, fp.employee_number
      into v_uid, v_role, v_status, v_first, v_last, v_id_num
    from public.faculty_profiles fp
    join public.user_profiles up on up.id = fp.user_id
    where lower(fp.employee_number) = lower(v_clean_faculty)
    limit 1;
  end if;

  -- 3) Match UUID directly if scanned from a legacy QR.
  if v_uid is null and v_code ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select up.id, up.role, up.account_status, up.first_name, up.last_name
      into v_uid, v_role, v_status, v_first, v_last
    from public.user_profiles up
    where up.id = v_code::uuid and up.role in ('student', 'faculty')
    limit 1;
    v_id_num := v_code;
  end if;

  if v_uid is null then
    return jsonb_build_object(
      'success', false,
      'action', 'invalid',
      'message', format('No patron found for ID "%s".', v_code)
    );
  end if;

  if v_status <> 'active' then
    return jsonb_build_object(
      'success', false,
      'action', 'inactive',
      'message', format('Account is %s.', v_status),
      'first_name', v_first,
      'last_name', v_last,
      'role', v_role
    );
  end if;

  select id into v_open_id
  from public.attendance
  where user_id = v_uid and attendance_status = 'inside' and time_out is null
  order by time_in desc
  limit 1;

  v_action := case when v_open_id is null then 'time_in' else 'time_out' end;

  -- Avoid duplicate pending queue entries for rapid double-scans within 30s.
  select id into v_existing_qid
  from public.attendance_scan_queue
  where user_id = v_uid
    and status = 'pending'
    and scanned_at >= now() - interval '30 seconds'
  order by scanned_at desc
  limit 1;

  if v_existing_qid is not null then
    return jsonb_build_object(
      'success', true,
      'action', v_action,
      'queue_id', v_existing_qid,
      'status', 'pending',
      'message', 'Already awaiting confirmation on Admin Dashboard.',
      'first_name', v_first,
      'last_name', v_last,
      'role', v_role,
      'identifier_number', v_id_num
    );
  end if;

  insert into public.attendance_scan_queue (
    user_id, scanned_code, requested_action, status, scanned_by
  ) values (
    v_uid, v_code, v_action, 'pending', auth.uid()
  )
  returning id into v_qid;

  return jsonb_build_object(
    'success', true,
    'action', v_action,
    'queue_id', v_qid,
    'status', 'pending',
    'message', 'Sent to Admin Dashboard for confirmation.',
    'first_name', v_first,
    'last_name', v_last,
    'role', v_role,
    'identifier_number', v_id_num
  );
end;
$$;

grant execute on function public.submit_attendance_scan(text) to authenticated;

-- 8. RPC: PC Admin confirms or rejects a queued scan.
create or replace function public.resolve_attendance_scan(
  p_queue_id bigint,
  p_decision text,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.attendance_scan_queue%rowtype;
  v_open_id bigint;
  v_att_id bigint;
  v_now timestamptz := now();
  v_note text := nullif(trim(coalesce(p_notes, '')), '');
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  if p_decision not in ('confirm', 'reject') then
    raise exception 'Invalid decision.';
  end if;

  select * into v_row
  from public.attendance_scan_queue
  where id = p_queue_id
  for update;

  if not found then
    return jsonb_build_object('success', false, 'message', 'Scan request not found.');
  end if;

  if v_row.status <> 'pending' then
    return jsonb_build_object(
      'success', false,
      'message', format('Scan already %s.', v_row.status),
      'status', v_row.status
    );
  end if;

  if p_decision = 'reject' then
    update public.attendance_scan_queue
    set status = 'rejected',
        resolved_by = auth.uid(),
        resolved_at = v_now,
        notes = coalesce(v_note, 'Rejected by administrator')
    where id = p_queue_id;

    return jsonb_build_object(
      'success', true,
      'status', 'rejected',
      'action', v_row.requested_action
    );
  end if;

  select id into v_open_id
  from public.attendance
  where user_id = v_row.user_id
    and attendance_status = 'inside'
    and time_out is null
  order by time_in desc
  limit 1;

  if v_open_id is null then
    insert into public.attendance (
      user_id, visit_date, time_in, attendance_status, remarks
    ) values (
      v_row.user_id, current_date, v_now, 'inside', v_note
    )
    returning id into v_att_id;
  else
    update public.attendance
    set time_out = v_now,
        attendance_status = 'completed',
        remarks = coalesce(v_note, remarks)
    where id = v_open_id
    returning id into v_att_id;
  end if;

  update public.attendance_scan_queue
  set status = 'confirmed',
      attendance_id = v_att_id,
      resolved_by = auth.uid(),
      resolved_at = v_now,
      notes = v_note
  where id = p_queue_id;

  return jsonb_build_object(
    'success', true,
    'status', 'confirmed',
    'action', case when v_open_id is null then 'time_in' else 'time_out' end,
    'attendance_id', v_att_id
  );
end;
$$;

grant execute on function public.resolve_attendance_scan(bigint, text, text) to authenticated;
