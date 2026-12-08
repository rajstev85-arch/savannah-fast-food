create or replace function private.submit_savannah_order_with_rewards(
 p_customer_name text,
 p_customer_phone text,
 p_delivery_location text,
 p_instructions text,
 p_items jsonb,
 p_reward_points integer default 0,
 p_pin text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
 v_phone text:=private.normalize_savannah_rewards_phone(p_customer_phone);
 m private.savannah_rewards_members%rowtype;
 v_member_id uuid;
 v_total bigint:=0;
 v_order_id uuid;
 v_attempts integer;
 v_tracking_token uuid;
 v_created_at timestamptz;
begin
 if coalesce(p_reward_points,0)<0 then return jsonb_build_object('ok',false,'code','invalid_points'); end if;
 if coalesce(p_reward_points,0)>0 then
   select * into m from private.savannah_rewards_members where phone=v_phone for update;
   if not found then return jsonb_build_object('ok',false,'code','not_member','message','No Savannah Rewards membership was found for this phone number.'); end if;
   if m.locked_until is not null and m.locked_until>now() then
     return jsonb_build_object('ok',false,'code','locked','locked_until',m.locked_until,'message','Rewards redemption is locked for two hours after three incorrect PIN attempts.');
   end if;
   if p_pin is null or p_pin !~ '^[0-9]{4}$' or extensions.crypt(coalesce(p_pin,''),m.pin_hash)<>m.pin_hash then
     v_attempts:=m.failed_pin_attempts+1;
     if v_attempts>=3 then
       update private.savannah_rewards_members set failed_pin_attempts=0,locked_until=now()+interval '2 hours',updated_at=now() where id=m.id;
       return jsonb_build_object('ok',false,'code','locked','message','Three incorrect Rewards PIN attempts. Rewards redemption is locked for two hours.');
     end if;
     update private.savannah_rewards_members set failed_pin_attempts=v_attempts,updated_at=now() where id=m.id;
     return jsonb_build_object('ok',false,'code','wrong_pin','attempts_remaining',3-v_attempts,'message','Incorrect Rewards PIN.');
   end if;
   update private.savannah_rewards_members set failed_pin_attempts=0,locked_until=null,updated_at=now() where id=m.id;
   select coalesce(sum(c.price_kes*(x.value->>'quantity')::integer),0) into v_total
   from jsonb_array_elements(p_items) x(value)
   join private.combo_catalog c on c.combo_name=btrim(x.value->>'combo_name') and c.is_active=true and c.price_reviewed=true;
   if p_reward_points>m.balance_points then return jsonb_build_object('ok',false,'code','insufficient_points','points_balance',m.balance_points,'message','You do not have enough points for that redemption.'); end if;
   if p_reward_points>v_total then return jsonb_build_object('ok',false,'code','points_exceed_order','order_total',v_total,'message','You cannot redeem more points than the order total.'); end if;
 end if;

 v_order_id:=private.create_savannah_order(p_customer_name,p_customer_phone,p_delivery_location,p_instructions,p_items);

 if coalesce(p_reward_points,0)>0 then
   update public.orders set rewards_member_id=m.id,rewards_points_redeemed=p_reward_points where id=v_order_id;
   update private.savannah_rewards_members set balance_points=balance_points-p_reward_points,updated_at=now() where id=m.id;
   insert into private.savannah_rewards_ledger(member_id,order_id,event_type,points,note)
   values(m.id,v_order_id,'redeemed',-p_reward_points,'Points reserved for order redemption.');
   v_member_id:=m.id;
 else
   select id into v_member_id from private.savannah_rewards_members where phone=v_phone;
   if v_member_id is not null then
     update public.orders set rewards_member_id=v_member_id where id=v_order_id;
   end if;
 end if;

 -- Create the private tracking token in the same transaction as the order.
 insert into private.savannah_tracking_tokens(order_id)
 values(v_order_id)
 on conflict(order_id) do nothing;
 select t.token,o.created_at into v_tracking_token,v_created_at
 from private.savannah_tracking_tokens t
 join public.orders o on o.id=t.order_id
 where t.order_id=v_order_id;

 return jsonb_build_object(
   'ok',true,
   'order_id',v_order_id,
   'tracking_token',v_tracking_token,
   'created_at',v_created_at,
   'can_cancel',true,
   'cancellation_seconds_remaining',greatest(0,ceil(extract(epoch from (v_created_at+interval '3 minutes'-now())))::integer),
   'points_redeemed',coalesce(p_reward_points,0),
   'points_balance',case when coalesce(p_reward_points,0)>0 then m.balance_points-p_reward_points else null end,
   'cash_due_kes',greatest(0,(select total_kes from public.orders where id=v_order_id)-coalesce(p_reward_points,0))
 );
end
$function$;