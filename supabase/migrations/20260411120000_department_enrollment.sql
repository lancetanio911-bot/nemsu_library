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
