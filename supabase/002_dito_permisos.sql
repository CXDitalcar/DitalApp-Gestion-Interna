-- =====================================================================
-- DitalApp-Gestion-Interna · 002 · Permisos de las tablas dito_ para usuarios con sesión
-- En este proyecto las tablas nuevas no quedan abiertas automáticamente a la página:
-- sin esto, la página recibe "permission denied" y Devoluciones entra en modo demostración.
-- Solo da acceso a quienes iniciaron sesión (rol authenticated); lo que cada uno ve lo
-- siguen filtrando las reglas RLS del archivo 001. No toca nada fuera de dito_.
-- dito_admins queda cerrada: solo la leen las funciones.
-- =====================================================================
grant select, insert, update on public.dito_personas to authenticated;
grant select, insert, update, delete on public.dito_dev_equipo to authenticated;
grant select, insert, update, delete on public.dito_dev_casos to authenticated;
grant execute on function public.dito_es_admin() to authenticated;
grant execute on function public.dito_dev_actualizar(text, jsonb) to authenticated;
grant execute on function public.dito_dev_puede_ver(public.dito_dev_casos) to authenticated;
grant execute on function public.dito_dev_puede_escribir() to authenticated;
