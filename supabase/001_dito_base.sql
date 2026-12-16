-- =====================================================================
-- DitalApp-Gestion-Interna · 001 · Base: personas, administradores y Devoluciones
-- Se ejecuta UNA vez en Supabase › SQL Editor (proyecto compartido con las
-- plataformas de Luis). Todo lleva prefijo dito_ y no toca ninguna tabla,
-- función ni regla de las plataformas existentes.
--
-- El filtro por perfil se hace aquí (RLS), en el servidor: la página solo
-- recibe las filas que a esa persona le corresponde ver.
-- Los administradores NO van en este archivo (el repo es público): se
-- agregan a mano con el bloque del final, en el SQL Editor.
-- =====================================================================

-- ---------- Administradores (acceso total) ----------
create table if not exists public.dito_admins (
  email text primary key check (email = lower(email))
);
alter table public.dito_admins enable row level security;
-- Nadie la lee ni la escribe desde la página; solo las funciones de abajo.

create or replace function public.dito_es_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dito_admins a where a.email = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;

-- ---------- Personas (nombre visible de cada cuenta) ----------
create table if not exists public.dito_personas (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null,
  nombre text not null default '',
  actualizado timestamptz not null default now()
);
alter table public.dito_personas enable row level security;

drop policy if exists dito_personas_leer on public.dito_personas;
create policy dito_personas_leer on public.dito_personas
  for select to authenticated using (true);  -- solo nombre y correo corporativo, para mostrar quién hizo qué

drop policy if exists dito_personas_propia on public.dito_personas;
create policy dito_personas_propia on public.dito_personas
  for insert to authenticated with check (id = auth.uid() and email = lower(coalesce(auth.jwt() ->> 'email', '')));

drop policy if exists dito_personas_editar on public.dito_personas;
create policy dito_personas_editar on public.dito_personas
  for update to authenticated using (id = auth.uid() or public.dito_es_admin())
  with check (id = auth.uid() or public.dito_es_admin());

-- ---------- Devoluciones: equipo (perfil de cada persona en el módulo) ----------
create table if not exists public.dito_dev_equipo (
  id uuid primary key references auth.users (id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  perfil text generated always as (data ->> 'perfil') stored,
  local text generated always as (nullif(data ->> 'local', '')) stored,
  grupo text generated always as (nullif(data ->> 'grupo', '')) stored,
  actualizado timestamptz not null default now()
);
alter table public.dito_dev_equipo enable row level security;

drop policy if exists dito_dev_equipo_leer on public.dito_dev_equipo;
create policy dito_dev_equipo_leer on public.dito_dev_equipo
  for select to authenticated using (true);  -- la bandeja necesita saber quién cumple cada perfil

drop policy if exists dito_dev_equipo_admin on public.dito_dev_equipo;
create policy dito_dev_equipo_admin on public.dito_dev_equipo
  for all to authenticated using (public.dito_es_admin()) with check (public.dito_es_admin());

-- ---------- Devoluciones: casos ----------
create table if not exists public.dito_dev_casos (
  id text primary key,
  data jsonb not null,
  numero text generated always as (data ->> 'numero') stored,
  local text generated always as (data ->> 'local') stored,
  grupo text generated always as (data ->> 'grupo') stored,
  vendedor_uid text generated always as (nullif(data ->> 'vendedorUid', '')) stored,
  creado_por uuid not null default auth.uid(),
  creado timestamptz not null default now(),
  actualizado timestamptz not null default now()
);
create unique index if not exists dito_dev_casos_numero on public.dito_dev_casos (numero);
alter table public.dito_dev_casos enable row level security;

-- Qué casos ve cada persona (mismo criterio que el prototipo, ahora en el servidor).
create or replace function public.dito_dev_puede_ver(c public.dito_dev_casos)
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or exists (
    select 1 from public.dito_dev_equipo e
    where e.id = auth.uid() and (
      e.perfil in ('web','coord','calculo','aprob','nc','pago','gcom','ggen')
      or (e.perfil = 'jefe' and e.local is not null and c.local = e.local)
      or (e.perfil = 'gerente' and e.grupo is not null and c.grupo = e.grupo)
      or (e.perfil = 'vendedor' and (c.vendedor_uid = auth.uid()::text
            or (c.vendedor_uid is null and e.local is not null and c.local = e.local)))
    )
  );
$$;

-- Quién puede escribir (Gerencia General y "sin perfil" solo leen).
create or replace function public.dito_dev_puede_escribir()
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or exists (
    select 1 from public.dito_dev_equipo e
    where e.id = auth.uid() and e.perfil in ('vendedor','jefe','gerente','web','coord','calculo','aprob','nc','pago','gcom')
  );
$$;

drop policy if exists dito_dev_casos_leer on public.dito_dev_casos;
create policy dito_dev_casos_leer on public.dito_dev_casos
  for select to authenticated using (public.dito_dev_puede_ver(dito_dev_casos));

drop policy if exists dito_dev_casos_crear on public.dito_dev_casos;
create policy dito_dev_casos_crear on public.dito_dev_casos
  for insert to authenticated with check (public.dito_dev_puede_escribir() and creado_por = auth.uid());

drop policy if exists dito_dev_casos_editar on public.dito_dev_casos;
create policy dito_dev_casos_editar on public.dito_dev_casos
  for update to authenticated
  using (public.dito_dev_puede_escribir() and public.dito_dev_puede_ver(dito_dev_casos))
  with check (public.dito_dev_puede_escribir());

drop policy if exists dito_dev_casos_borrar on public.dito_dev_casos;
create policy dito_dev_casos_borrar on public.dito_dev_casos
  for delete to authenticated using (public.dito_es_admin());

-- Número de caso asignado en el servidor: si el correlativo ya existe, se toma el siguiente del año.
create or replace function public.dito_dev_numerar()
returns trigger language plpgsql security definer set search_path = public as $$
declare anio text; sig int;
begin
  anio := coalesce(substring(new.data ->> 'dia0' from 1 for 4), to_char(now(), 'YYYY'));
  if new.data ->> 'numero' is null or exists (select 1 from public.dito_dev_casos where numero = new.data ->> 'numero') then
    perform pg_advisory_xact_lock(hashtext('dito_dev_numero_' || anio));
    select coalesce(max((regexp_match(numero, '^DEV-\d{4}-(\d+)$'))[1]::int), 0) + 1 into sig
      from public.dito_dev_casos where numero like 'DEV-' || anio || '-%';
    new.data := jsonb_set(new.data, '{numero}', to_jsonb('DEV-' || anio || '-' || lpad(sig::text, 3, '0')));
  end if;
  new.creado_por := auth.uid();
  return new;
end $$;
drop trigger if exists dito_dev_numerar on public.dito_dev_casos;
create trigger dito_dev_numerar before insert on public.dito_dev_casos
  for each row execute function public.dito_dev_numerar();

-- Cambio parcial atómico (solo los campos que cambian), respetando RLS.
create or replace function public.dito_dev_actualizar(p_id text, p_cambios jsonb)
returns void language plpgsql security invoker set search_path = public as $$
begin
  if jsonb_typeof(p_cambios) <> 'object' then raise exception 'cambios inválidos'; end if;
  update public.dito_dev_casos
     set data = (data || (p_cambios - 'numero' - 'id')), actualizado = now()
   where id = p_id;
  if not found then raise exception 'sin permiso o caso inexistente'; end if;
end $$;

-- Avisos en vivo a las páginas abiertas.
do $$ begin
  begin alter publication supabase_realtime add table public.dito_dev_casos; exception when others then null; end;
  begin alter publication supabase_realtime add table public.dito_dev_equipo; exception when others then null; end;
end $$;

-- =====================================================================
-- ADMINISTRADORES: ejecutar aparte, con los correos reales (no van al repo):
--   insert into public.dito_admins (email) values ('correo1@ditalcar.cl'), ('correo2@ditalcar.cl')
--   on conflict do nothing;
-- =====================================================================
