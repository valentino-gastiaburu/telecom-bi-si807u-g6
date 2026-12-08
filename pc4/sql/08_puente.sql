-- PC4 · 08 puente A, B, C (migración p4_puente)
-- A (hechos y catálogo antiguos), B (hechos nuevos, catálogo antiguo), C (ambos nuevos)
create function p4_core.puente(p_ant int, p_nue int)
returns table(mes date, segmento_id text, medida text, a numeric, b numeric, c numeric, efecto_hechos numeric, efecto_reclasificacion numeric, variacion_total numeric)
language sql stable as $$
  with a as (select * from p4_core.agg(p_ant, p_ant)), b as (select * from p4_core.agg(p_nue, p_ant)), c as (select * from p4_core.agg(p_nue, p_nue)),
  k as (select mes, segmento_id from a union select mes, segmento_id from b union select mes, segmento_id from c),
  m as (
    select k.mes, k.segmento_id, 'ingresos'::text medida,
      coalesce((select ingresos from a where a.mes=k.mes and a.segmento_id=k.segmento_id),0) va,
      coalesce((select ingresos from b where b.mes=k.mes and b.segmento_id=k.segmento_id),0) vb,
      coalesce((select ingresos from c where c.mes=k.mes and c.segmento_id=k.segmento_id),0) vc from k
    union all
    select k.mes, k.segmento_id, 'reclamos',
      coalesce((select reclamos from a where a.mes=k.mes and a.segmento_id=k.segmento_id),0),
      coalesce((select reclamos from b where b.mes=k.mes and b.segmento_id=k.segmento_id),0),
      coalesce((select reclamos from c where c.mes=k.mes and c.segmento_id=k.segmento_id),0) from k)
  select mes, segmento_id, medida, va, vb, vc, vb - va, vc - vb, vc - va from m $$;
