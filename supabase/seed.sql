-- Dados fictícios para o Supabase local. Nunca rode em produção.
-- Login: teste@example.com / senha-de-teste
-- As datas acompanham o dia de hoje em São Paulo.
create temporary table hoje as
select
  (now() at time zone 'America/Sao_Paulo')::date as dia,
  date_trunc('month', now() at time zone 'America/Sao_Paulo')::date as mes,
  (now() at time zone 'America/Sao_Paulo')::timestamp(3) as agora;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change
) values (
  '00000000-0000-0000-0000-000000000000', '11111111-1111-4111-8111-111111111111',
  'authenticated', 'authenticated', 'teste@example.com',
  extensions.crypt('senha-de-teste', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', ''
);
insert into auth.identities (id, user_id, provider_id, provider, identity_data,
  last_sign_in_at, created_at, updated_at)
values (gen_random_uuid(), '11111111-1111-4111-8111-111111111111',
  '11111111-1111-4111-8111-111111111111', 'email',
  '{"sub":"11111111-1111-4111-8111-111111111111","email":"teste@example.com"}',
  now(), now(), now());

-- O trigger de novo usuário já criou o cartão padrão.
update public.cards set id = 'c0000000-0000-4000-8000-000000000001',
  name = 'Cartão Azul', closing_day = 3, due_day = 10
where user_id = '11111111-1111-4111-8111-111111111111';
insert into public.cards (id, user_id, name, closing_day, due_day, is_archived)
select 'c0000000-0000-4000-8000-000000000002'::uuid, '11111111-1111-4111-8111-111111111111'::uuid,
  'Cartão Verde', null::smallint, extract(day from dia)::smallint, false from hoje
union all
select 'c0000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111',
  'Cartão Antigo', null, null, true from hoje;

insert into public.purchases (id, user_id, card_id, description, purchase_date,
  first_installment_month, installment_count, total_amount_cents, notes, is_disabled)
select ('b0000000-0000-4000-8000-00000000000' || n)::uuid,
  '11111111-1111-4111-8111-111111111111', ('c0000000-0000-4000-8000-00000000000' || card)::uuid,
  description, (mes + make_interval(months => start_offset))::date,
  (mes + make_interval(months => start_offset))::date, parcels, total, notes, disabled
from hoje, (values
  (1, 1, 'Notebook', -3, 10, 459990, 'Garantia de 2 anos', false),
  (2, 2, 'Geladeira', -1, 6, 320000, null, false),
  (3, 1, 'Jantar de aniversário', 0, 1, 24001, null, false),
  (4, 1, 'Tênis', -5, 3, 38990, null, false),
  (5, 2, 'Curso cancelado', -1, 4, 80000, null, true)
) as p(n, card, description, start_offset, parcels, total, notes, disabled);

insert into public.monthly_expenses (user_id, card_id, description, amount_cents,
  start_month, end_month, is_disabled)
select '11111111-1111-4111-8111-111111111111', ('c0000000-0000-4000-8000-00000000000' || card)::uuid,
  description, amount, (mes + make_interval(months => start_offset))::date,
  (mes + make_interval(months => end_offset))::date, disabled
from hoje, (values
  (1, 'Streaming', 3990, -8, null::integer, false),
  (2, 'Academia', 11990, -4, null, false),
  (1, 'Seguro viagem', 5500, -6, -2, false),
  (2, 'Revista', 1990, -6, null, true)
) as m(card, description, amount, start_offset, end_offset, disabled);

insert into public.spending_limits (user_id, month, amount_cents)
select '11111111-1111-4111-8111-111111111111', (mes - interval '1 month')::date, 120000 from hoje;

-- Dois saldos, com uma diferença sem explicação entre eles.
insert into public.account_entries (id, user_id, kind, occurred_at, included, amount_cents,
  description, category, card_id, invoice_month, settles)
select ('a0000000-0000-4000-8000-0000000000' || n)::uuid, '11111111-1111-4111-8111-111111111111',
  kind, agora - age::interval, included, amount, description, category,
  ('c0000000-0000-4000-8000-00000000000' || card)::uuid,
  case when card is not null then mes end, false
from hoje, (values
  ('01', 'balance', '6 days', false, 250000, null, null, null::integer),
  ('02', 'income', '5 days', false, 300000, 'Freela', 'Salário', null),
  ('03', 'expense', '4 days', false, 18750, 'Compras da semana', 'Mercado', null),
  ('04', 'expense', '1 day', true, 6400, 'Farmácia', 'Saúde', null),
  ('05', 'balance', '1 day', false, 512000, null, null, null),
  ('06', 'expense', '20 hours', false, 12000, 'Pizza com amigos', 'Alimentação', null),
  ('07', 'expense', '3 hours', false, 2350, 'Aplicativo de transporte', 'Transporte', null),
  ('08', 'payment', '2 hours', false, 20000, null, null, 1)
) as e(n, kind, age, included, amount, description, category, card);

insert into public.receivables (id, user_id, person, amount_cents, entry_id, purchase_id,
  description, since)
select ('d0000000-0000-4000-8000-00000000000' || n)::uuid,
  '11111111-1111-4111-8111-111111111111', person, amount, entry::uuid, purchase::uuid,
  description, case when description is not null then dia - 12 end
from hoje, (values
  (1, 'Bia', 4000, 'a0000000-0000-4000-8000-000000000006', null, null),
  (2, 'Caio', 4000, 'a0000000-0000-4000-8000-000000000006', null, null),
  (3, 'Bia', 12000, null, 'b0000000-0000-4000-8000-000000000003', null),
  (4, 'Dora', 7500, null, null, 'Ingresso do show')
) as r(n, person, amount, entry, purchase, description);

insert into public.account_entries (user_id, kind, occurred_at, amount_cents, description,
  category, receivable_id)
select '11111111-1111-4111-8111-111111111111', 'income', agora - interval '1 hour', 1500,
  'Caio · Pizza com amigos', 'Outros', 'd0000000-0000-4000-8000-000000000002' from hoje;

drop table hoje;
