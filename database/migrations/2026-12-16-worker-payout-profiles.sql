-- Savannah staging migration: worker payout preferences (M-Pesa or bank transfer)
create table if not exists public.worker_payout_profiles (
  id uuid primary key default gen_random_uuid(),
  worker_user_id uuid not null unique,
  preferred_method text not null check (preferred_method in ('mpesa','bank')),
  mpesa_phone text,
  bank_name text,
  account_name text,
  account_number text,
  branch_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint worker_payout_method_details_check check (
    (preferred_method = 'mpesa' and mpesa_phone is not null and bank_name is null and account_name is null and account_number is null and branch_code is null)
    or
    (preferred_method = 'bank' and mpesa_phone is null and bank_name is not null and account_name is not null and account_number is not null)
  ),
  constraint worker_payout_mpesa_phone_check check (
    mpesa_phone is null or mpesa_phone ~ '^(\\+254|254|0)7[0-9]{8}$'
  )
);
alter table public.worker_payout_profiles enable row level security;
create policy worker_payout_profiles_select_scope on public.worker_payout_profiles
for select to authenticated using (private.is_admin() or worker_user_id = auth.uid());
create policy worker_payout_profiles_worker_insert on public.worker_payout_profiles
for insert to authenticated with check (private.current_app_role() = 'annotator' and worker_user_id = auth.uid());
create policy worker_payout_profiles_worker_update on public.worker_payout_profiles
for update to authenticated using (worker_user_id = auth.uid() and private.current_app_role() = 'annotator')
with check (worker_user_id = auth.uid() and private.current_app_role() = 'annotator');

grant select, insert, update on public.worker_payout_profiles to authenticated;
