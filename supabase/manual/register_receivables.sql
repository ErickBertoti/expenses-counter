-- Execute somente após a migration, se aplicada manualmente pelo SQL Editor.
insert into supabase_migrations.schema_migrations (version, statements, name)
values ('20261221190000', array[]::text[], 'receivables')
on conflict (version) do nothing;
