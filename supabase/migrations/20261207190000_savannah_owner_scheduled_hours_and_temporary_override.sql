-- Owner-managed normal hours and expiring temporary overrides (Kenya time).
alter table public.savannah_store_settings add column if not exists opening_time time not null default time '08:30', add column if not exists closing_time time not null default time '18:00', add column if not exists override_mode text, add column if not exists override_until timestamptz;
alter table public.savannah_store_settings drop constraint if exists savannah_store_settings_override_mode_check;
alter table public.savannah_store_settings add constraint savannah_store_settings_override_mode_check check (override_mode is null or override_mode in ('open','closed'));
alter table public.savannah_store_settings drop constraint if exists savannah_store_settings_hours_check;
alter table public.savannah_store_settings add constraint savannah_store_settings_hours_check check (opening_time <> closing_time);
create or replace function private.savannah_ordering_is_open() returns boolean language plpgsql stable security definer set search_path='' as $$
declare s public.savannah_store_settings%rowtype; t time;
begin
 select * into s from public.savannah_store_settings where id=true;
 if not found or not coalesce(s.orders_enabled,false) then return false; end if;
 if s.override_mode is not null and s.override_until is not null and s.override_until>now() then return s.override_mode='open'; end if;
 t:=(now() at time zone 'Africa/Nairobi')::time;
 if s.opening_time<s.closing_time then return t>=s.opening_time and t<s.closing_time; else return t>=s.opening_time or t<s.closing_time; end if;
end; $$;
create or replace function private.enforce_savannah_order_hours() returns trigger language plpgsql security definer set search_path='' as $$
begin if not private.savannah_ordering_is_open() then raise exception 'Savannah is not accepting orders right now. Please check the opening hours.'; end if; return new; end; $$;
create or replace function private.get_savannah_owner_hours() returns table(orders_enabled boolean,opening_time time,closing_time time,override_mode text,override_until timestamptz,is_open boolean) language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not private.is_savannah_manager() then raise exception 'Manager access required'; end if;
 return query select s.orders_enabled,s.opening_time,s.closing_time,case when s.override_until>now() then s.override_mode else null end,case when s.override_until>now() then s.override_until else null end,private.savannah_ordering_is_open() from public.savannah_store_settings s where s.id=true;
end; $$;
create or replace function public.get_savannah_owner_hours() returns table(orders_enabled boolean,opening_time time,closing_time time,override_mode text,override_until timestamptz,is_open boolean) language sql stable set search_path='' as $$ select * from private.get_savannah_owner_hours(); $$;
create or replace function private.set_savannah_hours(p_opening_time time,p_closing_time time,p_override_mode text default null,p_override_until timestamptz default null) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not private.is_savannah_manager() then raise exception 'Manager access required'; end if;
 if p_opening_time is null or p_closing_time is null or p_opening_time=p_closing_time then raise exception 'Choose two different valid opening times.'; end if;
 if p_override_mode is not null and p_override_mode not in ('open','closed') then raise exception 'Invalid temporary override.'; end if;
 if p_override_mode is null then p_override_until:=null; elsif p_override_until is null or p_override_until<=now() or p_override_until>now()+interval '24 hours' then raise exception 'Temporary override must end within the next 24 hours.'; end if;
 update public.savannah_store_settings set opening_time=p_opening_time,closing_time=p_closing_time,override_mode=p_override_mode,override_until=p_override_until,updated_at=now() where id=true;
end; $$;
create or replace function public.set_savannah_hours(time,time,text,timestamptz) returns void language sql set search_path='' as $$ select private.set_savannah_hours($1,$2,$3,$4); $$;
drop function if exists public.get_savannah_customer_hours();
create function public.get_savannah_customer_hours() returns table(is_open boolean,opening_time time,closing_time time,override_until timestamptz,override_mode text) language sql stable security definer set search_path='' as $$
select private.savannah_ordering_is_open(),s.opening_time,s.closing_time,case when s.override_mode is not null and s.override_until>now() then s.override_until else null end,case when s.override_mode is not null and s.override_until>now() then s.override_mode else null end from public.savannah_store_settings s where s.id=true; $$;
grant execute on function public.get_savannah_customer_hours() to anon,authenticated;
grant execute on function public.get_savannah_owner_hours() to authenticated;
grant execute on function public.set_savannah_hours(time,time,text,timestamptz) to authenticated;
