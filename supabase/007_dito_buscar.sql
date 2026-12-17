-- =====================================================================
-- DitalApp · Gestión interna — 007: Seguimiento (buscador único)
-- Requiere 001 a 006. Se puede ejecutar más de una vez.
-- No crea tablas ni toca datos: solo agrega funciones de lectura.
-- Busca por NV, RUT, N° de ticket o solicitud, cliente, local, etc. en
-- Devoluciones, Solicitudes y Ruta de Experiencia. El filtro por perfil se
-- aplica aquí, en el servidor: lo que la persona no puede ver no se devuelve.
-- =====================================================================

-- Texto comparable: minúsculas y sin tildes.
create or replace function public.dito_buscar_norm(t text)
returns text language sql immutable as $$
  select lower(translate(coalesce(t, ''), 'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNaeiouun'));
$$;

-- ¿El texto contiene lo buscado? Compara tal cual y también sin puntos, guiones ni espacios
-- (así 12.345.678-9 se encuentra escribiendo 123456789, y una NV con o sin guion).
create or replace function public.dito_buscar_tiene(p_donde text, p_q text, p_qc text)
returns boolean language sql immutable as $$
  select position(p_q in public.dito_buscar_norm(p_donde)) > 0
      or (length(p_qc) >= 3 and position(p_qc in regexp_replace(public.dito_buscar_norm(p_donde), '[^a-z0-9]', '', 'g')) > 0);
$$;

create or replace function public.dito_buscar(p_texto text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  q text := public.dito_buscar_norm(btrim(coalesce(p_texto, '')));
  qc text;
  u public.dito_usuarios;
  r_dev jsonb; r_sol jsonb; r_ruta jsonb;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión.'; end if;
  q := regexp_replace(q, '\s+', ' ', 'g');
  if length(q) < 3 then raise exception 'Escribe al menos 3 letras o números.'; end if;
  if length(q) > 80 then raise exception 'El texto es muy largo.'; end if;
  qc := regexp_replace(q, '[^a-z0-9]', '', 'g');
  u := public.dito_sol_yo();

  -- Devoluciones (misma regla de visibilidad que la bandeja).
  select coalesce(jsonb_agg(x.j order by x.f desc), '[]'::jsonb) into r_dev from (
    select c.actualizado f, jsonb_build_object(
      'origen', 'DEVOLUCION', 'id', c.id, 'titulo', coalesce(c.numero, c.id),
      'estado', c.data ->> 'estado', 'local', c.local,
      'datos', jsonb_strip_nulls(jsonb_build_object(
        'Cliente', nullif(c.data ->> 'cliente', ''), 'RUT', nullif(c.data ->> 'rut', ''),
        'NV', nullif(c.data ->> 'notaVenta', ''), 'Factura', nullif(c.data ->> 'facturaNumero', ''),
        'Marca', nullif(c.data ->> 'marca', ''))),
      'fecha', c.actualizado) j
    from public.dito_dev_casos c
    where public.dito_dev_puede_ver(c)
      and public.dito_buscar_tiene(concat_ws(' ', c.numero, c.data ->> 'cliente', c.data ->> 'rut', c.data ->> 'notaVenta',
            c.data ->> 'facturaNumero', c.data ->> 'marca', c.local, c.grupo), q, qc)
    order by c.actualizado desc limit 30) x;

  -- Solicitudes (misma regla que la lista de Solicitudes).
  select coalesce(jsonb_agg(x.j order by x.f desc), '[]'::jsonb) into r_sol from (
    select s.actualizado f, jsonb_build_object(
      'origen', 'SOLICITUD', 'id', s.id, 'titulo', s.proceso_nombre, 'numero', s.id,
      'estado', s.estado, 'local', s.local,
      'datos', jsonb_build_object('Pidió', s.solicitante_nombre),
      'fecha', s.actualizado) j
    from public.dito_solicitudes s
    where public.dito_sol_puede_ver(u, s)
      and public.dito_buscar_tiene(concat_ws(' ', s.id, s.proceso_nombre, s.local, s.solicitante_nombre,
            (select string_agg(e ->> 'valor', ' ') from jsonb_array_elements(case when jsonb_typeof(s.campos) = 'array' then s.campos else '[]'::jsonb end) e),
            (select string_agg(v #>> '{}', ' ') from jsonb_path_query(s.filas, '$.**') v where jsonb_typeof(v) in ('string','number'))), q, qc)
    order by s.actualizado desc limit 30) x;

  -- Ruta de Experiencia (misma regla que la política de lectura de revisiones).
  select coalesce(jsonb_agg(x.j order by x.f desc), '[]'::jsonb) into r_ruta from (
    select r.actualizado f, jsonb_build_object(
      'origen', 'RUTA', 'id', r.id, 'titulo', case r.modo when 'AUDITORIA' then 'Auditoría' else 'Ruta de Experiencia' end,
      'estado', r.estado, 'local', r.local,
      'datos', jsonb_build_object('Hecha por', r.autor_nombre),
      'fecha', coalesce(r.finalizada, r.actualizado)) j
    from public.dito_ruta_revisiones r
    where (r.autor_id = auth.uid() or public.dito_ruta_puede_local(r.local))
      and public.dito_buscar_tiene(concat_ws(' ', r.id, r.local, r.autor_nombre, r.comentario, r.pendientes, r.ajustes,
            (select string_agg(e ->> 'detail', ' ') from jsonb_array_elements(case when jsonb_typeof(r.respuestas) = 'array' then r.respuestas else '[]'::jsonb end) e)), q, qc)
    order by r.actualizado desc limit 30) x;

  return jsonb_build_object('resultados', r_dev || r_sol || r_ruta,
    'tope', jsonb_array_length(r_dev) >= 30 or jsonb_array_length(r_sol) >= 30 or jsonb_array_length(r_ruta) >= 30);
end $$;

revoke all on function public.dito_buscar(text) from public, anon;
revoke all on function public.dito_buscar_norm(text) from public, anon;
revoke all on function public.dito_buscar_tiene(text, text, text) from public, anon;
grant execute on function public.dito_buscar(text) to authenticated;
