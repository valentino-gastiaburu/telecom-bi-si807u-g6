
create or replace function ef_ml.m2_puntuar_part(p_matriz text, p_modelo text, p_b float8[], p_particiones text[]) returns bigint language plpgsql as $$
declare eta text; v_n bigint; begin
  select string_agg(format('x[%s]*%s', q.c, p_b[q.c]), '+') into eta from generate_series(1, array_length(p_b,1)) q(c);
  delete from ef_ml.m2_score where modelo = p_modelo and particion = any(p_particiones);
  execute format('insert into ef_ml.m2_score select %L, cliente_id, instante, particion, segmento_id, y, 1 / (1 + exp(-greatest(-30, least(30, %s)))) from ef_ml.m2_x where modelo_id = %L and particion = any(%L)', p_modelo, eta, p_matriz, p_particiones);
  get diagnostics v_n = row_count; return v_n; end $$;
create or replace function ef_ml.m2_referencia_part(p_dataset text, p_particiones text[]) returns bigint language plpgsql as $$
declare v_n bigint; begin
  delete from ef_ml.m2_score where modelo = 'REF_REGLA' and particion = any(p_particiones);
  insert into ef_ml.m2_score
  select 'REF_REGLA', o.cliente_id, o.instante, o.particion, o.segmento_id, e.y,
         (o.contrato = 'month_to_month')::int + 1.0 / (2 + o.antig_meses)
  from ef_ds.m2_obs o join ef_ds.m2_etiqueta e using (dataset_id, cliente_id, instante)
  where o.dataset_id = p_dataset and o.particion = any(p_particiones);
  get diagnostics v_n = row_count; return v_n; end $$;
