
insert into ef_ctl.umbral(indicador, tarea, operador, valor, accion, responsable) values
('M1_frescura_dias','M1','>',35,'Revisar la carga mensual y relanzar el flujo; el tablero marca la estimación como antigua','Analista BI (responsable de datos)'),
('M1_cobertura_pct','M1','<',100,'Bloquear el uso de la salida y relanzar el flujo','Analista BI (responsable de datos)'),
('M1_mape_h1_maduro_pct','M1','>',3,'Revisar el modelo; el tablero muestra la persistencia como estimación oficial','Gerente Comercial y Analista BI'),
('M2_frescura_dias','M2','>',35,'Revisar la carga mensual y relanzar el flujo; la lista no se usa','Analista BI (responsable de datos)'),
('M2_cobertura_pct','M2','<',100,'Bloquear el uso de la lista y relanzar el flujo','Analista BI (responsable de datos)'),
('M2_psi_puntaje','M2','>',0.2,'Suspender la lista, restaurar la última salida válida e investigar el cambio','Analista BI; informa al Jefe de Retención'),
('M2_caida_reclamos_abiertos','M2','>',0.5,'Confirmar con el dueño de datos de Atención si cambió el registro de resoluciones; la lista se usa con advertencia','Responsable de datos de Atención al Cliente'),
('M2_captura_madura_pct','M2','<',20,'Volver a la regla operativa y reentrenar','Jefe de Retención');

create or replace function ef_ctl.monitorear(p_entorno text, p_run text) returns jsonb language plpgsql as $$
declare t record; v numeric; u record; mid bigint; res jsonb := '{}'::jsonb; v_inst_desc timestamp; p record; esperado int;
begin
  select max(fecha_carga) into v_inst_desc from tel_trusted.facturacion_v where corte_n <= (select corte_n from tel_ctl.publicado where id = 1);
  for t in select tarea from (values ('M1'),('M2')) x(tarea) loop
    execute format('select p.* from %I.puntero x join %I.publicacion p on p.pub_n = x.pub_n where x.tarea = $1', p_entorno, p_entorno) into p using t.tarea;
    if p.pub_n is null then continue; end if;
    for u in select * from ef_ctl.umbral where tarea = t.tarea loop
      v := null;
      if u.indicador like '%frescura_dias' then v := round(extract(epoch from (v_inst_desc - p.instante)) / 86400, 2);
      elsif u.indicador like '%cobertura_pct' then
        if t.tarea = 'M1' then select count(distinct sede_id) * 3 into esperado from tel_trusted.cliente;
        else select count(*) into esperado from ef_ds.m2_obs where dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p.modelo_id) and instante = p.instante; end if;
        execute format('select round(count(*) * 100.0 / %s, 2) from %I.pred_pub where pub_n = $1', esperado, p_entorno) into v using p.pub_n;
      elsif u.indicador = 'M2_psi_puntaje' then
        execute format($q$
          with ref as (select score from ef_ml.m2_score where modelo = $2 and particion = 'validacion'),
          cortes as (select array_agg(q order by k) c from (select k, percentile_cont(k / 10.0) within group (order by score) q from ref, generate_series(1, 9) k group by k) z),
          b_ref as (select width_bucket(score, (select c from cortes)) b, count(*)::numeric / (select count(*) from ref) pr from ref group by 1),
          act as (select valor::float8 score from %I.pred_pub where pub_n = $1),
          b_act as (select width_bucket(score, (select c from cortes)) b, count(*)::numeric / (select count(*) from act) pa from act group by 1)
          select round(sum((coalesce(pa, 0.0001) - coalesce(pr, 0.0001)) * ln(coalesce(pa, 0.0001) / coalesce(pr, 0.0001))), 4)
          from b_ref full join b_act using (b) $q$, p_entorno) into v using p.pub_n, p.modelo_id;
      elsif u.indicador = 'M2_caida_reclamos_abiertos' then
        select round(1 - (avg((o.reclamos_abiertos > 0)::int) filter (where o.instante = p.instante))
                       / nullif(avg((o.reclamos_abiertos > 0)::int) filter (where o.particion = 'entrenamiento'), 0), 4)
          into v from ef_ds.m2_obs o where o.dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p.modelo_id);
      elsif u.indicador = 'M2_captura_madura_pct' then
        select e.captura_pct into v from ef_ml.m2_evaluar(p.modelo_id, 'prueba', (select (artefacto->>'umbral')::float8 from ef_ml.modelo where modelo_id = p.modelo_id)) e where e.segmento = 'TOTAL';
      elsif u.indicador = 'M1_mape_h1_maduro_pct' then
        select round(avg(ape) * 100, 3) into v from ef_ml.m1_error where modelo = p.modelo_id and h = 1
          and origen = (select max(origen) from ef_ml.m1_error where modelo = p.modelo_id and h = 1);
      end if;
      insert into ef_ctl.medicion(run_id, tarea, indicador, valor, detalle) values (p_run, t.tarea, u.indicador, v,
        jsonb_build_object('entorno', p_entorno, 'pub_n', p.pub_n, 'instante', p.instante, 'umbral', u.operador || u.valor)) returning med_id into mid;
      if v is not null and ((u.operador = '>' and v > u.valor) or (u.operador = '<' and v < u.valor)) then
        insert into ef_ctl.alerta(med_id, indicador, valor, umbral, accion, responsable, nota)
        values (mid, u.indicador, v, u.valor, u.accion, u.responsable, 'entorno ' || p_entorno || ', publicación ' || p.pub_n);
      end if;
      res := res || jsonb_build_object(u.indicador, v);
    end loop;
  end loop;
  return res; end $$;

create or replace function ef_ctl.ejecutar_flujo(p_entorno text, p_tarea text, p_instante timestamp, p_op text, p_falla text default null) returns jsonb language plpgsql as $$
declare r text; m record; d text; n bigint; prep jsonb; val jsonb; pub jsonb; mon jsonb; v_corte int;
begin
  select * into m from ef_ml.modelo where tarea = p_tarea and estado in ('VIGENTE','EXPERIMENTAL') order by (estado = 'VIGENTE') desc, entrenado_en desc limit 1;
  select corte_n into v_corte from tel_ctl.publicado where id = 1;
  r := ef_ctl.iniciar_corrida('flujo_' || lower(p_tarea), jsonb_build_object('entorno', p_entorno, 'tarea', p_tarea, 'instante', p_instante, 'op_id', p_op, 'falla', p_falla), v_corte, m.modelo_id,
                              case when p_entorno = 'ef_test' then 'prueba' else 'produccion' end);
  perform ef_ctl.etapa_ini(r, 'preparacion', 1, m.dataset_id);
  if p_tarea = 'M1' then select count(*) into n from ef_ds.m1_vintage where dataset_id = m.dataset_id and origen = p_instante;
  else select count(*) into n from ef_ds.m2_obs where dataset_id = m.dataset_id and instante = p_instante; end if;
  if n = 0 then
    perform ef_ctl.etapa_fin(r, 'preparacion', 'ERROR', 'sin datos para el instante', 0);
    perform ef_ctl.cerrar_corrida(r, 'ERROR'); return jsonb_build_object('run_id', r, 'resultado', 'SIN_DATOS'); end if;
  perform ef_ctl.etapa_fin(r, 'preparacion', 'OK', 'huella ' || left(ef_ctl.huella_entrada(p_tarea, p_instante, m.modelo_id, v_corte), 16), n);
  perform ef_ctl.etapa_ini(r, 'inferencia', 2, m.modelo_id);
  prep := ef_ctl.preparar_salida(p_entorno, p_op, p_tarea, p_instante, r, p_falla);
  perform ef_ctl.etapa_fin(r, 'inferencia', 'OK', coalesce(prep->>'cand_id', prep->>'resultado'), (prep->>'filas')::bigint, prep);
  if prep->>'resultado' <> 'CANDIDATO' then
    perform ef_ctl.etapa_ini(r, 'publicacion', 4, p_op);
    perform ef_ctl.etapa_fin(r, 'publicacion', 'SIN_CAMBIO', prep->>'resultado', 0, prep);
    perform ef_ctl.cerrar_corrida(r, prep->>'resultado', prep); return jsonb_build_object('run_id', r) || prep; end if;
  perform ef_ctl.etapa_ini(r, 'validacion', 3, prep->>'cand_id');
  val := ef_ctl.validar_salida(p_entorno, prep->>'cand_id');
  perform ef_ctl.etapa_fin(r, 'validacion', case when (val->>'aprobado')::boolean then 'OK' else 'BLOQUEADO' end, 'aprobado=' || (val->>'aprobado'), null, val);
  perform ef_ctl.etapa_ini(r, 'publicacion', 4, p_op);
  pub := ef_ctl.publicar_salida(p_entorno, p_op, r);
  perform ef_ctl.etapa_fin(r, 'publicacion', case when pub->>'resultado' = 'PUBLICADO' then 'OK' else pub->>'resultado' end, 'pub_n=' || coalesce(pub->>'pub_n', pub->>'pub_visible', 'ninguna'), null, pub);
  perform ef_ctl.etapa_ini(r, 'monitoreo', 5, p_entorno);
  mon := ef_ctl.monitorear(p_entorno, r);
  perform ef_ctl.etapa_fin(r, 'monitoreo', 'OK', (select count(*) from ef_ctl.alerta a join ef_ctl.medicion d using (med_id) where d.run_id = r) || ' alertas', null, mon);
  perform ef_ctl.cerrar_corrida(r, pub->>'resultado', jsonb_build_object('publicacion', pub, 'monitoreo', mon));
  return jsonb_build_object('run_id', r, 'publicacion', pub, 'monitoreo', mon);
end $$;
