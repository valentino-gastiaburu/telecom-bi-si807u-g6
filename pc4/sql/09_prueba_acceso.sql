-- PC4 · 09 prueba de acceso por perfil (migración p4_prueba_acceso). Requiere: grant p4_supervisor, p4_restringido to postgres;
create function p4_core.prueba_acceso() returns table(perfil text, corte text, canal text, solicitud text, filas bigint, total numeric, resultado text)
language plpgsql as $$
declare r text; cte text; n bigint; t numeric;
begin
  foreach r in array array['p4_supervisor','p4_restringido'] loop
    foreach cte in array array['C1','C2'] loop
      perform p4_bi.fijar_corte(cte);
      execute 'set local role '||r;
      select count(*), coalesce(sum(ingresos),0) into n, t from p4_bi.v_kpi;
      perfil := r; corte := cte; canal := 'tablero (vista de KPI)'; solicitud := 'todos los segmentos'; filas := n; total := t; resultado := 'OK'; return next;
      select count(*), coalesce(sum(monto),0) into n, t from p4_bi.v_detalle;
      canal := 'detalle de registros'; solicitud := 'todos los segmentos'; filas := n; total := t; resultado := 'OK'; return next;
      select count(*), coalesce(sum(monto),0) into n, t from p4_bi.exportar_detalle(null);
      canal := 'exportación'; solicitud := 'todos los segmentos'; filas := n; total := t; resultado := 'OK'; return next;
      select count(*), coalesce(sum(monto),0) into n, t from p4_bi.exportar_detalle('SEG-CENTRO');
      canal := 'exportación'; solicitud := 'SEG-CENTRO'; filas := n; total := t; resultado := case when n = 0 then 'VACÍO (fuera de alcance)' else 'OK' end; return next;
      select count(*), coalesce(sum(ingresos),0) into n, t from p4_bi.snap_kpi where corte_n = p4_bi.corte_efectivo() and segmento_id = 'SEG-CENTRO';
      canal := 'consulta directa a la capa de consumo'; solicitud := 'SEG-CENTRO'; filas := n; total := t; resultado := case when n = 0 then 'VACÍO (fuera de alcance)' else 'OK' end; return next;
      begin
        perform 1 from p4_core.fact_fact limit 1;
        canal := 'consulta directa a hechos (p4_core)'; solicitud := 'cualquiera'; filas := 1; total := null; resultado := 'PERMITIDO (falla)'; return next;
      exception when insufficient_privilege then
        canal := 'consulta directa a hechos (p4_core)'; solicitud := 'cualquiera'; filas := 0; total := null; resultado := 'DENEGADO'; return next;
      end;
      begin
        perform 1 from p4_cand.cand_fact limit 1;
        canal := 'objetos candidatos (p4_cand)'; solicitud := 'cualquiera'; filas := 1; total := null; resultado := 'PERMITIDO (falla)'; return next;
      exception when insufficient_privilege then
        canal := 'objetos candidatos (p4_cand)'; solicitud := 'cualquiera'; filas := 0; total := null; resultado := 'DENEGADO'; return next;
      end;
      execute 'reset role';
    end loop;
  end loop;
  perform p4_bi.soltar_corte();
end $$;
