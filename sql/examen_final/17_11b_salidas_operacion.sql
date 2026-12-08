
create or replace function ef_ctl.preparar_salida(p_entorno text, p_op text, p_tarea text, p_instante timestamp, p_run text, p_falla text default null)
returns jsonb language plpgsql as $$
declare m record; v_corte int; h text; op record; v_int int; c text; art jsonb; v_n int;
begin
  perform ef_ctl.usar_entorno(p_entorno);
  select * into m from ef_ml.modelo where tarea = p_tarea and estado in ('VIGENTE','EXPERIMENTAL') order by (estado = 'VIGENTE') desc, entrenado_en desc limit 1;
  if m.modelo_id is null then raise exception 'sin modelo para %', p_tarea; end if;
  select corte_n into v_corte from tel_ctl.publicado where id = 1;
  h := ef_ctl.huella_entrada(p_tarea, p_instante, m.modelo_id, v_corte);
  select * into op from operacion where op_id = p_op for update;
  if found then
    v_int := op.intentos + 1;
    if op.huella_entrada <> h then
      insert into intento(op_id, intento, run_id, fin, estado, causa, huella_entrada) values (p_op, v_int, p_run, clock_timestamp(), 'RECHAZADO', 'OP_ID_REUTILIZADO', h);
      update operacion set intentos = v_int, actualizado = clock_timestamp() where op_id = p_op;
      return jsonb_build_object('op', p_op, 'resultado', 'OP_ID_REUTILIZADO', 'accion', 'rechazado: la operación conserva su huella y su publicación', 'pub_n', op.pub_n);
    end if;
    if op.estado = 'PUBLICADO' then
      insert into intento(op_id, intento, run_id, fin, estado, causa, huella_entrada) values (p_op, v_int, p_run, clock_timestamp(), 'SIN_CAMBIO', 'REENVIO_IDENTICO', h);
      update operacion set intentos = v_int, actualizado = clock_timestamp() where op_id = p_op;
      return jsonb_build_object('op', p_op, 'resultado', 'REENVIO_IDENTICO', 'pub_n', op.pub_n);
    end if;
  else
    v_int := 1;
    insert into operacion(op_id, tarea, modelo_id, corte_entrada, instante, huella_entrada, estado) values (p_op, p_tarea, m.modelo_id, v_corte, p_instante, h, 'PREPARANDO');
  end if;
  c := p_op || '-I' || v_int;
  insert into intento(op_id, intento, run_id, estado, huella_entrada) values (p_op, v_int, p_run, 'EN_CURSO', h);
  insert into cand(cand_id, op_id, tarea, modelo_id, corte_entrada, instante, estado) values (c, p_op, p_tarea, m.modelo_id, v_corte, p_instante, 'PREPARADO');
  if p_tarea = 'M1' then
    insert into cand_pred
    select c, 'M1', m.modelo_id, f.sede_id, ef_ds.segmento_de(f.sede_id, ((date_trunc('month', p_instante) + hh * interval '1 month') - interval '1 day')::date),
           p_instante, hh, (date_trunc('month', p_instante) + (hh - 1) * interval '1 month')::date, round(f.a + f.b * (hh - 1), 2), null
    from ef_ml.m1_ajustar(m.dataset_id, (m.config->>'w')::int, m.config->>'escala') f cross join generate_series(1,3) hh
    where f.origen = p_instante;
  else
    art := m.artefacto;
    insert into cand_pred
    select c, 'M2', m.modelo_id, o.cliente_id, o.segmento_id, p_instante, 2, o.mes_inst, round(s.p::numeric, 6), s.p >= (art->>'umbral')::float8
    from ef_ds.m2_obs o cross join lateral (select ef_ml.m2_score_artefacto(o, art) p) s
    where o.dataset_id = m.dataset_id and o.instante = p_instante;
  end if;
  if p_falla is not null then
    if p_entorno <> 'ef_test' then raise exception 'las fallas controladas solo se permiten en ef_test'; end if;
    if p_falla = 'incompleta' then delete from cand_pred where cand_id = c and abs(hashtext(entidad)) % 10 = 0;
    elsif p_falla = 'invalida' then update cand_pred set valor = null where cand_id = c and abs(hashtext(entidad)) % 50 = 0;
    elsif p_falla = 'duplicada' then insert into cand_pred select * from cand_pred where cand_id = c and abs(hashtext(entidad)) % 50 = 0;
    elsif p_falla = 'desplazada' then update cand_pred set valor = case when tarea = 'M2' then least(1, valor * 3) else valor * 1.15 end where cand_id = c;
    else raise exception 'falla desconocida: %', p_falla; end if;
  end if;
  select count(*) into v_n from cand_pred where cand_id = c;
  update cand set filas = v_n, huella_salida = (select encode(extensions.digest(string_agg(concat_ws('|', entidad, horizonte, valor), ';' order by entidad, horizonte), 'sha256'), 'hex') from cand_pred where cand_id = c) where cand_id = c;
  update operacion set estado = 'CANDIDATO', cand_id = c, intentos = v_int, actualizado = clock_timestamp(), causa = p_falla where op_id = p_op;
  return jsonb_build_object('op', p_op, 'resultado', 'CANDIDATO', 'cand_id', c, 'intento', v_int, 'filas', v_n, 'falla', p_falla);
end $$;

create or replace function ef_ctl.validar_salida(p_entorno text, p_cand text) returns jsonb language plpgsql as $$
declare c record; v_pub int; v_inst timestamp; esperado int; n int; nd int; nulos int; fuera int; r jsonb;
begin
  perform ef_ctl.usar_entorno(p_entorno);
  select * into c from cand where cand_id = p_cand;
  select corte_n into v_pub from tel_ctl.publicado where id = 1;
  select max(fecha_carga) into v_inst from tel_trusted.facturacion_v where corte_n <= v_pub;
  select count(*), count(distinct (entidad, horizonte)), count(*) filter (where valor is null or entidad is null or segmento_id is null),
         count(*) filter (where (c.tarea = 'M2' and (valor < 0 or valor > 1)) or (c.tarea = 'M1' and valor <= 0))
    into n, nd, nulos, fuera from cand_pred where cand_id = p_cand;
  if c.tarea = 'M1' then select count(distinct sede_id) * 3 into esperado from tel_trusted.cliente;
  else select count(*) into esperado from ef_ds.m2_obs where dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = c.modelo_id) and instante = c.instante; end if;
  r := jsonb_build_object(
    'esquema', jsonb_build_object('ok', nulos = 0 and fuera = 0, 'nulos', nulos, 'fuera_de_rango', fuera),
    'unicidad', jsonb_build_object('ok', n = nd, 'filas', n, 'claves_distintas', nd),
    'cobertura', jsonb_build_object('ok', nd = esperado, 'esperado', esperado, 'observado', nd),
    'cortes', jsonb_build_object('ok', c.corte_entrada = v_pub and c.instante = v_inst, 'corte_entrada', c.corte_entrada, 'corte_publicado', v_pub, 'instante', c.instante, 'instante_corte', v_inst),
    'modelo', jsonb_build_object('ok', exists (select 1 from ef_ml.modelo where modelo_id = c.modelo_id and estado in ('VIGENTE','EXPERIMENTAL')), 'modelo_id', c.modelo_id));
  r := r || jsonb_build_object('aprobado', (r->'esquema'->>'ok')::boolean and (r->'unicidad'->>'ok')::boolean and (r->'cobertura'->>'ok')::boolean and (r->'cortes'->>'ok')::boolean and (r->'modelo'->>'ok')::boolean);
  update cand set validacion = r, estado = case when (r->>'aprobado')::boolean then 'VALIDADO' else 'BLOQUEADO' end where cand_id = p_cand;
  return r; end $$;

create or replace function ef_ctl.publicar_salida(p_entorno text, p_op text, p_run text) returns jsonb language plpgsql as $$
declare op record; r jsonb; base int; v_pub int; c record; fallas text;
begin
  perform ef_ctl.usar_entorno(p_entorno);
  select * into op from operacion where op_id = p_op for update;
  if op.estado = 'PUBLICADO' then return jsonb_build_object('op', p_op, 'resultado', 'YA_PUBLICADO', 'pub_n', op.pub_n); end if;
  r := ef_ctl.validar_salida(p_entorno, op.cand_id);
  if not (r->>'aprobado')::boolean then
    select string_agg(k, ',') into fallas from jsonb_each(r) e(k, v) where jsonb_typeof(v) = 'object' and not (v->>'ok')::boolean;
    update operacion set estado = 'BLOQUEADO', actualizado = clock_timestamp(), causa = 'VALIDACION: ' || fallas where op_id = p_op;
    update intento set fin = clock_timestamp(), estado = 'BLOQUEADO', causa = 'VALIDACION: ' || fallas where op_id = p_op and intento = op.intentos;
    return jsonb_build_object('op', p_op, 'resultado', 'BLOQUEADO', 'fallas', fallas, 'validacion', r, 'pub_visible', (select pub_n from puntero where tarea = op.tarea));
  end if;
  select pub_n into base from puntero where tarea = op.tarea for update;
  select * into c from cand where cand_id = op.cand_id;
  insert into publicacion(tarea, cand_id, op_id, modelo_id, corte_entrada, instante, filas, huella_salida)
    values (op.tarea, c.cand_id, p_op, c.modelo_id, c.corte_entrada, c.instante, c.filas, c.huella_salida) returning pub_n into v_pub;
  insert into pred_pub select v_pub, tarea, modelo_id, entidad, segmento_id, instante, horizonte, objetivo, valor, marca from cand_pred where cand_id = c.cand_id;
  update puntero set pub_n = v_pub, actualizado = clock_timestamp(), motivo = 'publicación ' || p_op where tarea = op.tarea and pub_n is not distinct from base;
  update cand set estado = 'PUBLICADO' where cand_id = c.cand_id;
  update operacion set estado = 'PUBLICADO', pub_n = v_pub, actualizado = clock_timestamp(), causa = null where op_id = p_op;
  update intento set fin = clock_timestamp(), estado = 'PUBLICADO' where op_id = p_op and intento = op.intentos;
  return jsonb_build_object('op', p_op, 'resultado', 'PUBLICADO', 'pub_n', v_pub, 'pub_anterior', base);
end $$;

create or replace function ef_ctl.restaurar_salida(p_entorno text, p_tarea text, p_pub int, p_motivo text, p_alerta bigint default null) returns jsonb language plpgsql as $$
declare actual int; d0 int; d1 int; begin
  perform ef_ctl.usar_entorno(p_entorno);
  select pub_n into actual from puntero where tarea = p_tarea for update;
  if not exists (select 1 from publicacion where pub_n = p_pub and tarea = p_tarea) then raise exception 'publicación % inexistente para %', p_pub, p_tarea; end if;
  select corte_n into d0 from tel_ctl.publicado where id = 1;
  update puntero set pub_n = p_pub, actualizado = clock_timestamp(), motivo = 'restauración: ' || p_motivo where tarea = p_tarea;
  select corte_n into d1 from tel_ctl.publicado where id = 1;
  insert into restauracion(tarea, desde_pub, hacia_pub, motivo, alerta_id, corte_descriptivo_antes, corte_descriptivo_despues) values (p_tarea, actual, p_pub, p_motivo, p_alerta, d0, d1);
  return jsonb_build_object('tarea', p_tarea, 'desde_pub', actual, 'hacia_pub', p_pub, 'corte_descriptivo_antes', d0, 'corte_descriptivo_despues', d1); end $$;
