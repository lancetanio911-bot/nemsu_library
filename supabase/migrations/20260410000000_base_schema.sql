-- Base schema for NEMSU Library Attendance (fresh project bootstrap)
-- Apply BEFORE 20260411120000_department_enrollment.sql and 20260411121000_library_id_pickup.sql

create extension if not exists pgcrypto;

-- =========================
-- CORE TABLES
-- =========================

create table if not exists public.departments (
  id bigint generated always as identity primary key,
  department_name text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.programs (
  id bigint generated always as identity primary key,
  college_id bigint not null references public.departments(id) on delete cascade,
  program_name text not null,
  created_at timestamptz not null default now(),
  unique (college_id, program_name)
);

create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique,
  first_name text not null default '',
  middle_name text,
  last_name text not null default '',
  role text not null default 'student' check (role in ('student','faculty','admin')),
  account_status text not null default 'pending' check (account_status in ('pending','active','rejected','suspended')),
  contact_number text,
  profile_photo_url text,
  department_id bigint references public.departments(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.student_profiles (
  user_id uuid primary key references public.user_profiles(id) on delete cascade,
  student_number text not null unique,
  program text not null,
  year_level integer not null check (year_level between 1 and 6),
  section text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.faculty_profiles (
  user_id uuid primary key references public.user_profiles(id) on delete cascade,
  employee_number text not null unique,
  position text,
  department_id bigint references public.departments(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.faculty_access_requests (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  employee_number text not null,
  position text,
  requested_department_id bigint references public.departments(id) on delete set null,
  request_status text not null default 'pending' check (request_status in ('pending','approved','rejected')),
  admin_notes text,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.user_profiles(id),
  unique (user_id)
);

create table if not exists public.attendance (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  visit_date date not null default current_date,
  time_in timestamptz not null default now(),
  time_out timestamptz,
  attendance_status text not null default 'inside' check (attendance_status in ('inside','completed')),
  remarks text,
  created_at timestamptz not null default now()
);

create index if not exists idx_attendance_user_time on public.attendance(user_id, time_in desc);
create index if not exists idx_attendance_visit_date on public.attendance(visit_date);

create table if not exists public.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  title text not null,
  message text not null,
  notification_type text not null default 'general',
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user on public.notifications(user_id, created_at desc);

create table if not exists public.library_identifiers (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  identifier_hash text not null unique,
  identifier_type text not null check (identifier_type in ('school_barcode','faculty_qr')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, identifier_type)
);

-- =========================
-- AUTH -> PROFILE BOOTSTRAP
-- =========================

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.user_profiles (id, email, first_name, last_name, role, account_status)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'first_name',''),
    coalesce(new.raw_user_meta_data->>'last_name',''),
    'student',
    'pending'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- =========================
-- RLS
-- =========================

alter table public.departments enable row level security;
alter table public.programs enable row level security;
alter table public.user_profiles enable row level security;
alter table public.student_profiles enable row level security;
alter table public.faculty_profiles enable row level security;
alter table public.faculty_access_requests enable row level security;
alter table public.attendance enable row level security;
alter table public.notifications enable row level security;
alter table public.library_identifiers enable row level security;

-- helper: is active admin
create or replace function public.is_active_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_profiles up
    where up.id = auth.uid() and up.role = 'admin' and up.account_status = 'active'
  );
$$;

-- departments / programs: readable by signed-in users, managed by admin
drop policy if exists "departments_read" on public.departments;
create policy "departments_read" on public.departments
for select to authenticated using (true);
drop policy if exists "departments_admin_write" on public.departments;
create policy "departments_admin_write" on public.departments
for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());

drop policy if exists "programs_read" on public.programs;
create policy "programs_read" on public.programs
for select to authenticated using (true);
drop policy if exists "programs_admin_write" on public.programs;
create policy "programs_admin_write" on public.programs
for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());

-- user_profiles
drop policy if exists "profiles_select_own_or_admin" on public.user_profiles;
create policy "profiles_select_own_or_admin" on public.user_profiles
for select to authenticated
using (id = auth.uid() or public.is_active_admin());

drop policy if exists "profiles_insert_own" on public.user_profiles;
create policy "profiles_insert_own" on public.user_profiles
for insert to authenticated
with check (id = auth.uid());

drop policy if exists "profiles_update_own_or_admin" on public.user_profiles;
create policy "profiles_update_own_or_admin" on public.user_profiles
for update to authenticated
using (id = auth.uid() or public.is_active_admin())
with check (id = auth.uid() or public.is_active_admin());

-- student_profiles
drop policy if exists "student_profiles_select_own_or_admin" on public.student_profiles;
create policy "student_profiles_select_own_or_admin" on public.student_profiles
for select to authenticated using (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "student_profiles_insert_own_or_admin" on public.student_profiles;
create policy "student_profiles_insert_own_or_admin" on public.student_profiles
for insert to authenticated with check (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "student_profiles_update_own_or_admin" on public.student_profiles;
create policy "student_profiles_update_own_or_admin" on public.student_profiles
for update to authenticated using (user_id = auth.uid() or public.is_active_admin())
with check (user_id = auth.uid() or public.is_active_admin());

-- faculty_profiles
drop policy if exists "faculty_profiles_select_own_or_admin" on public.faculty_profiles;
create policy "faculty_profiles_select_own_or_admin" on public.faculty_profiles
for select to authenticated using (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "faculty_profiles_write_admin" on public.faculty_profiles;
create policy "faculty_profiles_write_admin" on public.faculty_profiles
for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());

-- faculty_access_requests
drop policy if exists "faculty_requests_select_own_or_admin" on public.faculty_access_requests;
create policy "faculty_requests_select_own_or_admin" on public.faculty_access_requests
for select to authenticated using (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "faculty_requests_insert_own" on public.faculty_access_requests;
create policy "faculty_requests_insert_own" on public.faculty_access_requests
for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "faculty_requests_update_own_or_admin" on public.faculty_access_requests;
create policy "faculty_requests_update_own_or_admin" on public.faculty_access_requests
for update to authenticated using (user_id = auth.uid() or public.is_active_admin())
with check (user_id = auth.uid() or public.is_active_admin());

-- attendance
drop policy if exists "attendance_select_own_or_admin" on public.attendance;
create policy "attendance_select_own_or_admin" on public.attendance
for select to authenticated using (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "attendance_admin_write" on public.attendance;
create policy "attendance_admin_write" on public.attendance
for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());

-- notifications
drop policy if exists "notifications_select_own" on public.notifications;
create policy "notifications_select_own" on public.notifications
for select to authenticated using (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "notifications_update_own" on public.notifications;
create policy "notifications_update_own" on public.notifications
for update to authenticated using (user_id = auth.uid() or public.is_active_admin())
with check (user_id = auth.uid() or public.is_active_admin());
drop policy if exists "notifications_insert_admin" on public.notifications;
create policy "notifications_insert_admin" on public.notifications
for insert to authenticated with check (public.is_active_admin() or user_id = auth.uid());

-- library_identifiers (admin + service use via RPC)
drop policy if exists "library_identifiers_admin_select" on public.library_identifiers;
create policy "library_identifiers_admin_select" on public.library_identifiers
for select to authenticated using (public.is_active_admin() or user_id = auth.uid());
drop policy if exists "library_identifiers_admin_write" on public.library_identifiers;
create policy "library_identifiers_admin_write" on public.library_identifiers
for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());
-- =========================
-- RPCs
-- =========================

-- Student submits own profile (creates/updates) and sets dept on profile
create or replace function public.submit_student_profile(
  p_student_number text,
  p_program text,
  p_year_level integer,
  p_section text,
  p_department_id bigint
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Not authenticated.';
  end if;

  insert into public.student_profiles (user_id, student_number, program, year_level, section)
  values (v_uid, trim(p_student_number), trim(p_program), p_year_level, nullif(trim(coalesce(p_section,'')), ''))
  on conflict (user_id) do update set
    student_number = excluded.student_number,
    program = excluded.program,
    year_level = excluded.year_level,
    section = excluded.section,
    updated_at = now();

  update public.user_profiles
  set department_id = p_department_id,
      updated_at = now()
  where id = v_uid;
end;
$$;

grant execute on function public.submit_student_profile(text, text, integer, text, bigint) to authenticated;

-- Faculty submits access request
create or replace function public.submit_faculty_access_request(
  p_employee_number text,
  p_position text,
  p_department_id bigint
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Not authenticated.';
  end if;

  insert into public.faculty_access_requests (
    user_id, employee_number, position, requested_department_id, request_status, submitted_at
  ) values (
    v_uid, trim(p_employee_number), nullif(trim(coalesce(p_position,'')), ''), p_department_id, 'pending', now()
  )
  on conflict (user_id) do update set
    employee_number = excluded.employee_number,
    position = excluded.position,
    requested_department_id = excluded.requested_department_id,
    request_status = 'pending',
    submitted_at = now(),
    reviewed_at = null,
    reviewed_by = null,
    admin_notes = null;

  return 'pending';
end;
$$;

grant execute on function public.submit_faculty_access_request(text, text, bigint) to authenticated;

-- Admin reviews student account
create or replace function public.review_student_account(
  p_student_user_id uuid,
  p_decision text,
  p_admin_notes text default null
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
  if p_decision not in ('approve','reject') then
    raise exception 'Invalid decision.';
  end if;
  v_status := case when p_decision = 'approve' then 'active' else 'rejected' end;

  update public.user_profiles
  set account_status = v_status,
      role = 'student',
      updated_at = now()
  where id = p_student_user_id;

  insert into public.notifications (user_id, title, message, notification_type)
  values (
    p_student_user_id,
    case when v_status = 'active' then 'Account Approved' else 'Account Rejected' end,
    coalesce(nullif(p_admin_notes,''), case when v_status='active'
      then 'Your student account has been approved. You may now use the library system.'
      else 'Your student account request was rejected. Please contact the library administrator.' end),
    'account_review'
  );

  return v_status;
end;
$$;

grant execute on function public.review_student_account(uuid, text, text) to authenticated;

-- Admin reviews faculty access request
create or replace function public.review_faculty_access_request(
  p_request_id bigint,
  p_decision text,
  p_department_id bigint default null,
  p_admin_notes text default null
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_status text;
  v_emp text;
  v_pos text;
  v_dept bigint;
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;
  if p_decision not in ('approve','reject') then
    raise exception 'Invalid decision.';
  end if;

  select user_id, employee_number, position, coalesce(p_department_id, requested_department_id)
    into v_uid, v_emp, v_pos, v_dept
  from public.faculty_access_requests
  where id = p_request_id;

  if v_uid is null then
    raise exception 'Request not found.';
  end if;

  v_status := case when p_decision = 'approve' then 'approved' else 'rejected' end;

  update public.faculty_access_requests
  set request_status = v_status,
      admin_notes = p_admin_notes,
      reviewed_at = now(),
      reviewed_by = auth.uid(),
      requested_department_id = coalesce(p_department_id, requested_department_id)
  where id = p_request_id;

  if v_status = 'approved' then
    update public.user_profiles
    set role = 'faculty', account_status = 'active', department_id = v_dept, updated_at = now()
    where id = v_uid;

    insert into public.faculty_profiles (user_id, employee_number, position, department_id)
    values (v_uid, v_emp, v_pos, v_dept)
    on conflict (user_id) do update set
      employee_number = excluded.employee_number,
      position = excluded.position,
      department_id = excluded.department_id,
      updated_at = now();
  else
    update public.user_profiles
    set account_status = 'rejected', updated_at = now()
    where id = v_uid;
  end if;

  insert into public.notifications (user_id, title, message, notification_type)
  values (
    v_uid,
    case when v_status = 'approved' then 'Faculty Access Approved' else 'Faculty Access Rejected' end,
    coalesce(nullif(p_admin_notes,''), case when v_status='approved'
      then 'Your faculty access request has been approved.'
      else 'Your faculty access request was rejected. Please contact the library administrator.' end),
    'account_review'
  );

  return v_status;
end;
$$;

grant execute on function public.review_faculty_access_request(bigint, text, bigint, text) to authenticated;
-- Admin generates/registers identifier (called by edge function as the admin user)
create or replace function public.register_my_library_identifier(
  p_target_user_id uuid,
  p_identifier_type text,
  p_identifier_hash text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target_role text;
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;
  if p_identifier_type not in ('school_barcode','faculty_qr') then
    raise exception 'Invalid identifier type.';
  end if;

  select role into v_target_role from public.user_profiles where id = p_target_user_id;
  if v_target_role is null then
    raise exception 'Target user not found.';
  end if;
  if p_identifier_type = 'school_barcode' and v_target_role <> 'student' then
    raise exception 'Student barcode can only be generated for student accounts.';
  end if;
  if p_identifier_type = 'faculty_qr' and v_target_role <> 'faculty' then
    raise exception 'Faculty QR can only be generated for faculty accounts.';
  end if;

  -- deactivate previous identifiers of same type for this user
  update public.library_identifiers
  set is_active = false, updated_at = now()
  where user_id = p_target_user_id and identifier_type = p_identifier_type and is_active = true;

  insert into public.library_identifiers (user_id, identifier_hash, identifier_type, is_active)
  values (p_target_user_id, p_identifier_hash, p_identifier_type, true)
  on conflict (identifier_hash) do update
    set user_id = excluded.user_id,
        identifier_type = excluded.identifier_type,
        is_active = true,
        updated_at = now();

  return jsonb_build_object('status','registered','user_id',p_target_user_id,'identifier_type',p_identifier_type);
end;
$$;

grant execute on function public.register_my_library_identifier(uuid, text, text) to authenticated;

-- Scan processing (called by edge function as the admin user)
create or replace function public.process_library_attendance_scan(
  p_identifier_hash text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_role text;
  v_status text;
  v_first text;
  v_last text;
  v_open_id bigint;
  v_now timestamptz := now();
begin
  if not public.is_active_admin() then
    raise exception 'Administrator access required.';
  end if;

  select li.user_id, up.role, up.account_status, up.first_name, up.last_name
    into v_uid, v_role, v_status, v_first, v_last
  from public.library_identifiers li
  join public.user_profiles up on up.id = li.user_id
  where li.identifier_hash = p_identifier_hash and li.is_active = true
  limit 1;

  if v_uid is null then
    return jsonb_build_object('success', false, 'action', 'invalid', 'message', 'Identifier not recognized or inactive.');
  end if;
  if v_status <> 'active' then
    return jsonb_build_object('success', false, 'action', 'inactive', 'message', 'Account is not active.', 'first_name', v_first, 'last_name', v_last, 'role', v_role);
  end if;

  select id into v_open_id
  from public.attendance
  where user_id = v_uid and attendance_status = 'inside' and time_out is null
  order by time_in desc
  limit 1;

  if v_open_id is null then
    insert into public.attendance (user_id, visit_date, time_in, attendance_status)
    values (v_uid, current_date, v_now, 'inside')
    returning id into v_open_id;

    return jsonb_build_object(
      'success', true,
      'action', 'time_in',
      'message', 'Time-in recorded.',
      'attendance_id', v_open_id,
      'first_name', v_first,
      'last_name', v_last,
      'role', v_role
    );
  else
    update public.attendance
    set time_out = v_now, attendance_status = 'completed'
    where id = v_open_id;

    return jsonb_build_object(
      'success', true,
      'action', 'time_out',
      'message', 'Time-out recorded.',
      'attendance_id', v_open_id,
      'first_name', v_first,
      'last_name', v_last,
      'role', v_role
    );
  end if;
end;
$$;

grant execute on function public.process_library_attendance_scan(text) to authenticated;

-- =========================
-- STORAGE (library-id-photos)
-- =========================
insert into storage.buckets (id, name, public)
values ('library-id-photos', 'library-id-photos', false)
on conflict (id) do nothing;

drop policy if exists "library_id_photos_admin_all" on storage.objects;
create policy "library_id_photos_admin_all" on storage.objects
for all to authenticated
using (bucket_id = 'library-id-photos' and public.is_active_admin())
with check (bucket_id = 'library-id-photos' and public.is_active_admin());

drop policy if exists "library_id_photos_own_read" on storage.objects;
create policy "library_id_photos_own_read" on storage.objects
for select to authenticated
using (bucket_id = 'library-id-photos' and owner = auth.uid());
