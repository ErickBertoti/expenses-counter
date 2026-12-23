-- Photos of an expense or card purchase, such as a store receipt.
-- The file is <user id>/<photo id>.jpg in the private bucket below.
create table public.photos (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_id uuid,
  purchase_id uuid,
  created_at timestamptz not null default now(),
  constraint photos_entry_fk foreign key (entry_id, user_id)
    references public.account_entries(id, user_id) on delete cascade,
  constraint photos_purchase_fk foreign key (purchase_id, user_id)
    references public.purchases(id, user_id) on delete cascade,
  constraint photos_one_source check (num_nonnulls(entry_id, purchase_id) = 1)
);
create index photos_user on public.photos(user_id);
create index photos_entry on public.photos(entry_id) where entry_id is not null;
create index photos_purchase on public.photos(purchase_id) where purchase_id is not null;

alter table public.photos enable row level security;
create policy own_photos on public.photos for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
revoke all on public.photos from public, anon;
grant select, insert, update, delete on public.photos to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', false, 5242880, array['image/jpeg']);

-- Each person only reaches the folder named after their own id.
create policy own_photo_files_select on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy own_photo_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy own_photo_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Only what changed is sent, so a form opened before another device added a photo
-- does not remove it.
create function public.change_photos(
  p_entry uuid, p_purchase uuid, p_added uuid[], p_removed uuid[]
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  delete from public.photos p
  where p.id = any(p_removed) and (p.entry_id = p_entry or p.purchase_id = p_purchase);

  -- One millisecond apart, to keep the order they were added in.
  insert into public.photos (id, user_id, entry_id, purchase_id, created_at)
  select x.id, (select auth.uid()), p_entry, p_purchase, now() + x.n * interval '1 millisecond'
  from unnest(p_added) with ordinality as x(id, n);
end;
$$;

-- The site keeps calling the versions without photos, which leave them as they are.
create function public.save_entry(
  p_id uuid, p_kind text, p_occurred_at timestamp, p_included boolean,
  p_amount_cents integer, p_description text, p_category text, p_parts jsonb,
  p_added_photos uuid[], p_removed_photos uuid[]
) returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  saved uuid := public.save_entry(p_id, p_kind, p_occurred_at, p_included, p_amount_cents,
    p_description, p_category, p_parts);
begin
  perform public.change_photos(saved, null, p_added_photos, p_removed_photos);
  return saved;
end;
$$;

create function public.save_purchase(
  p_id uuid, p_card_id uuid, p_description text, p_purchase_date date,
  p_first_installment_month date, p_installment_count integer,
  p_total_amount_cents integer, p_notes text, p_parts jsonb,
  p_added_photos uuid[], p_removed_photos uuid[]
) returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  saved uuid := public.save_purchase(p_id, p_card_id, p_description, p_purchase_date,
    p_first_installment_month, p_installment_count, p_total_amount_cents, p_notes, p_parts);
begin
  perform public.change_photos(null, saved, p_added_photos, p_removed_photos);
  return saved;
end;
$$;

revoke execute on function public.change_photos(uuid, uuid, uuid[], uuid[]),
  public.save_entry(uuid, text, timestamp, boolean, integer, text, text, jsonb, uuid[], uuid[]),
  public.save_purchase(uuid, uuid, text, date, date, integer, integer, text, jsonb, uuid[], uuid[])
  from public, anon;
grant execute on function public.change_photos(uuid, uuid, uuid[], uuid[]),
  public.save_entry(uuid, text, timestamp, boolean, integer, text, text, jsonb, uuid[], uuid[]),
  public.save_purchase(uuid, uuid, text, date, date, integer, integer, text, jsonb, uuid[], uuid[])
  to authenticated;
