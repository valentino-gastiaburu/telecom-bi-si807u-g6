-- PC4 · 99 limpieza de recursos. Elimina los objetos de esta práctica; no toca tel_raw, tel_trusted, tel_curated ni tel_ctl (PC3).
-- Antes: eliminar los roles de conexión del tablero (looker_*), si se crearon.
drop schema if exists p4_perf cascade;
drop schema if exists p4_bi cascade;
drop schema if exists p4_cand cascade;
drop schema if exists p4_core cascade;
drop schema if exists p4_in cascade;
drop role if exists p4_restringido;
drop role if exists p4_supervisor;
