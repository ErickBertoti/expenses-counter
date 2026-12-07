-- Card management: billing schedule, archiving and safer deletes.

alter table public.cards
  add column if not exists closing_day smallint,
  add column if not exists due_day smallint,
  add column if not exists is_archived boolean not null default false;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'cards_closing_day_range'
  ) then
    alter table public.cards
      add constraint cards_closing_day_range
        check (closing_day is null or closing_day between 1 and 31);
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'cards_due_day_range'
  ) then
    alter table public.cards
      add constraint cards_due_day_range
        check (due_day is null or due_day between 1 and 31);
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'cards_default_not_archived'
  ) then
    alter table public.cards
      add constraint cards_default_not_archived
        check (not (is_default and is_archived));
  end if;
end;
$$;

create unique index if not exists cards_user_name_unique_idx
  on public.cards (user_id, lower(btrim(name)));

-- Deleting a card must never delete the purchases or monthly expenses on it.
-- NO ACTION (checked at the end of the statement) still lets a user deletion
-- cascade to cards, purchases and monthly expenses in the same statement.
alter table public.purchases
  drop constraint if exists purchases_card_fk;

alter table public.purchases
  add constraint purchases_card_fk
    foreign key (card_id, user_id) references public.cards (id, user_id)
    on delete no action;

alter table public.monthly_expenses
  drop constraint if exists monthly_expenses_card_fk;

alter table public.monthly_expenses
  add constraint monthly_expenses_card_fk
    foreign key (card_id, user_id) references public.cards (id, user_id)
    on delete no action;
