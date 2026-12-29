-- ShopKhata multi-user schema with strict per-user Row Level Security (RLS)
-- and private per-user bill-photos storage bucket.

-- 1. Tables
create table if not exists public.shop_profiles (
  id text not null default 'default',
  user_id uuid not null references auth.users(id) on delete cascade,
  shop_name text not null,
  owner_name text not null,
  mobile text not null,
  upi_id text not null default '',
  biometric_lock_enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.customers (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  phone text not null,
  credit_limit integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id)
);

create table if not exists public.transactions (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  customer_id text not null,
  type text not null check (type in ('gave', 'got')),
  amount integer not null check (amount > 0),
  description text not null default '',
  payment_mode text not null default 'cash',
  due_date text,
  bill_photo_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, id),
  foreign key (user_id, customer_id)
    references public.customers (user_id, id)
    on delete cascade
);

-- 2. Indexes for incremental delta sync and lookups
create index if not exists idx_shop_profiles_user_updated
  on public.shop_profiles (user_id, updated_at);

create index if not exists idx_customers_user_updated
  on public.customers (user_id, updated_at);

create index if not exists idx_transactions_user_updated
  on public.transactions (user_id, updated_at);

create index if not exists idx_transactions_user_customer
  on public.transactions (user_id, customer_id);

-- 3. Enable RLS and enforce strict per-user isolation
alter table public.shop_profiles enable row level security;
alter table public.customers enable row level security;
alter table public.transactions enable row level security;

drop policy if exists "shop_profiles_user_isolation" on public.shop_profiles;
create policy "shop_profiles_user_isolation"
  on public.shop_profiles
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "customers_user_isolation" on public.customers;
create policy "customers_user_isolation"
  on public.customers
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "transactions_user_isolation" on public.transactions;
create policy "transactions_user_isolation"
  on public.transactions
  for all
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- 4. Private Storage Bucket for bill photos with per-user folder RLS
insert into storage.buckets (id, name, public)
values ('bill-photos', 'bill-photos', false)
on conflict (id) do nothing;

drop policy if exists "bill_photos_select_own" on storage.objects;
create policy "bill_photos_select_own"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'bill-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "bill_photos_insert_own" on storage.objects;
create policy "bill_photos_insert_own"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'bill-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "bill_photos_update_own" on storage.objects;
create policy "bill_photos_update_own"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'bill-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'bill-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "bill_photos_delete_own" on storage.objects;
create policy "bill_photos_delete_own"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'bill-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
