-- =====================================================================
-- DitalApp-Gestion-Interna · 004 · Usuarios, cargos, locales y áreas
-- La nómina de Gestión interna vive aquí (reemplaza a la lista 02_Usuarios para esta app).
--  · Cada persona tiene un id interno: se puede REEMPLAZAR su correo sin perder
--    procesos asignados ni historial.
--  · No se borra a nadie: se desactiva o se reemplaza.
--  · Cargo no reconocido = sin rol asignado (no ve procesos).
--  · Áreas: ADMINISTRACION, VENTAS, COMERCIAL. Cada cargo puede tener varias.
-- Se puede ejecutar más de una vez. No toca nada fuera de dito_.
-- =====================================================================

-- ---------- Cargos ----------
create table if not exists public.dito_cargos (
  codigo text primary key,
  nombre text not null,
  areas text[] not null default '{}',
  ve_todo boolean not null default false,   -- ve las tres áreas (Gerencia general y comercial)
  orden int not null default 100,
  constraint dito_cargos_areas check (areas <@ array['ADMINISTRACION','VENTAS','COMERCIAL'])
);
alter table public.dito_cargos enable row level security;

-- Áreas iniciales PROPUESTAS (se ajustan desde la app, en Administración › Cargos).
insert into public.dito_cargos (codigo, nombre, areas, ve_todo, orden) values
  ('VENDEDOR', 'Vendedor', '{VENTAS}', false, 10),
  ('ASISTENTE_JUNIOR', 'Junior', '{VENTAS}', false, 20),
  ('JEFATURA_LOCAL', 'Jefatura de Sucursal', '{VENTAS}', false, 30),
  ('JEFATURA_ZONAL', 'Jefatura Zonal', '{VENTAS}', false, 40),
  ('JEFATURA_MARCA', 'Jefatura de Marca', '{VENTAS}', false, 50),
  ('GERENCIA_MARCA', 'Gerencia de Marca', '{VENTAS}', false, 60),
  ('GERENCIA_VENTAS', 'Gerencia Ventas', '{VENTAS}', false, 70),
  ('EQUIPO_COMERCIAL', 'Equipo Comercial', '{COMERCIAL}', false, 80),
  ('JEFATURA_COMERCIAL_CLIENTES', 'Jefatura Comercial y Clientes', '{COMERCIAL}', false, 90),
  ('JEFATURA_OPERACIONES_COMERCIALES', 'Jefatura Operaciones Comerciales', '{COMERCIAL}', false, 100),
  ('JEFATURA_MARKETING', 'Equipo de Marketing', '{COMERCIAL}', false, 110),
  ('EXPERIENCIA_CLIENTES', 'Experiencia de Clientes', '{ADMINISTRACION,VENTAS,COMERCIAL}', false, 120),
  ('PROJECT_MANAGER', 'Project Manager', '{ADMINISTRACION,VENTAS,COMERCIAL}', false, 130),
  ('ADMINISTRATIVO', 'Administrativo', '{ADMINISTRACION}', false, 140),
  ('ASISTENTE_GERENCIA', 'Asistente de Gerencia', '{ADMINISTRACION}', false, 150),
  ('JEFATURA_ADMINISTRACION', 'Jefatura Administración', '{ADMINISTRACION}', false, 160),
  ('GERENCIA_ADMINISTRACION', 'Gerencia Administración', '{ADMINISTRACION}', false, 170),
  ('GERENCIA_COMERCIAL', 'Gerencia Comercial', '{ADMINISTRACION,VENTAS,COMERCIAL}', true, 180),
  ('GERENCIA_GENERAL', 'Gerencia General', '{ADMINISTRACION,VENTAS,COMERCIAL}', true, 190)
on conflict (codigo) do nothing;

-- ---------- Usuarios ----------
create table if not exists public.dito_usuarios (
  id uuid primary key default gen_random_uuid(),          -- id interno: no cambia aunque cambie el correo
  email text not null unique check (email = lower(email) and email like '%@ditalcar.cl'),
  nombre text not null default '',
  cargo text references public.dito_cargos (codigo),       -- null = sin rol asignado
  cargo_texto text not null default '',                    -- cargo tal como venía escrito, si no se reconoció
  locales text[] not null default '{}',
  marcas text[] not null default '{}',
  alcance text not null default 'LOCAL' check (alcance in ('LOCAL','MULTILOCAL','MARCA','ZONA','RED')),
  areas text[],                                            -- null = las del cargo; con valor = excepción para esta persona
  activo boolean not null default true,
  auth_id uuid unique,                                     -- cuenta de Supabase enlazada (se llena al ingresar)
  auth_id_anterior uuid,                                   -- cuenta de quien ocupaba el puesto antes del reemplazo
  creado timestamptz not null default now(),
  actualizado timestamptz not null default now(),
  actualizado_por text not null default '',
  constraint dito_usuarios_areas check (areas is null or areas <@ array['ADMINISTRACION','VENTAS','COMERCIAL'])
);
alter table public.dito_usuarios enable row level security;

-- Historial de correos de cada puesto (para saber quién estuvo antes).
create table if not exists public.dito_usuarios_correos (
  id bigint generated always as identity primary key,
  usuario_id uuid not null references public.dito_usuarios (id),
  email text not null,
  hasta timestamptz not null default now(),
  cambiado_por text not null default ''
);
alter table public.dito_usuarios_correos enable row level security;

create or replace function public.dito_usuarios_sello()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(btrim(new.email));
  new.actualizado := now();
  new.actualizado_por := lower(coalesce(auth.jwt() ->> 'email', ''));
  if tg_op = 'UPDATE' then
    new.id := old.id; new.creado := old.creado;
    -- El correo solo cambia con la función de reemplazo (que conserva el historial).
    if new.email <> old.email and coalesce(current_setting('dito.reemplazo', true), '') <> 'si' then
      raise exception 'El correo se cambia con "Reemplazar correo".';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists dito_usuarios_sello on public.dito_usuarios;
create trigger dito_usuarios_sello before insert or update on public.dito_usuarios
  for each row execute function public.dito_usuarios_sello();

-- ---------- Reglas de acceso ----------
drop policy if exists dito_cargos_leer on public.dito_cargos;
create policy dito_cargos_leer on public.dito_cargos for select to authenticated using (true);
drop policy if exists dito_cargos_admin on public.dito_cargos;
create policy dito_cargos_admin on public.dito_cargos for all to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());

drop policy if exists dito_usuarios_leer on public.dito_usuarios;
create policy dito_usuarios_leer on public.dito_usuarios for select to authenticated
  using (public.dito_es_admin() or auth_id = auth.uid());
drop policy if exists dito_usuarios_crear on public.dito_usuarios;
create policy dito_usuarios_crear on public.dito_usuarios for insert to authenticated
  with check (public.dito_es_admin());
drop policy if exists dito_usuarios_editar on public.dito_usuarios;
create policy dito_usuarios_editar on public.dito_usuarios for update to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());
-- Sin regla de borrado: nadie puede borrar usuarios.

drop policy if exists dito_usuarios_correos_leer on public.dito_usuarios_correos;
create policy dito_usuarios_correos_leer on public.dito_usuarios_correos for select to authenticated
  using (public.dito_es_admin());

grant select, insert, update on public.dito_cargos to authenticated;
grant select, insert, update on public.dito_usuarios to authenticated;
grant select on public.dito_usuarios_correos to authenticated;

-- ---------- Mi perfil (se llama al ingresar) ----------
-- Enlaza la cuenta con su ficha por correo y devuelve cargo, locales y áreas.
-- Si la ficha viene de un reemplazo, traspasa lo que tenía asignado la persona anterior.
create or replace function public.dito_mi_perfil()
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_uid uuid := auth.uid();
  v_admin boolean := public.dito_es_admin();
  u public.dito_usuarios;
  c public.dito_cargos;
begin
  if v_uid is null or v_email = '' then return null; end if;
  select * into u from public.dito_usuarios where email = v_email;
  if u.id is null then
    return jsonb_build_object('registrado', false, 'admin', v_admin, 'email', v_email);
  end if;

  if u.auth_id is distinct from v_uid then
    if u.auth_id_anterior is not null and u.auth_id_anterior <> v_uid then
      -- Devoluciones: el perfil del módulo y los casos como vendedor pasan a la nueva cuenta.
      update public.dito_dev_equipo set id = v_uid
       where id = u.auth_id_anterior and not exists (select 1 from public.dito_dev_equipo where id = v_uid);
      update public.dito_dev_casos set data = jsonb_set(data, '{vendedorUid}', to_jsonb(v_uid::text))
       where vendedor_uid = u.auth_id_anterior::text;
    end if;
    perform set_config('dito.reemplazo', 'si', true);
    update public.dito_usuarios set auth_id = v_uid, auth_id_anterior = null where id = u.id;
    u.auth_id := v_uid;
  end if;

  select * into c from public.dito_cargos where codigo = u.cargo;
  return jsonb_build_object(
    'registrado', true, 'admin', v_admin, 'id', u.id, 'email', u.email, 'nombre', u.nombre,
    'activo', u.activo,
    'cargo', u.cargo, 'cargo_nombre', c.nombre, 'cargo_texto', u.cargo_texto,
    'locales', to_jsonb(u.locales), 'marcas', to_jsonb(u.marcas), 'alcance', u.alcance,
    'areas', to_jsonb(coalesce(u.areas, c.areas, '{}'::text[])),
    've_todo', (v_admin or coalesce(c.ve_todo, false))
  );
end $$;
revoke all on function public.dito_mi_perfil() from public;
grant execute on function public.dito_mi_perfil() to authenticated;

-- ---------- Reemplazar correo (solo administradores) ----------
create or replace function public.dito_usuario_reemplazar(p_id uuid, p_email text, p_nombre text default null)
returns void language plpgsql volatile security definer set search_path = public as $$
declare
  v_nuevo text := lower(btrim(coalesce(p_email, '')));
  u public.dito_usuarios;
begin
  if not public.dito_es_admin() then raise exception 'Solo administradores.'; end if;
  if v_nuevo !~ '^[^@\s]+@ditalcar\.cl$' then raise exception 'El correo debe ser @ditalcar.cl.'; end if;
  select * into u from public.dito_usuarios where id = p_id;
  if u.id is null then raise exception 'Usuario inexistente.'; end if;
  if v_nuevo = u.email then raise exception 'Es el mismo correo.'; end if;
  if exists (select 1 from public.dito_usuarios where email = v_nuevo) then
    raise exception 'Ese correo ya pertenece a otra ficha.';
  end if;
  insert into public.dito_usuarios_correos (usuario_id, email, cambiado_por)
  values (u.id, u.email, lower(coalesce(auth.jwt() ->> 'email', '')));
  perform set_config('dito.reemplazo', 'si', true);
  update public.dito_usuarios
     set email = v_nuevo,
         nombre = coalesce(nullif(btrim(p_nombre), ''), nombre),
         auth_id_anterior = coalesce(auth_id, auth_id_anterior),
         auth_id = null,
         activo = true
   where id = u.id;
end $$;
revoke all on function public.dito_usuario_reemplazar(uuid, text, text) from public;
grant execute on function public.dito_usuario_reemplazar(uuid, text, text) to authenticated;
