-- What other people owe: their part of an expense or card purchase, or a debt on its own.
alter table public.account_entries
  add constraint account_entries_id_user_id_unique unique (id, user_id);
alter table public.purchases
  add constraint purchases_id_user_id_unique unique (id, user_id);

create table public.receivables (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  person text not null check (length(btrim(person)) between 1 and 80),
  amount_cents integer not null check (amount_cents > 0),
  entry_id uuid,
  purchase_id uuid,
  description text check (length(btrim(description)) between 1 and 160),
  since date,
  created_at timestamptz not null default now(),
  constraint receivables_id_user_id_unique unique (id, user_id),
  constraint receivables_entry_fk foreign key (entry_id, user_id)
    references public.account_entries(id, user_id) on delete cascade,
  constraint receivables_purchase_fk foreign key (purchase_id, user_id)
    references public.purchases(id, user_id) on delete cascade,
  -- Split parts take their description and date from the expense or purchase.
  constraint receivables_one_source check (
    num_nonnulls(entry_id, purchase_id, description) = 1
    and (description is null) = (since is null)
  )
);
create index receivables_user on public.receivables(user_id);
create index receivables_entry on public.receivables(entry_id) where entry_id is not null;
create index receivables_purchase on public.receivables(purchase_id) where purchase_id is not null;

-- Money received is an income linked to the debt. NO ACTION keeps a debt, and the
-- expense it came from, from being deleted while money received for it is on record.
alter table public.account_entries
  add column receivable_id uuid,
  add constraint account_entries_receivable_fk foreign key (receivable_id, user_id)
    references public.receivables(id, user_id) on delete no action,
  add constraint account_entries_receipt_is_income
    check (receivable_id is null or kind = 'income');
create index account_receipts on public.account_entries(receivable_id)
  where receivable_id is not null;

alter table public.receivables enable row level security;
create policy own_receivables on public.receivables for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
revoke all on public.receivables from public, anon;
grant select, insert, update, delete on public.receivables to authenticated;

-- The functions below run with the caller's own permissions, so row level security
-- still applies. They exist to save an expense and its split in one transaction.
create function public.replace_split(
  p_entry uuid, p_purchase uuid, p_total integer, p_parts jsonb
) returns void language plpgsql security invoker set search_path = '' as $$
declare
  kept integer;
begin
  if (select coalesce(sum(x.amount_cents), 0)
      from jsonb_to_recordset(p_parts) as x(amount_cents bigint)) > p_total then
    raise exception 'split exceeds total' using errcode = 'check_violation';
  end if;

  delete from public.receivables r
  where (r.entry_id = p_entry or r.purchase_id = p_purchase)
    and not exists (
      select from jsonb_to_recordset(p_parts) as x(id uuid) where x.id = r.id
    );

  update public.receivables r
  set person = btrim(x.person), amount_cents = x.amount_cents
  from jsonb_to_recordset(p_parts) as x(id uuid, person text, amount_cents integer)
  where r.id = x.id and (r.entry_id = p_entry or r.purchase_id = p_purchase);
  get diagnostics kept = row_count;
  -- A part that no longer exists must not vanish silently.
  if kept <> (select count(x.id) from jsonb_to_recordset(p_parts) as x(id uuid)) then
    raise exception 'stale split' using errcode = 'no_data_found';
  end if;

  insert into public.receivables (user_id, person, amount_cents, entry_id, purchase_id)
  select (select auth.uid()), btrim(x.person), x.amount_cents, p_entry, p_purchase
  from jsonb_to_recordset(p_parts) as x(id uuid, person text, amount_cents integer)
  where x.id is null;
end;
$$;

create function public.save_entry(
  p_id uuid, p_kind text, p_occurred_at timestamp, p_included boolean,
  p_amount_cents integer, p_description text, p_category text, p_parts jsonb
) returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  saved uuid;
begin
  if p_kind not in ('expense', 'income')
    or (p_kind = 'income' and jsonb_array_length(p_parts) > 0) then
    raise exception 'invalid kind' using errcode = 'check_violation';
  end if;
  if p_id is null then
    insert into public.account_entries
      (user_id, kind, occurred_at, included, amount_cents, description, category)
    values ((select auth.uid()), p_kind, p_occurred_at, p_included, p_amount_cents,
      p_description, p_category)
    returning id into saved;
  else
    update public.account_entries
    set kind = p_kind, occurred_at = p_occurred_at, included = p_included,
      amount_cents = p_amount_cents, description = p_description, category = p_category
    where id = p_id and kind in ('expense', 'income') and receivable_id is null
    returning id into strict saved;
  end if;
  perform public.replace_split(saved, null, p_amount_cents, p_parts);
  return saved;
end;
$$;

create function public.save_purchase(
  p_id uuid, p_card_id uuid, p_description text, p_purchase_date date,
  p_first_installment_month date, p_installment_count integer,
  p_total_amount_cents integer, p_notes text, p_parts jsonb
) returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  saved uuid;
begin
  if p_id is null then
    insert into public.purchases (user_id, card_id, description, purchase_date,
      first_installment_month, installment_count, total_amount_cents, notes)
    values ((select auth.uid()), p_card_id, p_description, p_purchase_date,
      p_first_installment_month, p_installment_count, p_total_amount_cents, p_notes)
    returning id into saved;
  else
    update public.purchases
    set card_id = p_card_id, description = p_description, purchase_date = p_purchase_date,
      first_installment_month = p_first_installment_month,
      installment_count = p_installment_count,
      total_amount_cents = p_total_amount_cents, notes = p_notes
    where id = p_id
    returning id into strict saved;
  end if;
  perform public.replace_split(null, saved, p_total_amount_cents, p_parts);
  return saved;
end;
$$;

revoke execute on function public.replace_split(uuid, uuid, integer, jsonb),
  public.save_entry(uuid, text, timestamp, boolean, integer, text, text, jsonb),
  public.save_purchase(uuid, uuid, text, date, date, integer, integer, text, jsonb)
  from public, anon;
grant execute on function public.replace_split(uuid, uuid, integer, jsonb),
  public.save_entry(uuid, text, timestamp, boolean, integer, text, text, jsonb),
  public.save_purchase(uuid, uuid, text, date, date, integer, integer, text, jsonb)
  to authenticated;
