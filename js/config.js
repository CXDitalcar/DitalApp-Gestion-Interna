// Configuración pública de DitalApp-Gestion-Interna.
// Solo la dirección del proyecto y la clave PÚBLICA (rol "anon"), la misma que ya usan
// las plataformas de Luis. Lo que cada persona ve lo deciden las reglas (RLS) en Supabase.
// La clave de servicio (service_role / secret) NUNCA va aquí ni en ningún archivo del repo.
window.DITO_CONFIG = {
  supabaseUrl: "https://gqkxcqhlfxaywweyysza.supabase.co",
  supabaseAnonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imdxa3hjcWhsZnhheXd3ZXl5c3phIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTE0MDU4NTMsImV4cCI6MjEwNjk4MTg1M30.Z5eXtgJYz28AeT6FR4PzQYDqiSn4TNjzsCDMxYkeRTo",
  // Sitio público de seguimiento para clientes (repositorio aparte).
  seguimientoUrl: "https://cxditalcar.github.io/Seguimiento/",
  plataformas: [
    { id: "seguimiento-comercial", nombre: "Seguimiento Comercial", url: "https://lolivares284.github.io/seguimiento-comercial/" },
    { id: "call-center", nombre: "Call center BDC", url: "https://lolivares284.github.io/ditalcar-callcenter-leads/" }
  ]
};
