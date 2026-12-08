create or replace function private.get_savannah_public_tracking(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_result jsonb;
begin
  if p_token is null or p_token !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$' then
    return null;
  end if;

  select jsonb_build_object(
    'order_ref', left(o.id::text, 8),
    'status', o.status,
    'payment_status', o.payment_status,
    'created_at', o.created_at,
    'updated_at', o.updated_at,
    'can_cancel', (
      o.status = 'received'
      and o.handled_by is null
      and o.payment_status <> 'paid'
      and o.archived_at is null
      and o.created_at >= now() - interval '3 minutes'
    ),
    'cancellation_seconds_remaining', case
      when o.status = 'received'
       and o.handled_by is null
       and o.payment_status <> 'paid'
       and o.archived_at is null
       and o.created_at >= now() - interval '3 minutes'
      then greatest(0, ceil(extract(epoch from (o.created_at + interval '3 minutes' - now())))::integer)
      else 0
    end
  )
  into v_result
  from private.savannah_tracking_tokens t
  join public.orders o on o.id = t.order_id
  where t.token = p_token::uuid
  limit 1;

  return v_result;
end;
$function$;