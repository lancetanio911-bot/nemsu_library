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
