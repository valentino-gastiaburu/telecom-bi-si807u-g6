-- PC4 · 15 roles de conexión para el tablero (Looker Studio). NO se versionan contraseñas.
-- Cada fuente de datos del tablero usa su propio rol de inicio de sesión, miembro de un perfil.
-- Reemplace <CONTRASEÑA> por una contraseña generada en su gestor de contraseñas; no la comparta ni la suba al repositorio.
create role looker_supervisor login password '<CONTRASEÑA>' in role p4_supervisor;
create role looker_restringido login password '<CONTRASEÑA>' in role p4_restringido;
-- Conexión: panel Connect de Supabase (Session pooler), usuario looker_supervisor.<ref-del-proyecto> y base postgres.
-- Fuentes: p4_bi.v_kpi, p4_bi.v_detalle, p4_bi.v_puente y p4_bi.v_corte_visible.
