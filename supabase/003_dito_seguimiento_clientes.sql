-- =====================================================================
-- DitalApp-Gestion-Interna · 003 · Seguimiento para clientes (sitio público aparte)
-- El cliente entra SIN cuenta y SOLO con su N° de ticket. Por eso el ticket ya no es
-- correlativo: lleva 8 caracteres al azar (DEV-2026-K7M4-X9Q2) y no se puede adivinar.
-- La página pública no puede leer ninguna tabla: solo puede llamar a la función
-- dito_seg_consultar, que devuelve lo mínimo de UN ticket.
-- No entrega RUT, teléfono, vendedor, nombres internos, comprobantes ni historial.
-- Se puede ejecutar más de una vez. No toca nada fuera de dito_.
-- =====================================================================

-- Limpieza de la versión anterior (ticket + código), si alcanzó a ejecutarse.
drop trigger if exists dito_seg_poner_codigo on public.dito_dev_casos;
drop function if exists public.dito_seg_poner_codigo();
drop function if exists public.dito_seg_nuevo_codigo();
drop function if exists public.dito_seg_consultar(text, text);
drop table if exists public.dito_seg_intentos;
update public.dito_dev_casos set data = data - 'codigoCliente' where data ? 'codigoCliente';

-- 8 caracteres al azar, sin letras ni números que se confundan (sin 0, O, 1, I).
create or replace function public.dito_ticket_azar()
returns text language sql volatile as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + (get_byte(b, i) % 32), 1), '')
    from (select uuid_send(gen_random_uuid()) as b) x, unnest(array[0,1,2,3,4,5,9,10]) as i;  -- bytes totalmente aleatorios del uuid
$$;

create or replace function public.dito_ticket_nuevo(p_anio text)
returns text language plpgsql volatile security definer set search_path = public as $$
declare s text; n text;
begin
  loop
    s := public.dito_ticket_azar();
    n := 'DEV-' || p_anio || '-' || substr(s, 1, 4) || '-' || substr(s, 5, 4);
    exit when not exists (select 1 from public.dito_dev_casos where numero = n);
  end loop;
  return n;
end $$;

-- Número de caso: siempre al azar. Se respeta el que propone la página solo si tiene
-- el formato correcto y no existe; si no, el servidor asigna uno.
create or replace function public.dito_dev_numerar()
returns trigger language plpgsql security definer set search_path = public as $$
declare anio text; prop text;
begin
  anio := coalesce(substring(new.data ->> 'dia0' from '^\d{4}'), to_char(now(), 'YYYY'));
  prop := new.data ->> 'numero';
  if prop is null or prop !~ '^DEV-\d{4}-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$'
     or exists (select 1 from public.dito_dev_casos where numero = prop) then
    new.data := jsonb_set(new.data, '{numero}', to_jsonb(public.dito_ticket_nuevo(anio)));
  end if;
  new.creado_por := auth.uid();
  return new;
end $$;

-- Casos que ya existían con número correlativo (DEV-2026-001): pasan a número al azar.
update public.dito_dev_casos
   set data = jsonb_set(data, '{numero}', to_jsonb(public.dito_ticket_nuevo(substring(numero from '^DEV-(\d{4})-'))))
 where numero ~ '^DEV-\d{4}-\d+$';

-- El número no se puede cambiar desde la página.
create or replace function public.dito_dev_actualizar(p_id text, p_cambios jsonb)
returns void language plpgsql security invoker set search_path = public as $$
begin
  if jsonb_typeof(p_cambios) <> 'object' then raise exception 'cambios inválidos'; end if;
  update public.dito_dev_casos
     set data = (data || (p_cambios - 'numero' - 'id')), actualizado = now()
   where id = p_id;
  if not found then raise exception 'sin permiso o caso inexistente'; end if;
end $$;

-- Registro de intentos fallidos por origen, para frenar a quien pruebe números al azar.
create table public.dito_seg_intentos (
  id bigint generated always as identity primary key,
  origen text not null,
  ts timestamptz not null default now()
);
create index dito_seg_intentos_origen on public.dito_seg_intentos (origen, ts);
alter table public.dito_seg_intentos enable row level security;  -- sin reglas: nadie la lee desde una página

-- Consulta pública: N° de ticket → datos mínimos del ticket.
create or replace function public.dito_seg_consultar(p_numero text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  k text := upper(regexp_replace(coalesce(p_numero, ''), '[^0-9A-Za-z]', '', 'g'));
  n text;
  v_origen text;
  c public.dito_dev_casos;
  d jsonb;
  fallos int;
begin
  begin
    v_origen := split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1);
  exception when others then v_origen := '';
  end;
  v_origen := coalesce(nullif(btrim(v_origen), ''), 'desconocido');

  delete from public.dito_seg_intentos where ts < now() - interval '2 days';
  select count(*) into fallos from public.dito_seg_intentos i
   where i.origen = v_origen and i.ts > now() - interval '15 minutes';
  if fallos >= (case when v_origen = 'desconocido' then 200 else 10 end) then
    return jsonb_build_object('error', 'espera');
  end if;

  -- Se acepta con o sin guiones y con o sin "DEV": DEV-2026-K7M4-X9Q2, 2026K7M4X9Q2…
  if k like 'DEV%' then k := substr(k, 4); end if;
  if k ~ '^\d{4}[A-Z0-9]{8}$' then
    n := 'DEV-' || substr(k, 1, 4) || '-' || substr(k, 5, 4) || '-' || substr(k, 9, 4);
    select * into c from public.dito_dev_casos where numero = n;
  end if;
  if n is null or c.id is null then
    insert into public.dito_seg_intentos (origen) values (v_origen);
    return jsonb_build_object('error', 'no');
  end if;
  d := c.data;

  return jsonb_build_object('ticket', jsonb_build_object(
    'numero', d ->> 'numero',
    'tipo', coalesce(d ->> 'tipo', 'devolucion'),
    'estado', d ->> 'estado',
    'local', d ->> 'local',
    'marca', d ->> 'marca',
    'nombre', split_part(btrim(coalesce(d ->> 'cliente', '')), ' ', 1),
    'dia0', d ->> 'dia0',
    'montoCalculado', d -> 'montoCalculado',
    'montoInformado', d -> 'montoInformado',
    'pago', case when jsonb_typeof(d -> 'pago') = 'object'
                 then jsonb_build_object('fecha', d -> 'pago' ->> 'fecha', 'medio', d -> 'pago' ->> 'medio') end,
    'faltantes', case when jsonb_typeof(d -> 'faltantes') = 'array'
                 then (select coalesce(jsonb_agg(f ->> 'doc'), '[]'::jsonb)
                         from jsonb_array_elements(d -> 'faltantes') f where f ->> 'entregado' is null)
                 else '[]'::jsonb end,
    'avisos', case when jsonb_typeof(d -> 'avisos') = 'array'
                 then (select coalesce(jsonb_agg(jsonb_build_object('tipo', a ->> 'tipo', 'ts', a ->> 'ts')), '[]'::jsonb)
                         from jsonb_array_elements(d -> 'avisos') a)
                 else '[]'::jsonb end,
    'actualizado', c.actualizado
  ));
end $$;

revoke all on function public.dito_seg_consultar(text) from public;
grant execute on function public.dito_seg_consultar(text) to anon, authenticated;
grant execute on function public.dito_dev_actualizar(text, jsonb) to authenticated;
