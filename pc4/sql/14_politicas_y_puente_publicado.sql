-- PC4 · 14 políticas por pertenencia de rol y puente publicado (migración p4_politicas_por_pertenencia_y_puente_publicado)
-- Ejecutar DESPUÉS de 10_rendimiento (usa p4_perf.agg_mat). Permite que un rol de conexión del tablero, miembro de un perfil, herede la regla.
drop policy p_kpi on p4_bi.snap_kpi;
drop policy p_det on p4_bi.snap_detalle;
drop policy p_acc on p4_bi.acceso;
drop policy p_mat on p4_perf.agg_mat;
create policy p_kpi on p4_bi.snap_kpi for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where pg_has_role(current_user, a.rol, 'member')));
create policy p_det on p4_bi.snap_detalle for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where pg_has_role(current_user, a.rol, 'member')));
create policy p_acc on p4_bi.acceso for select to p4_supervisor, p4_restringido using (pg_has_role(current_user, rol, 'member'));
create policy p_mat on p4_perf.agg_mat for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where pg_has_role(current_user, a.rol, 'member')));

create table p4_bi.puente_publicado(corte_ant int not null, corte_nue int not null, mes date not null, segmento_id text not null, medida text not null,
  a numeric not null, b numeric not null, c numeric not null, efecto_hechos numeric not null, efecto_reclasificacion numeric not null, variacion_total numeric not null,
  primary key (corte_ant, corte_nue, mes, segmento_id, medida));
insert into p4_bi.puente_publicado select 1, 2, mes, segmento_id, medida, a, b, c, efecto_hechos, efecto_reclasificacion, variacion_total from p4_core.puente(1,2);
alter table p4_bi.puente_publicado enable row level security;
create policy p_pte on p4_bi.puente_publicado for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where pg_has_role(current_user, a.rol, 'member')));
grant select on p4_bi.puente_publicado to p4_supervisor, p4_restringido;
create view p4_bi.v_puente with (security_invoker = true) as
  select 'C'||corte_ant||' a C'||corte_nue as puente, mes, segmento_id, medida, a as "A_cierre_referencia", b as "B_cambio_hechos", c as "C_cierre_revisado",
         efecto_hechos as "B_menos_A", efecto_reclasificacion as "C_menos_B", variacion_total as "C_menos_A"
  from p4_bi.puente_publicado;
grant select on p4_bi.v_puente to p4_supervisor, p4_restringido;
