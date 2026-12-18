-- =====================================================================
-- DitalApp · Gestión interna — 008: Devoluciones por procesos (ya no por perfil)
-- Requiere 001 a 007. Se puede ejecutar más de una vez. No toca nada fuera de dito_.
--
--  · Cada persona tiene marcados, en su ficha de Administración (dito_usuarios), los
--    PROCESOS de devoluciones que gestiona (varios a la vez), o "Solo consulta".
--  · Locales y marcas salen de la misma ficha. El módulo ya no tiene locales ni grupos propios.
--  · Administrador = quien está en dito_admins (dito_es_admin()): ve todo y puede todo.
--  · Las reglas de acceso (RLS) de los casos pasan a leer la ficha, no dito_dev_equipo.
--  · dito_dev_equipo NO se borra: queda como respaldo del perfil antiguo; ya nadie la usa.
--
-- Procesos (clave → qué ve):
--   registro          Registro y expediente   sus locales y los casos con vendedorUid propio
--   registro_web      Registro web            todos
--   validacion_local  Validación del local    sus locales
--   revision          Revisión del expediente todos
--   calculo           Cálculo del monto       todos
--   aprobacion        Aprobación              todos
--   nota_credito      Nota de crédito         todos
--   pago              Pago                    todos
--   seguimiento       Seguimiento y escalamiento  sus marcas (sin marcas en la ficha = todas)
-- Solo consulta (dev_consulta): ve todos los casos, no escribe. No convive con procesos.
--
-- La migración inicial (más abajo) solo llena fichas que aún no tienen procesos ni consulta.
-- Si este archivo se vuelve a ejecutar DESPUÉS de que alguien quedó sin procesos a propósito,
-- esa persona recuperaría los de su perfil antiguo: no lo vuelvas a ejecutar sin necesidad.
-- =====================================================================

-- ---------- Columnas nuevas en la ficha ----------
alter table public.dito_usuarios add column if not exists dev_procesos text[] not null default '{}';
alter table public.dito_usuarios add column if not exists dev_consulta boolean not null default false;

alter table public.dito_usuarios drop constraint if exists dito_usuarios_dev_procesos;
alter table public.dito_usuarios add constraint dito_usuarios_dev_procesos check (
  dev_procesos <@ array['registro','registro_web','validacion_local','revision','calculo','aprobacion','nota_credito','pago','seguimiento']::text[]
);
alter table public.dito_usuarios drop constraint if exists dito_usuarios_dev_consulta;
alter table public.dito_usuarios add constraint dito_usuarios_dev_consulta check (
  not dev_consulta or cardinality(dev_procesos) = 0
);

-- ---------- Migración inicial desde el perfil antiguo (dito_dev_equipo) ----------
-- Solo fichas enlazadas a la cuenta (auth_id) que aún no tienen procesos ni consulta.
-- Los locales y grupos del módulo NO se migran: sus nombres no coinciden con los de la ficha.
update public.dito_usuarios u
   set dev_procesos = case e.perfil
         when 'vendedor' then array['registro']
         when 'jefe'     then array['validacion_local']
         when 'gerente'  then array['seguimiento']
         when 'web'      then array['registro_web']
         when 'coord'    then array['revision']
         when 'calculo'  then array['calculo']
         when 'aprob'    then array['aprobacion']
         when 'nc'       then array['nota_credito']
         when 'pago'     then array['pago']
         when 'gcom'     then array['seguimiento']
         else array[]::text[]
       end::text[],
       dev_consulta = (e.perfil = 'ggen')
  from public.dito_dev_equipo e
 where e.id = u.auth_id
   and e.perfil in ('vendedor','jefe','gerente','web','coord','calculo','aprob','nc','pago','gcom','ggen')
   and cardinality(u.dev_procesos) = 0
   and not u.dev_consulta;

-- ---------- Qué casos ve cada persona (ahora según su ficha) ----------
create or replace function public.dito_dev_puede_ver(c public.dito_dev_casos)
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or exists (
    select 1 from public.dito_usuarios u
    where u.auth_id = auth.uid() and u.activo and (
      u.dev_consulta
      or u.dev_procesos && array['registro_web','revision','calculo','aprobacion','nota_credito','pago']::text[]
      or ('validacion_local' = any(u.dev_procesos) and c.local = any(u.locales))
      or ('seguimiento' = any(u.dev_procesos) and (
            cardinality(u.marcas) = 0
            or lower(btrim(c.data ->> 'marca')) in (select lower(btrim(m)) from unnest(u.marcas) m)))
      or ('registro' = any(u.dev_procesos) and (
            c.vendedor_uid = auth.uid()::text
            or (c.vendedor_uid is null and c.local = any(u.locales))))
    )
  );
$$;

-- ---------- Quién puede escribir (Solo consulta y "sin procesos" solo leen) ----------
-- La base solo distingue "puede escribir o no"; qué acción corresponde a cada proceso lo ordena la página.
create or replace function public.dito_dev_puede_escribir()
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or exists (
    select 1 from public.dito_usuarios u
    where u.auth_id = auth.uid() and u.activo and not u.dev_consulta and cardinality(u.dev_procesos) > 0
  );
$$;

grant execute on function public.dito_dev_puede_ver(public.dito_dev_casos) to authenticated;
grant execute on function public.dito_dev_puede_escribir() to authenticated;

-- ---------- Mi perfil: ahora también devuelve los procesos de Devoluciones ----------
-- Misma función del archivo 004; solo se agregan dev_procesos y dev_consulta al resultado.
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
    've_todo', (v_admin or coalesce(c.ve_todo, false)),
    'dev_procesos', to_jsonb(u.dev_procesos), 'dev_consulta', u.dev_consulta
  );
end $$;
revoke all on function public.dito_mi_perfil() from public;
grant execute on function public.dito_mi_perfil() to authenticated;
