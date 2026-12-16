# DitalApp · Gestión interna

Portal de DitalApp publicado en GitHub Pages, con ingreso por Supabase (mismo correo y contraseña que Seguimiento Comercial y Call center BDC).

## Qué hay
- `index.html`: ingreso, recuperación de contraseña e inicio, con botones a las plataformas de gestión.
- `devoluciones/`: módulo de Devoluciones por anulación de venta (protocolo del 14-12-2026). Es el prototipo del chat "Plataforma de devoluciones", conectado a Supabase con `js/claude-shim.js`.
- `js/config.js`: dirección del proyecto de Supabase y clave **pública** (rol anon). Nunca la clave de servicio.
- `supabase/001_dito_base.sql`: tablas `dito_*` y reglas de acceso (RLS). Se ejecuta una vez en el SQL Editor.

## Seguridad
- Lo que cada persona ve lo filtra Supabase (RLS), no la pantalla.
- Ningún secreto, dato de cliente ni correo de administrador en este repositorio.
- No toca tablas ni funciones de las plataformas existentes del mismo proyecto: todo lleva prefijo `dito_`.

## Pendiente
- Carga inteligente (lectura de documentos con IA): apagada; necesita una clave de IA en un servidor.
- Web pública para clientes con N° de ticket.
- Resto de las pantallas de DitalApp: cuando el servidor de la oficina (NUC) quede en línea.
