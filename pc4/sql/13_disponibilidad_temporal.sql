-- PC4 · 13 conjunto histórico para el examen integrador (migración p4_disponibilidad_temporal)
create table p4_core.dd_campo(campo text primary key, tipo text not null, fuente text not null, fecha_negocio text not null, primera_disponibilidad text not null, ausencias text not null, vinculo_origen text not null);
insert into p4_core.dd_campo values
 ('cliente_id','unidad','p4_core.cliente','—','C0 (catálogo base)','no aplica','cliente_id del catálogo de la PC3'),
 ('mes_prediccion','unidad','parámetro de la vista','mes de la factura','—','no aplica','—'),
 ('instante_prediccion','instante','parámetro de la vista','—','—','no aplica','—'),
 ('monto_mes','predictor','p4_core.fact_fact','mes (mes de facturación)','publicado_en del corte donde entró la versión','nulo con indicador sin_factura','factura_id y version'),
 ('segmento_conocido','predictor','p4_core.sede_version','vigencia de negocio de la sede','publicado_en del corte donde entró la versión del catálogo','no aplica (toda sede tiene vigencia)','sede_id y corte del catálogo'),
 ('reclamos_previos','predictor','p4_core.fact_inter','fecha del evento','publicado_en del corte donde entró el evento','cero si no hay eventos','evento_id y version'),
 ('y_reclamo_mes_siguiente','objetivo','p4_core.fact_inter','fecha del evento en el mes siguiente','se observa al cerrar el horizonte (30 días)','cero si no hay reclamos','evento_id y version');

create function p4_core.historico_pred(p_instante timestamptz, p_mes date default date '2026-09-01')
returns table(cliente_id text, mes_prediccion date, instante_prediccion timestamptz, monto_mes numeric, factura_id text, version_usada int, corte_monto text, disponible_monto_en timestamptz,
              sin_factura boolean, correccion_posterior_excluida boolean, segmento_conocido text, corte_catalogo text, reclamos_previos int, y_reclamo_mes_siguiente int, fin_horizonte date)
language sql stable as $$
  with vc as (select max(c.corte_n) n from p4_core.corte c where c.publicado_en <= p_instante),
  fv as (
    select distinct on (f.factura_id) f.factura_id, f.version, f.cliente_id, f.monto, c.corte_id, c.publicado_en
    from p4_core.fact_fact f join p4_core.corte c on c.corte_n = f.conocido_desde
    where f.mes = p_mes and c.publicado_en <= p_instante order by f.factura_id, f.version desc),
  post as (select distinct f.factura_id from p4_core.fact_fact f join p4_core.corte c on c.corte_n = f.conocido_desde where f.mes = p_mes and c.publicado_en > p_instante),
  cat as (select s.* from p4_core.sede_version s, vc where s.conocido_desde <= vc.n and (s.conocido_hasta is null or vc.n < s.conocido_hasta)),
  prev as (
    select e.cliente_id, count(*)::int n from p4_core.fact_inter e join p4_core.corte c on c.corte_n = e.conocido_desde
    where e.tipo = 'reclamo' and e.fecha_evento < (p_mes + interval '1 month') and c.publicado_en <= p_instante group by e.cliente_id),
  obj as (
    select e.cliente_id, count(*)::int n from p4_core.fact_inter e
    where e.tipo = 'reclamo' and e.fecha_evento >= (p_mes + interval '1 month') and e.fecha_evento < (p_mes + interval '2 month') group by e.cliente_id)
  select cl.cliente_id, p_mes, p_instante, fv.monto, fv.factura_id, fv.version, fv.corte_id, fv.publicado_en,
         fv.factura_id is null, coalesce(fv.factura_id in (select factura_id from post), false),
         cs.segmento_id, 'C'||(select n from vc),
         coalesce(prev.n,0), (coalesce(obj.n,0) > 0)::int, ((p_mes + interval '2 month')::date - 1)
  from p4_core.cliente cl
  left join fv on fv.cliente_id = cl.cliente_id
  left join cat cs on cs.sede_id = cl.sede_id and p_mes >= cs.vig_desde and (cs.vig_hasta is null or p_mes < cs.vig_hasta)
  left join prev on prev.cliente_id = cl.cliente_id
  left join obj on obj.cliente_id = cl.cliente_id $$;
