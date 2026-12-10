-- Savannah final audit: expose authoritative hours and secure legacy tracking
-- Safe to apply after review; this file is staged on the final-audit-fixes branch.

drop function if exists public.get_savannah_customer_hours();

create function public.get_savannah_customer_hours()
returns table (
  is_open boolean,
  opening_time time,
  closing_time time,
  override_mode text,
  override_until timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    private.savannah_ordering_is_open(),
    s.opening_time,
    s.closing_time,
    case
      when s.override_mode is not null and s.override_until > now()
      then s.override_mode
      else null
    end,
    case
      when s.override_mode is not null and s.override_until > now()
      then s.override_until
      else null
    end
  from public.savannah_store_settings s
  where s.id = true;
$$;

revoke all on function public.get_savannah_customer_hours() from public;
grant execute on function public.get_savannah_customer_hours() to anon, authenticated;

-- The customer checkout creates a random tracking token atomically with the order.
-- This legacy function can mint a tracking token from an order ID and phone number
-- and is no longer needed by the current customer website.
revoke execute on function private.create_savannah_tracking_link(uuid, text) from public, anon, authenticated;

-- Cover the three foreign keys identified by the Supabase performance advisor.
create index if not exists savannah_customer_contact_log_contacted_by_idx
  on private.savannah_customer_contact_log(contacted_by);
create index if not exists savannah_customer_contact_log_order_id_idx
  on private.savannah_customer_contact_log(order_id);
create index if not exists savannah_order_payments_recorded_by_idx
  on private.savannah_order_payments(recorded_by);
