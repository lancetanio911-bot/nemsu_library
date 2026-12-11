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
