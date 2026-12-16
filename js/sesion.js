// Sesión compartida de DitalApp-Gestion-Interna: un solo cliente de Supabase para todas las páginas.
// Mismo correo y contraseña que las plataformas de Luis (mismo proyecto de Supabase).
(function () {
  const cfg = window.DITO_CONFIG;
  if (!window.supabase || !cfg) { console.error("[DitalApp] Falta supabase-js o config.js"); return; }
  const sb = window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, storageKey: "dito-sb-sesion" }
  });

  // Raíz del sitio (funciona igual en GitHub Pages /DitalApp-Gestion-Interna/ y en una prueba local).
  const raiz = (() => {
    const s = document.currentScript && document.currentScript.src;
    return s ? s.replace(/js\/sesion\.js(\?.*)?$/, "") : location.origin + "/";
  })();

  function nombreDesdeCorreo(email) {
    const base = String(email || "").split("@")[0].replace(/[._-]+/g, " ").trim();
    return base.replace(/\b\p{L}/gu, (l) => l.toUpperCase());
  }

  // Registra (o actualiza) el nombre visible de la persona en dito_personas.
  async function registrarPersona(user) {
    if (!user) return;
    const meta = user.user_metadata || {};
    const nombre = String(meta.nombre || meta.full_name || meta.name || "").trim() || nombreDesdeCorreo(user.email);
    try {
      const { data } = await sb.from("dito_personas").select("id,nombre").eq("id", user.id).maybeSingle();
      if (!data) await sb.from("dito_personas").insert({ id: user.id, email: String(user.email || "").toLowerCase(), nombre });
    } catch (e) { /* la base aún no está creada: no bloquea el ingreso */ }
  }

  async function sesionActual() {
    const { data } = await sb.auth.getSession();
    return data.session || null;
  }

  // Para páginas internas: si no hay sesión, vuelve al ingreso y luego regresa aquí.
  async function exigirSesion() {
    const s = await sesionActual();
    if (!s) {
      location.replace(raiz + "?volver=" + encodeURIComponent(location.pathname + location.hash));
      return new Promise(() => {});
    }
    return s;
  }

  async function esAdmin() {
    try { const { data, error } = await sb.rpc("dito_es_admin"); return !error && data === true; }
    catch (e) { return false; }
  }

  // Ficha de la persona en la nómina (cargo, locales, áreas). null si la base de usuarios aún no existe.
  async function miPerfil() {
    try { const { data, error } = await sb.rpc("dito_mi_perfil"); return error ? null : (data || null); }
    catch (e) { return null; }
  }

  async function salir() { await sb.auth.signOut(); location.replace(raiz); }

  window.DITO = { sb, raiz, sesionActual, exigirSesion, registrarPersona, esAdmin, miPerfil, salir, nombreDesdeCorreo };
})();
