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
  username text,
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

create unique index if not exists idx_user_profiles_username_lower
  on public.user_profiles (lower(username))
  where username is not null;

create table if not exists public.student_profiles (
  user_id uuid primary key references public.user_profiles(id) on delete cascade,
  student_number text not null unique,
  program text not null,
  year_level integer not null check (year_level between 1 and 6),
  section text,
  nickname text,
  gender text,
  date_of_birth date,
  civil_status text,
  home_address text,
  emergency_contact_name text,
  emergency_contact_number text,
  alternate_contact_number text,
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
  attendance_status text not null default 'inside' check (attendance_status in ('inside','completed','voided')),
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
drop function if exists public.submit_student_profile(text, text, integer, text, bigint);
create or replace function public.submit_student_profile(
  p_student_number text,
  p_program text,
  p_year_level integer,
  p_section text,
  p_department_id bigint,
  p_middle_name text default null,
  p_gender text default null,
  p_date_of_birth date default null,
  p_civil_status text default null,
  p_home_address text default null,
  p_emergency_contact_name text default null,
  p_emergency_contact_number text default null,
  p_nickname text default null,
  p_alternate_contact_number text default null,
  p_username text default null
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

  insert into public.student_profiles (
    user_id,
    student_number,
    program,
    year_level,
    section,
    nickname,
    gender,
    date_of_birth,
    civil_status,
    home_address,
    emergency_contact_name,
    emergency_contact_number,
    alternate_contact_number
  )
  values (
    v_uid,
    trim(p_student_number),
    trim(p_program),
    p_year_level,
    nullif(trim(coalesce(p_section, '')), ''),
    nullif(trim(coalesce(p_nickname, '')), ''),
    nullif(trim(coalesce(p_gender, '')), ''),
    p_date_of_birth,
    nullif(trim(coalesce(p_civil_status, '')), ''),
    nullif(trim(coalesce(p_home_address, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_name, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_number, '')), ''),
    nullif(trim(coalesce(p_alternate_contact_number, '')), '')
  )
  on conflict (user_id) do update set
    student_number = excluded.student_number,
    program = excluded.program,
    year_level = excluded.year_level,
    section = excluded.section,
    nickname = excluded.nickname,
    gender = excluded.gender,
    date_of_birth = excluded.date_of_birth,
    civil_status = excluded.civil_status,
    home_address = excluded.home_address,
    emergency_contact_name = excluded.emergency_contact_name,
    emergency_contact_number = excluded.emergency_contact_number,
    alternate_contact_number = excluded.alternate_contact_number,
    updated_at = now();

  update public.user_profiles
  set department_id = p_department_id,
      middle_name = coalesce(
        nullif(trim(coalesce(p_middle_name, '')), ''),
        middle_name
      ),
      username = coalesce(
        nullif(trim(coalesce(p_username, '')), ''),
        username
      ),
      updated_at = now()
  where id = v_uid;
end;
$$;

grant execute on function public.submit_student_profile(
  text, text, integer, text, bigint, text, text, date, text, text, text, text, text, text, text
) to authenticated;

-- Saves the contact number and uploaded photo path for the registering user
create or replace function public.update_my_registration_details(
  p_contact_number text,
  p_profile_photo_url text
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

  update public.user_profiles
  set contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
      profile_photo_url = nullif(trim(coalesce(p_profile_photo_url, '')), ''),
      updated_at = now()
  where id = v_uid;

  if not found then
    raise exception 'Profile not found.';
  end if;
end;
$$;

grant execute on function public.update_my_registration_details(text, text) to authenticated;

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


-- ===== NEXT MIGRATION =====

-- A: Statistical report support (enrollment per department per month)
-- Stores official enrollment figures used for attendance percentage.
create table if not exists public.department_enrollment (
  id bigserial primary key,
  department_id bigint not null references public.departments(id) on delete cascade,
  report_month date not null, -- first day of month
  enrolled_students integer not null default 0 check (enrolled_students >= 0),
  updated_by uuid references public.user_profiles(id),
  updated_at timestamptz not null default now(),
  unique (department_id, report_month)
);

alter table public.department_enrollment enable row level security;

-- Admins can manage enrollment figures.
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'department_enrollment'
      and policyname = 'Admins manage department enrollment'
  ) then
    create policy "Admins manage department enrollment"
      on public.department_enrollment
      for all
      to authenticated
      using (
        exists (
          select 1 from public.user_profiles up
          where up.id = auth.uid()
            and up.role = 'admin'
            and up.account_status = 'active'
        )
      )
      with check (
        exists (
          select 1 from public.user_profiles up
          where up.id = auth.uid()
            and up.role = 'admin'
            and up.account_status = 'active'
        )
      );
  end if;
end $$;

create index if not exists idx_department_enrollment_month
  on public.department_enrollment(report_month);


-- ===== NEXT MIGRATION =====

-- C: Library ID application/status + pickup notification
create table if not exists public.library_id_applications (
  id bigserial primary key,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','processing','ready_for_pickup','claimed','cancelled')),
  notes text,
  requested_at timestamptz not null default now(),
  ready_at timestamptz,
  claimed_at timestamptz,
  processed_by uuid references public.user_profiles(id),
  updated_at timestamptz not null default now(),
  unique (user_id)
);

alter table public.library_id_applications enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies where schemaname='public' and tablename='library_id_applications'
      and policyname='Admins manage library id applications'
  ) then
    create policy "Admins manage library id applications"
      on public.library_id_applications for all to authenticated
      using (exists (
        select 1 from public.user_profiles up
        where up.id = auth.uid() and up.role='admin' and up.account_status='active'
      ))
      with check (exists (
        select 1 from public.user_profiles up
        where up.id = auth.uid() and up.role='admin' and up.account_status='active'
      ));
  end if;
  if not exists (
    select 1 from pg_policies where schemaname='public' and tablename='library_id_applications'
      and policyname='Users read own library id application'
  ) then
    create policy "Users read own library id application"
      on public.library_id_applications for select to authenticated
      using (user_id = auth.uid());
  end if;
end $$;

-- RPC: set status and auto-create notification when ready for pickup.
create or replace function public.set_library_id_status(
  p_user_id uuid,
  p_status text,
  p_notes text default null
)
returns table(status text)
language plpgsql
security definer
as $$
declare
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_now timestamptz := now();
begin
  select exists(
    select 1 from public.user_profiles up
    where up.id = v_actor and up.role='admin' and up.account_status='active'
  ) into v_is_admin;
  if not v_is_admin then
    raise exception 'Administrator access required.';
  end if;
  if p_status not in ('pending','processing','ready_for_pickup','claimed','cancelled') then
    raise exception 'Invalid status.';
  end if;

  insert into public.library_id_applications as a (
    user_id, status, notes, ready_at, claimed_at, processed_by, updated_at
  ) values (
    p_user_id,
    p_status,
    p_notes,
    case when p_status = 'ready_for_pickup' then v_now else null end,
    case when p_status = 'claimed' then v_now else null end,
    v_actor,
    v_now
  )
  on conflict (user_id) do update set
    status = excluded.status,
    notes = excluded.notes,
    ready_at = case when p_status = 'ready_for_pickup' then v_now else a.ready_at end,
    claimed_at = case when p_status = 'claimed' then v_now else a.claimed_at end,
    processed_by = v_actor,
    updated_at = v_now;

  if p_status = 'ready_for_pickup' then
    insert into public.notifications (user_id, title, message, notification_type, is_read, created_at)
    values (
      p_user_id,
      'Library ID Ready for Pickup',
      coalesce(nullif(p_notes,''), 'Your library ID is ready for pickup at the NEMSU-Lianga Campus Library. Please bring a valid ID.'),
      'library_id',
      false,
      v_now
    );
  end if;

  return query select p_status;
end;
$$;

grant execute on function public.set_library_id_status(uuid, text, text) to authenticated;

-- =========================
-- VOID ATTENDANCE
-- =========================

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

-- ===== NEXT MIGRATION (20260413000000_patron_information.sql) =====

-- Library Patron Information Form support for student registration.
-- Fields follow the NEMSU-Lianga "Library Patron Information Form":
-- Student ID, Last/First/Middle Name, Nickname, Gender, Course, Address,
-- Birth Date, Year Level, Contact Person, Email, Username, Cell No. 1, Cell No. 2.
-- Also restores the registration details RPC used by the app.

alter table public.student_profiles
  add column if not exists nickname text,
  add column if not exists date_of_birth date,
  add column if not exists civil_status text,
  add column if not exists home_address text,
  add column if not exists emergency_contact_name text,
  add column if not exists emergency_contact_number text,
  add column if not exists alternate_contact_number text;

-- Rename earlier provisional "sex" column to match the form ("GENDER").
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and table_name = 'student_profiles'
      and column_name = 'sex'
  ) and not exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and table_name = 'student_profiles'
      and column_name = 'gender'
  ) then
    alter table public.student_profiles rename column sex to gender;
  end if;
end $$;

alter table public.student_profiles
  add column if not exists gender text;

-- Username from the patron form (unique, case-insensitive).
alter table public.user_profiles
  add column if not exists username text;

create unique index if not exists idx_user_profiles_username_lower
  on public.user_profiles (lower(username))
  where username is not null;

-- RPC used by the registration screen to save contact number and photo path.
create or replace function public.update_my_registration_details(
  p_contact_number text,
  p_profile_photo_url text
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

  update public.user_profiles
  set contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
      profile_photo_url = nullif(trim(coalesce(p_profile_photo_url, '')), ''),
      updated_at = now()
  where id = v_uid;

  if not found then
    raise exception 'Profile not found.';
  end if;
end;
$$;

grant execute on function public.update_my_registration_details(text, text) to authenticated;

-- Replace submit_student_profile so it also stores patron form fields.
drop function if exists public.submit_student_profile(text, text, integer, text, bigint);

create or replace function public.submit_student_profile(
  p_student_number text,
  p_program text,
  p_year_level integer,
  p_section text,
  p_department_id bigint,
  p_middle_name text default null,
  p_gender text default null,
  p_date_of_birth date default null,
  p_civil_status text default null,
  p_home_address text default null,
  p_emergency_contact_name text default null,
  p_emergency_contact_number text default null,
  p_nickname text default null,
  p_alternate_contact_number text default null,
  p_username text default null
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

  insert into public.student_profiles (
    user_id,
    student_number,
    program,
    year_level,
    section,
    nickname,
    gender,
    date_of_birth,
    civil_status,
    home_address,
    emergency_contact_name,
    emergency_contact_number,
    alternate_contact_number
  )
  values (
    v_uid,
    trim(p_student_number),
    trim(p_program),
    p_year_level,
    nullif(trim(coalesce(p_section, '')), ''),
    nullif(trim(coalesce(p_nickname, '')), ''),
    nullif(trim(coalesce(p_gender, '')), ''),
    p_date_of_birth,
    nullif(trim(coalesce(p_civil_status, '')), ''),
    nullif(trim(coalesce(p_home_address, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_name, '')), ''),
    nullif(trim(coalesce(p_emergency_contact_number, '')), ''),
    nullif(trim(coalesce(p_alternate_contact_number, '')), '')
  )
  on conflict (user_id) do update set
    student_number = excluded.student_number,
    program = excluded.program,
    year_level = excluded.year_level,
    section = excluded.section,
    nickname = excluded.nickname,
    gender = excluded.gender,
    date_of_birth = excluded.date_of_birth,
    civil_status = excluded.civil_status,
    home_address = excluded.home_address,
    emergency_contact_name = excluded.emergency_contact_name,
    emergency_contact_number = excluded.emergency_contact_number,
    alternate_contact_number = excluded.alternate_contact_number,
    updated_at = now();

  update public.user_profiles
  set department_id = p_department_id,
      middle_name = coalesce(
        nullif(trim(coalesce(p_middle_name, '')), ''),
        middle_name
      ),
      username = coalesce(
        nullif(trim(coalesce(p_username, '')), ''),
        username
      ),
      updated_at = now()
  where id = v_uid;
end;
$$;

grant execute on function public.submit_student_profile(
  text, text, integer, text, bigint, text, text, date, text, text, text, text, text, text, text
) to authenticated;

-- ===== NEXT MIGRATION (20260414000000_registrar_patrons_and_scan_queue.sql) =====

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

-- ===== NEXT MIGRATION (20260415000000_departments_seed_and_visitor_logbook.sql) =====

-- Seed NEMSU-Lianga official departments (FM-LIBS-016) + Visitor/Public User's Logbook (FM-LIBS-011).

insert into public.departments (department_name)
values
  ('BEED'),
  ('BSED-Science'),
  ('BSES'),
  ('BSBA-FM & BE'),
  ('BSCS'),
  ('BSHM'),
  ('BSFI'),
  ('BSMB'),
  ('FACULTY'),
  ('VISITOR')
on conflict (department_name) do nothing;

-- Public User's / Visitor Logbook table matching FM-LIBS-011
create table if not exists public.visitor_logs (
  id bigserial primary key,
  visit_date date not null default current_date,
  time_in timestamptz not null default now(),
  time_out timestamptz,
  visitor_name text not null,
  department_or_affiliation text not null default '',
  purpose text not null default '',
  status text not null default 'inside' check (status in ('inside','completed','voided')),
  recorded_by uuid references public.user_profiles(id),
  created_at timestamptz not null default now()
);

create index if not exists idx_visitor_logs_date
  on public.visitor_logs(visit_date desc, time_in desc);

alter table public.visitor_logs enable row level security;

drop policy if exists "Admins manage visitor logs" on public.visitor_logs;
create policy "Admins manage visitor logs"
  on public.visitor_logs
  for all
  to authenticated
  using (public.is_active_admin())
  with check (public.is_active_admin());

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.visitor_logs;
    exception when duplicate_object then null;
    end;
  end if;
end $$;

-- ===== NEXT MIGRATION (20260416000000_scan_action_purpose_and_cleanup.sql) =====

-- Add visit purpose to attendance & scan queue, and support explicit Time-In / Time-Out action from mobile scanner.

alter table public.attendance
  add column if not exists purpose text;

alter table public.attendance_scan_queue
  add column if not exists purpose text;

drop function if exists public.submit_attendance_scan(text);

create or replace function public.submit_attendance_scan(
  p_scanned_code text,
  p_requested_action text default null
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

  if p_requested_action is not null and p_requested_action not in ('time_in', 'time_out') then
    return jsonb_build_object('success', false, 'action', 'invalid', 'message', 'Invalid scan mode.');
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

  if p_requested_action = 'time_in' then
    if v_open_id is not null then
      return jsonb_build_object(
        'success', false,
        'action', 'rejected',
        'message', 'Patron is already timed in inside the library. Switch scanner to TIME-OUT.',
        'first_name', v_first,
        'last_name', v_last,
        'role', v_role,
        'identifier_number', v_id_num
      );
    end if;
    v_action := 'time_in';
  elsif p_requested_action = 'time_out' then
    if v_open_id is null then
      return jsonb_build_object(
        'success', false,
        'action', 'rejected',
        'message', 'Patron has no active time-in session. Switch scanner to TIME-IN.',
        'first_name', v_first,
        'last_name', v_last,
        'role', v_role,
        'identifier_number', v_id_num
      );
    end if;
    v_action := 'time_out';
  else
    v_action := case when v_open_id is null then 'time_in' else 'time_out' end;
  end if;

  -- Avoid duplicate pending queue entries for rapid double-scans within 30s.
  select id into v_existing_qid
  from public.attendance_scan_queue
  where user_id = v_uid
    and requested_action = v_action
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

grant execute on function public.submit_attendance_scan(text, text) to authenticated;

drop function if exists public.resolve_attendance_scan(bigint, text, text);

create or replace function public.resolve_attendance_scan(
  p_queue_id bigint,
  p_decision text,
  p_notes text default null,
  p_purpose text default null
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
  v_purpose text := nullif(trim(coalesce(p_purpose, '')), '');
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
        notes = coalesce(v_note, 'Rejected by administrator'),
        purpose = v_purpose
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

  if v_row.requested_action = 'time_in' then
    if v_open_id is not null then
      return jsonb_build_object('success', false, 'message', 'Patron is already timed in.');
    end if;

    insert into public.attendance (
      user_id, visit_date, time_in, attendance_status, remarks, purpose
    ) values (
      v_row.user_id, current_date, v_now, 'inside', v_note, v_purpose
    )
    returning id into v_att_id;
  else
    if v_open_id is null then
      return jsonb_build_object('success', false, 'message', 'Patron has no active time-in record.');
    end if;

    update public.attendance
    set time_out = v_now,
        attendance_status = 'completed',
        remarks = coalesce(v_note, remarks),
        purpose = coalesce(v_purpose, purpose)
    where id = v_open_id
    returning id into v_att_id;
  end if;

  update public.attendance_scan_queue
  set status = 'confirmed',
      attendance_id = v_att_id,
      resolved_by = auth.uid(),
      resolved_at = v_now,
      notes = v_note,
      purpose = v_purpose
  where id = p_queue_id;

  return jsonb_build_object(
    'success', true,
    'status', 'confirmed',
    'action', v_row.requested_action,
    'attendance_id', v_att_id
  );
end;
$$;

grant execute on function public.resolve_attendance_scan(bigint, text, text, text) to authenticated;
