create or replace function public.cancel_savannah_customer_order(p_token text)
returns boolean
language sql
security definer
set search_path = ''
as $function$
  select private.cancel_savannah_customer_order(p_token);
$function$;

revoke all on function private.cancel_savannah_customer_order(text) from public, anon, authenticated;
revoke all on function public.cancel_savannah_customer_order(text) from public;
grant execute on function public.cancel_savannah_customer_order(text) to anon, authenticated;