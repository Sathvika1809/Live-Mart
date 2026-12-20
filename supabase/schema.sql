-- Live MART Supabase Database Schema
-- Paste this entire script into Supabase Dashboard -> SQL Editor -> New query -> Run

create extension if not exists "pgcrypto";

-- 1. users
create table if not exists public.users (
  id uuid primary key default gen_random_uuid(),
  auth_id uuid unique references auth.users(id) on delete cascade,
  name text not null,
  email text not null,
  role text not null check (role in ('customer', 'retailer', 'wholesaler', 'delivery_partner')),
  phone text,
  location text,
  address text,
  profile_image text,
  business_name text,
  gst_number text,
  license_number text,
  vehicle_type text,
  vehicle_number text,
  is_deleted boolean default false,
  deleted_at timestamptz,
  created_at timestamptz default now()
);

-- 2. retailers
create table if not exists public.retailers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text unique not null,
  phone text default '',
  address text default '',
  rating numeric default 0,
  total_orders integer default 0,
  total_spent numeric default 0,
  status text default 'active',
  created_at timestamptz default now()
);

-- 3. delivery_partners
create table if not exists public.delivery_partners (
  id uuid primary key default gen_random_uuid(),
  auth_id uuid unique references auth.users(id) on delete cascade,
  name text not null,
  phone text,
  vehicle_type text,
  is_available boolean default true,
  created_at timestamptz default now()
);

-- 4. products
create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null,
  price numeric not null default 0,
  stock integer not null default 0,
  description text,
  image_url text,
  retailer_id uuid,
  wholesaler_id uuid,
  cost_price numeric,
  retailer_price numeric,
  availability_date date,
  region text,
  is_deleted boolean default false,
  deleted_at timestamptz,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- 5. orders
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number text unique,
  customer_id uuid not null,
  customer_name text,
  customer_phone text,
  phone text,
  total_price numeric not null default 0,
  discount_amount numeric default 0,
  status text default 'pending',
  delivery_status text default 'pending',
  payment_method text,
  payment_status text default 'pending',
  stripe_payment_intent_id text,
  delivery_address text,
  delivery_lat numeric,
  delivery_lng numeric,
  estimated_delivery text,
  delivery_partner_id uuid references public.delivery_partners(id) on delete set null,
  created_at timestamptz default now()
);

-- 6. order_items
create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text,
  quantity integer not null default 1,
  price numeric not null default 0,
  created_at timestamptz default now()
);

-- 7. retailer_orders (wholesaler -> retailer bulk transactions)
create table if not exists public.retailer_orders (
  id uuid primary key default gen_random_uuid(),
  retailer_id uuid not null,
  retailer_name text,
  wholesaler_id uuid not null,
  items jsonb not null default '[]'::jsonb,
  total_amount numeric not null default 0,
  status text default 'completed',
  created_at timestamptz default now()
);

-- 8. delivery_tracking
create table if not exists public.delivery_tracking (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  delivery_partner_id uuid not null references public.delivery_partners(id) on delete cascade,
  latitude numeric not null,
  longitude numeric not null,
  status text,
  created_at timestamptz default now()
);

-- 9. reviews
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  user_id uuid not null,
  user_name text,
  order_id uuid references public.orders(id) on delete set null,
  rating integer not null check (rating >= 1 and rating <= 5),
  review_text text,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  unique (product_id, user_id)
);

-- 10. queries (constraint names match queryService.ts joins)
create table if not exists public.queries (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null,
  retailer_id uuid,
  order_id uuid references public.orders(id) on delete set null,
  product_id uuid references public.products(id) on delete set null,
  subject text not null,
  message text not null,
  status text default 'open' check (status in ('open', 'in_progress', 'resolved', 'closed')),
  priority text default 'medium' check (priority in ('low', 'medium', 'high')),
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  constraint queries_customer_id_fkey foreign key (customer_id) references public.users(id) on delete cascade,
  constraint queries_retailer_id_fkey foreign key (retailer_id) references public.users(id) on delete set null
);

-- 11. query_responses
create table if not exists public.query_responses (
  id uuid primary key default gen_random_uuid(),
  query_id uuid not null references public.queries(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  message text not null,
  created_at timestamptz default now()
);

-- RPC: get_retailer_earnings
create or replace function public.get_retailer_earnings(p_retailer_id uuid)
returns json
language sql
stable
as $$
  select json_build_object(
    'totalEarnings', coalesce(sum(case when o.delivery_status = 'delivered' then oi.price * oi.quantity else 0 end), 0),
    'pendingEarnings', coalesce(sum(case when o.delivery_status <> 'delivered' and o.delivery_status <> 'cancelled' then oi.price * oi.quantity else 0 end), 0),
    'totalOrders', count(distinct o.id)
  )
  from public.order_items oi
  join public.products p on p.id = oi.product_id
  join public.orders o on o.id = oi.order_id
  where p.retailer_id = p_retailer_id;
$$;

-- RPC: get_wholesaler_earnings
create or replace function public.get_wholesaler_earnings(p_wholesaler_id uuid)
returns json
language sql
stable
as $$
  select json_build_object(
    'totalEarnings', coalesce(sum(case when status = 'completed' then total_amount else 0 end), 0),
    'pendingEarnings', coalesce(sum(case when status <> 'completed' and status <> 'cancelled' then total_amount else 0 end), 0),
    'totalOrders', count(*)
  )
  from public.retailer_orders
  where wholesaler_id = p_wholesaler_id;
$$;

-- Storage bucket for profile avatars
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

-- Dev storage policies for avatars bucket
drop policy if exists "Avatar public read" on storage.objects;
create policy "Avatar public read"
  on storage.objects for select
  using (bucket_id = 'avatars');

drop policy if exists "Avatar authenticated upload" on storage.objects;
create policy "Avatar authenticated upload"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'avatars');

drop policy if exists "Avatar authenticated update" on storage.objects;
create policy "Avatar authenticated update"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'avatars');

-- Realtime for orders (used in DeliveryPartnerDashboard)
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'orders'
  ) then
    alter publication supabase_realtime add table public.orders;
  end if;
end $$;

-- DEV ONLY: Disable RLS so local signup/testing works out of the box.
-- Before deploying to production, enable RLS and add strict per-user policies!
alter table public.users disable row level security;
alter table public.retailers disable row level security;
alter table public.delivery_partners disable row level security;
alter table public.products disable row level security;
alter table public.orders disable row level security;
alter table public.order_items disable row level security;
alter table public.retailer_orders disable row level security;
alter table public.delivery_tracking disable row level security;
alter table public.reviews disable row level security;
alter table public.queries disable row level security;
alter table public.query_responses disable row level security;

-- Explicit grants for anon and authenticated roles (required on newer Supabase projects)
grant usage on schema public to anon, authenticated;
grant all on all tables in schema public to anon, authenticated;
grant all on all sequences in schema public to anon, authenticated;
grant execute on all functions in schema public to anon, authenticated;
notify pgrst, 'reload schema';
