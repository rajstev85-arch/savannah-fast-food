create or replace function private.cancel_savannah_customer_order(p_token text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order_id uuid;
  v_status text;
  v_created_at timestamptz;
  v_handled_by uuid;
  v_payment_status text;
  v_archived_at timestamptz;
  v_count integer;
begin
  if p_token is null or p_token !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$' then
    raise exception 'This cancellation link is invalid.';
  end if;

  select o.id, o.status, o.created_at, o.handled_by, o.payment_status, o.archived_at
    into v_order_id, v_status, v_created_at, v_handled_by, v_payment_status, v_archived_at
  from private.savannah_tracking_tokens t
  join public.orders o on o.id = t.order_id
  where t.token = p_token::uuid
  for update of o;

  if not found then
    raise exception 'We could not verify this order. Please use the original tracking link.';
  end if;

  if v_status <> 'received' or v_handled_by is not null or v_payment_status = 'paid' or v_archived_at is not null then
    raise exception 'This order can no longer be cancelled online.';
  end if;

  if v_created_at < now() - interval '3 minutes' then
    raise exception 'The 3-minute cancellation window has ended.';
  end if;

  update public.orders
     set status = 'cancelled',
         updated_at = now()
   where id = v_order_id
     and status = 'received'
     and handled_by is null
     and payment_status <> 'paid'
     and archived_at is null
     and created_at >= now() - interval '3 minutes';

  get diagnostics v_count = row_count;
  if v_count <> 1 then
    raise exception 'This order can no longer be cancelled. Please refresh your tracking page.';
  end if;

  -- The existing status-history and Rewards-refund triggers record the cancellation
  -- and return any reserved points within this same transaction.
  return true;
end;
$function$;

create or replace function public.cancel_savannah_customer_order(p_token text)
returns boolean
language sql
set search_path = ''
as $function$
  select private.cancel_savannah_customer_order(p_token);
$function$;

revoke all on function public.cancel_savannah_customer_order(text) from public;
grant execute on function public.cancel_savannah_customer_order(text) to anon, authenticated;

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
    )
  )
  into v_result
  from private.savannah_tracking_tokens t
  join public.orders o on o.id = t.order_id
  where t.token = p_token::uuid
  limit 1;

  return v_result;
end;
$function$;

drop policy if exists "Savannah staff can read orders" on public.orders;
create policy "Savannah staff can read orders"
on public.orders
for select
to authenticated
using (
  (select private.is_savannah_staff())
  and (
    (select private.is_savannah_manager())
    or status <> 'cancelled'
  )
);
