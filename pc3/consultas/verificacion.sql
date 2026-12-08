-- P6: valores del último corte publicado (comparar con el tablero)
select mes, region, k1_ingresos, k2_clientes, k3_arpu, k4_var_mom, k5_reclamos_x1000, k6_churn_mensual
from tel_curated.kpi_publicado
where corte_n = (select max(corte_n) from tel_curated.kpi_publicado)
order by mes desc, region;

-- Umbrales (línea base C0 = kpi(1)): media y desviación
select 'K3' k, round(avg(k3_arpu),4) media, round(stddev_samp(k3_arpu),4) sd from tel_curated.kpi(1)
union all select 'K4', round(avg(k4_var_mom),4), round(stddev_samp(k4_var_mom),4) from tel_curated.kpi(1)
union all select 'K5', round(avg(k5_reclamos_x1000),4), round(stddev_samp(k5_reclamos_x1000),4) from tel_curated.kpi(1)
union all select 'K6', round(avg(k6_churn_mensual),4), round(stddev_samp(k6_churn_mensual),4) from tel_curated.kpi(1);

-- Oportunidad: eventos con más de 1 mes de rezago por lote
with e as (select lote, fecha_evento::date f from tel_raw.raw_interacciones where intento='1'),
m as (select lote, date_trunc('month',max(f)) mx from e group by lote)
select e.lote, count(*) filas, count(*) filter (where date_trunc('month',f) < m.mx - interval '1 month') mas_de_1_mes
from e join m using(lote) group by e.lote order by 1;

-- Granularidad: K1 por mes, directo vs. tablero
with vig as (select distinct on (factura_id) factura_id, cliente_id, mes_facturacion, monto from tel_trusted.facturacion_v where corte_n<=4 order by factura_id, version desc),
dir as (select mes_facturacion mes, sum(monto) filter (where monto>0 and cliente_id in (select cliente_id from tel_trusted.cliente)) k1 from vig group by 1),
k as (select mes, sum(k1_ingresos) k1 from tel_curated.kpi_publicado group by 1)
select count(*) meses, sum(case when dir.k1=k.k1 then 1 else 0 end) iguales, max(abs(dir.k1-k.k1)) dif_max from dir join k using(mes);
