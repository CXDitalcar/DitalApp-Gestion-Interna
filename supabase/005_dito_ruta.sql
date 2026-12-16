-- =====================================================================
-- DitalApp-Gestion-Interna · 005 · Ruta de Experiencia (parte de cero, sin historial)
-- Requiere 001, 002 y 004. Se puede ejecutar más de una vez. No toca nada fuera de dito_
-- (salvo crear el espacio privado de fotos "dito-ruta" y sus dos reglas).
--  · Quién ve y quién llena se decide AQUÍ, no en la pantalla.
--  · Una revisión finalizada no se puede modificar. Nadie puede borrar revisiones.
--  · Las fotos quedan en un espacio privado y se pueden volver a ver.
-- =====================================================================

-- ---------- Locales (con sus marcas) ----------
create table if not exists public.dito_locales (
  nombre text primary key,
  marcas text[] not null default '{}',
  activo boolean not null default true,
  orden int not null default 100
);
alter table public.dito_locales enable row level security;
insert into public.dito_locales (nombre, marcas, orden) values
  ('Cantagallo', '{Chery,Mitsubishi,JMC,KGM}', 10),
  ('Chery Norte', '{Chery}', 20),
  ('Geely Norte', '{Geely}', 30),
  ('Chery Alameda', '{Chery}', 40),
  ('Geely Alameda', '{Geely}', 50),
  ('Stellantis Nueva Tobalaba', '{Fiat,Jeep,RAM,Peugeot,Citroën,Leapmotor}', 60),
  ('KGM-JMC Nueva Tobalaba', '{KGM,JMC}', 70),
  ('Seminuevos Nueva Tobalaba', '{}', 80),
  ('BYD Nueva Tobalaba', '{BYD}', 90),
  ('Chery-MMC Tobalaba', '{Chery,Mitsubishi}', 100),
  ('Geely Tobalaba', '{Geely}', 110),
  ('Chery-Renault Vespucio', '{Chery,Renault}', 120),
  ('Seminuevos Florida', '{}', 130),
  ('Geely Florida', '{Geely}', 140),
  ('Chery Florida', '{Chery}', 150),
  ('Stellantis Costanera', '{Fiat,Jeep,RAM,Peugeot,Citroën,Leapmotor}', 160),
  ('Astara Costanera', '{Chery,JMC,Mitsubishi,Nissan,KGM}', 170),
  ('Geely Costanera', '{Geely}', 180)
on conflict (nombre) do nothing;

-- ---------- Puntos de la Ruta (una sola fuente; la pantalla los lee de aquí) ----------
create table if not exists public.dito_ruta_puntos (
  id text primary key,
  seccion text not null,
  pregunta text not null,
  estados text[] not null,
  detalle_etiqueta text not null default 'Detallar',
  detalle_obligatorio text[] not null default '{}',
  evidencia boolean not null default false,
  faltantes text[] not null default '{}',
  procesos jsonb not null default '[]',      -- procesos de Solicitudes relacionados (se usan en el paso siguiente)
  orden int not null,
  activo boolean not null default true
);
alter table public.dito_ruta_puntos enable row level security;
insert into public.dito_ruta_puntos (id, seccion, pregunta, estados, detalle_etiqueta, detalle_obligatorio, evidencia, faltantes, procesos, orden) values
  ('RUTA-SALA-01', 'Sala de Ventas', 'Fachada y sala de ventas limpias, ordenadas y en óptimas condiciones.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar qué falta o qué debe corregirse', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"EXP-OTR-01","label":"Otra solicitud de Experiencia"}]', 10),
  ('RUTA-SALA-02', 'Sala de Ventas', 'Campañas comerciales y material publicitario vigente; material desactualizado retirado de exhibición y correctamente almacenado.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"COM-MAT-01","label":"Materiales de Marketing"}]', 20),
  ('RUTA-SALA-03', 'Sala de Ventas', 'Organigrama y horarios de atención actualizados y exhibidos.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar cambios necesarios', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"EXP-ORG-01","label":"Organigrama"},{"code":"EXP-HOR-01","label":"Horarios de atención"}]', 30),
  ('RUTA-EQUIPO-01', 'Imagen del equipo', 'Todo el equipo se presenta con uniforme corporativo completo.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar uniforme faltante', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"COL-UNF-01","label":"Uniformes"}]', 40),
  ('RUTA-EQUIPO-02', 'Imagen del equipo', 'Todo el equipo se presenta con credencial actualizada y visible. Para vendedores con menos de un mes se acepta credencial temporal/genérica.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar credencial faltante o desactualizada', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"COL-CRE-01","label":"Credencial"}]', 50),
  ('RUTA-EQUIPO-03', 'Imagen del equipo', 'Todos los ejecutivos de venta tienen pie de firma actualizado.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar pie de firma faltante o desactualizado', '{NO_CUMPLE,SOLICITADO}', false, '{}', '[{"code":"COL-FIR-01","label":"Pie de firma"}]', 60),
  ('RUTA-ZONA-01', 'Zonas de Experiencia', 'Zona de café operativa, ordenada y abastecida con los insumos necesarios (café, té, azúcar, endulzante, vasos, revolvedores, cafetera, servilletas, entre otros).', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar faltantes en zona de café', '{NO_CUMPLE,SOLICITADO}', true, '{}', '[{"code":"INS-ZEX-01","label":"Zonas de experiencia"}]', 70),
  ('RUTA-ZONA-02', 'Zonas de Experiencia', 'Zona de niños operativa, ordenada y abastecida con los insumos necesarios (mesa sobre goma EVA, dibujos corporativos, lápices y porta lápiz).', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar faltantes en zona de niños', '{NO_CUMPLE,SOLICITADO}', true, '{}', '[{"code":"INS-ZEX-01","label":"Zonas de experiencia"}]', 80),
  ('RUTA-ATENCION-01', 'Atención y Recepción', 'Basado en la última semana, ningún cliente ha esperado más de 1 minuto en showroom antes de ser saludado.', '{CUMPLE,NO_CUMPLE}', 'Observación', '{}', false, '{}', '[]', 90),
  ('RUTA-ATENCION-02', 'Atención y Recepción', 'Basado en la última semana, no ha habido ningún reclamo de cliente por la atención de algún vendedor.', '{CUMPLE,NO_CUMPLE}', 'Observación', '{}', false, '{}', '[]', 100),
  ('RUTA-ATENCION-03', 'Atención y Recepción', 'Basado en la última semana, ningún cliente ha tenido que pedir bebestible; se le ofrece de manera activa.', '{CUMPLE,NO_CUMPLE}', 'Observación', '{}', false, '{}', '[]', 110),
  ('RUTA-ATENCION-04', 'Atención y Recepción', 'Basado en la última semana, ningún ejecutivo ha pedido ayuda con conocimiento y manejo de situaciones que debería saber realizar por su cuenta.', '{CUMPLE,NO_CUMPLE}', 'Observación o necesidad de capacitación', '{}', false, '{}', '[]', 120),
  ('RUTA-UNIDADES-01', 'Unidades', 'Están siendo utilizadas las patentes, fichas de eficiencia energética, elementos de seguridad opcionales y fichas de producto.', '{CUMPLE,NO_CUMPLE,SOLICITADO}', 'Detallar faltante, marca y modelo', '{NO_CUMPLE,SOLICITADO}', true, '{Patente,"PAI de precio","Eficiencia Energética","Elementos de seguridad opcionales","Logos adhesivos","Ficha de producto"}', '[{"code":"COM-PME-01","label":"Patente de modelo / exhibición"},{"code":"EXP-FEE-01","label":"Ficha de eficiencia energética"},{"code":"EXP-SEG-01","label":"Elementos de seguridad opcional"},{"code":"EXP-OTR-01","label":"Otro faltante de unidad"}]', 130)
on conflict (id) do nothing;

-- ---------- Revisiones (Ruta y Auditoría) ----------
create table if not exists public.dito_ruta_revisiones (
  id text primary key check (id ~ '^RUTA-[A-Z0-9-]{6,40}$'),
  modo text not null check (modo in ('RUTA','AUDITORIA')),
  local text not null references public.dito_locales (nombre),
  estado text not null default 'BORRADOR' check (estado in ('BORRADOR','FINALIZADA')),
  autor_id uuid not null,
  autor_email text not null default '',
  autor_nombre text not null default '',
  autor_cargo text,
  respuestas jsonb not null default '[]',
  ajustes text not null default '',
  pendientes text not null default '',
  comentario text not null default '',
  cumple int not null default 0,
  no_cumple int not null default 0,
  solicitado int not null default 0,
  creado timestamptz not null default now(),
  actualizado timestamptz not null default now(),
  finalizada timestamptz
);
create index if not exists dito_ruta_revisiones_local on public.dito_ruta_revisiones (local, finalizada desc);
alter table public.dito_ruta_revisiones enable row level security;

-- ---------- Configuración (interruptor de la Ruta) ----------
create table if not exists public.dito_config (
  clave text primary key,
  valor jsonb not null default '{}',
  actualizado timestamptz not null default now(),
  actualizado_por text not null default ''
);
alter table public.dito_config enable row level security;

-- ---------- Quién puede qué ----------
-- Acceso a un local: mismas reglas que la DitalApp actual, tomadas de la ficha en dito_usuarios.
create or replace function public.dito_ruta_puede_local(p_local text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare u public.dito_usuarios;
begin
  if p_local is null or auth.uid() is null then return false; end if;
  if public.dito_es_admin() then return true; end if;
  select * into u from public.dito_usuarios where auth_id = auth.uid();
  if u.id is null or not u.activo or u.cargo is null then return false; end if;
  if u.cargo in ('EXPERIENCIA_CLIENTES','PROJECT_MANAGER','JEFATURA_COMERCIAL_CLIENTES','GERENCIA_GENERAL','GERENCIA_COMERCIAL','GERENCIA_VENTAS') then return true; end if;
  if cardinality(u.locales) = 0 and u.alcance = 'RED' and u.cargo <> 'VENDEDOR' then return true; end if;
  if p_local = any (u.locales) then return true; end if;
  if u.cargo in ('GERENCIA_MARCA','JEFATURA_MARCA') or u.alcance = 'MARCA' then
    return exists (select 1 from public.dito_locales l where l.nombre = p_local and l.marcas && u.marcas);
  end if;
  return false;
end $$;

create or replace function public.dito_ruta_puede_auditar()
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or exists (
    select 1 from public.dito_usuarios u
     where u.auth_id = auth.uid() and u.activo
       and u.cargo in ('EXPERIENCIA_CLIENTES','PROJECT_MANAGER','JEFATURA_COMERCIAL_CLIENTES','GERENCIA_MARCA','JEFATURA_MARCA','JEFATURA_ZONAL'));
$$;

create or replace function public.dito_ruta_puede_ver(p_id text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dito_ruta_revisiones r
                  where r.id = p_id and (r.autor_id = auth.uid() or public.dito_ruta_puede_local(r.local)));
$$;

create or replace function public.dito_ruta_puede_subir(p_id text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dito_ruta_revisiones r
                  where r.id = p_id and r.estado = 'BORRADOR' and r.autor_id = auth.uid());
$$;

-- Locales que puedo usar y si puedo auditar (para armar la pantalla).
create or replace function public.dito_ruta_mi_acceso()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'locales', coalesce((select jsonb_agg(l.nombre order by l.orden) from public.dito_locales l
                          where l.activo and public.dito_ruta_puede_local(l.nombre)), '[]'::jsonb),
    'auditar', public.dito_ruta_puede_auditar(),
    'admin', public.dito_es_admin());
$$;

-- ---------- Reglas de lectura (escribir solo se puede con las funciones de abajo) ----------
drop policy if exists dito_locales_leer on public.dito_locales;
create policy dito_locales_leer on public.dito_locales for select to authenticated using (true);
drop policy if exists dito_locales_admin on public.dito_locales;
create policy dito_locales_admin on public.dito_locales for all to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());

drop policy if exists dito_ruta_puntos_leer on public.dito_ruta_puntos;
create policy dito_ruta_puntos_leer on public.dito_ruta_puntos for select to authenticated using (true);

drop policy if exists dito_ruta_revisiones_leer on public.dito_ruta_revisiones;
create policy dito_ruta_revisiones_leer on public.dito_ruta_revisiones for select to authenticated
  using (autor_id = auth.uid() or public.dito_ruta_puede_local(local));

drop policy if exists dito_config_leer on public.dito_config;
create policy dito_config_leer on public.dito_config for select to authenticated using (true);

grant select, insert, update on public.dito_locales to authenticated;
grant select on public.dito_ruta_puntos, public.dito_ruta_revisiones, public.dito_config to authenticated;

-- ---------- Guardar o finalizar una revisión ----------
-- Todo lo que antes validaba solo la pantalla se valida aquí.
create or replace function public.dito_ruta_guardar(p jsonb, p_finalizar boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  v_id text := coalesce(p ->> 'id', '');
  v_modo text := coalesce(p ->> 'modo', 'RUTA');
  v_local text := p ->> 'local';
  v_resp jsonb := coalesce(p -> 'respuestas', '[]'::jsonb);
  v_ajustes text := btrim(coalesce(p ->> 'ajustes', ''));
  v_pend text := btrim(coalesce(p ->> 'pendientes', ''));
  v_com text := btrim(coalesce(p ->> 'comentario', ''));
  u public.dito_usuarios;
  r public.dito_ruta_revisiones;
  q public.dito_ruta_puntos;
  a jsonb;
  v_st text;
  c int := 0; n int := 0; s int := 0;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión.'; end if;
  if v_id !~ '^RUTA-[A-Z0-9-]{6,40}$' then raise exception 'Identificador de revisión inválido.'; end if;
  if v_modo not in ('RUTA','AUDITORIA') then raise exception 'Tipo de revisión inválido.'; end if;
  if jsonb_typeof(v_resp) <> 'array' or octet_length(v_resp::text) > 200000 then raise exception 'Respuestas inválidas.'; end if;

  select * into r from public.dito_ruta_revisiones where id = v_id for update;
  if r.id is not null then
    if r.estado = 'FINALIZADA' then raise exception 'Esta revisión ya fue finalizada y no se puede modificar.'; end if;
    if r.autor_id <> auth.uid() then raise exception 'Solo quien inició la revisión puede modificarla.'; end if;
    v_modo := r.modo;
  end if;

  if v_local is null or not exists (select 1 from public.dito_locales where nombre = v_local and activo) then
    raise exception 'Selecciona el local antes de guardar.';
  end if;
  if not public.dito_ruta_puede_local(v_local) then raise exception 'No tienes acceso a ese local.'; end if;
  if v_modo = 'AUDITORIA' and not public.dito_ruta_puede_auditar() then raise exception 'Tu cargo no puede hacer auditorías.'; end if;

  for q in select * from public.dito_ruta_puntos where activo order by orden loop
    select x into a from jsonb_array_elements(v_resp) x where x ->> 'itemId' = q.id limit 1;
    v_st := a ->> 'status';
    if v_st is not null and not (v_st = any (q.estados)) then raise exception 'Respuesta no válida en: %', q.pregunta; end if;
    if v_st = 'CUMPLE' then c := c + 1; elsif v_st = 'NO_CUMPLE' then n := n + 1; elsif v_st = 'SOLICITADO' then s := s + 1; end if;
    if p_finalizar then
      if v_st is null then raise exception 'Falta responder: %', q.pregunta; end if;
      if v_st = any (q.detalle_obligatorio) and btrim(coalesce(a ->> 'detail', '')) = '' then
        raise exception 'Falta detallar: %', q.pregunta;
      end if;
      if q.evidencia and (jsonb_typeof(a -> 'evidence') is distinct from 'array' or jsonb_array_length(a -> 'evidence') = 0) then
        raise exception 'Falta subir imagen de verificación en: %', q.seccion;
      end if;
      if cardinality(q.faltantes) > 0 and v_st <> 'CUMPLE'
         and (jsonb_typeof(a -> 'missing') is distinct from 'array' or jsonb_array_length(a -> 'missing') = 0) then
        raise exception 'En %, selecciona qué elemento está faltando.', q.seccion;
      end if;
      if a ->> 'resolutionMode' = 'LOCAL_ACTION' then
        if btrim(coalesce(a #>> '{localAction,owner}', '')) = '' then raise exception 'Falta responsable del plan local: %', q.pregunta; end if;
        if btrim(coalesce(a #>> '{localAction,dueDate}', '')) = '' then raise exception 'Falta fecha compromiso del plan local: %', q.pregunta; end if;
        if btrim(coalesce(a #>> '{localAction,note}', '')) = '' then raise exception 'Falta detallar el plan local: %', q.pregunta; end if;
      end if;
    end if;
  end loop;

  if p_finalizar then
    if v_ajustes = '' then raise exception 'Completa las modificaciones o ajustes realizados durante la caminata.'; end if;
    if v_pend = '' then raise exception 'Completa las acciones correctivas pendientes, responsable y fecha compromiso.'; end if;
  end if;

  select * into u from public.dito_usuarios where auth_id = auth.uid();
  insert into public.dito_ruta_revisiones as t
    (id, modo, local, estado, autor_id, autor_email, autor_nombre, autor_cargo, respuestas, ajustes, pendientes, comentario,
     cumple, no_cumple, solicitado, finalizada)
  values
    (v_id, v_modo, v_local, case when p_finalizar then 'FINALIZADA' else 'BORRADOR' end, auth.uid(),
     lower(coalesce(auth.jwt() ->> 'email', '')), coalesce(u.nombre, ''), u.cargo, v_resp, v_ajustes, v_pend, v_com,
     c, n, s, case when p_finalizar then now() end)
  on conflict (id) do update set
    local = excluded.local, estado = excluded.estado, respuestas = excluded.respuestas,
    ajustes = excluded.ajustes, pendientes = excluded.pendientes, comentario = excluded.comentario,
    cumple = excluded.cumple, no_cumple = excluded.no_cumple, solicitado = excluded.solicitado,
    finalizada = excluded.finalizada, actualizado = now()
  returning t.* into r;
  return to_jsonb(r);
end $$;

-- ---------- Interruptor de la Ruta (solo administradores) ----------
-- Encendido: la adherencia se cuenta desde la semana de activación. Apagado: "En implementación". No borra datos.
create or replace function public.dito_ruta_interruptor(p_activa boolean)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.dito_es_admin() then raise exception 'Solo administradores.'; end if;
  v := jsonb_build_object('activa', coalesce(p_activa, false), 'desde', case when p_activa then to_jsonb(now()) else 'null'::jsonb end);
  insert into public.dito_config (clave, valor, actualizado, actualizado_por)
  values ('RUTA_IMPLEMENTACION', v, now(), lower(coalesce(auth.jwt() ->> 'email', '')))
  on conflict (clave) do update set valor = excluded.valor, actualizado = now(), actualizado_por = excluded.actualizado_por;
  return v;
end $$;

revoke all on function public.dito_ruta_guardar(jsonb, boolean) from public;
revoke all on function public.dito_ruta_interruptor(boolean) from public;
revoke all on function public.dito_ruta_mi_acceso() from public;
revoke all on function public.dito_ruta_puede_local(text) from public;
revoke all on function public.dito_ruta_puede_auditar() from public;
revoke all on function public.dito_ruta_puede_ver(text) from public;
revoke all on function public.dito_ruta_puede_subir(text) from public;
grant execute on function public.dito_ruta_guardar(jsonb, boolean) to authenticated;
grant execute on function public.dito_ruta_interruptor(boolean) to authenticated;
grant execute on function public.dito_ruta_mi_acceso() to authenticated;
grant execute on function public.dito_ruta_puede_local(text) to authenticated;
grant execute on function public.dito_ruta_puede_auditar() to authenticated;
grant execute on function public.dito_ruta_puede_ver(text) to authenticated;
grant execute on function public.dito_ruta_puede_subir(text) to authenticated;

-- ---------- Fotos de verificación: espacio privado "dito-ruta" ----------
-- Ruta de cada archivo: <id de la revisión>/<punto>/<archivo>. Máximo 10 MB, imágenes o PDF.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('dito-ruta', 'dito-ruta', false, 10485760, array['image/*','application/pdf'])
on conflict (id) do nothing;

drop policy if exists dito_ruta_fotos_ver on storage.objects;
create policy dito_ruta_fotos_ver on storage.objects for select to authenticated
  using (bucket_id = 'dito-ruta' and public.dito_ruta_puede_ver((storage.foldername(name))[1]));
drop policy if exists dito_ruta_fotos_subir on storage.objects;
create policy dito_ruta_fotos_subir on storage.objects for insert to authenticated
  with check (bucket_id = 'dito-ruta' and public.dito_ruta_puede_subir((storage.foldername(name))[1]));
