-- =====================================================================
-- DitalApp-Gestion-Interna · 006 · Solicitudes (Procesos Showroom)
-- Requiere 004 (usuarios y cargos) y 005 (locales). Parte de cero: no trae historial.
--  · El catálogo (procesos, campos y responsables por cargo) es el vigente de la DitalApp actual.
--  · Nadie lee ni escribe las tablas de solicitudes desde la página: todo pasa por
--    funciones que validan quién es la persona, qué puede ver y qué paso puede dar.
--  · Responsables por PERSONA se asignan desde la app (no hay correos en este archivo).
-- Se puede ejecutar más de una vez. No toca nada fuera de dito_.
-- =====================================================================

-- ---------- Catálogo ----------
create table if not exists public.dito_sol_procesos (
  codigo text primary key,
  nombre text not null,
  familia text not null,
  descripcion text not null default '',
  area text not null default '',
  disponibilidad text not null default 'ACTIVO' check (disponibilidad in ('ACTIVO','BETA','CONSTRUCCION','OCULTO')),
  flujo text not null default 'ESTANDAR' check (flujo in ('ESTANDAR','PROPUESTA')),
  cierre text not null default 'CONFIRMAR' check (cierre in ('CONFIRMAR','INSTALADA','FOTO')),
  revision_local text not null default 'NUNCA' check (revision_local in ('NUNCA','SOLO_VENDEDOR','SIEMPRE')),
  solicitantes text[] not null default '{}',          -- cargos que pueden pedirlo
  sla_dias int,                                       -- plazo de gestión
  sla_corridos boolean not null default false,        -- días corridos (si no, hábiles)
  sla_defecto boolean not null default false,         -- plazo "por defecto", aún no oficial
  permite_ajuste boolean not null default false,      -- aprobar con ajuste de monto
  espera_aprobacion boolean not null default false,   -- botón "En espera de aprobación"
  monto_propuesta boolean not null default false,     -- si se informa monto, pasa al flujo con propuesta
  desde_brecha boolean not null default true,         -- se puede crear desde una brecha de la Ruta
  manual boolean not null default true,               -- se puede crear a mano
  aviso text not null default '',
  horas_confirmacion int not null default 48,
  orden int not null default 100,
  activo boolean not null default true
);
alter table public.dito_sol_procesos enable row level security;

create table if not exists public.dito_sol_campos (
  id text primary key,
  proceso text not null references public.dito_sol_procesos (codigo) on delete cascade,
  clave text not null,
  etiqueta text not null,
  tipo text not null,
  obligatorio boolean not null default false,
  opciones text[] not null default '{}',
  ayuda text not null default '',
  repetible boolean not null default false,
  es_monto boolean not null default false,
  orden int not null default 100,
  activo boolean not null default true
);
alter table public.dito_sol_campos enable row level security;

-- Responsables de cada proceso: por cargo o por persona (nunca ambos).
create table if not exists public.dito_sol_asignaciones (
  id uuid primary key default gen_random_uuid(),
  proceso text not null references public.dito_sol_procesos (codigo) on delete cascade,
  tipo text not null check (tipo in ('GESTOR','APROBADOR','OBSERVADOR')),
  cargo text references public.dito_cargos (codigo),
  usuario_id uuid references public.dito_usuarios (id),
  condicion text not null default 'SIEMPRE',
  etiqueta text not null default '',
  principal boolean not null default false,
  activo boolean not null default true,
  constraint dito_sol_asig_uno check ((cargo is null) <> (usuario_id is null))
);
alter table public.dito_sol_asignaciones enable row level security;
create unique index if not exists dito_sol_asig_cargo on public.dito_sol_asignaciones (proceso, tipo, cargo) where cargo is not null;
create unique index if not exists dito_sol_asig_persona on public.dito_sol_asignaciones (proceso, tipo, usuario_id) where usuario_id is not null;

-- El catálogo lo administran solo los administradores; el resto lo recibe por dito_sol_mi_acceso().
drop policy if exists dito_sol_procesos_admin on public.dito_sol_procesos;
create policy dito_sol_procesos_admin on public.dito_sol_procesos for all to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());
drop policy if exists dito_sol_campos_admin on public.dito_sol_campos;
create policy dito_sol_campos_admin on public.dito_sol_campos for all to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());
drop policy if exists dito_sol_asig_admin on public.dito_sol_asignaciones;
create policy dito_sol_asig_admin on public.dito_sol_asignaciones for all to authenticated
  using (public.dito_es_admin()) with check (public.dito_es_admin());
grant select, insert, update, delete on public.dito_sol_procesos, public.dito_sol_campos, public.dito_sol_asignaciones to authenticated;

-- ---------- Solicitudes e historial (sin acceso directo: solo por funciones) ----------
create table if not exists public.dito_solicitudes (
  id text primary key check (id ~ '^SOL-\d{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$'),
  proceso text not null references public.dito_sol_procesos (codigo),
  proceso_nombre text not null,
  flujo text not null default 'ESTANDAR',
  local text not null,
  estado text not null check (estado in ('RECIBIDA','INFORMACION_REQUERIDA','PENDIENTE_APROBACION','EN_GESTION','RESUELTA_POR_CONFIRMAR','RESUELTA','RECHAZADA')),
  contexto text check (contexto in ('JEFATURA_LOCAL','PROCESO','PRESUPUESTO_COMERCIAL','PROPUESTA_MARCA')),
  solicitante_id uuid not null references public.dito_usuarios (id),
  solicitante_nombre text not null default '',
  solicitante_cargo text not null default '',
  responsable_id uuid references public.dito_usuarios (id),
  responsable_nombre text not null default '',
  responsable_etiqueta text not null default '',
  gestor_id uuid references public.dito_usuarios (id),
  gestor_nombre text not null default '',
  gestor_etiqueta text not null default '',
  retorno jsonb,                                  -- a dónde vuelve después de "falta información"
  campos jsonb not null default '[]',             -- [{clave, etiqueta, tipo, valor, aprobado}]
  filas jsonb not null default '[]',              -- filas repetibles: [{CLAVE: valor}]
  propuesta jsonb,                                -- {vuelta, etapa}
  en_espera boolean not null default false,
  reabierta boolean not null default false,
  origen jsonb,                                   -- {ruta, punto} si nació de una brecha
  participantes uuid[] not null default '{}',
  sla_dias int,
  sla_corridos boolean not null default false,
  sla_defecto boolean not null default false,
  gestion_desde timestamptz,
  pausa_desde timestamptz,
  pausa_min int not null default 0,
  pausa_motivo text not null default '',
  confirmar_hasta timestamptz,
  creado timestamptz not null default now(),
  actualizado timestamptz not null default now(),
  cerrada timestamptz
);
alter table public.dito_solicitudes enable row level security;
create index if not exists dito_solicitudes_act on public.dito_solicitudes (actualizado desc);

create table if not exists public.dito_sol_historial (
  id bigint generated always as identity primary key,
  solicitud text not null references public.dito_solicitudes (id),
  ts timestamptz not null default now(),
  tipo text not null,
  titulo text not null,
  detalle text not null default '',
  autor_id uuid references public.dito_usuarios (id),
  autor_nombre text not null default '',
  autor_etiqueta text not null default '',
  adjuntos jsonb not null default '[]'            -- [{ruta, nombre, tipo, tamano}]
);
alter table public.dito_sol_historial enable row level security;
create index if not exists dito_sol_historial_sol on public.dito_sol_historial (solicitud, id);

-- ---------- Catálogo vigente (generado desde la DitalApp actual; no pisa lo que ya se ajustó en la app) ----------
insert into public.dito_sol_procesos (codigo, nombre, familia, descripcion, area, disponibilidad, flujo, cierre, revision_local, solicitantes, sla_dias, sla_corridos, sla_defecto, permite_ajuste, espera_aprobacion, monto_propuesta, desde_brecha, manual, aviso, horas_confirmacion, orden, activo) values
  ('COL-CRE-01', 'Credencial', 'COLABORADORES', 'Credencial de colaborador. El teléfono es obligatorio.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','PROJECT_MANAGER','ASISTENTE_GERENCIA','ADMINISTRATIVO','EQUIPO_COMERCIAL','GERENCIA_GENERAL']::text[], 5, false, false, false, false, false, true, true, '', 48, 10, true),
  ('COL-FIR-01', 'Pie de firma', 'COLABORADORES', 'Creación o actualización del pie de firma corporativo. Al recibirlo, marcas que quedó instalado.', 'Marketing', 'ACTIVO', 'ESTANDAR', 'INSTALADA', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','PROJECT_MANAGER','ASISTENTE_GERENCIA','ADMINISTRATIVO','EQUIPO_COMERCIAL','GERENCIA_GENERAL']::text[], 5, false, false, false, false, false, true, true, '', 48, 20, true),
  ('EXP-HOR-01', 'Horarios de atención', 'EXPERIENCIA', 'Creación, actualización o reposición del horario de atención del local. El horario lo obtiene Experiencia.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, true, true, '', 48, 10, true),
  ('EXP-SEN-01', 'Señalizaciones', 'EXPERIENCIA', 'Creación, actualización o reposición de señalizaciones del local.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, true, true, '', 48, 20, true),
  ('EXP-ORG-01', 'Organigrama del local', 'EXPERIENCIA', 'Creación, actualización o reposición del organigrama visible del local.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, true, true, '', 48, 30, true),
  ('EXP-FEE-01', 'Ficha de eficiencia energética', 'DOCUMENTACION', 'Fichas de eficiencia energética por modelo.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, true, true, '', 48, 20, true),
  ('EXP-SEG-01', 'Elementos de seguridad opcional', 'DOCUMENTACION', 'Fichas de elementos de seguridad opcional por modelo.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, true, true, '', 48, 30, true),
  ('EXP-OTR-01', 'Otra solicitud de Experiencia', 'EXPERIENCIA', 'Necesidades del local que no calzan en otro proceso. Si informas un monto, pasa al flujo con propuesta.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES','EQUIPO_COMERCIAL','JEFATURA_MARKETING','VENDEDOR','ASISTENTE_JUNIOR']::text[], 5, false, true, true, false, true, true, true, '', 48, 70, true),
  ('COL-TI-01', 'Habilitación tecnológica de colaborador', 'COLABORADORES', 'Computador, correo corporativo, accesos a plataformas, credenciales digitales, red/WiFi y habilitacion TI de colaboradores.', 'TI', 'CONSTRUCCION', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 5, false, false, false, false, false, false, true, '', 48, 40, true),
  ('COL-TI-02', 'Soporte TI', 'COLABORADORES', 'Problemas o soporte tecnologico posterior a la habilitacion: equipos, red, correo, plataformas y accesos.', 'TI', 'CONSTRUCCION', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','ADMINISTRATIVO','EQUIPO_COMERCIAL']::text[], 5, false, false, false, false, false, false, true, '', 48, 50, true),
  ('COL-UNF-01', 'Uniformes', 'COLABORADORES', 'Solicitud o reposicion de uniforme de colaborador.', 'Por definir', 'CONSTRUCCION', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','ADMINISTRATIVO','EQUIPO_COMERCIAL']::text[], null, false, false, false, false, false, true, true, '', 48, 30, true),
  ('UNI-PED-01', 'Creación / notificación de pedido', 'UNIDADES', 'Creacion o notificacion de pedido de unidad para avanzar la gestion comercial.', 'Por definir', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], null, false, false, false, false, false, false, true, '', 48, 110, true),
  ('UNI-GES-01', 'Gestión de unidad', 'UNIDADES', 'Gestion general sobre una unidad cuando el requerimiento no corresponde a traslado, bonificacion u otro proceso especifico.', 'Por definir', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], null, false, false, false, false, false, false, true, '', 48, 130, true),
  ('UNI-DEV-01', 'Devolución web', 'UNIDADES', 'Gestion de devolucion de reserva/pago web. Mantener trazabilidad de solicitud, validacion, aprobaciones y deposito.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_ZONAL','JEFATURA_MARCA','GERENCIA_VENTAS','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','ADMINISTRATIVO']::text[], null, false, false, true, false, false, false, true, '', 48, 140, true),
  ('UNI-VUE-01', 'Vuelto de negocio', 'UNIDADES', 'Gestion de diferencia entre VPP y pie / vuelto de negocio, incluyendo validacion y deposito.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_ZONAL','JEFATURA_MARCA','GERENCIA_VENTAS','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','ADMINISTRATIVO']::text[], null, false, false, true, false, false, false, true, '', 48, 150, true),
  ('UNI-PAT-01', 'Patentes definitivas', 'UNIDADES', 'Solicitud y seguimiento de patente definitiva del vehiculo.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_ZONAL','JEFATURA_MARCA','GERENCIA_VENTAS','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','ADMINISTRATIVO']::text[], null, false, false, false, false, false, false, true, '', 48, 160, true),
  ('UNI-FAC-01', 'Facturación', 'UNIDADES', 'Solicitud o gestion de facturacion asociada a unidad/operacion.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_ZONAL','JEFATURA_MARCA','GERENCIA_VENTAS','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','ADMINISTRATIVO']::text[], null, false, false, false, false, false, false, true, '', 48, 170, true),
  ('UNI-USA-01', 'Toma de usados', 'UNIDADES', 'Solicitud asociada a toma/evaluacion de vehiculo usado dentro de una operacion.', 'Toma de Usados', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], null, false, false, false, false, false, false, true, '', 48, 180, true),
  ('INS-PED-01', 'Pedido de insumos · clásico', 'INSUMOS_SHOWROOM', 'Solicitud clasica de insumos: el usuario selecciona insumo, cantidad requerida, motivo y puede adjuntar/comentar.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','ADMINISTRATIVO','EQUIPO_COMERCIAL']::text[], null, false, false, false, false, false, true, true, '', 48, 200, true),
  ('INS-200-01', 'Reposición de insumos 2.0', 'INSUMOS_SHOWROOM', 'El local informa solo stock actual. El sistema calcula la reposicion requerida usando una recomendacion dinamica por local, insumo y periodo.', 'Administracion', 'BETA', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','ADMINISTRATIVO','EQUIPO_COMERCIAL']::text[], null, false, false, false, false, false, false, true, '', 48, 210, true),
  ('INS-ZEX-01', 'Zonas de experiencia', 'EXPERIENCIA', 'Zona de café, zona niños, recepción o sala. Experiencia y la Gerencia de Marca acuerdan la propuesta antes de pasar a Gerencia Comercial.', 'Experiencia de Clientes', 'ACTIVO', 'PROPUESTA', 'FOTO', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 14, true, false, false, false, false, true, true, 'El café y los consumibles de la zona de café se piden en Insumos.', 48, 40, true),
  ('INS-MOB-01', 'Mobiliario y equipamiento', 'EXPERIENCIA', 'Mobiliario y equipamiento del local. Experiencia y la Gerencia de Marca acuerdan la propuesta antes de pasar a Gerencia Comercial.', 'Experiencia de Clientes', 'ACTIVO', 'PROPUESTA', 'FOTO', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 14, true, false, true, false, false, true, true, '', 48, 50, true),
  ('INS-MAN-01', 'Instalaciones e infraestructura', 'EXPERIENCIA', 'Reparaciones, mantención e infraestructura del local. Experiencia y la Gerencia de Marca acuerdan la propuesta antes de pasar a Gerencia Comercial.', 'Experiencia de Clientes', 'ACTIVO', 'PROPUESTA', 'FOTO', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 14, true, false, true, false, false, true, true, '', 48, 60, true),
  ('COM-PME-01', 'Patente de modelo / exhibicion', 'DOCUMENTACION', 'Patente de modelo o de exhibición para el showroom.', 'Marketing', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES','VENDEDOR','ASISTENTE_JUNIOR']::text[], 5, false, false, false, false, false, true, true, '', 48, 15, true),
  ('COM-MAT-01', 'Banderas y materiales de Marketing', 'COMERCIAL', 'Banderas, gráficas, POP, pendones y otros materiales de Marketing.', 'Marketing', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES','VENDEDOR','ASISTENTE_JUNIOR']::text[], 5, false, false, false, false, false, true, true, '', 48, 20, true),
  ('OTR-COM-01', 'Comisiones de Ventas', 'OTROS', 'Gestion operativa de comisiones de ventas y planillas relacionadas.', 'Project Management', 'OCULTO', 'ESTANDAR', 'CONFIRMAR', 'NUNCA', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','ADMINISTRATIVO','EQUIPO_COMERCIAL']::text[], null, false, false, false, false, false, false, true, '', 48, 400, true),
  ('UNI-DOC-PAI', 'PAI / Precio', 'DOCUMENTACION', 'PAI de precio por marca para la sala de ventas.', 'Marketing', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES','VENDEDOR','ASISTENTE_JUNIOR']::text[], 5, false, false, false, true, false, true, true, '', 48, 10, true),
  ('UNI-DOC-FIC', 'Ficha de producto (impresa)', 'DOCUMENTACION', 'Fichas de producto impresas por modelo.', 'Experiencia de Clientes', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['VENDEDOR','ASISTENTE_JUNIOR','JEFATURA_LOCAL','GERENCIA_MARCA','GERENCIA_COMERCIAL','EXPERIENCIA_CLIENTES']::text[], 5, false, true, false, false, false, true, true, '', 48, 40, true),
  ('COM-OTR-01', 'Otra solicitud de Marketing', 'COMERCIAL', 'Necesidades de Marketing que no son banderas ni materiales.', 'Marketing', 'ACTIVO', 'ESTANDAR', 'CONFIRMAR', 'SOLO_VENDEDOR', array['JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_VENTAS','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','JEFATURA_MARKETING','EQUIPO_COMERCIAL','EXPERIENCIA_CLIENTES','VENDEDOR','ASISTENTE_JUNIOR']::text[], 5, false, true, false, false, false, false, true, '', 48, 30, true)
on conflict (codigo) do nothing;

insert into public.dito_sol_campos (id, proceso, clave, etiqueta, tipo, obligatorio, opciones, ayuda, repetible, es_monto, orden, activo) values
  ('COL-CRE-01-NOMBRE_COLABORADOR', 'COL-CRE-01', 'NOMBRE_COLABORADOR', 'Nombre colaborador', 'TEXT', true, array[]::text[], 'Puede ser el propio solicitante u otro colaborador.', false, false, 10, true),
  ('COL-CRE-01-CARGO', 'COL-CRE-01', 'CARGO', 'Cargo', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('COL-CRE-01-TELEFONO', 'COL-CRE-01', 'TELEFONO', 'Número de teléfono', 'PHONE', true, array[]::text[], 'Siempre obligatorio.', false, false, 30, true),
  ('COL-CRE-01-EMAIL_CORPORATIVO', 'COL-CRE-01', 'EMAIL_CORPORATIVO', 'Correo corporativo', 'EMAIL', false, array[]::text[], '', false, false, 40, true),
  ('COL-CRE-01-TIPO_CREDENCIAL', 'COL-CRE-01', 'TIPO_CREDENCIAL', 'Tipo de solicitud', 'SELECT', true, array['Nueva','Reposición','Actualización de datos']::text[], '', false, false, 50, true),
  ('COL-CRE-01-MOTIVO', 'COL-CRE-01', 'MOTIVO', 'Motivo / detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 70, true),
  ('COL-CRE-01-OBSERVACIONES', 'COL-CRE-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 80, true),
  ('COL-FIR-01-NOMBRE_COLABORADOR', 'COL-FIR-01', 'NOMBRE_COLABORADOR', 'Nombre colaborador', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('COL-FIR-01-CARGO', 'COL-FIR-01', 'CARGO', 'Cargo', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('COL-FIR-01-TELEFONO', 'COL-FIR-01', 'TELEFONO', 'Número de teléfono', 'PHONE', true, array[]::text[], 'Obligatorio para pie de firma.', false, false, 30, true),
  ('COL-FIR-01-EMAIL_CORPORATIVO', 'COL-FIR-01', 'EMAIL_CORPORATIVO', 'Correo corporativo', 'EMAIL', true, array[]::text[], '', false, false, 40, true),
  ('COL-FIR-01-TIPO_SOLICITUD', 'COL-FIR-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Creación','Actualización']::text[], '', false, false, 50, true),
  ('COL-FIR-01-OBSERVACIONES', 'COL-FIR-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 60, true),
  ('COL-TI-01-NOMBRE_COLABORADOR', 'COL-TI-01', 'NOMBRE_COLABORADOR', 'Colaborador', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('COL-TI-01-CARGO', 'COL-TI-01', 'CARGO', 'Cargo', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('COL-TI-01-TIPO_NECESIDAD', 'COL-TI-01', 'TIPO_NECESIDAD', 'Tipo de necesidad', 'SELECT', true, array['Computador','Correo corporativo','Acceso a plataforma','Credencial digital','Red / WiFi','Otro']::text[], '', false, false, 30, true),
  ('COL-TI-01-PLATAFORMA', 'COL-TI-01', 'PLATAFORMA', 'Plataforma / sistema', 'TEXT', false, array[]::text[], '', false, false, 40, true),
  ('COL-TI-01-DETALLE', 'COL-TI-01', 'DETALLE', 'Detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 50, true),
  ('COL-TI-01-FECHA_REQUERIDA', 'COL-TI-01', 'FECHA_REQUERIDA', 'Fecha requerida', 'DATE', false, array[]::text[], '', false, false, 60, true),
  ('COL-TI-01-CONTACTO', 'COL-TI-01', 'CONTACTO', 'Teléfono de contacto', 'PHONE', false, array[]::text[], '', false, false, 70, true),
  ('COL-TI-01-OBSERVACIONES', 'COL-TI-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 80, true),
  ('COL-TI-02-TIPO_INCIDENCIA', 'COL-TI-02', 'TIPO_INCIDENCIA', 'Tipo de incidencia', 'SELECT', true, array['Equipo','Correo','Plataforma','Red / WiFi','Acceso','Otro']::text[], '', false, false, 10, false),
  ('COL-TI-02-EQUIPO_SISTEMA', 'COL-TI-02', 'EQUIPO_SISTEMA', 'Equipo / sistema afectado', 'TEXT', false, array[]::text[], '', false, false, 20, false),
  ('COL-TI-02-DETALLE', 'COL-TI-02', 'DETALLE', 'Detalle del problema', 'TEXTAREA', true, array[]::text[], '', false, false, 30, false),
  ('COL-TI-02-URGENCIA', 'COL-TI-02', 'URGENCIA', 'Urgencia', 'SELECT', true, array['Normal','Alta','Crítica']::text[], '', false, false, 40, false),
  ('COL-UNF-01-NOMBRE_COLABORADOR', 'COL-UNF-01', 'NOMBRE_COLABORADOR', 'Colaborador', 'TEXT', true, array[]::text[], '', false, false, 10, false),
  ('COL-UNF-01-TIPO_PRENDA', 'COL-UNF-01', 'TIPO_PRENDA', 'Tipo de prenda', 'SELECT', true, array['Camisa / blusa','Polera','Chaqueta','Pantalón','Otro']::text[], '', false, false, 20, false),
  ('COL-UNF-01-TALLA', 'COL-UNF-01', 'TALLA', 'Talla', 'TEXT', true, array[]::text[], '', false, false, 30, false),
  ('COL-UNF-01-CANTIDAD', 'COL-UNF-01', 'CANTIDAD', 'Cantidad', 'NUMBER', true, array[]::text[], '', false, false, 40, false),
  ('COL-UNF-01-MOTIVO', 'COL-UNF-01', 'MOTIVO', 'Motivo', 'SELECT', true, array['Ingreso','Reposición','Cambio de talla','Daño','Otro']::text[], '', false, false, 50, false),
  ('COL-UNF-01-OBSERVACIONES', 'COL-UNF-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 60, false),
  ('INS-200-01-INSUMO', 'INS-200-01', 'INSUMO', 'Insumo', 'CATALOG_ITEM', true, array[]::text[], '', true, false, 10, true),
  ('INS-200-01-STOCK_ACTUAL', 'INS-200-01', 'STOCK_ACTUAL', 'Stock actual', 'NUMBER', true, array[]::text[], '', true, false, 20, true),
  ('INS-200-01-CANTIDAD_RECOMENDADA', 'INS-200-01', 'CANTIDAD_RECOMENDADA', 'Cantidad recomendada del período', 'INTERNAL_NUMBER', false, array[]::text[], '', true, false, 30, true),
  ('INS-200-01-CANTIDAD_REPOSICION', 'INS-200-01', 'CANTIDAD_REPOSICION', 'Cantidad a reponer', 'INTERNAL_NUMBER', false, array[]::text[], 'Se calcula después de informar stock; no se muestra antes del envío.', true, false, 40, true),
  ('INS-200-01-MESES_REFERENCIA', 'INS-200-01', 'MESES_REFERENCIA', 'Meses de referencia utilizados', 'INTERNAL_NUMBER', false, array[]::text[], '', false, false, 50, true),
  ('INS-200-01-CONFIANZA_MODELO', 'INS-200-01', 'CONFIANZA_MODELO', 'Confianza del cálculo', 'INTERNAL_TEXT', false, array['Inicial','Media','Alta']::text[], '', false, false, 60, true),
  ('INS-200-01-VERSION_REGLA', 'INS-200-01', 'VERSION_REGLA', 'Versión de regla utilizada', 'INTERNAL_TEXT', false, array[]::text[], '', false, false, 70, true),
  ('INS-200-01-COMENTARIO_POSTERIOR', 'INS-200-01', 'COMENTARIO_POSTERIOR', 'Comentario de la reposición', 'TEXTAREA', false, array[]::text[], '', false, false, 80, true),
  ('INS-MAN-01-SECTOR', 'INS-MAN-01', 'SECTOR', 'Sector / ubicación', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('INS-MAN-01-TIPO_PROBLEMA', 'INS-MAN-01', 'TIPO_PROBLEMA', 'Tipo de necesidad', 'SELECT', true, array['Reparación','Mantención','Instalación','Pintura','Electricidad','Gasfitería','Infraestructura','Otro']::text[], '', false, false, 20, true),
  ('INS-MAN-01-DESCRIPCION', 'INS-MAN-01', 'DESCRIPCION', 'Descripción', 'TEXTAREA', true, array[]::text[], '', false, false, 30, true),
  ('INS-MAN-01-URGENCIA', 'INS-MAN-01', 'URGENCIA', 'Urgencia', 'SELECT', true, array['Normal','Alta','Crítica']::text[], '', false, false, 40, true),
  ('INS-MAN-01-MONTO_PRESUPUESTO', 'INS-MAN-01', 'MONTO_PRESUPUESTO', 'Monto presupuesto', 'CURRENCY', false, array[]::text[], '', false, true, 50, true),
  ('INS-MAN-01-PROVEEDOR', 'INS-MAN-01', 'PROVEEDOR', 'Proveedor / referencia', 'TEXT', false, array[]::text[], '', false, false, 60, true),
  ('INS-MOB-01-ELEMENTO', 'INS-MOB-01', 'ELEMENTO', 'Elemento', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('INS-MOB-01-CANTIDAD', 'INS-MOB-01', 'CANTIDAD', 'Cantidad', 'NUMBER', true, array[]::text[], '', false, false, 20, true),
  ('INS-MOB-01-MOTIVO', 'INS-MOB-01', 'MOTIVO', 'Motivo', 'SELECT', true, array['Reposición','Daño','Faltante','Implementación','Mejora','Otro']::text[], '', false, false, 30, true),
  ('INS-MOB-01-DESCRIPCION', 'INS-MOB-01', 'DESCRIPCION', 'Descripción / especificación', 'TEXTAREA', true, array[]::text[], '', false, false, 40, true),
  ('INS-MOB-01-MONTO_PRESUPUESTO', 'INS-MOB-01', 'MONTO_PRESUPUESTO', 'Monto presupuesto', 'CURRENCY', false, array[]::text[], '', false, true, 50, true),
  ('INS-MOB-01-PROVEEDOR', 'INS-MOB-01', 'PROVEEDOR', 'Proveedor / referencia', 'TEXT', false, array[]::text[], '', false, false, 60, true),
  ('INS-PED-01-INSUMO', 'INS-PED-01', 'INSUMO', 'Insumo', 'CATALOG_ITEM', true, array[]::text[], 'Se alimentará desde 16_CatalogoInsumos.', true, false, 10, true),
  ('INS-PED-01-CANTIDAD_SOLICITADA', 'INS-PED-01', 'CANTIDAD_SOLICITADA', 'Cantidad solicitada', 'NUMBER', true, array[]::text[], '', true, false, 20, true),
  ('INS-PED-01-MOTIVO_REPOSICION', 'INS-PED-01', 'MOTIVO_REPOSICION', 'Motivo de reposición', 'SELECT', true, array['Consumo normal','Quiebre de stock','Aumento de demanda','Nuevo requerimiento','Daño / pérdida','Otro']::text[], '', true, false, 30, true),
  ('INS-PED-01-COMENTARIO_ITEM', 'INS-PED-01', 'COMENTARIO_ITEM', 'Comentario', 'TEXTAREA', false, array[]::text[], 'Comentario opcional por línea.', true, false, 40, true),
  ('INS-PED-01-COMENTARIO_GENERAL', 'INS-PED-01', 'COMENTARIO_GENERAL', 'Comentario general', 'TEXTAREA', false, array[]::text[], '', false, false, 90, true),
  ('INS-ZEX-01-ZONA', 'INS-ZEX-01', 'ZONA', 'Zona de experiencia', 'SELECT', true, array['Zona de café','Zona niños','Recepción / espera','Sala de ventas','Otra']::text[], '', false, false, 10, true),
  ('INS-ZEX-01-TIPO_NECESIDAD', 'INS-ZEX-01', 'TIPO_NECESIDAD', 'Tipo de necesidad', 'SELECT', true, array['Reposición','Reparación','Implementación','Mejora','Limpieza / orden','Otro']::text[], '', false, false, 20, true),
  ('INS-ZEX-01-DESCRIPCION', 'INS-ZEX-01', 'DESCRIPCION', 'Descripción', 'TEXTAREA', true, array[]::text[], '', false, false, 30, true),
  ('INS-ZEX-01-PRIORIDAD', 'INS-ZEX-01', 'PRIORIDAD', 'Prioridad', 'SELECT', false, array['Normal','Alta']::text[], '', false, false, 40, true),
  ('INS-ZEX-01-OBSERVACIONES', 'INS-ZEX-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 50, true),
  ('OTR-COM-01-PERIODO', 'OTR-COM-01', 'PERIODO', 'Período de comisión', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('OTR-COM-01-COLABORADOR', 'OTR-COM-01', 'COLABORADOR', 'Colaborador / vendedor', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('OTR-COM-01-TIPO_SOLICITUD', 'OTR-COM-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Consulta','Diferencia','Corrección','Revisión','Otro']::text[], '', false, false, 30, true),
  ('OTR-COM-01-MONTO_REFERENCIA', 'OTR-COM-01', 'MONTO_REFERENCIA', 'Monto de referencia', 'CURRENCY', false, array[]::text[], '', false, true, 40, true),
  ('OTR-COM-01-DETALLE', 'OTR-COM-01', 'DETALLE', 'Detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 50, true),
  ('UNI-DEV-01-CLIENTE', 'UNI-DEV-01', 'CLIENTE', 'Cliente', 'TEXT', true, array[]::text[], '', false, false, 10, false),
  ('UNI-DEV-01-RUT', 'UNI-DEV-01', 'RUT', 'RUT', 'TEXT', true, array[]::text[], '', false, false, 20, false),
  ('UNI-DEV-01-NV_OPERACION', 'UNI-DEV-01', 'NV_OPERACION', 'NV / Nº operación', 'TEXT', false, array[]::text[], '', false, false, 30, false),
  ('UNI-DEV-01-MONTO_DEVOLUCION', 'UNI-DEV-01', 'MONTO_DEVOLUCION', 'Monto a devolver', 'CURRENCY', true, array[]::text[], '', false, true, 40, false),
  ('UNI-DEV-01-MOTIVO', 'UNI-DEV-01', 'MOTIVO', 'Motivo', 'TEXTAREA', true, array[]::text[], '', false, false, 50, false),
  ('UNI-DEV-01-BANCO', 'UNI-DEV-01', 'BANCO', 'Banco', 'TEXT', true, array[]::text[], '', false, false, 60, false),
  ('UNI-DEV-01-TIPO_CUENTA', 'UNI-DEV-01', 'TIPO_CUENTA', 'Tipo de cuenta', 'SELECT', true, array['Cuenta corriente','Cuenta vista','Cuenta RUT','Cuenta de ahorro','Otro']::text[], '', false, false, 70, false),
  ('UNI-DEV-01-NUMERO_CUENTA', 'UNI-DEV-01', 'NUMERO_CUENTA', 'Nº de cuenta', 'TEXT', true, array[]::text[], '', false, false, 80, false),
  ('UNI-DEV-01-EMAIL_CLIENTE', 'UNI-DEV-01', 'EMAIL_CLIENTE', 'Correo cliente', 'EMAIL', false, array[]::text[], '', false, false, 90, false),
  ('UNI-FAC-01-VIN', 'UNI-FAC-01', 'VIN', 'VIN', 'VIN', false, array[]::text[], '', false, false, 10, true),
  ('UNI-FAC-01-NV_OPERACION', 'UNI-FAC-01', 'NV_OPERACION', 'NV / Nº operación', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('UNI-FAC-01-CLIENTE_RAZON_SOCIAL', 'UNI-FAC-01', 'CLIENTE_RAZON_SOCIAL', 'Cliente / Razón social', 'TEXT', true, array[]::text[], '', false, false, 30, true),
  ('UNI-FAC-01-RUT', 'UNI-FAC-01', 'RUT', 'RUT', 'TEXT', true, array[]::text[], '', false, false, 40, true),
  ('UNI-FAC-01-TIPO_REQUERIMIENTO', 'UNI-FAC-01', 'TIPO_REQUERIMIENTO', 'Tipo de requerimiento', 'SELECT', true, array['Emitir factura','Corregir factura','Reemitir','Nota de crédito / revisión','Otro']::text[], '', false, false, 50, true),
  ('UNI-FAC-01-DETALLE', 'UNI-FAC-01', 'DETALLE', 'Detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 60, true),
  ('UNI-GES-01-VIN', 'UNI-GES-01', 'VIN', 'VIN', 'VIN', true, array[]::text[], '', false, false, 10, false),
  ('UNI-GES-01-MARCA', 'UNI-GES-01', 'MARCA', 'Marca', 'TEXT', true, array[]::text[], '', false, false, 20, false),
  ('UNI-GES-01-MODELO', 'UNI-GES-01', 'MODELO', 'Modelo', 'TEXT', true, array[]::text[], '', false, false, 30, false),
  ('UNI-GES-01-TIPO_GESTION', 'UNI-GES-01', 'TIPO_GESTION', 'Tipo de gestión', 'SELECT', true, array['Regularización','Documentación','Corrección de datos','Coordinación','Otro']::text[], '', false, false, 40, false),
  ('UNI-GES-01-DETALLE', 'UNI-GES-01', 'DETALLE', 'Detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 50, false),
  ('UNI-GES-01-FECHA_REQUERIDA', 'UNI-GES-01', 'FECHA_REQUERIDA', 'Fecha requerida', 'DATE', false, array[]::text[], '', false, false, 60, false),
  ('UNI-PAT-01-VIN', 'UNI-PAT-01', 'VIN', 'VIN', 'VIN', true, array[]::text[], '', false, false, 10, true),
  ('UNI-PAT-01-MARCA', 'UNI-PAT-01', 'MARCA', 'Marca', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('UNI-PAT-01-MODELO', 'UNI-PAT-01', 'MODELO', 'Modelo', 'TEXT', true, array[]::text[], '', false, false, 30, true),
  ('UNI-PAT-01-NV_OPERACION', 'UNI-PAT-01', 'NV_OPERACION', 'NV / Nº operación', 'TEXT', false, array[]::text[], '', false, false, 40, true),
  ('UNI-PAT-01-TIPO_SOLICITUD', 'UNI-PAT-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Nueva patente','Seguimiento','Corrección']::text[], '', false, false, 50, true),
  ('UNI-PAT-01-FECHA_REQUERIDA', 'UNI-PAT-01', 'FECHA_REQUERIDA', 'Fecha requerida / entrega comprometida', 'DATE', false, array[]::text[], '', false, false, 60, true),
  ('UNI-PAT-01-OBSERVACIONES', 'UNI-PAT-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 70, true),
  ('UNI-PED-01-MARCA', 'UNI-PED-01', 'MARCA', 'Marca', 'TEXT', true, array[]::text[], '', false, false, 10, false),
  ('UNI-PED-01-MODELO', 'UNI-PED-01', 'MODELO', 'Modelo', 'TEXT', true, array[]::text[], '', false, false, 20, false),
  ('UNI-PED-01-VERSION', 'UNI-PED-01', 'VERSION', 'Versión', 'TEXT', false, array[]::text[], '', false, false, 30, false),
  ('UNI-PED-01-COLOR', 'UNI-PED-01', 'COLOR', 'Color', 'TEXT', false, array[]::text[], '', false, false, 40, false),
  ('UNI-PED-01-CANTIDAD', 'UNI-PED-01', 'CANTIDAD', 'Cantidad', 'NUMBER', true, array[]::text[], '', false, false, 50, false),
  ('UNI-PED-01-MOTIVO', 'UNI-PED-01', 'MOTIVO', 'Motivo / detalle', 'TEXTAREA', true, array[]::text[], '', false, false, 60, false),
  ('UNI-USA-01-CLIENTE', 'UNI-USA-01', 'CLIENTE', 'Cliente', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('UNI-USA-01-RUT', 'UNI-USA-01', 'RUT', 'RUT', 'TEXT', false, array[]::text[], '', false, false, 20, true),
  ('UNI-USA-01-MARCA_USADO', 'UNI-USA-01', 'MARCA_USADO', 'Marca vehículo usado', 'TEXT', true, array[]::text[], '', false, false, 30, true),
  ('UNI-USA-01-MODELO_USADO', 'UNI-USA-01', 'MODELO_USADO', 'Modelo vehículo usado', 'TEXT', true, array[]::text[], '', false, false, 40, true),
  ('UNI-USA-01-ANIO', 'UNI-USA-01', 'ANIO', 'Año', 'NUMBER', true, array[]::text[], '', false, false, 50, true),
  ('UNI-USA-01-PATENTE', 'UNI-USA-01', 'PATENTE', 'Patente', 'TEXT', true, array[]::text[], '', false, false, 60, true),
  ('UNI-USA-01-KILOMETRAJE', 'UNI-USA-01', 'KILOMETRAJE', 'Kilometraje', 'NUMBER', true, array[]::text[], '', false, false, 70, true),
  ('UNI-USA-01-VALOR_ESPERADO', 'UNI-USA-01', 'VALOR_ESPERADO', 'Valor esperado / referencia', 'CURRENCY', false, array[]::text[], '', false, true, 80, true),
  ('UNI-USA-01-DETALLE', 'UNI-USA-01', 'DETALLE', 'Detalle / antecedentes', 'TEXTAREA', false, array[]::text[], '', false, false, 90, true),
  ('UNI-VUE-01-CLIENTE', 'UNI-VUE-01', 'CLIENTE', 'Cliente', 'TEXT', true, array[]::text[], '', false, false, 10, true),
  ('UNI-VUE-01-RUT', 'UNI-VUE-01', 'RUT', 'RUT', 'TEXT', true, array[]::text[], '', false, false, 20, true),
  ('UNI-VUE-01-NV_OPERACION', 'UNI-VUE-01', 'NV_OPERACION', 'NV', 'TEXT', true, array[]::text[], '', false, false, 30, true),
  ('UNI-VUE-01-VPP', 'UNI-VUE-01', 'VPP', 'VPP', 'CURRENCY', true, array[]::text[], '', false, true, 40, true),
  ('UNI-VUE-01-PIE_PAGADO', 'UNI-VUE-01', 'PIE_PAGADO', 'Pie pagado', 'CURRENCY', true, array[]::text[], '', false, true, 50, true),
  ('UNI-VUE-01-MONTO_SOLICITADO', 'UNI-VUE-01', 'MONTO_SOLICITADO', 'Monto de vuelto calculado', 'CALCULATED_CURRENCY', true, array[]::text[], '', false, true, 60, true),
  ('UNI-VUE-01-MOTIVO', 'UNI-VUE-01', 'MOTIVO', 'Motivo / antecedente', 'TEXTAREA', true, array[]::text[], '', false, false, 70, true),
  ('UNI-VUE-01-DATOS_PAGO', 'UNI-VUE-01', 'DATOS_PAGO', 'Datos para depósito / devolución', 'TEXTAREA', true, array[]::text[], '', false, false, 80, true),
  ('EXP-HOR-01-TIPO_SOLICITUD', 'EXP-HOR-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Nuevo','Actualización','Reposición']::text[], '', false, false, 10, true),
  ('EXP-HOR-01-EXPLICACION', 'EXP-HOR-01', 'EXPLICACION', 'Explicación / motivo', 'TEXTAREA', true, array[]::text[], '', false, false, 20, true),
  ('EXP-SEN-01-TIPO_SOLICITUD', 'EXP-SEN-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Nueva señalización','Actualización','Reposición','Corrección']::text[], '', false, false, 10, true),
  ('EXP-SEN-01-DETALLE', 'EXP-SEN-01', 'DETALLE', '¿Qué cambios se requieren o qué está mal?', 'TEXTAREA', true, array[]::text[], '', false, false, 20, true),
  ('EXP-ORG-01-TIPO_SOLICITUD', 'EXP-ORG-01', 'TIPO_SOLICITUD', 'Tipo de solicitud', 'SELECT', true, array['Nuevo','Actualización','Reposición']::text[], '', false, false, 10, true),
  ('EXP-ORG-01-CAMBIOS', 'EXP-ORG-01', 'CAMBIOS', '¿Qué cambios se requieren o qué está mal?', 'TEXTAREA', true, array[]::text[], '', false, false, 20, true),
  ('EXP-FEE-01-MODELO', 'EXP-FEE-01', 'MODELO', 'Modelo', 'MODEL_SELECT', true, array[]::text[], 'Elige el modelo de la lista de precios. Si no aparece, elige "Otro" y escríbelo.', true, false, 10, true),
  ('EXP-FEE-01-CANTIDAD', 'EXP-FEE-01', 'CANTIDAD', 'Cantidad', 'NUMBER', false, array[]::text[], '', true, false, 20, true),
  ('EXP-FEE-01-OBSERVACIONES', 'EXP-FEE-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 30, true),
  ('EXP-SEG-01-MODELO', 'EXP-SEG-01', 'MODELO', 'Modelo', 'MODEL_SELECT', true, array[]::text[], 'Elige el modelo de la lista de precios. Si no aparece, elige "Otro" y escríbelo.', true, false, 10, true),
  ('EXP-SEG-01-CANTIDAD', 'EXP-SEG-01', 'CANTIDAD', 'Cantidad', 'NUMBER', false, array[]::text[], '', true, false, 20, true),
  ('EXP-SEG-01-OBSERVACIONES', 'EXP-SEG-01', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 30, true),
  ('UNI-DOC-FIC-MODELO', 'UNI-DOC-FIC', 'MODELO', 'Modelo', 'MODEL_SELECT', true, array[]::text[], 'Elige el modelo de la lista de precios. Si no aparece, elige "Otro" y escríbelo.', true, false, 10, true),
  ('UNI-DOC-FIC-CANTIDAD', 'UNI-DOC-FIC', 'CANTIDAD', 'Cantidad', 'NUMBER', false, array[]::text[], '', true, false, 20, true),
  ('UNI-DOC-FIC-OBSERVACIONES', 'UNI-DOC-FIC', 'OBSERVACIONES', 'Observaciones', 'TEXTAREA', false, array[]::text[], '', false, false, 30, true),
  ('EXP-OTR-01-DETALLE', 'EXP-OTR-01', 'DETALLE', 'Detalle de la necesidad', 'TEXTAREA', true, array[]::text[], '', false, false, 10, true),
  ('EXP-OTR-01-PRIORIDAD', 'EXP-OTR-01', 'PRIORIDAD', 'Prioridad', 'SELECT', true, array['Normal','Alta','Crítica / impide operación']::text[], '', false, false, 20, true),
  ('EXP-OTR-01-MONTO_PRESUPUESTO', 'EXP-OTR-01', 'MONTO_PRESUPUESTO', 'Monto de presupuesto (si existe)', 'CURRENCY', false, array[]::text[], 'Si informas un monto, la solicitud pasa al flujo con propuesta (Experiencia y Gerencia de Marca, luego Gerencia Comercial).', false, true, 30, true),
  ('COM-PME-01-MARCA', 'COM-PME-01', 'MARCA', 'Marca', 'BRAND_SELECT', true, array[]::text[], '', false, false, 10, true),
  ('COM-PME-01-TIPO_PATENTE', 'COM-PME-01', 'TIPO_PATENTE', 'Tipo de patente', 'SELECT', true, array['Modelo','Exhibición']::text[], '', false, false, 20, true),
  ('COM-PME-01-CANTIDAD', 'COM-PME-01', 'CANTIDAD', 'Cantidad', 'NUMBER', true, array[]::text[], '', false, false, 30, true),
  ('COM-PME-01-MOTIVO', 'COM-PME-01', 'MOTIVO', 'Motivo / detalle', 'TEXTAREA', false, array[]::text[], '', false, false, 40, true),
  ('COM-OTR-01-DETALLE', 'COM-OTR-01', 'DETALLE', '¿Qué necesitas?', 'TEXTAREA', true, array[]::text[], '', false, false, 10, true),
  ('COM-OTR-01-MARCA', 'COM-OTR-01', 'MARCA', 'Marca (si aplica)', 'BRAND_SELECT', false, array[]::text[], '', false, false, 20, true),
  ('COM-OTR-01-PRIORIDAD', 'COM-OTR-01', 'PRIORIDAD', 'Prioridad', 'SELECT', true, array['Normal','Alta']::text[], '', false, false, 30, true),
  ('COM-MAT-01-TIPO_MATERIAL', 'COM-MAT-01', 'TIPO_MATERIAL', 'Tipo de material', 'SELECT', true, array['Bandera','Gráfica','POP','Pendón','Otro']::text[], '', false, false, 10, true),
  ('COM-MAT-01-MARCA', 'COM-MAT-01', 'MARCA', 'Marca', 'BRAND_SELECT', false, array[]::text[], '', false, false, 20, true),
  ('COM-MAT-01-CANTIDAD', 'COM-MAT-01', 'CANTIDAD', 'Cantidad', 'NUMBER', true, array[]::text[], '', false, false, 30, true),
  ('COM-MAT-01-MOTIVO', 'COM-MAT-01', 'MOTIVO', 'Motivo', 'TEXTAREA', false, array[]::text[], '', false, false, 40, true),
  ('COM-MAT-01-ESPECIFICACION', 'COM-MAT-01', 'ESPECIFICACION', 'Especificación / medida', 'TEXTAREA', false, array[]::text[], '', false, false, 50, true),
  ('UNI-DOC-PAI-MARCA', 'UNI-DOC-PAI', 'MARCA', 'Marca', 'BRAND_SELECT', true, array[]::text[], '', false, false, 10, true),
  ('UNI-DOC-PAI-MOTIVO', 'UNI-DOC-PAI', 'MOTIVO', 'Motivo / detalle', 'TEXTAREA', false, array[]::text[], '', false, false, 20, true)
on conflict (id) do nothing;

-- Responsables por cargo. Los que hoy están por persona (equipo de Marketing, Administración) se asignan desde la app.
insert into public.dito_sol_asignaciones (proceso, tipo, cargo, condicion, etiqueta, principal) values
  ('EXP-HOR-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-SEN-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-ORG-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-FEE-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-SEG-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-OTR-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('EXP-OTR-01', 'APROBADOR', 'GERENCIA_COMERCIAL', 'SI_REQUIERE_PRESUPUESTO', 'Gerencia Comercial', true),
  ('COL-CRE-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('COL-FIR-01', 'GESTOR', 'JEFATURA_MARKETING', 'SIEMPRE', 'Equipo de Marketing', false),
  ('UNI-VUE-01', 'APROBADOR', 'GERENCIA_ADMINISTRACION', 'SIEMPRE', 'Gerencia Administración', true),
  ('UNI-VUE-01', 'OBSERVADOR', 'JEFATURA_ADMINISTRACION', 'SIEMPRE', 'Jefatura Administración', false),
  ('UNI-VUE-01', 'OBSERVADOR', 'GERENCIA_ADMINISTRACION', 'SIEMPRE', 'Gerencia Administración', false),
  ('UNI-PAT-01', 'OBSERVADOR', 'JEFATURA_ADMINISTRACION', 'SIEMPRE', 'Jefatura Administración', false),
  ('UNI-PAT-01', 'OBSERVADOR', 'GERENCIA_ADMINISTRACION', 'SIEMPRE', 'Gerencia Administración', false),
  ('UNI-FAC-01', 'OBSERVADOR', 'JEFATURA_ADMINISTRACION', 'SIEMPRE', 'Jefatura Administración', false),
  ('UNI-FAC-01', 'OBSERVADOR', 'GERENCIA_ADMINISTRACION', 'SIEMPRE', 'Gerencia Administración', false),
  ('UNI-USA-01', 'OBSERVADOR', 'GERENCIA_VENTAS', 'SIEMPRE', 'Gerencia de Ventas', false),
  ('INS-PED-01', 'APROBADOR', 'GERENCIA_ADMINISTRACION', 'SEGUN_CONFIGURACION', 'Gerencia Administración', true),
  ('INS-PED-01', 'OBSERVADOR', 'JEFATURA_ADMINISTRACION', 'SIEMPRE', 'Jefatura Administración', false),
  ('INS-200-01', 'OBSERVADOR', 'JEFATURA_ADMINISTRACION', 'SIEMPRE', 'Jefatura Administración', false),
  ('INS-200-01', 'OBSERVADOR', 'GERENCIA_ADMINISTRACION', 'SIEMPRE', 'Gerencia Administración', false),
  ('INS-ZEX-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('INS-MOB-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('INS-MAN-01', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true),
  ('COM-PME-01', 'GESTOR', 'JEFATURA_MARKETING', 'SIEMPRE', 'Equipo de Marketing', false),
  ('COM-MAT-01', 'GESTOR', 'JEFATURA_MARKETING', 'SIEMPRE', 'Equipo de Marketing', false),
  ('OTR-COM-01', 'OBSERVADOR', 'GERENCIA_VENTAS', 'SIEMPRE', 'Gerencia de Ventas', false),
  ('UNI-DOC-PAI', 'GESTOR', 'JEFATURA_MARKETING', 'SIEMPRE', 'Equipo de Marketing', false),
  ('COM-OTR-01', 'GESTOR', 'JEFATURA_MARKETING', 'SIEMPRE', 'Equipo de Marketing', false),
  ('UNI-DOC-FIC', 'GESTOR', 'EXPERIENCIA_CLIENTES', 'SIEMPRE', 'Experiencia de Clientes', true)
on conflict do nothing;

-- ---------- Ayudas internas ----------
-- Mi ficha (activa y con cargo). Sin ficha o sin cargo = no participa.
create or replace function public.dito_sol_yo()
returns public.dito_usuarios language sql stable security definer set search_path = public as $$
  select u.* from public.dito_usuarios u where u.auth_id = auth.uid() and u.activo and u.cargo is not null limit 1;
$$;

-- Equivalencias de cargos de la DitalApp actual: PM = Experiencia; Gerencia de Marca cubre Jefatura de Marca y Zonal.
create or replace function public.dito_sol_equivale(p_mio text, p_conf text)
returns boolean language sql immutable as $$
  select p_mio is not null and p_conf is not null and (
    p_mio = p_conf
    or (p_mio = 'PROJECT_MANAGER' and p_conf = 'EXPERIENCIA_CLIENTES')
    or (p_mio = 'GERENCIA_MARCA' and p_conf in ('JEFATURA_MARCA','JEFATURA_ZONAL')));
$$;

create or replace function public.dito_sol_experiencia(u public.dito_usuarios)
returns boolean language sql immutable as $$
  select u.cargo in ('EXPERIENCIA_CLIENTES','PROJECT_MANAGER');
$$;

-- El local es de la persona: está en su ficha o, para cargos de marca, comparte marca.
create or replace function public.dito_sol_mi_local(u public.dito_usuarios, p_local text)
returns boolean language sql stable security definer set search_path = public as $$
  select u.id is not null and p_local is not null and (
    p_local = any (u.locales)
    or ((u.cargo in ('GERENCIA_MARCA','JEFATURA_MARCA') or u.alcance = 'MARCA')
        and exists (select 1 from public.dito_locales l where l.nombre = p_local and l.marcas && u.marcas)));
$$;

-- Perfiles atados a su local: lo asignado a su cargo solo les llega si es de su local.
create or replace function public.dito_sol_atado(u public.dito_usuarios)
returns boolean language sql immutable as $$
  select u.cargo not in ('EXPERIENCIA_CLIENTES','PROJECT_MANAGER','GERENCIA_GENERAL','GERENCIA_COMERCIAL','GERENCIA_VENTAS','GERENCIA_ADMINISTRACION','JEFATURA_COMERCIAL_CLIENTES')
     and (u.alcance in ('LOCAL','MULTILOCAL') or u.cargo in ('VENDEDOR','JEFATURA_LOCAL'));
$$;

-- Tengo una asignación activa en el proceso (p_tipo null = de cualquier tipo).
create or replace function public.dito_sol_asignado(u public.dito_usuarios, p_proceso text, p_tipo text)
returns boolean language sql stable security definer set search_path = public as $$
  select u.id is not null and exists (
    select 1 from public.dito_sol_asignaciones a
     where a.proceso = p_proceso and a.activo and (p_tipo is null or a.tipo = p_tipo)
       and (a.usuario_id = u.id or public.dito_sol_equivale(u.cargo, a.cargo)));
$$;

-- Locales en los que la persona puede pedir.
create or replace function public.dito_sol_mis_locales(u public.dito_usuarios)
returns text[] language plpgsql stable security definer set search_path = public as $$
declare r text[];
begin
  if u.id is null then
    if public.dito_es_admin() then
      return coalesce((select array_agg(l.nombre order by l.orden) from public.dito_locales l where l.activo), '{}');
    end if;
    return '{}';
  end if;
  if cardinality(u.locales) > 0 then
    return coalesce((select array_agg(l.nombre order by l.orden) from public.dito_locales l where l.activo and l.nombre = any (u.locales)), '{}');
  end if;
  if (u.alcance = 'MARCA' or u.cargo in ('GERENCIA_MARCA','JEFATURA_MARCA')) and cardinality(u.marcas) > 0 then
    return coalesce((select array_agg(l.nombre order by l.orden) from public.dito_locales l where l.activo and l.marcas && u.marcas), '{}');
  end if;
  if public.dito_es_admin() or u.alcance in ('RED','ZONA') or u.cargo in ('JEFATURA_ZONAL','GERENCIA_VENTAS','GERENCIA_COMERCIAL','GERENCIA_ADMINISTRACION','JEFATURA_COMERCIAL_CLIENTES','JEFATURA_OPERACIONES_COMERCIALES','JEFATURA_ADMINISTRACION','JEFATURA_MARKETING','EXPERIENCIA_CLIENTES','PROJECT_MANAGER') then
    select array_agg(l.nombre order by l.orden) into r from public.dito_locales l where l.activo;
    return coalesce(r, '{}');
  end if;
  return '{}';
end $$;

-- ---------- Qué puede hacer la persona con una solicitud ----------
-- p_admin = false: solo lo que le toca por su cargo (para la bandeja "Por hacer").
create or replace function public.dito_sol_puede_aprobar(u public.dito_usuarios, s public.dito_solicitudes, p_admin boolean default true)
returns boolean language plpgsql stable security definer set search_path = public as $$
begin
  if u.id is null or s.estado <> 'PENDIENTE_APROBACION' or s.solicitante_id = u.id then return false; end if;
  if p_admin and public.dito_es_admin() then return true; end if;
  if s.contexto = 'JEFATURA_LOCAL' then
    if s.responsable_id = u.id then return u.cargo in ('JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA'); end if;
    if u.cargo = 'JEFATURA_LOCAL' and s.local = any (u.locales) then return true; end if;
    -- Sin jefatura encontrada al crear: la toma la Gerencia o Jefatura de Marca del local.
    return s.responsable_id is null and u.cargo in ('GERENCIA_MARCA','JEFATURA_MARCA') and public.dito_sol_mi_local(u, s.local);
  elsif s.contexto = 'PRESUPUESTO_COMERCIAL' then
    return u.cargo = 'GERENCIA_COMERCIAL';
  elsif s.contexto = 'PROPUESTA_MARCA' then
    return s.responsable_id = u.id or (u.cargo = 'GERENCIA_MARCA' and public.dito_sol_mi_local(u, s.local));
  end if;
  return public.dito_sol_asignado(u, s.proceso, 'APROBADOR');
end $$;

create or replace function public.dito_sol_puede_gestionar(u public.dito_usuarios, s public.dito_solicitudes)
returns boolean language sql stable security definer set search_path = public as $$
  select u.id is not null and (public.dito_es_admin() or public.dito_sol_asignado(u, s.proceso, 'GESTOR'));
$$;

create or replace function public.dito_sol_puede_confirmar(u public.dito_usuarios, s public.dito_solicitudes)
returns boolean language sql stable security definer set search_path = public as $$
  select u.id is not null and (s.solicitante_id = u.id or (u.cargo = 'JEFATURA_LOCAL' and s.local = any (u.locales)));
$$;

create or replace function public.dito_sol_puede_ver(u public.dito_usuarios, s public.dito_solicitudes)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare propio boolean;
begin
  if public.dito_es_admin() then return true; end if;
  if u.id is null then return false; end if;
  if s.solicitante_id = u.id or s.responsable_id = u.id or s.gestor_id = u.id or u.id = any (s.participantes) then return true; end if;
  -- Decisión 17-dic: Gerencia Comercial ve todas (solo lectura); Gerencia General solo lo que le toca.
  if u.cargo = 'GERENCIA_COMERCIAL' then return true; end if;
  if u.cargo in ('GERENCIA_VENTAS','GERENCIA_ADMINISTRACION','EXPERIENCIA_CLIENTES','PROJECT_MANAGER') then return true; end if;
  if u.cargo = 'JEFATURA_LOCAL' and s.local = any (u.locales) then return true; end if;
  if u.cargo in ('GERENCIA_MARCA','JEFATURA_MARCA') and public.dito_sol_mi_local(u, s.local) then return true; end if;
  if public.dito_sol_puede_aprobar(u, s) then return true; end if;
  propio := not public.dito_sol_atado(u) or public.dito_sol_mi_local(u, s.local);
  return propio and public.dito_sol_asignado(u, s.proceso, null);
end $$;

-- Para las reglas de archivos: por id.
create or replace function public.dito_sol_puede_ver_id(p_id text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dito_solicitudes s where s.id = p_id and public.dito_sol_puede_ver(public.dito_sol_yo(), s));
$$;
create or replace function public.dito_sol_puede_subir_id(p_id text)
returns boolean language sql stable security definer set search_path = public as $$
  select (public.dito_sol_yo()).id is not null and exists (
    select 1 from public.dito_solicitudes s
     where s.id = p_id and s.cerrada is null and public.dito_sol_puede_ver(public.dito_sol_yo(), s));
$$;

-- Qué le toca hacer a la persona en una solicitud (para la bandeja).
create or replace function public.dito_sol_mi_accion(u public.dito_usuarios, s public.dito_solicitudes)
returns text language plpgsql stable security definer set search_path = public as $$
begin
  if u.id is null then return null; end if;
  if s.estado = 'PENDIENTE_APROBACION' and public.dito_sol_puede_aprobar(u, s, false) then
    return case when s.contexto = 'PROPUESTA_MARCA' then 'REVISAR_PROPUESTA' else 'APROBAR' end;
  end if;
  if s.estado = 'INFORMACION_REQUERIDA' and s.solicitante_id = u.id then return 'ENTREGAR_INFO'; end if;
  if s.estado = 'RESUELTA_POR_CONFIRMAR' and public.dito_sol_puede_confirmar(u, s) then return 'CONFIRMAR'; end if;
  if s.estado = 'RECIBIDA' and public.dito_sol_asignado(u, s.proceso, 'GESTOR') then return 'TOMAR'; end if;
  if s.estado = 'EN_GESTION' and s.gestor_id = u.id then return 'GESTIONAR'; end if;
  return null;
end $$;

-- N° de solicitud no correlativo: SOL-2026-K7M4-X9Q2.
create or replace function public.dito_sol_numero()
returns text language plpgsql volatile security definer set search_path = public as $$
declare abc text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; s text; i int; v text;
begin
  loop
    s := '';
    for i in 1..8 loop s := s || substr(abc, 1 + floor(random() * length(abc))::int, 1); end loop;
    v := 'SOL-' || to_char(now(), 'YYYY') || '-' || substr(s, 1, 4) || '-' || substr(s, 5, 4);
    exit when not exists (select 1 from public.dito_solicitudes where id = v);
  end loop;
  return v;
end $$;

-- ---------- Rutas del flujo (devuelven lo que cambia) ----------
-- A la persona o cargo que gestiona el proceso.
create or replace function public.dito_sol_ruta_gestor(p_proceso text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a public.dito_sol_asignaciones; n text; e text;
begin
  select * into a from public.dito_sol_asignaciones x
   where x.proceso = p_proceso and x.tipo = 'GESTOR' and x.activo
   order by x.principal desc, (x.usuario_id is null) desc, x.id limit 1;
  if a.id is null then
    return jsonb_build_object('estado', 'RECIBIDA', 'contexto', null, 'responsable_id', null, 'responsable_nombre', 'Por asignar', 'responsable_etiqueta', 'Por asignar');
  end if;
  e := coalesce(nullif(a.etiqueta, ''), (select c.nombre from public.dito_cargos c where c.codigo = a.cargo), 'Responsable');
  if a.usuario_id is not null then select u.nombre into n from public.dito_usuarios u where u.id = a.usuario_id; end if;
  -- Aunque haya una persona principal, la solicitud queda abierta al equipo gestor hasta que alguien la toma.
  return jsonb_build_object('estado', 'RECIBIDA', 'contexto', null, 'responsable_id', null,
    'responsable_nombre', coalesce(nullif(n, ''), e), 'responsable_etiqueta', e);
end $$;

-- A la aprobación del proceso, si corresponde; si no, al gestor. Nadie se aprueba a sí mismo.
create or replace function public.dito_sol_ruta_proceso(p_proceso text, p_quien uuid, p_cargo text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a public.dito_sol_asignaciones; n text; e text;
begin
  select * into a from public.dito_sol_asignaciones x
   where x.proceso = p_proceso and x.tipo = 'APROBADOR' and x.activo
   order by x.principal desc, x.id limit 1;
  if a.id is null or a.condicion <> 'SIEMPRE' or a.usuario_id = p_quien or (a.usuario_id is null and a.cargo = p_cargo) then
    return public.dito_sol_ruta_gestor(p_proceso);
  end if;
  e := coalesce(nullif(a.etiqueta, ''), (select c.nombre from public.dito_cargos c where c.codigo = a.cargo), 'Aprobación');
  if a.usuario_id is not null then select u.nombre into n from public.dito_usuarios u where u.id = a.usuario_id; end if;
  return jsonb_build_object('estado', 'PENDIENTE_APROBACION', 'contexto', 'PROCESO', 'responsable_id', a.usuario_id,
    'responsable_nombre', coalesce(nullif(n, ''), e), 'responsable_etiqueta', e);
end $$;

-- Jefatura que revisa lo que pide un vendedor: Jefatura de Sucursal; si no hay, Gerencia de Marca; después los cargos antiguos.
create or replace function public.dito_sol_jefatura(p_local text)
returns public.dito_usuarios language plpgsql stable security definer set search_path = public as $$
declare j public.dito_usuarios;
begin
  select * into j from public.dito_usuarios u where u.activo and u.cargo = 'JEFATURA_LOCAL' and p_local = any (u.locales) order by u.nombre limit 1;
  if j.id is not null then return j; end if;
  select * into j from public.dito_usuarios u where u.activo and u.cargo = 'GERENCIA_MARCA' and public.dito_sol_mi_local(u, p_local) order by (p_local = any (u.locales)) desc, u.nombre limit 1;
  if j.id is not null then return j; end if;
  select * into j from public.dito_usuarios u where u.activo and u.cargo = 'JEFATURA_MARCA' and public.dito_sol_mi_local(u, p_local) order by u.nombre limit 1;
  if j.id is not null then return j; end if;
  select * into j from public.dito_usuarios u where u.activo and u.cargo = 'JEFATURA_ZONAL' and (cardinality(u.locales) = 0 or p_local = any (u.locales)) order by u.nombre limit 1;
  return j;
end $$;

create or replace function public.dito_sol_gerencia_marca(p_local text)
returns public.dito_usuarios language sql stable security definer set search_path = public as $$
  select u.* from public.dito_usuarios u
   where u.activo and u.cargo = 'GERENCIA_MARCA' and public.dito_sol_mi_local(u, p_local)
   order by (p_local = any (u.locales)) desc, u.nombre limit 1;
$$;

-- ---------- Lo que necesita la pantalla para armarse ----------
create or replace function public.dito_sol_mi_acceso()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  u public.dito_usuarios := public.dito_sol_yo();
  v_admin boolean := public.dito_es_admin();
  v_exp boolean;
  v_proc jsonb;
begin
  if u.id is null and not v_admin then
    return jsonb_build_object('ficha', false, 'admin', false, 'procesos', '[]'::jsonb, 'locales', '[]'::jsonb, 'bandeja', false);
  end if;
  v_exp := v_admin or coalesce(public.dito_sol_experiencia(u), false);
  select coalesce(jsonb_agg(jsonb_build_object(
      'codigo', p.codigo, 'nombre', p.nombre, 'familia', p.familia, 'descripcion', p.descripcion, 'area', p.area,
      'disponibilidad', p.disponibilidad, 'flujo', p.flujo, 'cierre', p.cierre,
      'sla_dias', p.sla_dias, 'sla_corridos', p.sla_corridos, 'sla_defecto', p.sla_defecto,
      'aviso', p.aviso, 'monto_propuesta', p.monto_propuesta, 'manual', p.manual, 'desde_brecha', p.desde_brecha,
      'campos', coalesce((select jsonb_agg(jsonb_build_object('clave', c.clave, 'etiqueta', c.etiqueta, 'tipo', c.tipo,
                   'obligatorio', c.obligatorio, 'opciones', to_jsonb(c.opciones), 'ayuda', c.ayuda, 'repetible', c.repetible, 'es_monto', c.es_monto) order by c.orden, c.id)
                 from public.dito_sol_campos c where c.proceso = p.codigo and c.activo), '[]'::jsonb)
    ) order by p.orden, p.codigo), '[]'::jsonb) into v_proc
  from public.dito_sol_procesos p
  where p.activo and u.id is not null
    and (p.disponibilidad <> 'OCULTO' or v_exp)
    and (v_exp or exists (select 1 from unnest(p.solicitantes) r where public.dito_sol_equivale(u.cargo, r)));
  return jsonb_build_object(
    'ficha', u.id is not null, 'admin', v_admin, 'nombre', u.nombre, 'cargo', u.cargo,
    'cargo_nombre', (select c.nombre from public.dito_cargos c where c.codigo = u.cargo),
    'procesos', v_proc,
    'locales', to_jsonb(public.dito_sol_mis_locales(u)),
    'marcas', coalesce((select jsonb_agg(m order by m) from (select distinct unnest(l.marcas) m from public.dito_locales l where l.activo) x), '[]'::jsonb),
    'bandeja', v_admin or u.cargo in ('JEFATURA_LOCAL','JEFATURA_MARCA','JEFATURA_ZONAL','GERENCIA_MARCA','GERENCIA_COMERCIAL')
               or exists (select 1 from public.dito_sol_asignaciones a where a.activo and a.tipo in ('GESTOR','APROBADOR')
                           and (a.usuario_id = u.id or public.dito_sol_equivale(u.cargo, a.cargo))));
end $$;

-- Quién ve el nombre exacto de quien gestiona (el resto ve el área).
create or replace function public.dito_sol_ve_nombres(u public.dito_usuarios, s public.dito_solicitudes)
returns boolean language sql stable security definer set search_path = public as $$
  select public.dito_es_admin() or (u.id is not null and (
    u.cargo in ('EXPERIENCIA_CLIENTES','PROJECT_MANAGER','GERENCIA_VENTAS','GERENCIA_ADMINISTRACION','GERENCIA_COMERCIAL','GERENCIA_GENERAL')
    or public.dito_sol_asignado(u, s.proceso, null)));
$$;

-- Lista de solicitudes que la persona puede ver (las más recientes primero).
create or replace function public.dito_sol_lista()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u public.dito_usuarios := public.dito_sol_yo();
begin
  return coalesce((
    select jsonb_agg(x.j order by x.act desc) from (
      select s.actualizado act, jsonb_build_object(
        'id', s.id, 'proceso', s.proceso, 'proceso_nombre', s.proceso_nombre, 'flujo', s.flujo, 'local', s.local,
        'estado', s.estado, 'contexto', s.contexto, 'solicitante', s.solicitante_nombre,
        'mia', s.solicitante_id = u.id,
        'responsable', case when public.dito_sol_ve_nombres(u, s) or s.responsable_id = s.solicitante_id or s.contexto = 'JEFATURA_LOCAL' then s.responsable_nombre else s.responsable_etiqueta end,
        'etapa', s.propuesta ->> 'etapa', 'en_espera', s.en_espera, 'reabierta', s.reabierta,
        'sla_dias', s.sla_dias, 'sla_corridos', s.sla_corridos, 'gestion_desde', s.gestion_desde,
        'pausa_desde', s.pausa_desde, 'pausa_min', s.pausa_min,
        'creado', s.creado, 'actualizado', s.actualizado, 'cerrada', s.cerrada,
        'mi_accion', public.dito_sol_mi_accion(u, s)) j
      from public.dito_solicitudes s
      where public.dito_sol_puede_ver(u, s)
      order by s.actualizado desc limit 400) x), '[]'::jsonb);
end $$;

create or replace function public.dito_sol_detalle(p_id text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  u public.dito_usuarios := public.dito_sol_yo();
  s public.dito_solicitudes;
  p public.dito_sol_procesos;
  v_nombres boolean;
begin
  select * into s from public.dito_solicitudes where id = p_id;
  if s.id is null or not public.dito_sol_puede_ver(u, s) then
    raise exception 'No encontramos esa solicitud o no tienes acceso.';
  end if;
  select * into p from public.dito_sol_procesos where codigo = s.proceso;
  v_nombres := public.dito_sol_ve_nombres(u, s);
  return jsonb_build_object(
    'solicitud', jsonb_build_object(
      'id', s.id, 'proceso', s.proceso, 'proceso_nombre', s.proceso_nombre, 'flujo', s.flujo, 'local', s.local,
      'estado', s.estado, 'contexto', s.contexto,
      'solicitante', s.solicitante_nombre, 'solicitante_cargo', (select c.nombre from public.dito_cargos c where c.codigo = s.solicitante_cargo),
      'responsable', case when v_nombres or s.responsable_id = s.solicitante_id or s.contexto = 'JEFATURA_LOCAL' then s.responsable_nombre else s.responsable_etiqueta end,
      'responsable_etiqueta', s.responsable_etiqueta,
      'gestor', case when v_nombres then s.gestor_nombre else s.gestor_etiqueta end,
      'campos', s.campos, 'filas', s.filas, 'propuesta', s.propuesta, 'en_espera', s.en_espera, 'reabierta', s.reabierta,
      'origen', s.origen, 'sla_dias', s.sla_dias, 'sla_corridos', s.sla_corridos, 'sla_defecto', s.sla_defecto,
      'gestion_desde', s.gestion_desde, 'pausa_desde', s.pausa_desde, 'pausa_min', s.pausa_min, 'pausa_motivo', s.pausa_motivo,
      'confirmar_hasta', s.confirmar_hasta, 'creado', s.creado, 'actualizado', s.actualizado, 'cerrada', s.cerrada),
    'proceso', jsonb_build_object('cierre', p.cierre, 'permite_ajuste', p.permite_ajuste, 'espera_aprobacion', p.espera_aprobacion, 'area', p.area),
    'permisos', jsonb_build_object(
      'aprobar', public.dito_sol_puede_aprobar(u, s),
      'gestionar', public.dito_sol_puede_gestionar(u, s),
      'confirmar', public.dito_sol_puede_confirmar(u, s),
      'solicitante', u.id is not null and s.solicitante_id = u.id,
      'comentar', u.id is not null and s.cerrada is null,
      'mi_accion', public.dito_sol_mi_accion(u, s)),
    'historial', coalesce((select jsonb_agg(jsonb_build_object(
        'ts', h.ts, 'tipo', h.tipo, 'titulo', h.titulo, 'detalle', h.detalle,
        'autor', case when v_nombres or h.autor_id = u.id or h.autor_id = s.solicitante_id then h.autor_nombre else h.autor_etiqueta end,
        'adjuntos', h.adjuntos) order by h.id)
      from public.dito_sol_historial h where h.solicitud = s.id), '[]'::jsonb));
end $$;

-- ---------- Crear una solicitud ----------
-- p = { proceso, local, campos: {CLAVE: valor}, filas: [{CLAVE: valor}], origen: {ruta, punto} }
create or replace function public.dito_sol_crear(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  u public.dito_usuarios := public.dito_sol_yo();
  pr public.dito_sol_procesos;
  c public.dito_sol_campos;
  j public.dito_usuarios;
  v_local text := btrim(coalesce(p ->> 'local', ''));
  v_exp boolean;
  v_val text;
  v_campos jsonb := '[]'::jsonb;
  v_filas jsonb := '[]'::jsonb;
  v_fila jsonb;
  v_limpia jsonb;
  v_monto numeric := 0;
  v_flujo text;
  v_ruta jsonb;
  v_origen jsonb;
  v_id text;
  v_existe text;
  v_rep boolean := false;
begin
  if u.id is null then raise exception 'Tu cuenta aún no tiene cargo asignado. Pide a Experiencia de Clientes que te cargue en Administración.'; end if;
  select * into pr from public.dito_sol_procesos where codigo = p ->> 'proceso' and activo;
  if pr.codigo is null then raise exception 'Ese tipo de solicitud no existe.'; end if;
  v_exp := public.dito_es_admin() or public.dito_sol_experiencia(u);
  if pr.disponibilidad <> 'ACTIVO' and not (pr.disponibilidad = 'OCULTO' and v_exp) then
    raise exception 'Este tipo de solicitud aún no está disponible.';
  end if;
  if not v_exp and not exists (select 1 from unnest(pr.solicitantes) r where public.dito_sol_equivale(u.cargo, r)) then
    raise exception 'Tu cargo no puede pedir este tipo de solicitud.';
  end if;
  if v_local = '' or not (v_local = any (public.dito_sol_mis_locales(u))) then
    raise exception 'Elige un local de los que tienes asignados.';
  end if;

  -- Origen: una brecha de la Ruta que la persona puede ver.
  if jsonb_typeof(p -> 'origen') = 'object' and coalesce(p -> 'origen' ->> 'ruta', '') <> '' then
    if not pr.desde_brecha then raise exception 'Este tipo de solicitud no se crea desde la Ruta.'; end if;
    if not exists (select 1 from public.dito_ruta_revisiones r where r.id = p -> 'origen' ->> 'ruta' and r.local = v_local
                    and (r.autor_id = auth.uid() or public.dito_ruta_puede_local(r.local))) then
      raise exception 'No encontramos esa revisión de la Ruta para este local.';
    end if;
    v_origen := jsonb_build_object('ruta', p -> 'origen' ->> 'ruta', 'punto', left(coalesce(p -> 'origen' ->> 'punto', ''), 40));
    select s.id into v_existe from public.dito_solicitudes s
     where s.proceso = pr.codigo and s.cerrada is null and s.origen = v_origen limit 1;
    if v_existe is not null then return jsonb_build_object('id', v_existe, 'existente', true); end if;
  elsif not pr.manual then
    raise exception 'Este tipo de solicitud no se crea a mano.';
  end if;

  -- Campos simples.
  for c in select * from public.dito_sol_campos x where x.proceso = pr.codigo and x.activo and not x.repetible order by x.orden, x.id loop
    v_val := btrim(coalesce(p -> 'campos' ->> c.clave, ''));
    if length(v_val) > 2000 then raise exception 'El campo "%" es demasiado largo.', c.etiqueta; end if;
    if v_val = '' then
      if c.obligatorio then raise exception 'Falta completar: %.', c.etiqueta; end if;
      continue;
    end if;
    if c.tipo in ('NUMBER','CURRENCY') then
      if v_val !~ '^\d{1,12}$' then raise exception 'El campo "%" debe ser un número, sin puntos ni letras.', c.etiqueta; end if;
      if c.tipo = 'CURRENCY' then v_monto := greatest(v_monto, v_val::numeric); end if;
    elsif c.tipo = 'SELECT' and cardinality(c.opciones) > 0 and not (v_val = any (c.opciones)) then
      raise exception 'Elige una opción válida en "%".', c.etiqueta;
    elsif c.tipo = 'EMAIL' and v_val !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      raise exception 'Revisa el correo en "%".', c.etiqueta;
    elsif c.tipo = 'PHONE' and v_val !~ '^\+?[\d\s-]{8,16}$' then
      raise exception 'Revisa el teléfono en "%".', c.etiqueta;
    elsif c.tipo = 'DATE' and v_val !~ '^\d{4}-\d{2}-\d{2}$' then
      raise exception 'Revisa la fecha en "%".', c.etiqueta;
    end if;
    v_campos := v_campos || jsonb_build_array(jsonb_build_object('clave', c.clave, 'etiqueta', c.etiqueta, 'tipo', c.tipo, 'valor', v_val));
  end loop;

  -- Filas repetibles (por ejemplo, modelo y cantidad).
  select exists (select 1 from public.dito_sol_campos x where x.proceso = pr.codigo and x.activo and x.repetible) into v_rep;
  if v_rep then
    if jsonb_typeof(p -> 'filas') is distinct from 'array' or jsonb_array_length(p -> 'filas') = 0 then raise exception 'Agrega al menos una fila.'; end if;
    if jsonb_array_length(p -> 'filas') > 30 then raise exception 'Máximo 30 filas por solicitud.'; end if;
    for v_fila in select * from jsonb_array_elements(p -> 'filas') loop
      v_limpia := '{}'::jsonb;
      for c in select * from public.dito_sol_campos x where x.proceso = pr.codigo and x.activo and x.repetible order by x.orden, x.id loop
        v_val := btrim(coalesce(v_fila ->> c.clave, ''));
        if length(v_val) > 300 then raise exception 'El campo "%" es demasiado largo.', c.etiqueta; end if;
        if v_val = '' then
          if c.obligatorio then raise exception 'Falta completar en una fila: %.', c.etiqueta; end if;
          continue;
        end if;
        if c.tipo in ('NUMBER','CURRENCY') and v_val !~ '^\d{1,12}$' then raise exception 'En las filas, "%" debe ser un número.', c.etiqueta; end if;
        v_limpia := v_limpia || jsonb_build_object(c.clave, v_val);
      end loop;
      v_filas := v_filas || jsonb_build_array(v_limpia);
    end loop;
  end if;

  v_flujo := case when pr.flujo = 'PROPUESTA' or (pr.monto_propuesta and v_monto > 0) then 'PROPUESTA' else 'ESTANDAR' end;

  -- Primer destino: jefatura (si quien pide es vendedor o junior), aprobación del proceso o gestor.
  v_ruta := null;
  if (pr.revision_local = 'SOLO_VENDEDOR' and u.cargo in ('VENDEDOR','ASISTENTE_JUNIOR'))
     or (pr.revision_local = 'SIEMPRE' and u.cargo <> 'JEFATURA_LOCAL') then
    j := public.dito_sol_jefatura(v_local);
    if j.id is null or j.id <> u.id then
      v_ruta := jsonb_build_object('estado', 'PENDIENTE_APROBACION', 'contexto', 'JEFATURA_LOCAL', 'responsable_id', j.id,
        'responsable_nombre', coalesce(nullif(j.nombre, ''), 'Jefatura correspondiente'),
        'responsable_etiqueta', case when j.id is null then 'Jefatura correspondiente' when j.cargo = 'JEFATURA_LOCAL' then 'Jefatura de Sucursal' else 'Gerencia de Marca' end);
    end if;
  end if;
  if v_ruta is null then v_ruta := public.dito_sol_ruta_proceso(pr.codigo, u.id, u.cargo); end if;

  v_id := public.dito_sol_numero();
  insert into public.dito_solicitudes (id, proceso, proceso_nombre, flujo, local, estado, contexto,
    solicitante_id, solicitante_nombre, solicitante_cargo, responsable_id, responsable_nombre, responsable_etiqueta,
    campos, filas, propuesta, origen, participantes, sla_dias, sla_corridos, sla_defecto)
  values (v_id, pr.codigo, pr.nombre, v_flujo, v_local, v_ruta ->> 'estado', v_ruta ->> 'contexto',
    u.id, u.nombre, u.cargo, nullif(v_ruta ->> 'responsable_id', '')::uuid, v_ruta ->> 'responsable_nombre', v_ruta ->> 'responsable_etiqueta',
    v_campos, v_filas, case when v_flujo = 'PROPUESTA' then jsonb_build_object('vuelta', 0, 'etapa', 'EXPERIENCIA') end, v_origen, array[u.id],
    case when v_flujo = 'PROPUESTA' then 14 else pr.sla_dias end,
    case when v_flujo = 'PROPUESTA' then true else pr.sla_corridos end,
    case when v_flujo = 'PROPUESTA' then false else pr.sla_defecto end);

  insert into public.dito_sol_historial (solicitud, tipo, titulo, detalle, autor_id, autor_nombre, autor_etiqueta)
  values (v_id, 'CREADA', 'Solicitud ingresada',
    case when v_origen is not null then 'Nace de una brecha de la Ruta de Experiencia.' else '' end, u.id, u.nombre, 'Solicitante');

  -- Experiencia crea proyectos "con propuesta" por iniciativa propia: entra directo a la gestión.
  if v_flujo = 'PROPUESTA' and public.dito_sol_experiencia(u) and v_ruta ->> 'estado' = 'RECIBIDA' then
    update public.dito_solicitudes set estado = 'EN_GESTION', gestor_id = u.id, gestor_nombre = u.nombre, gestor_etiqueta = 'Experiencia de Clientes',
      responsable_id = u.id, responsable_nombre = u.nombre, responsable_etiqueta = 'Experiencia de Clientes', gestion_desde = now()
     where id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- ---------- Avanzar una solicitud ----------
-- p = { comentario, adjuntos: [{ruta, nombre, tipo, tamano}], ajustes: {CLAVE: monto} }
create or replace function public.dito_sol_accion(p_id text, p_accion text, p jsonb default '{}'::jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  u public.dito_usuarios := public.dito_sol_yo();
  s public.dito_solicitudes;
  pr public.dito_sol_procesos;
  g public.dito_usuarios;
  v_com text := left(btrim(coalesce(p ->> 'comentario', '')), 2000);
  v_adj jsonb := '[]'::jsonb;
  a jsonb;
  r jsonb;
  v_aprobar boolean; v_gestionar boolean; v_confirmar boolean;
  v_tipo text; v_titulo text; v_detalle text := '';
  v_etiqueta text;
  v_min int;
  v_campos jsonb; v_el jsonb; v_cambio boolean := false; v_traza text := ''; v_nuevo text;
  v_etapa text;
begin
  if u.id is null then raise exception 'Tu cuenta aún no tiene cargo asignado.'; end if;
  select * into s from public.dito_solicitudes where id = p_id for update;
  if s.id is null or not public.dito_sol_puede_ver(u, s) then raise exception 'No encontramos esa solicitud o no tienes acceso.'; end if;
  if s.cerrada is not null then raise exception 'Esta solicitud ya está cerrada.'; end if;
  select * into pr from public.dito_sol_procesos where codigo = s.proceso;
  v_aprobar := public.dito_sol_puede_aprobar(u, s);
  v_gestionar := public.dito_sol_puede_gestionar(u, s);
  v_confirmar := public.dito_sol_puede_confirmar(u, s);
  v_etapa := coalesce(s.propuesta ->> 'etapa', '');
  v_min := case when s.pausa_desde is null then 0 else greatest(0, round(extract(epoch from now() - s.pausa_desde) / 60)::int) end;
  v_etiqueta := case when s.solicitante_id = u.id then 'Solicitante'
                     when v_gestionar and not v_aprobar then coalesce(nullif(pr.area, ''), 'Área responsable')
                     else coalesce((select c.nombre from public.dito_cargos c where c.codigo = u.cargo), '') end;

  -- Adjuntos: ya subidos al espacio privado, dentro de la carpeta de esta solicitud.
  if jsonb_typeof(p -> 'adjuntos') = 'array' then
    if jsonb_array_length(p -> 'adjuntos') > 10 then raise exception 'Máximo 10 archivos por vez.'; end if;
    for a in select * from jsonb_array_elements(p -> 'adjuntos') loop
      if left(coalesce(a ->> 'ruta', ''), length(p_id) + 1) <> p_id || '/'
         or not exists (select 1 from storage.objects o where o.bucket_id = 'dito-solicitudes' and o.name = a ->> 'ruta') then
        raise exception 'Un archivo no se subió bien. Vuelve a intentarlo.';
      end if;
      v_adj := v_adj || jsonb_build_array(jsonb_build_object('ruta', a ->> 'ruta', 'nombre', left(coalesce(a ->> 'nombre', 'archivo'), 200),
                 'tipo', left(coalesce(a ->> 'tipo', ''), 100), 'tamano', a -> 'tamano'));
    end loop;
  end if;

  if p_accion = 'aprobar' then
    if not v_aprobar or s.contexto = 'PROPUESTA_MARCA' then raise exception 'No te corresponde aprobar esta solicitud.'; end if;
    v_tipo := 'APROBADA';
    -- Ajuste de montos (opcional): conserva lo solicitado y guarda lo aprobado.
    if jsonb_typeof(p -> 'ajustes') = 'object' and (p -> 'ajustes') <> '{}'::jsonb then
      if not pr.permite_ajuste then raise exception 'Este tipo de solicitud no permite ajustar montos.'; end if;
      if v_com = '' then raise exception 'Explica el ajuste en el comentario.'; end if;
      v_campos := '[]'::jsonb;
      for v_el in select * from jsonb_array_elements(s.campos) loop
        if (p -> 'ajustes') ? (v_el ->> 'clave') and v_el ->> 'tipo' = 'CURRENCY' then
          v_nuevo := btrim(coalesce(p -> 'ajustes' ->> (v_el ->> 'clave'), ''));
          if v_nuevo !~ '^\d{1,12}$' then raise exception 'El monto aprobado debe ser un número, sin puntos.'; end if;
          if v_nuevo::numeric <> (v_el ->> 'valor')::numeric then v_cambio := true; end if;
          v_traza := v_traza || (v_el ->> 'etiqueta') || ': solicitado $' || replace(to_char((v_el ->> 'valor')::numeric, 'FM999,999,999,999'), ',', '.')
                     || ' · aprobado $' || replace(to_char(v_nuevo::numeric, 'FM999,999,999,999'), ',', '.') || '. ';
          v_el := v_el || jsonb_build_object('aprobado', v_nuevo);
        end if;
        v_campos := v_campos || jsonb_build_array(v_el);
      end loop;
      if not v_cambio then raise exception 'El monto aprobado es igual al solicitado: aprueba sin ajuste.'; end if;
      s.campos := v_campos;
      v_tipo := 'APROBADA_CON_AJUSTE'; v_titulo := 'Aprobada con ajuste'; v_detalle := v_traza || 'Comentario: ' || v_com;
    end if;
    if s.contexto = 'PRESUPUESTO_COMERCIAL' then
      s.estado := 'EN_GESTION'; s.responsable_id := s.gestor_id; s.responsable_nombre := coalesce(nullif(s.gestor_nombre, ''), 'Responsable de gestión');
      s.responsable_etiqueta := coalesce(nullif(s.gestor_etiqueta, ''), 'Responsable de gestión');
      s.pausa_min := s.pausa_min + v_min; s.pausa_desde := null; s.pausa_motivo := '';
      if s.flujo = 'PROPUESTA' then
        s.propuesta := coalesce(s.propuesta, '{}'::jsonb) || jsonb_build_object('etapa', 'EJECUCION');
        v_titulo := coalesce(v_titulo, 'Aprobada por Gerencia Comercial'); if v_detalle = '' then v_detalle := 'Comienza la ejecución.'; end if;
      end if;
      s.contexto := null;
    else
      if s.contexto = 'JEFATURA_LOCAL' then
        r := public.dito_sol_ruta_proceso(s.proceso, s.solicitante_id, s.solicitante_cargo);
        v_titulo := coalesce(v_titulo, 'Revisión aprobada');
      else
        r := public.dito_sol_ruta_gestor(s.proceso);
      end if;
      s.estado := r ->> 'estado'; s.contexto := r ->> 'contexto'; s.responsable_id := nullif(r ->> 'responsable_id', '')::uuid;
      s.responsable_nombre := r ->> 'responsable_nombre'; s.responsable_etiqueta := r ->> 'responsable_etiqueta';
    end if;
    v_titulo := coalesce(v_titulo, 'Solicitud aprobada');
    if v_detalle = '' then v_detalle := coalesce(nullif(v_com, ''), 'La solicitud avanzó al siguiente paso.'); end if;

  elsif p_accion = 'rechazar' then
    if not v_aprobar or s.contexto = 'PROPUESTA_MARCA' then raise exception 'No te corresponde rechazar esta solicitud.'; end if;
    if v_com = '' then raise exception 'Escribe el motivo del rechazo.'; end if;
    s.estado := 'RECHAZADA'; s.cerrada := now(); s.pausa_desde := null;
    v_tipo := 'RECHAZADA'; v_titulo := 'Solicitud rechazada'; v_detalle := v_com;

  elsif p_accion = 'pedir_info' then
    if not ((v_aprobar and s.estado = 'PENDIENTE_APROBACION') or (v_gestionar and s.estado in ('RECIBIDA','EN_GESTION'))) then
      raise exception 'No te corresponde pedir información en esta solicitud.';
    end if;
    if v_com = '' then raise exception 'Escribe qué información falta.'; end if;
    s.retorno := jsonb_build_object('estado', s.estado, 'responsable_id', s.responsable_id, 'responsable_nombre', s.responsable_nombre,
                   'responsable_etiqueta', s.responsable_etiqueta, 'pausada', s.pausa_desde is not null, 'motivo', s.pausa_motivo);
    if s.pausa_desde is null then s.pausa_desde := now(); end if;
    s.pausa_motivo := 'Falta información';
    s.estado := 'INFORMACION_REQUERIDA'; s.responsable_id := s.solicitante_id; s.responsable_nombre := s.solicitante_nombre; s.responsable_etiqueta := 'Solicitante';
    v_tipo := 'INFO_PEDIDA'; v_titulo := 'Información solicitada'; v_detalle := v_com;

  elsif p_accion = 'entregar_info' then
    if s.estado <> 'INFORMACION_REQUERIDA' or s.solicitante_id <> u.id then raise exception 'No hay información pendiente de tu parte.'; end if;
    if v_com = '' then raise exception 'Escribe la información que te pidieron.'; end if;
    s.estado := coalesce(s.retorno ->> 'estado', 'RECIBIDA');
    s.responsable_id := nullif(s.retorno ->> 'responsable_id', '')::uuid;
    s.responsable_nombre := coalesce(s.retorno ->> 'responsable_nombre', ''); s.responsable_etiqueta := coalesce(s.retorno ->> 'responsable_etiqueta', '');
    if coalesce((s.retorno ->> 'pausada')::boolean, false) then
      s.pausa_motivo := coalesce(s.retorno ->> 'motivo', '');
    else
      s.pausa_min := s.pausa_min + v_min; s.pausa_desde := null; s.pausa_motivo := '';
    end if;
    s.retorno := null;
    v_tipo := 'INFO_ENTREGADA'; v_titulo := 'Información entregada'; v_detalle := v_com;

  elsif p_accion = 'tomar' then
    if not v_gestionar or s.estado <> 'RECIBIDA' then raise exception 'Esta solicitud no está disponible para tomar.'; end if;
    s.estado := 'EN_GESTION'; s.gestor_id := u.id; s.gestor_nombre := u.nombre;
    s.gestor_etiqueta := coalesce(nullif(s.responsable_etiqueta, ''), nullif(pr.area, ''), 'Área responsable');
    s.responsable_id := u.id; s.responsable_nombre := u.nombre; s.responsable_etiqueta := s.gestor_etiqueta;
    s.gestion_desde := coalesce(s.gestion_desde, now());
    v_tipo := 'GESTION'; v_titulo := 'Solicitud tomada'; v_detalle := 'Comienza la gestión del área responsable.';

  elsif p_accion = 'pedir_presupuesto' then
    if not v_gestionar or s.estado <> 'EN_GESTION' or s.flujo = 'PROPUESTA' or pr.espera_aprobacion then
      raise exception 'No corresponde pedir aprobación en este momento.';
    end if;
    select * into g from public.dito_usuarios x where x.activo and x.cargo = 'GERENCIA_COMERCIAL' order by x.nombre limit 1;
    s.estado := 'PENDIENTE_APROBACION'; s.contexto := 'PRESUPUESTO_COMERCIAL';
    s.responsable_id := g.id; s.responsable_nombre := coalesce(nullif(g.nombre, ''), 'Gerencia Comercial'); s.responsable_etiqueta := 'Gerencia Comercial';
    s.pausa_desde := coalesce(s.pausa_desde, now()); s.pausa_motivo := 'Esperando aprobación';
    v_tipo := 'APROBACION_PEDIDA'; v_titulo := 'Aprobación solicitada';
    v_detalle := coalesce(nullif(v_com, ''), 'La gestión queda en pausa mientras se revisa la aprobación.');

  elsif p_accion = 'espera' then
    if not v_gestionar or s.estado <> 'EN_GESTION' or not pr.espera_aprobacion then raise exception 'No corresponde en este momento.'; end if;
    v_tipo := 'GESTION';
    if s.en_espera then
      s.en_espera := false; s.pausa_min := s.pausa_min + v_min; s.pausa_desde := null; s.pausa_motivo := '';
      v_titulo := 'Gestión reanudada'; v_detalle := 'La aprobación llegó; el plazo vuelve a correr.';
    else
      s.en_espera := true; s.pausa_desde := coalesce(s.pausa_desde, now()); s.pausa_motivo := 'En espera de aprobación';
      v_titulo := 'En espera de aprobación'; v_detalle := 'El plazo queda en pausa hasta que llegue la aprobación.';
    end if;

  elsif p_accion = 'comentar' then
    if v_com = '' and jsonb_array_length(v_adj) = 0 then raise exception 'Escribe un comentario o adjunta un archivo.'; end if;
    v_tipo := 'COMENTARIO'; v_titulo := case when jsonb_array_length(v_adj) > 0 then 'Adjunto agregado' else 'Comentario' end; v_detalle := v_com;

  elsif p_accion = 'enviar_propuesta' then
    if not v_gestionar or s.estado <> 'EN_GESTION' or s.flujo <> 'PROPUESTA' or v_etapa not in ('EXPERIENCIA','ACUERDO') then
      raise exception 'No corresponde enviar una propuesta en este momento.';
    end if;
    g := public.dito_sol_gerencia_marca(s.local);
    s.propuesta := coalesce(s.propuesta, '{}'::jsonb) || jsonb_build_object('vuelta', coalesce((s.propuesta ->> 'vuelta')::int, 0) + 1, 'etapa', 'MARCA');
    s.estado := 'PENDIENTE_APROBACION'; s.contexto := 'PROPUESTA_MARCA';
    s.responsable_id := g.id; s.responsable_nombre := coalesce(nullif(g.nombre, ''), 'Gerencia de Marca'); s.responsable_etiqueta := 'Gerencia de Marca';
    v_tipo := 'GESTION'; v_titulo := 'Propuesta enviada a Gerencia de Marca (vuelta ' || (s.propuesta ->> 'vuelta') || ')'; v_detalle := v_com;

  elsif p_accion in ('marca_acuerdo','marca_cambios') then
    if not v_aprobar or s.contexto is distinct from 'PROPUESTA_MARCA' then raise exception 'No te corresponde revisar esta propuesta.'; end if;
    if p_accion = 'marca_cambios' and v_com = '' then raise exception 'Escribe qué cambios pides.'; end if;
    s.estado := 'EN_GESTION'; s.contexto := null;
    s.responsable_id := s.gestor_id; s.responsable_nombre := coalesce(nullif(s.gestor_nombre, ''), 'Experiencia de Clientes');
    s.responsable_etiqueta := coalesce(nullif(s.gestor_etiqueta, ''), 'Experiencia de Clientes');
    if p_accion = 'marca_acuerdo' then
      s.propuesta := s.propuesta || jsonb_build_object('etapa', 'ACUERDO');
      v_tipo := 'APROBADA'; v_titulo := 'Gerencia de Marca de acuerdo con la propuesta';
    else
      s.propuesta := s.propuesta || jsonb_build_object('etapa', 'EXPERIENCIA');
      v_tipo := 'COMENTARIO'; v_titulo := 'Gerencia de Marca pide cambios';
    end if;
    v_detalle := v_com;

  elsif p_accion = 'enviar_comercial' then
    if not v_gestionar or s.estado <> 'EN_GESTION' or s.flujo <> 'PROPUESTA' or v_etapa <> 'ACUERDO' then
      raise exception 'Primero debe haber acuerdo con Gerencia de Marca.';
    end if;
    select * into g from public.dito_usuarios x where x.activo and x.cargo = 'GERENCIA_COMERCIAL' order by x.nombre limit 1;
    s.propuesta := s.propuesta || jsonb_build_object('etapa', 'GERENCIA_COMERCIAL');
    s.estado := 'PENDIENTE_APROBACION'; s.contexto := 'PRESUPUESTO_COMERCIAL';
    s.responsable_id := g.id; s.responsable_nombre := coalesce(nullif(g.nombre, ''), 'Gerencia Comercial'); s.responsable_etiqueta := 'Gerencia Comercial';
    s.pausa_desde := coalesce(s.pausa_desde, now()); s.pausa_motivo := 'En aprobación de Gerencia Comercial';
    v_tipo := 'APROBACION_PEDIDA'; v_titulo := 'Enviada a Gerencia Comercial';
    v_detalle := 'Hay acuerdo entre Experiencia y Gerencia de Marca. El plazo queda en pausa mientras Gerencia Comercial revisa.';

  elsif p_accion = 'resolver' then
    if not v_gestionar or s.estado <> 'EN_GESTION' or (s.flujo = 'PROPUESTA' and v_etapa <> 'EJECUCION') then
      raise exception 'Aún no corresponde marcarla como resuelta.';
    end if;
    s.estado := 'RESUELTA_POR_CONFIRMAR'; s.confirmar_hasta := now() + make_interval(hours => pr.horas_confirmacion);
    s.pausa_min := s.pausa_min + v_min; s.pausa_desde := null; s.pausa_motivo := ''; s.en_espera := false;
    s.responsable_id := s.solicitante_id; s.responsable_nombre := s.solicitante_nombre; s.responsable_etiqueta := 'Solicitante / Jefatura de Sucursal';
    v_tipo := 'RESUELTA_INFORMADA'; v_titulo := 'Marcada como resuelta'; v_detalle := coalesce(nullif(v_com, ''), 'Queda pendiente de confirmación.');

  elsif p_accion = 'confirmar' then
    if s.estado <> 'RESUELTA_POR_CONFIRMAR' or not v_confirmar then raise exception 'No hay una resolución pendiente de tu confirmación.'; end if;
    if pr.cierre = 'FOTO' and jsonb_array_length(v_adj) = 0 then raise exception 'Para cerrar, sube una foto de cómo quedó la implementación.'; end if;
    s.estado := 'RESUELTA'; s.cerrada := now();
    v_tipo := 'RESUELTA';
    v_titulo := case pr.cierre when 'INSTALADA' then 'Instalada' when 'FOTO' then 'Implementación confirmada con foto' else 'Resolución confirmada' end;
    v_detalle := coalesce(nullif(v_com, ''), 'La solicitud quedó cerrada.');

  elsif p_accion = 'no_resuelto' then
    if s.estado <> 'RESUELTA_POR_CONFIRMAR' or not v_confirmar then raise exception 'No hay una resolución pendiente de tu confirmación.'; end if;
    if v_com = '' then raise exception 'Cuéntanos qué falta por resolver.'; end if;
    s.estado := 'EN_GESTION'; s.reabierta := true; s.confirmar_hasta := null;
    s.responsable_id := s.gestor_id; s.responsable_nombre := s.gestor_nombre; s.responsable_etiqueta := s.gestor_etiqueta;
    v_tipo := 'NO_RESUELTA'; v_titulo := 'No resuelto'; v_detalle := v_com;

  else
    raise exception 'Acción desconocida.';
  end if;

  if not (u.id = any (s.participantes)) then s.participantes := s.participantes || u.id; end if;
  s.actualizado := now();
  update public.dito_solicitudes set (estado, contexto, responsable_id, responsable_nombre, responsable_etiqueta, gestor_id, gestor_nombre, gestor_etiqueta,
      retorno, campos, propuesta, en_espera, reabierta, participantes, gestion_desde, pausa_desde, pausa_min, pausa_motivo, confirmar_hasta, actualizado, cerrada)
    = (s.estado, s.contexto, s.responsable_id, s.responsable_nombre, s.responsable_etiqueta, s.gestor_id, s.gestor_nombre, s.gestor_etiqueta,
      s.retorno, s.campos, s.propuesta, s.en_espera, s.reabierta, s.participantes, s.gestion_desde, s.pausa_desde, s.pausa_min, s.pausa_motivo, s.confirmar_hasta, s.actualizado, s.cerrada)
   where id = s.id;
  insert into public.dito_sol_historial (solicitud, tipo, titulo, detalle, autor_id, autor_nombre, autor_etiqueta, adjuntos)
  values (s.id, v_tipo, v_titulo, coalesce(v_detalle, ''), u.id, u.nombre, v_etiqueta, v_adj);
  return jsonb_build_object('ok', true, 'estado', s.estado);
end $$;

-- ---------- Permisos de las funciones ----------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'dito\_sol\_%' loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
  end loop;
end $$;
grant execute on function public.dito_sol_mi_acceso() to authenticated;
grant execute on function public.dito_sol_lista() to authenticated;
grant execute on function public.dito_sol_detalle(text) to authenticated;
grant execute on function public.dito_sol_crear(jsonb) to authenticated;
grant execute on function public.dito_sol_accion(text, text, jsonb) to authenticated;
grant execute on function public.dito_sol_puede_ver_id(text) to authenticated;
grant execute on function public.dito_sol_puede_subir_id(text) to authenticated;

-- ---------- Archivos: espacio privado "dito-solicitudes" ----------
-- Ruta de cada archivo: <N° de solicitud>/<archivo>. Máximo 10 MB, imágenes o PDF.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('dito-solicitudes', 'dito-solicitudes', false, 10485760, array['image/*','application/pdf'])
on conflict (id) do nothing;

drop policy if exists dito_sol_archivos_ver on storage.objects;
create policy dito_sol_archivos_ver on storage.objects for select to authenticated
  using (bucket_id = 'dito-solicitudes' and public.dito_sol_puede_ver_id((storage.foldername(name))[1]));
drop policy if exists dito_sol_archivos_subir on storage.objects;
create policy dito_sol_archivos_subir on storage.objects for insert to authenticated
  with check (bucket_id = 'dito-solicitudes' and public.dito_sol_puede_subir_id((storage.foldername(name))[1]));
