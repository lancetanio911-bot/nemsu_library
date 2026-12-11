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
