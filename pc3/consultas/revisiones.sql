-- Períodos revisados: ingresos (K1) por mes y región en C0..C3 (kpi(1) a kpi(4)); la vista de diagnóstico lee esta tabla
delete from tel_curated.kpi_revisiones;
insert into tel_curated.kpi_revisiones
select c3.mes, c3.region, c0.k1_ingresos, c1.k1_ingresos, c2.k1_ingresos, c3.k1_ingresos, c3.k1_ingresos - coalesce(c0.k1_ingresos,0),
  case when c0.k1_ingresos is null then 'Mes nuevo' when abs(c3.k1_ingresos - c0.k1_ingresos) > 0.005 then 'Revisado' else 'Sin cambios' end,
  round((c3.k1_ingresos - c0.k1_ingresos) / nullif(c0.k1_ingresos,0), 4)
from tel_curated.kpi(4) c3
left join tel_curated.kpi(1) c0 on c0.mes=c3.mes and c0.region=c3.region
left join tel_curated.kpi(2) c1 on c1.mes=c3.mes and c1.region=c3.region
left join tel_curated.kpi(3) c2 on c2.mes=c3.mes and c2.region=c3.region;
