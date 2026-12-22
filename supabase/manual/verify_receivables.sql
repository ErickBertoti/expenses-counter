-- Espere uma linha, com todas as colunas verdadeiras.
select
  (select relrowsecurity from pg_class
    where oid = to_regclass('public.receivables')) as rls,
  exists (select from pg_policies where schemaname = 'public' and tablename = 'receivables'
    and 'authenticated' = any(roles) and cmd = 'ALL'
    and qual is not null and with_check is not null) as politica,
  (select bool_and(has_table_privilege('authenticated', 'public.receivables', p))
      and not bool_or(has_table_privilege('anon', 'public.receivables', p))
    from unnest(array['select', 'insert', 'update', 'delete']) p) as permissoes,
  (select count(*) = 3 and bool_and(not prosecdef)
      and bool_and(has_function_privilege('authenticated', oid, 'execute'))
      and not bool_or(has_function_privilege('anon', oid, 'execute'))
    from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('replace_split', 'save_entry', 'save_purchase')) as funcoes,
  exists (select from pg_constraint
    where conname = 'account_entries_receivable_fk' and confdeltype = 'a') as recebimentos,
  exists (select from supabase_migrations.schema_migrations
    where version = '20261221190000') as registrada;
