
create table ef_bi.hecho_ingreso_sede(corte_n int not null, mes date not null, segmento_id text not null, sede_id text not null,
  ingresos numeric not null, facturas int not null, clientes int not null, primary key (corte_n, mes, sede_id));
create table ef_bi.detalle_factura(corte_n int not null, factura_id text not null, version int not null, cliente_id text not null, mes date not null,
  sede_id text not null, segmento_id text not null, monto numeric not null, primary key (corte_n, factura_id));
alter table ef_bi.hecho_ingreso_sede enable row level security;
alter table ef_bi.detalle_factura enable row level security;
create policy p_his on ef_bi.hecho_ingreso_sede for select using (segmento_id in (select ef_bi.segmentos_permitidos()));
create policy p_det on ef_bi.detalle_factura for select using (segmento_id in (select ef_bi.segmentos_permitidos()));

-- Carga de la capa multidimensional desde el corte descriptivo publicado (misma regla de K1 de la PC3)
create or replace function ef_bi.refrescar_olap() returns jsonb language plpgsql as $$
declare c int := (select corte_n from tel_ctl.publicado where id = 1); n1 bigint; n2 bigint; begin
  delete from ef_bi.hecho_ingreso_sede where corte_n = c; delete from ef_bi.detalle_factura where corte_n = c;
  insert into ef_bi.detalle_factura
  select c, f.factura_id, f.version, f.cliente_id, f.mes_facturacion, cl.sede_id, s.segmento_id, f.monto
  from (select distinct on (factura_id) * from tel_trusted.facturacion_v where corte_n <= c order by factura_id, version desc) f
  join tel_trusted.cliente cl using (cliente_id)
  join tel_trusted.sede_hist h on h.sede_id = cl.sede_id and ((f.mes_facturacion + interval '1 month') - interval '1 day')::date >= h.vigente_desde
       and (((f.mes_facturacion + interval '1 month') - interval '1 day')::date < h.vigente_hasta or h.vigente_hasta is null)
  join ef_ctl.segmento s on s.region = h.region
  where f.mes_facturacion >= date '2026-08-01';
  get diagnostics n1 = row_count;
  insert into ef_bi.hecho_ingreso_sede
  select c, f.mes_facturacion, s.segmento_id, cl.sede_id, sum(f.monto), count(*), count(distinct f.cliente_id)
  from (select distinct on (factura_id) * from tel_trusted.facturacion_v where corte_n <= c order by factura_id, version desc) f
  join tel_trusted.cliente cl using (cliente_id)
  join tel_trusted.sede_hist h on h.sede_id = cl.sede_id and ((f.mes_facturacion + interval '1 month') - interval '1 day')::date >= h.vigente_desde
       and (((f.mes_facturacion + interval '1 month') - interval '1 day')::date < h.vigente_hasta or h.vigente_hasta is null)
  join ef_ctl.segmento s on s.region = h.region
  group by f.mes_facturacion, s.segmento_id, cl.sede_id;
  get diagnostics n2 = row_count;
  return jsonb_build_object('corte', c, 'detalle', n1, 'hecho_sede', n2); end $$;

-- Cubo: jerarquía tiempo (mes) x geografía (segmento > sede); medidas aditivas; K2 no aditivo se recalcula por nivel
create view ef_bi.v_cubo_ingresos with (security_invoker = true) as
  select corte_n, mes, coalesce(segmento_id, 'TODOS') as segmento_id, coalesce(sede_id, 'TODAS') as sede_id,
         case when grouping(segmento_id) = 1 then 'mes' when grouping(sede_id) = 1 then 'mes-segmento' else 'mes-segmento-sede' end as nivel,
         sum(ingresos) as ingresos, sum(facturas) as facturas
  from ef_bi.hecho_ingreso_sede group by corte_n, mes, rollup(segmento_id, sede_id);

create or replace function ef_ctl.prueba_f1() returns table(kpi text, corte text, mes date, segmento text, independiente numeric, sql_pc3 numeric, capa_consumo numeric, dif_max numeric, tolerancia numeric, resultado text)
language sql stable as $$
  with b as (
    select e.corte, e.mes, g.segmento_id, e.k1, k.k1_ingresos, s.k1_ingresos s1, e.k6, k.k6_churn_mensual, s.k6_churn_mensual s6
    from tel_ctl.kpi_esperado e join tel_curated.kpi_publicado k on k.mes = e.mes and k.region = e.region and k.corte_id = e.corte
    join ef_ctl.segmento g on g.region = e.region join ef_bi.kpi_snap s on s.mes = e.mes and s.segmento_id = g.segmento_id and s.corte_id = e.corte)
  select 'K1 ingresos', corte, mes, segmento_id, k1, k1_ingresos, s1, greatest(abs(k1 - k1_ingresos), abs(k1_ingresos - s1)), 0.01,
         case when greatest(abs(k1 - k1_ingresos), abs(k1_ingresos - s1)) <= 0.01 then 'CONCILIA' else 'NO CONCILIA' end from b
  union all
  select 'K6 churn mensual', corte, mes, segmento_id, k6, round(k6_churn_mensual, 4), round(s6, 4), greatest(abs(k6 - round(k6_churn_mensual, 4)), abs(round(k6_churn_mensual,4) - round(s6,4))), 0.0001,
         case when greatest(abs(k6 - round(k6_churn_mensual, 4)), abs(round(k6_churn_mensual,4) - round(s6,4))) <= 0.0001 then 'CONCILIA' else 'NO CONCILIA' end from b $$;
grant select on ef_bi.hecho_ingreso_sede, ef_bi.detalle_factura, ef_bi.v_cubo_ingresos to p4_supervisor, p4_restringido, authenticated;
