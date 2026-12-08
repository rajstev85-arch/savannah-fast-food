alter function public.cancel_savannah_customer_order(text) security invoker;
revoke all on function private.cancel_savannah_customer_order(text) from public;
grant execute on function private.cancel_savannah_customer_order(text) to anon, authenticated;