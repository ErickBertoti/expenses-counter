-- Civil time in America/Sao_Paulo. A balance is an observation, never a cash flow.
create table public.account_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('balance','income','expense','payment')),
  occurred_at timestamp(3) without time zone not null,
  included boolean not null default false,
  amount_cents integer not null check (kind = 'balance' or amount_cents > 0),
  description text,
  category text,
  card_id uuid,
  invoice_month date,
  settles boolean not null default false,
  created_at timestamptz not null default now(),
  foreign key (card_id,user_id) references public.cards(id,user_id) on delete no action,
  check (kind <> 'balance' or not included),
  check (
    (kind in ('income','expense') and description is not null and length(btrim(description)) between 1 and 160
      and category is not null and category in ('Alimentação','Mercado','Transporte','Casa','Saúde','Lazer','Salário','Outros'))
    or (kind in ('balance','payment') and description is null and category is null)
  ),
  check (
    (kind = 'payment' and card_id is not null and invoice_month is not null and extract(day from invoice_month) = 1)
    or (kind <> 'payment' and card_id is null and invoice_month is null and not settles)
  )
);
create unique index account_balance_time on public.account_entries(user_id, occurred_at) where kind = 'balance';
create index account_history on public.account_entries(user_id, occurred_at, id);
create index account_payments on public.account_entries(user_id, card_id, invoice_month) where card_id is not null;

create table public.spending_limits (
  user_id uuid not null references auth.users(id) on delete cascade,
  month date not null check (extract(day from month) = 1),
  amount_cents integer not null check (amount_cents >= 0),
  primary key (user_id, month)
);

alter table public.account_entries enable row level security;
alter table public.spending_limits enable row level security;
create policy own_entries on public.account_entries for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy own_limits on public.spending_limits for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
revoke all on public.account_entries, public.spending_limits from public, anon;
grant select, insert, update, delete on public.account_entries, public.spending_limits to authenticated;
