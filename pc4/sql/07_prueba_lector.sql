-- PC4 · 07 prueba del lector con corte fijado (migración p4_prueba_lector)
create function p4_core.prueba_lector(p_corte_fijado text, p_op text, p_cand text, p_interrumpir boolean)
returns table(fase text, corte_leido text, ingresos_total numeric, reclamos_total int, filas_detalle bigint, ingresos_detalle numeric, resultado_publicacion text)
language plpgsql as $$
declare j jsonb;
begin
  perform p4_bi.fijar_corte(p_corte_fijado);
  return query select '1 antes de publicar (corte fijado)', (select corte_id from p4_bi.v_corte_visible), (select sum(k.ingresos) from p4_bi.v_kpi k), (select sum(k.reclamos)::int from p4_bi.v_kpi k), (select count(*) from p4_bi.v_detalle), (select sum(d.monto) from p4_bi.v_detalle d), null::text;
  j := p4_core.ejecutar(p_op, p_cand, p_interrumpir);
  return query select '2 después de publicar (mismo corte fijado)', (select corte_id from p4_bi.v_corte_visible), (select sum(k.ingresos) from p4_bi.v_kpi k), (select sum(k.reclamos)::int from p4_bi.v_kpi k), (select count(*) from p4_bi.v_detalle), (select sum(d.monto) from p4_bi.v_detalle d), j::text;
  perform p4_bi.soltar_corte();
  return query select '3 nueva sesión sin corte fijado', (select corte_id from p4_bi.v_corte_visible), (select sum(k.ingresos) from p4_bi.v_kpi k), (select sum(k.reclamos)::int from p4_bi.v_kpi k), (select count(*) from p4_bi.v_detalle), (select sum(d.monto) from p4_bi.v_detalle d), null::text;
end $$;
