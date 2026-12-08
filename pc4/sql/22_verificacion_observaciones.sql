-- PC4 · 22 verificación posterior a la revisión (2026-12-06). Solo lectura sobre p4_* y tel_trusted.
-- Cada bloque responde a un indicador de la revisión; el resultado esperado está en el comentario.

-- V1. Correspondencia PC3 → C0 (indicador 1): mismos clientes, facturas, eventos e importes que el corte C3 de la PC3
with cli as (select cliente_id from tel_trusted.cliente where sede_id in ('S04','S05','S10')),
f as (select distinct on (factura_id) * from tel_trusted.facturacion_v where corte_n <= 4 and mes_facturacion between '2026-08-01' and '2026-10-01' and cliente_id in (select cliente_id from cli) order by factura_id, version desc),
e as (select distinct on (evento_id) * from tel_trusted.interaccion_v where corte_n <= 4 and fecha_evento between '2026-08-01' and '2026-10-31' and cliente_id in (select cliente_id from cli) order by evento_id, version desc)
select (select count(*) from cli) pc3_clientes, (select count(*) from p4_core.cliente) c0_clientes,
       (select count(*) from f) pc3_facturas, (select count(*) from p4_core.fact_fact where conocido_desde = 0) c0_facturas,
       (select sum(monto) from f) pc3_monto, (select sum(monto) from p4_core.fact_fact where conocido_desde = 0) c0_monto,
       (select count(*) from e) pc3_eventos, (select count(*) from p4_core.fact_inter where conocido_desde = 0) c0_eventos,
       (select count(*) from (select factura_id, version, cliente_id, mes_facturacion, monto from f
                              except select factura_id, version, cliente_id, mes, monto from p4_core.fact_fact where conocido_desde = 0) z) dif_facturas,
       (select count(*) from (select evento_id, version, cliente_id, fecha_evento, tipo from e
                              except select evento_id, version, cliente_id, fecha_evento, tipo from p4_core.fact_inter where conocido_desde = 0) z) dif_eventos;
-- esperado: 4 758 / 4 758; 10 766 / 10 766; 857 364,46 / 857 364,46; 1 805 / 1 805; 0; 0

-- V2. Reconstrucción con ambos ejes (indicador 2): región de S05 por fecha de negocio y corte de conocimiento
select n as corte, d as fecha_negocio, s.region, s.segmento_id, s.vig_desde, s.vig_hasta, s.conocido_desde, s.conocido_hasta
from generate_series(0, 2) n, (values (date '2026-08-15'), (date '2026-09-15'), (date '2026-10-15')) x(d),
     lateral (select * from p4_core.cat_en(n) c where c.sede_id = 'S05' and d >= c.vig_desde and (c.vig_hasta is null or d < c.vig_hasta)) s
order by 1, 2;
-- esperado: Norte en C0 y C1 para las tres fechas; en C2, Norte el 15-08 y Centro el 15-09 y el 15-10

-- V3. Conciliación independiente por período, segmento y corte (indicadores 9 y 10).
-- Parte de tel_trusted (PC3) y de las entradas p4_in; no usa tablas ni funciones de p4_core.
with k(c) as (values (0), (1), (2)),
cli as (select cliente_id, sede_id from tel_trusted.cliente where sede_id in ('S04','S05','S10')),
f0 as (select distinct on (factura_id) factura_id, version, cliente_id, mes_facturacion mes, monto from tel_trusted.facturacion_v
       where corte_n <= 4 and mes_facturacion between '2026-08-01' and '2026-10-01' order by factura_id, version desc),
fk as (select k.c, x.* from k cross join lateral (
         select distinct on (factura_id) factura_id, cliente_id, mes, monto from (
           select factura_id, version, cliente_id, mes, monto from f0
           union all select factura_id, version, cliente_id, mes, monto from p4_in.in_fact
           where (lote = 'L1' and k.c >= 1) or (lote = 'L2' and k.c >= 2)) u
         order by factura_id, version desc) x),
e0 as (select distinct on (evento_id) evento_id, cliente_id, fecha_evento, tipo from tel_trusted.interaccion_v
       where corte_n <= 4 and fecha_evento between '2026-08-01' and '2026-10-31' order by evento_id, version desc),
ek as (select k.c, x.* from k cross join lateral (
         select evento_id, cliente_id, fecha_evento, tipo from e0
         union all select evento_id, cliente_id, fecha_evento, tipo from p4_in.in_inter
         where (lote = 'L1' and k.c >= 1) or (lote = 'L2' and k.c >= 2)) x),
reg as (select sede_id, region from tel_trusted.sede_hist where vigente_hasta is null),
seg as (select k.c, s.sede_id, d.mes,
               case when s.sede_id = 'S05' and k.c >= 2
                         and d.mes >= (select min(vig_desde) from p4_in.in_sede where lote = 'L2' and sede_id = 'S05' and region = 'Centro')
                    then 'SEG-CENTRO' else 'SEG-' || upper(r.region) end segm
        from k, (select distinct sede_id from cli) s join reg r using (sede_id),
             (values (date '2026-08-01'), (date '2026-09-01'), (date '2026-10-01')) d(mes)),
ind as (select fk.c, fk.mes, sg.segm, sum(monto) ing, count(distinct fk.cliente_id) cl
        from fk join cli using (cliente_id) join seg sg on sg.c = fk.c and sg.sede_id = cli.sede_id and sg.mes = fk.mes group by 1, 2, 3),
rec as (select ek.c, date_trunc('month', fecha_evento)::date mes, sg.segm, count(*) r
        from ek join cli using (cliente_id) join seg sg on sg.c = ek.c and sg.sede_id = cli.sede_id and sg.mes = date_trunc('month', fecha_evento)::date
        where tipo = 'reclamo' group by 1, 2, 3)
select i.c corte, i.mes, i.segm, i.ing ingresos_independiente, s.ingresos ingresos_consumo, i.ing - s.ingresos dif,
       coalesce(r.r, 0) reclamos_independiente, s.reclamos reclamos_consumo, i.cl clientes_independiente, s.clientes clientes_consumo
from ind i left join rec r using (c, mes, segm)
left join p4_bi.snap_kpi s on s.corte_n = i.c and s.mes = i.mes and s.segmento_id = i.segm
order by 1, 2, 3;
-- esperado: 18 filas con diferencia 0,00 en ingresos y 0 en reclamos y clientes

-- V4. Seis KPI por corte, mes y segmento (indicador 11). K6 con la definición de la PC3:
-- bajas del mes / clientes activos al inicio del mes, segmentados con el catálogo del corte.
with k(c) as (values (1), (2)),
m(mes) as (values (date '2026-08-01'), (date '2026-09-01'), (date '2026-10-01')),
cl as (select cliente_id, sede_id, fecha_alta, fecha_baja from tel_trusted.cliente where sede_id in ('S04','S05','S10')),
segm as (select k.c, m.mes, cl.cliente_id, s.segmento_id from k cross join m join cl on true
         join lateral (select segmento_id from p4_core.cat_en(k.c) s where s.sede_id = cl.sede_id and m.mes >= s.vig_desde
                       and (s.vig_hasta is null or m.mes < s.vig_hasta)) s on true),
churn as (select c, mes, segmento_id,
                 count(*) filter (where cl.fecha_alta < mes and (cl.fecha_baja is null or cl.fecha_baja >= mes)) activos,
                 count(*) filter (where cl.fecha_baja >= mes and cl.fecha_baja < mes + interval '1 month' and cl.fecha_alta < mes) bajas
          from segm join cl using (cliente_id) group by 1, 2, 3),
kp as (select corte_n c, mes, segmento_id, ingresos k1, clientes k2, round(ingresos / clientes, 2) k3,
              round(reclamos * 1000.0 / clientes, 2) k5, reclamos from p4_bi.snap_kpi where corte_n in (1, 2))
select kp.c, kp.mes, kp.segmento_id, k1, k2, k3,
       round(100 * (k1 / lag(k1) over (partition by kp.c, kp.segmento_id order by kp.mes) - 1), 2) k4_pct,
       reclamos, k5, ch.bajas, ch.activos, round(100.0 * ch.bajas / nullif(ch.activos, 0), 2) k6_pct
from kp join churn ch using (c, mes, segmento_id) order by 1, 3, 2;

-- V5. Facturas que explican la variación de Norte entre C1 y C2 (indicador 11)
with a as (select * from p4_bi.snap_detalle where corte_n = 1), b as (select * from p4_bi.snap_detalle where corte_n = 2)
select a.mes, count(*) filter (where a.segmento_id = 'SEG-NORTE' and b.segmento_id = 'SEG-CENTRO') facturas_que_salen,
       sum(b.monto) filter (where a.segmento_id = 'SEG-NORTE' and b.segmento_id = 'SEG-CENTRO') monto_que_sale,
       count(*) filter (where a.version <> b.version) cambian_version,
       (array_agg(a.factura_id order by a.factura_id) filter (where a.segmento_id <> b.segmento_id))[1:3] ejemplos
from a join b using (factura_id) group by 1 order by 1;

-- V6. Acceso por perfil en tablero, detalle, exportación y consulta directa (indicador 13)
select * from p4_core.prueba_acceso();

-- V7. Equivalencia de estrategias por perfil y combinación de cortes (indicador 14)
select * from p4_perf.equivalencia();

-- V8. Mediciones repetidas por día, consulta, estrategia y perfil, sin la repetición de calentamiento (indicador 15)
select consulta, estrategia, perfil, medido::date dia, count(*) n, min(med_id) desde, max(med_id) hasta,
       round(percentile_cont(0.5) within group (order by ms)::numeric, 1) mediana, round(min(ms), 1) min, round(max(ms), 1) max,
       round(stddev(ms), 1) de, min(filas) filas
from p4_perf.medicion where rep > 0 group by 1, 2, 3, 4 order by 1, 3, 2, 4;

-- V9. Dos observaciones con la disponibilidad de cada predictor (indicador 20)
select * from p4_core.historico_pred((select publicado_en from p4_core.corte where corte_n = 1), '2026-09-01')
where cliente_id in ('CUST0000000003', 'CUST0000000008');
select e.evento_id, e.cliente_id, e.fecha_evento, e.tipo, e.conocido_desde, c.publicado_en
from p4_core.fact_inter e join p4_core.corte c on c.corte_n = e.conocido_desde
where e.cliente_id in ('CUST0000000003', 'CUST0000000008') order by 2, 3;

-- V10. Diccionario del conjunto histórico (indicador 19)
select * from p4_core.dd_campo;
