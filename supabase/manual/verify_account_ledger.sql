-- Espere duas linhas, com todas as colunas booleanas verdadeiras.
select t.nome,
  c.relrowsecurity as rls,
  exists (
    select from pg_policies p where p.schemaname = 'public' and p.tablename = t.nome
    and 'authenticated' = any(p.roles) and p.cmd = 'ALL'
    and p.qual is not null and p.with_check is not null
  ) as politica,
  (select count(*) = 4 from information_schema.role_table_grants g
    where g.table_schema = 'public' and g.table_name = t.nome
    and g.grantee = 'authenticated' and g.privilege_type in ('SELECT','INSERT','UPDATE','DELETE')
  ) as permissoes,
  exists (
    select from pg_constraint k where k.conrelid = to_regclass('public.account_entries')
    and k.confrelid = 'public.cards'::regclass and k.confdeltype = 'a'
    and pg_get_constraintdef(k.oid) like 'FOREIGN KEY (card_id, user_id)%'
  ) as fk_cartao,
  exists (select from supabase_migrations.schema_migrations
    where version = '20261221120000' and name = 'account_ledger') as registrada
from (values ('account_entries'), ('spending_limits')) t(nome)
left join pg_class c on c.oid = to_regclass('public.' || t.nome);
