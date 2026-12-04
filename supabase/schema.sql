-- Bombay Dhaba & Restaurant: database + all business logic.
-- Tables are locked (RLS on, no policies). The browser only calls the functions below.
create extension if not exists pgcrypto;

create table if not exists settings(key text primary key, value text not null);
create table if not exists dining_tables(
  no int primary key, seats int not null default 4,
  token text not null default encode(gen_random_bytes(9),'hex'), active bool not null default true);
create table if not exists menu_items(
  id serial primary key, name text not null, name_hi text, category text not null,
  veg bool not null default true, half_price int, full_price int not null check (full_price>=0),
  description text, photo text, photo_ver int not null default 0, available bool not null default true,
  is_deal bool not null default false, allergens text[] not null default '{}', sort int not null default 0,
  sample bool not null default false, created_at timestamptz not null default now());
create table if not exists sessions(
  id uuid primary key default gen_random_uuid(), table_no int not null references dining_tables(no),
  status text not null default 'open' check (status in ('open','paid','void')),
  opened_at timestamptz not null default now(), paid_at timestamptz,
  subtotal int, discount int not null default 0, total int, pay_method text,
  customer_phone text, points_earned int not null default 0, points_used int not null default 0,
  receipt_key text not null default encode(gen_random_bytes(8),'hex'));
create unique index if not exists one_open_session_per_table on sessions(table_no) where status='open';
create table if not exists orders(
  id bigserial primary key, session_id uuid not null references sessions(id), table_no int not null,
  status text not null default 'new' check (status in ('new','cooking','ready','served','cancelled')),
  note text, placed_at timestamptz not null default now(), cooking_at timestamptz, ready_at timestamptz,
  served_at timestamptz, client_id text unique);
create index if not exists orders_status on orders(status);
create table if not exists order_items(
  id bigserial primary key, order_id bigint not null references orders(id) on delete cascade,
  item_id int, name text not null, portion text not null check (portion in ('half','full')),
  qty int not null check (qty between 1 and 20), unit_price int not null);
create table if not exists calls(
  id bigserial primary key, table_no int not null, kind text not null check (kind in ('waiter','bill','water')),
  created_at timestamptz not null default now(), resolved_at timestamptz);
create table if not exists customers(
  phone text primary key, name text, points int not null default 0, visits int not null default 0,
  spent int not null default 0, updated_at timestamptz not null default now());
create table if not exists bookings(
  id bigserial primary key, code text not null default upper(encode(gen_random_bytes(3),'hex')),
  name text not null, phone text not null, party int not null check (party between 1 and 40),
  slot_start timestamptz not null, slot_end timestamptz not null, table_no int,
  status text not null default 'confirmed' check (status in ('confirmed','seated','cancelled','no_show')),
  note text, created_at timestamptz not null default now());
create table if not exists login_attempts(k text primary key, fails int not null default 0, locked_until timestamptz);

alter table settings enable row level security; alter table dining_tables enable row level security;
alter table menu_items enable row level security; alter table sessions enable row level security;
alter table orders enable row level security; alter table order_items enable row level security;
alter table calls enable row level security; alter table customers enable row level security;
alter table bookings enable row level security; alter table login_attempts enable row level security;
revoke all on all tables in schema public from anon, authenticated;

-- ---------- helpers ----------
create or replace function _set(k text) returns text language sql stable security definer set search_path=public as
$$ select value from settings where key=k $$;

create or replace function _auth(p_pin text, p_need text default 'kitchen') returns text
language plpgsql security definer set search_path=public,extensions as $$
declare r text;
begin
  if p_pin is null or length(p_pin)<4 then raise exception 'BAD_PIN'; end if;
  if _set('pin_owner')=crypt(p_pin,_set('pin_owner')) then r:='owner';
  elsif _set('pin_kitchen')=crypt(p_pin,_set('pin_kitchen')) then r:='kitchen';
  end if;
  if r is null then
    perform pg_sleep(1.2); -- slows brute force (a raise would roll back any counter)
    raise exception 'BAD_PIN';
  end if;
  if p_need='owner' and r<>'owner' then raise exception 'OWNER_ONLY'; end if;
  delete from login_attempts where k='pin';
  return r;
end $$;

create or replace function _table_ok(p_table int, p_key text) returns void
language plpgsql security definer set search_path=public as $$
begin
  if not exists(select 1 from dining_tables where no=p_table and active and token=p_key) then
    raise exception 'BAD_TABLE: this QR is not valid, ask the staff'; end if;
end $$;

create or replace function _session_json(p_sid uuid) returns jsonb
language sql stable security definer set search_path=public as $$
  select coalesce(jsonb_build_object(
    'orders',(select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'status',o.status,'note',o.note,'placed_at',o.placed_at,
        'items',(select jsonb_agg(jsonb_build_object('name',i.name,'portion',i.portion,'qty',i.qty,'price',i.unit_price) order by i.id) from order_items i where i.order_id=o.id)
      ) order by o.id),'[]'::jsonb) from orders o where o.session_id=p_sid),
    'subtotal',(select coalesce(sum(i.qty*i.unit_price),0) from orders o join order_items i on i.order_id=o.id where o.session_id=p_sid and o.status<>'cancelled')
  ),'{}'::jsonb) $$;

-- ---------- public ----------
create or replace function get_public() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('name',_set('name'),'tagline',_set('tagline'),'phone',_set('phone'),'address',_set('address'),
    'open',_set('open_time'),'close',_set('close_time'),'maps',_set('maps_url'),'tables',(select count(*) from dining_tables where active),
    'rate',_set('points_per_100')::int,'redeem_points',_set('redeem_points')::int,'redeem_value',_set('redeem_value')::int) $$;

create or replace function get_menu() returns jsonb language sql stable security definer set search_path=public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'name_hi',name_hi,'category',category,'veg',veg,
    'half',half_price,'full',full_price,'desc',description,'available',available,'deal',is_deal,'allergens',allergens,
    'ver',photo_ver,'has_photo',(photo is not null),'sample',sample) order by sort,id),'[]'::jsonb) from menu_items $$;

create or replace function get_photos(p_ids int[]) returns jsonb language sql stable security definer set search_path=public as $$
  select coalesce(jsonb_object_agg(id::text,photo),'{}'::jsonb) from menu_items where id=any(p_ids) and photo is not null $$;

create or replace function table_state(p_table int, p_key text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare s sessions; res jsonb;
begin
  perform _table_ok(p_table,p_key);
  select * into s from sessions where table_no=p_table and status='open';
  res:=jsonb_build_object('table',p_table,'wifi_name',_set('wifi_name'),'wifi_pass',_set('wifi_pass'),'upi',_set('upi_id'),
     'shop',_set('name'),'rate',_set('points_per_100')::int);
  if s.id is null then return res||jsonb_build_object('session',null,'orders','[]'::jsonb,'subtotal',0,'calls','[]'::jsonb); end if;
  return res||_session_json(s.id)||jsonb_build_object('session',s.id,
    'calls',(select coalesce(jsonb_agg(kind),'[]'::jsonb) from calls where table_no=p_table and resolved_at is null));
end $$;

create or replace function place_order(p_table int, p_key text, p_items jsonb, p_note text, p_client_id text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare s sessions; oid bigint; it jsonb; m menu_items; n int:=0; pr int; port text; q int;
begin
  perform _table_ok(p_table,p_key);
  if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'EMPTY: cart is empty'; end if;
  if jsonb_array_length(p_items)>40 then raise exception 'TOO_MANY'; end if;
  if p_client_id is not null then
    select id into oid from orders where client_id=p_client_id;
    if oid is not null then return jsonb_build_object('order_id',oid,'duplicate',true); end if;
  end if;
  perform pg_advisory_xact_lock(7000+p_table);          -- one table at a time, tables never block each other
  select * into s from sessions where table_no=p_table and status='open';
  if s.id is null then insert into sessions(table_no) values(p_table) returning * into s; end if;
  insert into orders(session_id,table_no,note,client_id) values(s.id,p_table,left(p_note,200),p_client_id) returning id into oid;
  for it in select * from jsonb_array_elements(p_items) loop
    select * into m from menu_items where id=(it->>'id')::int;
    if m.id is null then raise exception 'NO_ITEM'; end if;
    if not m.available then raise exception 'SOLD_OUT: % is not available now', m.name; end if;
    port:=coalesce(it->>'portion','full'); q:=coalesce((it->>'qty')::int,1);
    if q<1 or q>20 then raise exception 'BAD_QTY'; end if;
    if port='half' then if m.half_price is null then raise exception 'NO_HALF: % has no half plate', m.name; end if; pr:=m.half_price;
    else port:='full'; pr:=m.full_price; end if;
    insert into order_items(order_id,item_id,name,portion,qty,unit_price) values(oid,m.id,m.name,port,q,pr);
    n:=n+q;
  end loop;
  return jsonb_build_object('order_id',oid,'items',n,'session',s.id);
end $$;

create or replace function cancel_order(p_table int, p_key text, p_order bigint) returns jsonb
language plpgsql security definer set search_path=public as $$
begin
  perform _table_ok(p_table,p_key);
  update orders set status='cancelled' where id=p_order and table_no=p_table and status='new'
    and session_id in (select id from sessions where status='open');
  if not found then raise exception 'CANT_CANCEL: kitchen already started this order'; end if;
  return '{"ok":true}'::jsonb;
end $$;

create or replace function call_staff(p_table int, p_key text, p_kind text) returns jsonb
language plpgsql security definer set search_path=public as $$
begin
  perform _table_ok(p_table,p_key);
  if not exists(select 1 from calls where table_no=p_table and kind=p_kind and resolved_at is null) then
    insert into calls(table_no,kind) values(p_table,p_kind); end if;
  return '{"ok":true}'::jsonb;
end $$;

create or replace function receipt(p_session uuid, p_key text) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare s sessions;
begin
  select * into s from sessions where id=p_session and receipt_key=p_key and status='paid';
  if s.id is null then raise exception 'NO_RECEIPT'; end if;
  return jsonb_build_object('shop',_set('name'),'address',_set('address'),'phone',_set('phone'),'table',s.table_no,
    'paid_at',s.paid_at,'method',s.pay_method,'subtotal',s.subtotal,'discount',s.discount,'total',s.total,'points',s.points_earned,
    'no',upper(left(s.id::text,8)),
    'lines',(select coalesce(jsonb_agg(jsonb_build_object('name',x.name,'portion',x.portion,'qty',x.qty,'price',x.unit_price) order by x.id),'[]'::jsonb)
      from (select i.* from order_items i join orders o on o.id=i.order_id where o.session_id=s.id and o.status<>'cancelled') x));
end $$;

create or replace function my_receipt(p_table int, p_key text) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare s sessions;
begin
  perform _table_ok(p_table,p_key);
  select * into s from sessions where table_no=p_table and status='paid' and paid_at>now()-interval '30 minutes' order by paid_at desc limit 1;
  if s.id is null then return null; end if;
  return jsonb_build_object('id',s.id,'key',s.receipt_key,'total',s.total);
end $$;

create or replace function reward_lookup(p_phone text) returns jsonb language sql stable security definer set search_path=public as $$
  select coalesce((select jsonb_build_object('points',points,'visits',visits) from customers where phone=regexp_replace(p_phone,'\D','','g')),
    '{"points":0,"visits":0}'::jsonb) $$;

-- bookings: 90-minute slot, auto-assign smallest free table that fits, race safe
create or replace function _free_table(p_party int, p_start timestamptz, p_end timestamptz) returns int
language sql stable security definer set search_path=public as $$
  select t.no from dining_tables t where t.active and t.seats>=p_party
   and not exists(select 1 from bookings b where b.table_no=t.no and b.status in ('confirmed','seated') and b.slot_start<p_end and b.slot_end>p_start)
   and not (p_start<now()+interval '90 minutes' and exists(select 1 from sessions s where s.table_no=t.no and s.status='open'))
  order by t.seats, t.no limit 1 $$;

create or replace function booking_times(p_date date, p_party int) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare o time:=_set('open_time')::time; c time:=_set('close_time')::time; t timestamp; res jsonb:='[]'::jsonb; st timestamptz;
begin
  t:=p_date+o;
  while t+interval '90 minutes' <= p_date+c loop
    st:=t at time zone 'Asia/Kolkata';
    if st>now()+interval '30 minutes' and _free_table(p_party,st,st+interval '90 minutes') is not null then
      res:=res||to_jsonb(to_char(t,'HH24:MI')); end if;
    t:=t+interval '30 minutes';
  end loop;
  return res;
end $$;

create or replace function create_booking(p_name text, p_phone text, p_party int, p_date date, p_time text, p_note text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare st timestamptz; tn int; b bookings; ph text:=regexp_replace(p_phone,'\D','','g');
begin
  if length(trim(coalesce(p_name,'')))<2 then raise exception 'NAME: enter your name'; end if;
  if length(ph)<10 then raise exception 'PHONE: enter a valid mobile number'; end if;
  if p_party<1 or p_party>40 then raise exception 'PARTY'; end if;
  st:=(p_date+p_time::time) at time zone 'Asia/Kolkata';
  if st<=now()+interval '30 minutes' then raise exception 'PAST: pick a later time'; end if;
  if st>now()+interval '30 days' then raise exception 'FAR: bookings open only 30 days ahead'; end if;
  if (select count(*) from bookings where phone=ph and status='confirmed' and slot_start>now())>=3 then raise exception 'LIMIT: 3 active bookings per number'; end if;
  perform pg_advisory_xact_lock(7999);
  tn:=_free_table(p_party,st,st+interval '90 minutes');
  if tn is null then raise exception 'FULL: no table free at that time, pick another time'; end if;
  insert into bookings(name,phone,party,slot_start,slot_end,table_no,note)
    values(left(trim(p_name),60),ph,p_party,st,st+interval '90 minutes',tn,left(p_note,200)) returning * into b;
  return jsonb_build_object('code',b.code,'table',b.table_no,'start',b.slot_start);
end $$;

create or replace function cancel_booking(p_code text, p_phone text) returns jsonb
language plpgsql security definer set search_path=public as $$
begin
  update bookings set status='cancelled' where code=upper(p_code) and phone=regexp_replace(p_phone,'\D','','g') and status='confirmed';
  if not found then raise exception 'NOT_FOUND: no active booking with this code and number'; end if;
  return '{"ok":true}'::jsonb;
end $$;

-- ---------- staff (PIN) ----------
create or replace function staff_login(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
begin return jsonb_build_object('role',_auth(p_pin,'kitchen')); end $$;

create or replace function board(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
declare r text:=_auth(p_pin,'kitchen');
begin
  return jsonb_build_object('now',now(),
   'orders',(select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'table',o.table_no,'status',o.status,'note',o.note,'placed_at',o.placed_at,
        'cooking_at',o.cooking_at,'ready_at',o.ready_at,
        'items',(select jsonb_agg(jsonb_build_object('name',i.name,'portion',i.portion,'qty',i.qty) order by i.id) from order_items i where i.order_id=o.id)
      ) order by o.id),'[]'::jsonb) from orders o where o.status in ('new','cooking','ready')),
   'calls',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'table',table_no,'kind',kind,'at',created_at) order by id),'[]'::jsonb) from calls where resolved_at is null),
   'tables',(select coalesce(jsonb_agg(jsonb_build_object('no',t.no,'seats',t.seats,'active',t.active,'session',s.id,
        'total',(select coalesce(sum(i.qty*i.unit_price),0) from orders o join order_items i on i.order_id=o.id where o.session_id=s.id and o.status<>'cancelled'),
        'orders',(select count(*) from orders o where o.session_id=s.id and o.status<>'cancelled'),
        'booked',(select to_char(min(b.slot_start) at time zone 'Asia/Kolkata','HH24:MI') from bookings b where b.table_no=t.no and b.status='confirmed' and b.slot_start>now() and b.slot_start<now()+interval '3 hours')
      ) order by t.no),'[]'::jsonb) from dining_tables t left join sessions s on s.table_no=t.no and s.status='open'),
   'role',r);
end $$;

create or replace function set_order_status(p_pin text, p_order bigint, p_status text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare cur text;
begin
  perform _auth(p_pin,'kitchen');
  select status into cur from orders where id=p_order for update;
  if cur is null then raise exception 'NO_ORDER'; end if;
  if p_status not in ('cooking','ready','served','cancelled') then raise exception 'BAD_STATUS'; end if;
  if cur in ('served','cancelled') then raise exception 'ALREADY_%', upper(cur); end if;
  update orders set status=p_status,
    cooking_at=case when p_status='cooking' then now() else cooking_at end,
    ready_at=case when p_status='ready' then now() else ready_at end,
    served_at=case when p_status='served' then now() else served_at end where id=p_order;
  return '{"ok":true}'::jsonb;
end $$;

create or replace function resolve_call(p_pin text, p_id bigint) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'kitchen'); update calls set resolved_at=now() where id=p_id; return '{"ok":true}'::jsonb; end $$;

create or replace function table_bill(p_pin text, p_table int) returns jsonb language plpgsql security definer set search_path=public as $$
declare s sessions;
begin
  perform _auth(p_pin,'kitchen');
  select * into s from sessions where table_no=p_table and status='open';
  if s.id is null then return jsonb_build_object('session',null); end if;
  return _session_json(s.id)||jsonb_build_object('session',s.id,'table',p_table,
    'pending',(select count(*) from orders where session_id=s.id and status in ('new','cooking')));
end $$;

create or replace function settle(p_pin text, p_session uuid, p_method text, p_discount int, p_phone text, p_redeem bool, p_force bool default false) returns jsonb
language plpgsql security definer set search_path=public as $$
declare s sessions; sub int; disc int:=greatest(coalesce(p_discount,0),0); used int:=0; earn int; ph text:=nullif(regexp_replace(coalesce(p_phone,''),'\D','','g'),''); tot int; c customers;
begin
  perform _auth(p_pin,'kitchen');
  if p_method not in ('cash','upi','card') then raise exception 'BAD_METHOD'; end if;
  select * into s from sessions where id=p_session for update;
  if s.id is null or s.status<>'open' then raise exception 'NOT_OPEN: this table bill is already closed'; end if;
  if exists(select 1 from orders where session_id=s.id and status in ('new','cooking')) and not coalesce(p_force,false) then
    raise exception 'PENDING: kitchen is still preparing some orders'; end if;
  select coalesce(sum(i.qty*i.unit_price),0) into sub from orders o join order_items i on i.order_id=o.id where o.session_id=s.id and o.status<>'cancelled';
  if sub=0 then raise exception 'EMPTY_BILL'; end if;
  if coalesce(p_redeem,false) and ph is not null then
    select * into c from customers where phone=ph;
    if c.phone is not null and c.points>=_set('redeem_points')::int then
      used:=_set('redeem_points')::int; disc:=disc+_set('redeem_value')::int; end if;
  end if;
  if disc>sub then disc:=sub; end if;
  tot:=sub-disc;
  earn:=case when ph is null then 0 else (tot/100)*_set('points_per_100')::int end;
  update sessions set status='paid',paid_at=now(),subtotal=sub,discount=disc,total=tot,pay_method=p_method,customer_phone=ph,points_earned=earn,points_used=used where id=s.id;
  update orders set status='served',served_at=coalesce(served_at,now()) where session_id=s.id and status in ('ready','new','cooking');
  update calls set resolved_at=now() where table_no=s.table_no and resolved_at is null;
  if ph is not null then
    insert into customers(phone,points,visits,spent) values(ph,earn-used,1,tot)
    on conflict(phone) do update set points=customers.points+earn-used,visits=customers.visits+1,spent=customers.spent+tot,updated_at=now();
  end if;
  return jsonb_build_object('session',s.id,'key',s.receipt_key,'subtotal',sub,'discount',disc,'total',tot,'earned',earn,'used',used);
end $$;

-- owner only
create or replace function dashboard(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
declare d0 timestamptz:=date_trunc('day',now() at time zone 'Asia/Kolkata') at time zone 'Asia/Kolkata';
begin
  perform _auth(p_pin,'owner');
  return jsonb_build_object(
   'sales',(select coalesce(sum(total),0) from sessions where status='paid' and paid_at>=d0),
   'bills',(select count(*) from sessions where status='paid' and paid_at>=d0),
   'avg',(select coalesce(round(avg(total)),0) from sessions where status='paid' and paid_at>=d0),
   'orders',(select count(*) from orders where placed_at>=d0 and status<>'cancelled'),
   'busy',(select count(*) from sessions where status='open'),
   'tables',(select count(*) from dining_tables where active),
   'pay',(select coalesce(jsonb_object_agg(pay_method,amt),'{}'::jsonb) from (select pay_method,sum(total) amt from sessions where status='paid' and paid_at>=d0 group by 1) x),
   'top',(select coalesce(jsonb_agg(jsonb_build_object('name',name,'qty',q)),'[]'::jsonb) from (select i.name,sum(i.qty) q from order_items i join orders o on o.id=i.order_id where o.placed_at>now()-interval '7 days' and o.status<>'cancelled' group by 1 order by 2 desc limit 6) x),
   'week',(select coalesce(jsonb_agg(jsonb_build_object('d',to_char(g,'DD Mon'),'v',coalesce((select sum(total) from sessions where status='paid' and (paid_at at time zone 'Asia/Kolkata')::date=g::date),0)) order by g),'[]'::jsonb)
      from generate_series((now() at time zone 'Asia/Kolkata')::date-6,(now() at time zone 'Asia/Kolkata')::date,interval '1 day') g),
   'customers',(select count(*) from customers),
   'bookings',(select count(*) from bookings where status='confirmed' and slot_start>now()));
end $$;

create or replace function admin_menu(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'name_hi',name_hi,'category',category,'veg',veg,'half',half_price,'full',full_price,
    'desc',description,'available',available,'deal',is_deal,'allergens',allergens,'ver',photo_ver,'has_photo',(photo is not null),'sample',sample,'sort',sort) order by sort,id),'[]'::jsonb) from menu_items);
end $$;

create or replace function upsert_item(p_pin text, p_item jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
declare i int:=nullif(p_item->>'id','')::int; nm text:=trim(coalesce(p_item->>'name','')); fp int:=(p_item->>'full')::int; hp int:=nullif(p_item->>'half','')::int;
begin
  perform _auth(p_pin,'owner');
  if length(nm)<2 then raise exception 'NAME: item name is needed'; end if;
  if fp is null or fp<0 then raise exception 'PRICE: full price is needed'; end if;
  if hp is not null and hp>fp then raise exception 'PRICE: half price cannot be more than full'; end if;
  if i is null then
    insert into menu_items(name,name_hi,category,veg,half_price,full_price,description,available,is_deal,allergens,sort)
    values(nm,nullif(p_item->>'name_hi',''),coalesce(p_item->>'category','Veg'),coalesce((p_item->>'veg')::bool,true),hp,fp,p_item->>'desc',
      coalesce((p_item->>'available')::bool,true),coalesce((p_item->>'deal')::bool,false),
      coalesce(array(select jsonb_array_elements_text(p_item->'allergens')),'{}'),coalesce((select max(sort)+1 from menu_items),1)) returning id into i;
  else
    update menu_items set name=nm,name_hi=nullif(p_item->>'name_hi',''),category=coalesce(p_item->>'category',category),veg=coalesce((p_item->>'veg')::bool,veg),
      half_price=hp,full_price=fp,description=p_item->>'desc',available=coalesce((p_item->>'available')::bool,available),is_deal=coalesce((p_item->>'deal')::bool,is_deal),
      allergens=coalesce(array(select jsonb_array_elements_text(p_item->'allergens')),allergens),sample=false where id=i;
  end if;
  return jsonb_build_object('id',i);
end $$;

create or replace function set_photo(p_pin text, p_id int, p_photo text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  if p_photo is not null and (left(p_photo,11)<>'data:image/' or length(p_photo)>400000) then raise exception 'PHOTO: image too big or not an image'; end if;
  update menu_items set photo=p_photo,photo_ver=photo_ver+1,sample=false where id=p_id; return '{"ok":true}'::jsonb; end $$;

create or replace function set_available(p_pin text, p_id int, p_av bool) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'kitchen'); update menu_items set available=p_av where id=p_id; return '{"ok":true}'::jsonb; end $$;

create or replace function delete_item(p_pin text, p_id int) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner'); delete from menu_items where id=p_id; return '{"ok":true}'::jsonb; end $$;

create or replace function get_settings(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  return (select jsonb_object_agg(key,value) from settings where key not like 'pin_%'); end $$;

create or replace function set_settings(p_pin text, p_vals jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
declare k text;
begin perform _auth(p_pin,'owner');
  for k in select jsonb_object_keys(p_vals) loop
    if k in ('name','tagline','phone','address','open_time','close_time','maps_url','wifi_name','wifi_pass','upi_id','points_per_100','redeem_points','redeem_value') then
      insert into settings(key,value) values(k,p_vals->>k) on conflict(key) do update set value=excluded.value; end if;
  end loop; return '{"ok":true}'::jsonb; end $$;

create or replace function admin_tables(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  return (select coalesce(jsonb_agg(jsonb_build_object('no',no,'seats',seats,'token',token,'active',active) order by no),'[]'::jsonb) from dining_tables); end $$;

create or replace function set_table(p_pin text, p_no int, p_seats int, p_active bool) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  if p_no<1 or p_no>200 then raise exception 'TABLE_NO'; end if;
  insert into dining_tables(no,seats,active) values(p_no,greatest(p_seats,1),coalesce(p_active,true))
  on conflict(no) do update set seats=greatest(p_seats,1),active=coalesce(p_active,true);
  return '{"ok":true}'::jsonb; end $$;

create or replace function regen_token(p_pin text, p_no int) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner'); update dining_tables set token=encode(gen_random_bytes(9),'hex') where no=p_no; return '{"ok":true}'::jsonb; end $$;

create or replace function admin_bookings(p_pin text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'kitchen');
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'code',code,'name',name,'phone',phone,'party',party,'table',table_no,'status',status,'note',note,
    'start',slot_start) order by slot_start),'[]'::jsonb) from bookings where slot_start>now()-interval '12 hours' and slot_start<now()+interval '30 days'); end $$;

create or replace function set_booking_status(p_pin text, p_id bigint, p_status text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'kitchen');
  if p_status not in ('confirmed','seated','cancelled','no_show') then raise exception 'BAD_STATUS'; end if;
  update bookings set status=p_status where id=p_id; return '{"ok":true}'::jsonb; end $$;

create or replace function change_pin(p_pin text, p_role text, p_new text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform _auth(p_pin,'owner');
  if p_new !~ '^\d{4,8}$' then raise exception 'PIN: use 4 to 8 digits'; end if;
  if p_role not in ('owner','kitchen') then raise exception 'ROLE'; end if;
  update settings set value=crypt(p_new,gen_salt('bf')) where key='pin_'||p_role; return '{"ok":true}'::jsonb; end $$;

-- ---------- grants ----------
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function get_public(), get_menu(), get_photos(int[]), table_state(int,text), place_order(int,text,jsonb,text,text),
  cancel_order(int,text,bigint), call_staff(int,text,text), receipt(uuid,text), my_receipt(int,text), reward_lookup(text),
  booking_times(date,int), create_booking(text,text,int,date,text,text), cancel_booking(text,text),
  staff_login(text), board(text), set_order_status(text,bigint,text), resolve_call(text,bigint), table_bill(text,int),
  settle(text,uuid,text,int,text,bool,bool), dashboard(text), admin_menu(text), upsert_item(text,jsonb), set_photo(text,int,text),
  set_available(text,int,bool), delete_item(text,int), get_settings(text), set_settings(text,jsonb), admin_tables(text),
  set_table(text,int,int,bool), regen_token(text,int), admin_bookings(text), set_booking_status(text,bigint,text), change_pin(text,text,text)
  to anon, authenticated;

-- pgcrypto lives in the "extensions" schema on Supabase
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prosecdef loop
    execute format('alter function %s set search_path=public,extensions', f.sig);
  end loop; end $$;
