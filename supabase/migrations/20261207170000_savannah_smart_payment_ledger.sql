create table if not exists private.savannah_order_payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete restrict,
  mpesa_amount_kes integer not null default 0 check (mpesa_amount_kes >= 0),
  cash_amount_kes integer not null default 0 check (cash_amount_kes >= 0),
  mpesa_sender_name text,
  recorded_by uuid not null references auth.users(id) on delete restrict,
  recorded_at timestamptz not null default clock_timestamp(),
  constraint savannah_order_payments_sender_check check (
    (mpesa_amount_kes = 0 and mpesa_sender_name is null)
    or
    (mpesa_amount_kes > 0 and mpesa_sender_name is not null
      and char_length(trim(mpesa_sender_name)) between 2 and 120)
  )
);

create index if not exists savannah_order_payments_recorded_at_idx
  on private.savannah_order_payments(recorded_at);

alter table private.savannah_order_payments enable row level security;
revoke all on table private.savannah_order_payments from public, anon, authenticated;

drop function if exists public.mark_savannah_order_paid(uuid);
drop function if exists private.mark_savannah_order_paid(uuid);

create or replace function private.mark_savannah_order_paid(
  p_order_id uuid,
  p_mpesa_amount integer,
  p_cash_amount integer,
  p_mpesa_sender_name text
)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_due bigint;
  v_item_count integer;
  v_cost_count integer;
  v_food_cost bigint;
  v_profit bigint;
  v_points integer;
  v_sender text;
  v_paid_at timestamptz;
begin
  if v_uid is null or not private.is_savannah_staff() then
    raise exception 'Staff access required';
  end if;

  if p_mpesa_amount is null or p_cash_amount is null
     or p_mpesa_amount < 0 or p_cash_amount < 0 then
    raise exception 'Enter valid non-negative M-PESA and cash amounts';
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Order not found';
  end if;

  if v_order.status <> 'delivered'
     or v_order.payment_status <> 'pay_after_delivery' then
    raise exception 'Payment can only be recorded once after delivery';
  end if;

  if v_order.handled_by is distinct from v_uid
     and not private.is_savannah_manager() then
    raise exception 'Only the assigned staff member or owner can record this payment';
  end if;

  v_due := greatest(
    coalesce(v_order.total_kes, 0)::bigint
      - coalesce(v_order.rewards_points_redeemed, 0)::bigint,
    0
  );

  if p_mpesa_amount::bigint + p_cash_amount::bigint <> v_due then
    raise exception 'M-PESA plus cash must equal the remaining amount due (KSh %)', v_due;
  end if;

  if p_mpesa_amount > 0 then
    v_sender := nullif(trim(coalesce(p_mpesa_sender_name, '')), '');
    if v_sender is null or char_length(v_sender) < 2 or char_length(v_sender) > 120 then
      raise exception 'Enter the M-PESA sender name shown in the payment message';
    end if;
  else
    v_sender := null;
  end if;

  v_paid_at := clock_timestamp();

  insert into private.savannah_order_payments(
    order_id, mpesa_amount_kes, cash_amount_kes, mpesa_sender_name, recorded_by, recorded_at
  )
  values (
    p_order_id, p_mpesa_amount, p_cash_amount, v_sender, v_uid, v_paid_at
  );

  update public.orders
  set payment_status = 'paid',
      paid_at = v_paid_at,
      updated_at = v_paid_at
  where id = p_order_id;

  if v_order.rewards_member_id is not null then
    select count(*), count(buying_cost_kes), coalesce(sum(buying_cost_kes * quantity), 0)
    into v_item_count, v_cost_count, v_food_cost
    from public.order_items
    where order_id = p_order_id;

    if v_item_count > 0 and v_item_count = v_cost_count then
      v_profit := v_order.total_kes
        - coalesce(v_order.rewards_points_redeemed, 0)
        - v_food_cost - 50;
      v_points := case
        when v_profit >= 100 then 3
        when v_profit >= 60 then 2
        when v_profit >= 30 then 1
        else 0
      end;

      if v_points > 0 then
        insert into private.savannah_rewards_ledger(
          member_id, order_id, event_type, points, note
        )
        values (
          v_order.rewards_member_id, p_order_id, 'earned', v_points,
          'Points awarded after order was delivered and paid.'
        )
        on conflict(order_id, event_type) where order_id is not null do nothing;

        if found then
          update private.savannah_rewards_members
          set balance_points = balance_points + v_points,
              updated_at = now()
          where id = v_order.rewards_member_id;
        end if;
      end if;
    end if;
  end if;

  return true;
end;
$function$;

create or replace function public.mark_savannah_order_paid(
  p_order_id uuid,
  p_mpesa_amount integer,
  p_cash_amount integer,
  p_mpesa_sender_name text
)
returns boolean
language sql
set search_path to ''
as $function$
  select private.mark_savannah_order_paid(
    p_order_id, p_mpesa_amount, p_cash_amount, p_mpesa_sender_name
  );
$function$;

revoke all on function private.mark_savannah_order_paid(uuid, integer, integer, text) from public, anon;
grant execute on function private.mark_savannah_order_paid(uuid, integer, integer, text) to authenticated;
revoke all on function public.mark_savannah_order_paid(uuid, integer, integer, text) from public, anon;
grant execute on function public.mark_savannah_order_paid(uuid, integer, integer, text) to authenticated;

create or replace function private.get_savannah_daily_payment_summary(p_date date)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_start timestamptz;
  v_end timestamptz;
  v_result jsonb;
begin
  if auth.uid() is null or not private.is_savannah_owner() then
    raise exception 'Owner access required';
  end if;
  if p_date is null then
    raise exception 'A report date is required';
  end if;

  v_start := p_date::timestamp at time zone 'Africa/Nairobi';
  v_end := (p_date + 1)::timestamp at time zone 'Africa/Nairobi';

  with day_payments as (
    select
      p.order_id,
      p.mpesa_amount_kes,
      p.cash_amount_kes,
      p.mpesa_sender_name,
      p.recorded_at,
      o.total_kes,
      o.handled_at,
      o.paid_at,
      coalesce(s.display_name, 'Unknown staff') as staff_name
    from private.savannah_order_payments p
    join public.orders o on o.id = p.order_id
    left join private.staff_members s on s.user_id = p.recorded_by
    where o.payment_status = 'paid'
      and o.paid_at >= v_start
      and o.paid_at < v_end
  ),
  legacy_unclassified as (
    select
      o.id,
      greatest(o.total_kes - coalesce(o.rewards_points_redeemed, 0), 0) as amount_kes
    from public.orders o
    left join private.savannah_order_payments p on p.order_id = o.id
    where o.payment_status = 'paid'
      and o.paid_at >= v_start
      and o.paid_at < v_end
      and p.id is null
  )
  select jsonb_build_object(
    'report_date', p_date,
    'mpesa_total_kes', coalesce((select sum(mpesa_amount_kes) from day_payments), 0),
    'cash_total_kes', coalesce((select sum(cash_amount_kes) from day_payments), 0),
    'declared_total_kes', coalesce((select sum(mpesa_amount_kes + cash_amount_kes) from day_payments), 0),
    'mpesa_only_orders', (select count(*) from day_payments where mpesa_amount_kes > 0 and cash_amount_kes = 0),
    'cash_only_orders', (select count(*) from day_payments where cash_amount_kes > 0 and mpesa_amount_kes = 0),
    'split_orders', (select count(*) from day_payments where mpesa_amount_kes > 0 and cash_amount_kes > 0),
    'rewards_only_orders', (select count(*) from day_payments where mpesa_amount_kes = 0 and cash_amount_kes = 0),
    'ledger_orders', (select count(*) from day_payments),
    'unclassified_legacy_orders', (select count(*) from legacy_unclassified),
    'unclassified_legacy_amount_kes', coalesce((select sum(amount_kes) from legacy_unclassified), 0),
    'payments', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'order_id', left(order_id::text, 8),
          'total_kes', total_kes,
          'mpesa_amount_kes', mpesa_amount_kes,
          'cash_amount_kes', cash_amount_kes,
          'sender_name', mpesa_sender_name,
          'staff_name', staff_name,
          'claimed_at', handled_at,
          'paid_at', paid_at,
          'elapsed_minutes', case
            when handled_at is not null then round(extract(epoch from (paid_at - handled_at)) / 60)::integer
            else null
          end
        )
        order by paid_at
      )
      from day_payments
    ), '[]'::jsonb),
    'staff_totals', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'staff_name', staff_name,
          'orders', order_count,
          'mpesa_total_kes', mpesa_total_kes,
          'cash_total_kes', cash_total_kes
        )
        order by staff_name
      )
      from (
        select staff_name,
          count(*) as order_count,
          sum(mpesa_amount_kes) as mpesa_total_kes,
          sum(cash_amount_kes) as cash_total_kes
        from day_payments
        group by staff_name
      ) staff_summary
    ), '[]'::jsonb)
  )
  into v_result;

  return v_result;
end;
$function$;

create or replace function public.get_savannah_daily_payment_summary(p_date date)
returns jsonb
language sql
set search_path to ''
as $function$
  select private.get_savannah_daily_payment_summary(p_date);
$function$;

revoke all on function private.get_savannah_daily_payment_summary(date) from public, anon;
grant execute on function private.get_savannah_daily_payment_summary(date) to authenticated;
revoke all on function public.get_savannah_daily_payment_summary(date) from public, anon;
grant execute on function public.get_savannah_daily_payment_summary(date) to authenticated;
