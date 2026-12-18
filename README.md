# DitalApp · Gestión interna

Portal de DitalApp publicado en GitHub Pages, con ingreso por Supabase (mismo correo y contraseña que Seguimiento Comercial y Call center BDC).

## Qué hay
- `index.html`: ingreso, recuperación de contraseña e inicio, con botones a las plataformas de gestión.
- `devoluciones/`: módulo de Devoluciones por anulación de venta (protocolo del 14-12-2026). Es el prototipo del chat "Plataforma de devoluciones", conectado a Supabase con `js/claude-shim.js`.
- `admin/`: Administración de usuarios. Ahí se asignan, en la ficha de cada persona, los **procesos de Devoluciones** que gestiona (varios a la vez) o "Solo consulta". Nadie elige sus propios procesos.
- `js/config.js`: dirección del proyecto de Supabase y clave **pública** (rol anon). Nunca la clave de servicio.
- `supabase/`: archivos `001` a `008`, en orden, en el SQL Editor (`001_dito_base.sql` crea las tablas `dito_*` y las reglas de acceso, RLS).
- `supabase/008_dito_dev_procesos.sql`: Devoluciones por procesos. Agrega `dev_procesos` y `dev_consulta` a la ficha (`dito_usuarios`), pasa los perfiles antiguos de `dito_dev_equipo` a procesos (solo fichas que aún no tienen) y hace que las reglas de acceso lean la ficha. Hasta ejecutarlo, Administración y Devoluciones avisan "Falta ejecutar el archivo 008 en Supabase."

## Devoluciones: procesos
- Procesos: Registro y expediente, Registro web, Validación del local, Revisión del expediente, Cálculo del monto, Aprobación, Nota de crédito, Pago, y Seguimiento y escalamiento. "Solo consulta" ve todos los casos sin poder hacer nada y no se combina con los procesos.
- El alcance sale de la misma ficha: locales (Registro y Validación del local) y marcas (Seguimiento; sin marcas = todas).
- Administrador = quien está en `dito_admins`: ve todo y puede todo. Solo los administradores tienen "Ver como…" (simular a una persona o armar una combinación); lo que hagan queda registrado a su nombre.

## Seguridad
- Lo que cada persona ve lo filtra Supabase (RLS), no la pantalla.
- Ningún secreto, dato de cliente ni correo de administrador en este repositorio.
- No toca tablas ni funciones de las plataformas existentes del mismo proyecto: todo lleva prefijo `dito_`.

## Pendiente
- Carga inteligente (lectura de documentos con IA): apagada; necesita una clave de IA en un servidor.
- Web pública para clientes con N° de ticket.
- Resto de las pantallas de DitalApp: cuando el servidor de la oficina (NUC) quede en línea.
