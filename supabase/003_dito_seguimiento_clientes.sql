-- =====================================================================
-- DitalApp-Supabase · 003 · Seguimiento para clientes (sitio público aparte)
-- El cliente entra SIN cuenta, con su N° de ticket y un código de seguimiento.
-- La página pública no puede leer ninguna tabla: solo puede llamar a la función
-- dito_seg_consultar, que devuelve lo mínimo de UN ticket si el código coincide.
-- No entrega RUT, teléfono, vendedor, nombres internos, comprobantes ni historial.
-- No toca nada fuera de dito_.
-- =====================================================================

-- Código de seguimiento de cada caso (8 caracteres, generado en el servidor).
create or replace function public.dito_seg_nuevo_codigo()
returns text language sql volatile as $$
  select upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
$$;

create or replace function public.dito_seg_poner_codigo()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- El código siempre lo pone el servidor, aunque la página mande otro.
  new.data := jsonb_set(new.data, '{codigoCliente}', to_jsonb(public.dito_seg_nuevo_codigo()));
  return new;
end $$;
drop trigger if exists dito_seg_poner_codigo on public.dito_dev_casos;
create trigger dito_seg_poner_codigo before insert on public.dito_dev_casos
  for each row execute function public.dito_seg_poner_codigo();

-- Casos que ya existían: se les asigna código.
update public.dito_dev_casos
   set data = jsonb_set(data, '{codigoCliente}', to_jsonb(public.dito_seg_nuevo_codigo()))
 where data ->> 'codigoCliente' is null;

-- El código no se puede cambiar desde la página (se suma a lo que ya protegía 001).
create or replace function public.dito_dev_actualizar(p_id text, p_cambios jsonb)
returns void language plpgsql security invoker set search_path = public as $$
begin
  if jsonb_typeof(p_cambios) <> 'object' then raise exception 'cambios inválidos'; end if;
  update public.dito_dev_casos
     set data = (data || (p_cambios - 'numero' - 'id' - 'codigoCliente')), actualizado = now()
   where id = p_id;
  if not found then raise exception 'sin permiso o caso inexistente'; end if;
end $$;

-- Registro de intentos, para frenar a quien pruebe códigos al azar.
create table if not exists public.dito_seg_intentos (
  id bigint generated always as identity primary key,
  numero text not null,
  ok boolean not null,
  ts timestamptz not null default now()
);
create index if not exists dito_seg_intentos_numero on public.dito_seg_intentos (numero, ts);
alter table public.dito_seg_intentos enable row level security;  -- sin reglas: nadie la lee desde una página

-- Consulta pública: N° de ticket + código → datos mínimos del ticket.
create or replace function public.dito_seg_consultar(p_numero text, p_codigo text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  n text := upper(regexp_replace(coalesce(p_numero, ''), '\s', '', 'g'));
  k text := upper(regexp_replace(coalesce(p_codigo, ''), '[^0-9A-Za-z]', '', 'g'));
  c public.dito_dev_casos;
  d jsonb;
  fallos int;
begin
  if length(n) = 0 or length(n) > 20 or length(k) = 0 or length(k) > 20 then
    return jsonb_build_object('error', 'no');
  end if;
  if n ~ '^\d{4}-\d+$' then n := 'DEV-' || n; end if;

  delete from public.dito_seg_intentos where ts < now() - interval '2 days';
  select count(*) into fallos from public.dito_seg_intentos
   where numero = n and ok = false and ts > now() - interval '15 minutes';
  if fallos >= 5 then return jsonb_build_object('error', 'espera'); end if;

  select * into c from public.dito_dev_casos where numero = n;
  if not found or c.data ->> 'codigoCliente' is null or upper(c.data ->> 'codigoCliente') <> k then
    insert into public.dito_seg_intentos (numero, ok) values (n, false);
    return jsonb_build_object('error', 'no');
  end if;
  insert into public.dito_seg_intentos (numero, ok) values (n, true);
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

revoke all on function public.dito_seg_consultar(text, text) from public;
grant execute on function public.dito_seg_consultar(text, text) to anon, authenticated;
grant execute on function public.dito_dev_actualizar(text, jsonb) to authenticated;
