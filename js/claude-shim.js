// Adaptador: el prototipo de Devoluciones se escribió para las capacidades de los artefactos de Claude
// (window.claude.use("db" | "user" | "sample")). Aquí se implementan esas mismas interfaces sobre
// Supabase, para no reescribir las reglas del protocolo. Qué casos ve cada persona lo filtra Supabase (RLS),
// según los procesos de devoluciones, locales y marcas de su ficha en Administración (dito_usuarios; ver 008).
//
//   db     → tabla dito_dev_casos (colección "casos"). La tabla dito_dev_equipo (perfil antiguo) ya no se usa.
//   user   → sesión de Supabase + tabla dito_personas (nombres) + dito_es_admin() (canEdit = administrador del sitio)
//   sample → no disponible todavía (la carga inteligente necesita una clave de IA en un servidor)
(function () {
  const D = window.DITO;
  if (!D) return;
  const sb = D.sb;
  const TABLAS = { casos: "dito_dev_casos" };

  const lista = (tabla) => sb.from(tabla).select("id,data").limit(5000);

  function snapshot(filas) {
    return {
      docs: filas.map((f) => ({ id: String(f.id), data: () => JSON.parse(JSON.stringify(f.data || {})) })),
      metadata: { fromCache: false }
    };
  }

  function coleccion(nombre) {
    const tabla = TABLAS[nombre];
    if (!tabla) throw new Error("Colección desconocida: " + nombre);
    return {
      onSnapshot(cb, onError) {
        let vivo = true, pendiente = null;
        const cargar = async () => {
          const { data, error } = await lista(tabla);
          if (!vivo) return;
          if (error) { if (onError) onError(error); return; }
          cb(snapshot(data || []));
        };
        const programar = () => { clearTimeout(pendiente); pendiente = setTimeout(cargar, 250); };
        cargar();
        const canal = sb.channel("dito-" + tabla + "-" + Math.random().toString(36).slice(2))
          .on("postgres_changes", { event: "*", schema: "public", table: tabla }, programar)
          .subscribe();
        // Respaldo por si el canal en vivo no está disponible.
        const intervalo = setInterval(cargar, 60000);
        document.addEventListener("visibilitychange", () => { if (!document.hidden) cargar(); });
        return () => { vivo = false; clearInterval(intervalo); sb.removeChannel(canal); };
      }
    };
  }

  function documento(ruta) {
    const [nombre, id] = String(ruta).split("/");
    const tabla = TABLAS[nombre];
    if (!tabla || !id) throw new Error("Ruta inválida: " + ruta);
    return {
      async set(doc) {
        const { error } = await sb.from(tabla).upsert({ id, data: doc });
        if (error) throw error;
      },
      async update(cambios) {
        if (nombre === "casos") {
          const { error } = await sb.rpc("dito_dev_actualizar", { p_id: id, p_cambios: cambios });
          if (error) throw error;
          return;
        }
        const { data, error } = await sb.from(tabla).select("data").eq("id", id).single();
        if (error) throw error;
        const { error: e2 } = await sb.from(tabla).update({ data: Object.assign({}, data.data, cambios) }).eq("id", id);
        if (e2) throw e2;
      },
      async delete() {
        const { error } = await sb.from(tabla).delete().eq("id", id);
        if (error) throw error;
      }
    };
  }

  const db = { collection: coleccion, doc: documento };

  async function crearUser() {
    const s = await D.sesionActual();
    if (!s) return null;
    const u = s.user;
    await D.registrarPersona(u);
    const admin = await D.esAdmin();
    const nombres = async (ids) => {
      const out = {};
      const limpios = (ids || []).filter((x) => /^[0-9a-f-]{36}$/i.test(String(x)));
      if (!limpios.length) return out;
      const { data } = await sb.from("dito_personas").select("id,nombre,email").in("id", limpios);
      for (const p of data || []) out[p.id] = { name: p.nombre || D.nombreDesdeCorreo(p.email) };
      return out;
    };
    let miNombre = D.nombreDesdeCorreo(u.email);
    try { const r = await nombres([u.id]); if (r[u.id]) miNombre = r[u.id].name; } catch (e) {}
    return {
      me: async () => ({ id: u.id, name: miNombre, email: u.email, canEdit: admin }),
      profiles: nombres,
      search: async (q) => {
        const t = String(q || "").trim().replace(/[%_,()]/g, "");
        if (t.length < 2) return [];
        const { data } = await sb.from("dito_personas").select("id,nombre,email")
          .or("nombre.ilike.%" + t + "%,email.ilike.%" + t + "%").limit(8);
        return (data || []).map((p) => ({ id: p.id, name: p.nombre || D.nombreDesdeCorreo(p.email) }));
      }
    };
  }

  window.claude = {
    use(nombre) {
      if (nombre === "db") return D.sesionActual().then((s) => (s ? db : null));
      if (nombre === "user") return crearUser();
      return Promise.resolve(null); // "sample" y cualquier otra: no disponible
    }
  };
})();
