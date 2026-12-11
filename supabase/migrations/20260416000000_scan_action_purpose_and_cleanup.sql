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
