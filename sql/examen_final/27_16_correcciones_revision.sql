
drop function if exists ef_bi.exportar_ingresos(text);
drop view if exists ef_bi.v_ingresos;
drop view if exists ef_bi.v_pronostico_sede;
create view ef_bi.v_pronostico_sede with (security_invoker = true) as
  select p.entidad as sede_id, p.segmento_id, p.objetivo as mes, p.horizonte, p.valor as ingreso_estimado_m1,
         v.ingreso as referencia_persistencia,
         case when p.segmento_id = 'SEG-NORTE' and p.horizonte = 1 then v.ingreso else p.valor end as estimacion_oficial,
         case when p.segmento_id = 'SEG-NORTE' and p.horizonte = 1 then 'PERSISTENCIA' else 'M1' end as fuente_oficial,
         p.modelo_id, p.instante
  from ef_out.pred_pub p join ef_out.puntero x on x.pub_n = p.pub_n and x.tarea = 'M1'
  left join ef_ds.m1_vintage v on v.dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p.modelo_id) and v.origen = p.instante and v.sede_id = p.entidad
       and v.mes = (date_trunc('month', p.instante) - interval '1 month')::date;
create view ef_bi.v_ingresos with (security_invoker = true) as
  select 'OBSERVADO'::text as tipo, k.mes, k.segmento_id, k.k1_ingresos as ingresos, null::int as horizonte, k.corte_id as corte, null::text as fuente
  from ef_bi.kpi_snap k
  union all
  select 'ESTIMACION_M1', s.mes, s.segmento_id, sum(s.ingreso_estimado_m1), s.horizonte, (select corte_id from tel_ctl.corte where corte_n = (select corte_n from tel_ctl.publicado where id = 1)), max(s.modelo_id)
  from ef_bi.v_pronostico_sede s group by s.mes, s.segmento_id, s.horizonte
  union all
  select 'ESTIMACION_OFICIAL', s.mes, s.segmento_id, sum(s.estimacion_oficial), s.horizonte, (select corte_id from tel_ctl.corte where corte_n = (select corte_n from tel_ctl.publicado where id = 1)), string_agg(distinct s.fuente_oficial, '+')
  from ef_bi.v_pronostico_sede s group by s.mes, s.segmento_id, s.horizonte;
create or replace function ef_bi.exportar_ingresos(p_segmento text default null) returns setof ef_bi.v_ingresos language sql stable as $$
  select * from ef_bi.v_ingresos where p_segmento is null or segmento_id = p_segmento order by segmento_id, mes, tipo $$;
grant select on ef_bi.v_pronostico_sede, ef_bi.v_ingresos to p4_supervisor, p4_restringido, authenticated;
grant execute on function ef_bi.exportar_ingresos(text) to p4_supervisor, p4_restringido, authenticated;

insert into ef_ctl.umbral(indicador, tarea, operador, valor, accion, responsable) values
('M2_caida_sin_factura','M2','>',0.5,'Confirmar con Facturación si cambió la entrega del cierre (clientes sin factura del mes anterior); la lista se usa con advertencia','Responsable de datos de Facturación')
on conflict (indicador) do nothing;
do $do$ declare src text; begin
  select pg_get_functiondef('ef_ctl.monitorear(text,text)'::regprocedure) into src;
  src := replace(src, $a$elsif u.indicador = 'M2_captura_madura_pct' then$a$,
    $b$elsif u.indicador = 'M2_caida_sin_factura' then
        select round(1 - (avg(o.sin_factura_m1::int) filter (where o.instante = p.instante))
                       / nullif(avg(o.sin_factura_m1::int) filter (where o.particion = 'entrenamiento'), 0), 4)
          into v from ef_ds.m2_obs o where o.dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p.modelo_id);
      elsif u.indicador = 'M2_captura_madura_pct' then$b$);
  src := replace(src, $a$if v is not null and ((u.operador = '>' and v > u.valor) or (u.operador = '<' and v < u.valor)) then$a$,
    $b$if v is not null and ((u.operador = '>' and v > u.valor) or (u.operador = '<' and v < u.valor))
         and not exists (select 1 from ef_ctl.alerta a2 join ef_ctl.medicion m2 using (med_id)
                         where a2.indicador = u.indicador and a2.estado = 'ABIERTA' and m2.detalle->>'entorno' = p_entorno) then$b$);
  if position('M2_caida_sin_factura' in src) = 0 or position('a2.estado' in src) = 0 then raise exception 'reemplazo no aplicado'; end if;
  execute src;
end $do$;
