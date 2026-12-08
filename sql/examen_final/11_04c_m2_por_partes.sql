
create or replace function ef_ds.m2_iniciar(p_run text, p_version int, p_corte int default 4) returns text language plpgsql as $$
declare d text := 'DS-M2-v' || p_version || '-C' || p_corte; t_corte timestamp; q text;
begin
  select max(fecha_carga) into t_corte from tel_trusted.facturacion_v where corte_n <= p_corte;
  q := 'ef_ds.construir_m2 / ef_ds.m2_instante · población activa al instante; predictores con disponible <= instante; '
    || 'etiqueta = baja en [mes, mes+2) confirmada en ef_ds.cierre(mes+1); particion = ef_ds.particion_m2(mes)';
  delete from ef_ds.m2_etiqueta where dataset_id = d; delete from ef_ds.m2_obs where dataset_id = d; delete from ef_ds.dataset where dataset_id = d;
  insert into ef_ds.dataset(dataset_id, tarea, version, corte_n, consulta, consulta_huella, run_id, notas)
  values (d, 'M2', p_version, p_corte, q, encode(extensions.digest(q,'sha256'),'hex'), p_run,
          'Unidad cliente-mes; instante = cierre del mes anterior; horizonte 2 meses; corte de datos ' || t_corte);
  return d; end $$;
create or replace function ef_ds.m2_cerrar(d text) returns text language plpgsql as $$
declare v_n bigint; v_h text; begin
  select count(*), encode(extensions.digest(string_agg(concat_ws('|', o.cliente_id, o.instante, o.antig_meses, o.contrato, o.tarifa, o.monto_m1, o.reclamos_90d, o.reclamos_abiertos, e.y), ';' order by o.cliente_id, o.instante),'sha256'),'hex')
    into v_n, v_h from ef_ds.m2_obs o join ef_ds.m2_etiqueta e using (dataset_id, cliente_id, instante) where o.dataset_id = d;
  update ef_ds.dataset set filas = v_n, huella = v_h,
    instante_desde = (select min(instante) from ef_ds.m2_obs where dataset_id = d),
    instante_hasta = (select max(instante) from ef_ds.m2_obs where dataset_id = d) where dataset_id = d;
  return d || ' ' || v_n || ' filas'; end $$;
create index if not exists m2_obs_inst on ef_ds.m2_obs(dataset_id, instante);
