create or replace function private.claim_savannah_order(p_order_id uuid)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_count integer;
begin
  if v_uid is null or not private.is_savannah_staff() then
    raise exception 'Staff access required';
  end if;

  update public.orders
     set handled_by = v_uid,
         handled_at = coalesce(handled_at, now()),
         updated_at = now()
   where id = p_order_id
     and status = 'received'
     and archived_at is null
     and (handled_by is null or handled_by = v_uid or private.is_savannah_manager());

  get diagnostics v_count = row_count;
  return v_count = 1;
end;
$function$;