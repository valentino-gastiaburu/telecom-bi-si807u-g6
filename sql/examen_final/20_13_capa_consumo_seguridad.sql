
create table ef_bi.acceso(rol text not null, segmento_id text not null references ef_ctl.segmento, primary key (rol, segmento_id));
insert into ef_bi.acceso select 'p4_supervisor', segmento_id from ef_ctl.segmento;
insert into ef_bi.acceso values ('p4_restringido', 'SEG-NORTE');
-- Usuarios del tablero (Supabase Auth) asignados a un perfil de la PC4
create table ef_bi.usuario_perfil(user_id uuid primary key, perfil text not null check (perfil in ('p4_supervisor','p4_restringido')), nota text);

create or replace function ef_bi.segmentos_permitidos() returns setof text language sql stable security definer set search_path = ef_bi, pg_catalog as $$
  select a.segmento_id from ef_bi.acceso a
  where pg_has_role(session_user, a.rol, 'member') or pg_has_role(current_user, a.rol, 'member')
     or a.rol = (select u.perfil from ef_bi.usuario_perfil u where u.user_id = (select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid)) $$;

create table ef_bi.kpi_snap(corte_n int not null, corte_id text not null, mes date not null, segmento_id text not null references ef_ctl.segmento,
  k1_ingresos numeric, k2_clientes int, k3_arpu numeric, k4_var_mom numeric, k5_reclamos_x1000 numeric, k6_churn_mensual numeric, primary key (corte_n, mes, segmento_id));
insert into ef_bi.kpi_snap select k.corte_n, k.corte_id, k.mes, s.segmento_id, k.k1_ingresos, k.k2_clientes, k.k3_arpu, k.k4_var_mom, k.k5_reclamos_x1000, k.k6_churn_mensual
  from tel_curated.kpi_publicado k join ef_ctl.segmento s on s.region = k.region;

alter table ef_bi.kpi_snap enable row level security;
alter table ef_out.pred_pub enable row level security;
create policy p_kpi on ef_bi.kpi_snap for select using (segmento_id in (select ef_bi.segmentos_permitidos()));
create policy p_pred on ef_out.pred_pub for select using (segmento_id in (select ef_bi.segmentos_permitidos()));

create view ef_bi.v_publicacion with (security_invoker = true) as
  select x.tarea, p.pub_n, p.modelo_id, m.version, m.estado as estado_modelo, p.instante as instante_prediccion, p.corte_entrada,
         (select corte_id from tel_ctl.corte where corte_n = p.corte_entrada) as corte_id, p.publicado_en as generado,
         case x.tarea when 'M1' then 'h = 1 a 3 meses' else 'baja en el mes y el siguiente' end as horizonte, p.filas as filas_publicadas,
         round(extract(epoch from ((select max(fecha_carga) from tel_trusted.facturacion_v where corte_n <= (select corte_n from tel_ctl.publicado where id = 1)) - p.instante)) / 86400) as antiguedad_dias,
         x.motivo, (select count(*) from ef_ctl.alerta a join ef_ctl.medicion d using (med_id) where d.tarea = x.tarea and a.estado = 'ABIERTA' and d.detalle->>'entorno' = 'ef_out') as alertas_abiertas
  from ef_out.puntero x join ef_out.publicacion p on p.pub_n = x.pub_n join ef_ml.modelo m on m.modelo_id = p.modelo_id;

create view ef_bi.v_ingresos with (security_invoker = true) as
  select 'OBSERVADO'::text as tipo, k.mes, k.segmento_id, k.k1_ingresos as ingresos, null::int as horizonte, k.corte_id as corte, null::text as modelo
  from ef_bi.kpi_snap k
  union all
  select 'ESTIMACION', p.objetivo, p.segmento_id, sum(p.valor), p.horizonte, 'C' || (pb.corte_entrada - 1), p.modelo_id
  from ef_out.pred_pub p join ef_out.puntero x on x.pub_n = p.pub_n and x.tarea = 'M1' join ef_out.publicacion pb on pb.pub_n = p.pub_n
  group by p.objetivo, p.segmento_id, p.horizonte, pb.corte_entrada, p.modelo_id;

create view ef_bi.v_pronostico_sede with (security_invoker = true) as
  select p.entidad as sede_id, p.segmento_id, p.objetivo as mes, p.horizonte, p.valor as ingreso_estimado,
         v.ingreso as referencia_persistencia, (p.segmento_id = 'SEG-NORTE' and p.horizonte = 1) as usar_con_referencia, p.modelo_id, p.instante
  from ef_out.pred_pub p join ef_out.puntero x on x.pub_n = p.pub_n and x.tarea = 'M1'
  left join ef_ds.m1_vintage v on v.dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p.modelo_id) and v.origen = p.instante and v.sede_id = p.entidad
       and v.mes = (date_trunc('month', p.instante) - interval '1 month')::date;

create view ef_bi.v_riesgo_baja with (security_invoker = true) as
  select p.entidad as cliente_id, p.segmento_id, p.objetivo as mes_campania, p.valor as probabilidad, p.marca as contactar,
         rank() over (partition by p.segmento_id order by p.valor desc) as prioridad_en_segmento, p.modelo_id, p.instante
  from ef_out.pred_pub p join ef_out.puntero x on x.pub_n = p.pub_n and x.tarea = 'M2';

create or replace function ef_bi.exportar_riesgo(p_segmento text default null) returns setof ef_bi.v_riesgo_baja language sql stable as $$
  select * from ef_bi.v_riesgo_baja where (p_segmento is null or segmento_id = p_segmento) and contactar order by segmento_id, prioridad_en_segmento $$;
create or replace function ef_bi.exportar_ingresos(p_segmento text default null) returns setof ef_bi.v_ingresos language sql stable as $$
  select * from ef_bi.v_ingresos where p_segmento is null or segmento_id = p_segmento order by segmento_id, mes, tipo $$;

-- Disponibilidad: la predicción solo aplica al corte descriptivo con que se generó
create or replace function ef_bi.prediccion_disponible(p_tarea text, p_corte_id text) returns jsonb language sql stable as $$
  select case when p.corte_id = p_corte_id
    then jsonb_build_object('disponible', true, 'pub_n', p.pub_n, 'modelo', p.modelo_id, 'generado', p.generado, 'antiguedad_dias', p.antiguedad_dias)
    else jsonb_build_object('disponible', false, 'mensaje', 'Predicción no disponible para el corte ' || p_corte_id || '; se muestra solo la parte descriptiva. La predicción vigente usa el corte ' || p.corte_id || '.') end
  from ef_bi.v_publicacion p where p.tarea = p_tarea $$;

grant usage on schema ef_bi to p4_supervisor, p4_restringido, authenticated;
grant select on ef_bi.kpi_snap, ef_bi.v_publicacion, ef_bi.v_ingresos, ef_bi.v_pronostico_sede, ef_bi.v_riesgo_baja to p4_supervisor, p4_restringido, authenticated;
grant execute on function ef_bi.exportar_riesgo(text), ef_bi.exportar_ingresos(text), ef_bi.prediccion_disponible(text, text), ef_bi.segmentos_permitidos() to p4_supervisor, p4_restringido, authenticated;
grant usage on schema ef_out, ef_ml, ef_ds, ef_ctl, tel_ctl, tel_trusted to p4_supervisor, p4_restringido, authenticated;
grant select on ef_out.pred_pub, ef_out.puntero, ef_out.publicacion to p4_supervisor, p4_restringido, authenticated;
grant select on ef_ml.modelo, ef_ctl.alerta, ef_ctl.medicion, tel_ctl.corte, tel_ctl.publicado to p4_supervisor, p4_restringido, authenticated;
grant select on ef_ds.m1_vintage to p4_supervisor, p4_restringido, authenticated;
grant select (fecha_carga, corte_n) on tel_trusted.facturacion_v to p4_supervisor, p4_restringido, authenticated;
revoke all on schema ef_test from public;
