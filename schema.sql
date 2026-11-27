-- =====================================================================
-- Harmonização · Gestão clínica  |  Schema Supabase
-- Cole no SQL Editor do Supabase e clique em RUN (pode rodar de novo sem problema).
-- Cada tabela guarda o registro completo em "data" (jsonb), então o app
-- continua igual e você ainda consegue consultar por paciente / data.
-- Segurança: RLS ligado; cada usuário só enxerga as próprias linhas.
-- =====================================================================

-- 1) Tabelas de dados clínicos --------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'patients','sessions','retornos','stock','appts','tx',
    'protocols','photos','evolutions','plans','budgets'
  ] loop
    execute format($f$
      create table if not exists public.%I (
        id          text        not null,
        user_id     uuid        not null default auth.uid()
                                references auth.users(id) on delete cascade,
        patient_id  text,
        data        jsonb       not null,
        created_at  timestamptz not null default now(),
        updated_at  timestamptz not null default now(),
        primary key (user_id, id)
      )$f$, t);

    execute format('create index if not exists %I on public.%I (user_id, patient_id)', t||'_pat_idx', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "dono" on public.%I', t);
    execute format($f$
      create policy "dono" on public.%I for all to authenticated
      using (user_id = (select auth.uid()))
      with check (user_id = (select auth.uid()))$f$, t);
  end loop;
end $$;

-- Índices úteis para rastreabilidade de lote e agenda
create index if not exists sessions_lote_idx on public.sessions (user_id, (data->>'lote'));
create index if not exists appts_date_idx    on public.appts    (user_id, (data->>'date'));
create index if not exists tx_date_idx       on public.tx       (user_id, (data->>'date'));

-- 2) Configurações da clínica (nome, modelos de mensagem, etc.) -----
create table if not exists public.cfg (
  user_id    uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.cfg enable row level security;
drop policy if exists "dono" on public.cfg;
create policy "dono" on public.cfg for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- 3) Bucket privado para fotos, radiografias e fichas ---------------
insert into storage.buckets (id, name, public)
values ('imagens', 'imagens', false)
on conflict (id) do nothing;

-- Cada usuário só acessa a própria pasta: <user_id>/<arquivo>
drop policy if exists "imagens_select" on storage.objects;
drop policy if exists "imagens_insert" on storage.objects;
drop policy if exists "imagens_update" on storage.objects;
drop policy if exists "imagens_delete" on storage.objects;

create policy "imagens_select" on storage.objects for select to authenticated
  using (bucket_id = 'imagens' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "imagens_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'imagens' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "imagens_update" on storage.objects for update to authenticated
  using (bucket_id = 'imagens' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "imagens_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'imagens' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- 4) Consulta de rastreabilidade (opcional, para usar no SQL Editor) -
-- select data->>'date' as data, data->>'patient_id' as paciente, data->>'product' as produto
-- from public.sessions where user_id = '<seu-uuid>' and data->>'lote' = 'A123' order by 1;
