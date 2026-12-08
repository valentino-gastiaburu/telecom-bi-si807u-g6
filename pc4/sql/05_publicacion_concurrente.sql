-- PC4 · 05 preparar, validar, publicar, confirmar y ejecutar (migración p4_publicacion_concurrente)
create function p4_core.preparar(p_cand text, p_op text, p_lote text, p_base int, p_intento int default 1)
returns jsonb language plpgsql as $$
declare v_h text; v_prev text;
begin
  select md5(coalesce(string_agg(x, ',' order by x), '')) into v_h from (
    select 'F|'||factura_id||'|'||version||'|'||md5(concat_ws('|',cliente_id,mes,monto)) x from p4_in.in_fact where lote = p_lote
    union all select 'E|'||evento_id||'|'||version||'|'||md5(concat_ws('|',cliente_id,fecha_evento,tipo)) from p4_in.in_inter where lote = p_lote
    union all select 'S|'||sede_id||'|'||region||'|'||vig_desde||'|'||coalesce(vig_hasta::text,'') from p4_in.in_sede where lote = p_lote) t;
  select huella into v_prev from p4_core.operacion_log where op_id = p_op and huella is not null and huella <> v_h limit 1;
  if v_prev is not null or exists (select 1 from p4_core.pub_registro where op_id = p_op and huella <> v_h) then
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado, causa)
    values (p_op, v_h, p_lote, p_cand, p_base, p_intento, clock_timestamp(), 'RECHAZADO', 'OP_ID_REUTILIZADO con huella distinta');
    return jsonb_build_object('estado','RECHAZADO','causa','OP_ID_REUTILIZADO con huella distinta','op_id',p_op);
  end if;
  insert into p4_cand.cand(cand_id, op_id, lote, base_n, huella, intento) values (p_cand, p_op, p_lote, p_base, v_h, p_intento);
  insert into p4_cand.cand_fact(cand_id, factura_id, version, cliente_id, mes, fecha_emision, monto, huella_fila, conocido_desde, op_id)
    select p_cand, factura_id, version, cliente_id, mes, fecha_emision, monto, md5(concat_ws('|',cliente_id,mes,monto)), p_base, p_op from p4_in.in_fact where lote = p_lote;
  insert into p4_cand.cand_inter(cand_id, evento_id, version, cliente_id, fecha_evento, tipo, huella_fila, conocido_desde, op_id)
    select p_cand, evento_id, version, cliente_id, fecha_evento, tipo, md5(concat_ws('|',cliente_id,fecha_evento,tipo)), p_base, p_op from p4_in.in_inter where lote = p_lote;
  insert into p4_cand.cand_sede(cand_id, sede_id, region, segmento_id, vig_desde, vig_hasta)
    select p_cand, sede_id, region, segmento_id, vig_desde, vig_hasta from p4_in.in_sede where lote = p_lote;
  insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado)
    values (p_op, v_h, p_lote, p_cand, p_base, p_intento, clock_timestamp(), 'PREPARADO');
  return jsonb_build_object('estado','PREPARADO','cand_id',p_cand,'op_id',p_op,'corte_base',p_base,'huella',v_h);
end $$;

-- Calidad bloqueante: contrato, unicidad, referencia, grano y vigencia
create function p4_core.validar(p_cand text) returns jsonb language plpgsql as $$
declare c record; n_contrato int; n_conf int; n_ref int; n_grano int; n_solape int; n_vig int; n_dup int; fallas text := '';
begin
  select * into c from p4_cand.cand where cand_id = p_cand;
  delete from p4_core.validacion where cand_id = p_cand;
  select (select count(*) from p4_cand.cand_fact where cand_id = p_cand and (cliente_id is null or mes is null or monto is null or monto <= 0))
       + (select count(*) from p4_cand.cand_inter where cand_id = p_cand and (cliente_id is null or fecha_evento is null or tipo not in ('reclamo','consulta','llamada_soporte')))
    into n_contrato;
  select (select count(*) from p4_cand.cand_fact cf join p4_core.fact_fact b using (factura_id, version) where cf.cand_id = p_cand and b.huella_fila <> cf.huella_fila and b.conocido_desde <= c.base_n)
       + (select count(*) from p4_cand.cand_inter ci join p4_core.fact_inter b using (evento_id, version) where ci.cand_id = p_cand and b.huella_fila <> ci.huella_fila and b.conocido_desde <= c.base_n)
    into n_conf;
  select (select count(*) from p4_cand.cand_fact cf where cf.cand_id = p_cand and cf.cliente_id is not null and not exists (select 1 from p4_core.cliente x where x.cliente_id = cf.cliente_id))
       + (select count(*) from p4_cand.cand_inter ci where ci.cand_id = p_cand and ci.cliente_id is not null and not exists (select 1 from p4_core.cliente x where x.cliente_id = ci.cliente_id))
       + (select count(*) from p4_cand.cand_sede s where s.cand_id = p_cand and not exists (select 1 from p4_core.cliente x where x.sede_id = s.sede_id))
    into n_ref;
  select (select count(*) from (select factura_id, version from p4_cand.cand_fact where cand_id = p_cand group by 1,2 having count(distinct huella_fila) > 1) a)
       + (select count(*) from (select evento_id, version from p4_cand.cand_inter where cand_id = p_cand group by 1,2 having count(distinct huella_fila) > 1) b)
    into n_grano;
  select (select count(*) from p4_cand.cand_fact cf join p4_core.fact_fact b using (factura_id, version) where cf.cand_id = p_cand and b.huella_fila = cf.huella_fila and b.conocido_desde <= c.base_n)
    into n_dup;
  select count(*) into n_solape from p4_cand.cand_sede a join p4_cand.cand_sede b
    on a.cand_id = b.cand_id and a.sede_id = b.sede_id and (a.vig_desde, coalesce(a.vig_hasta,'9999-12-31')) < (b.vig_desde, coalesce(b.vig_hasta,'9999-12-31'))
   and a.vig_desde < coalesce(b.vig_hasta,'9999-12-31') and b.vig_desde < coalesce(a.vig_hasta,'9999-12-31')
   where a.cand_id = p_cand;
  -- vigencia: cada hecho vigente en la base debe tener exactamente una versión aplicable en el catálogo resultante
  with cat as (
    select sede_id, vig_desde, vig_hasta from p4_core.cat_en(c.base_n) where sede_id not in (select sede_id from p4_cand.cand_sede where cand_id = p_cand)
    union all select sede_id, vig_desde, vig_hasta from p4_cand.cand_sede where cand_id = p_cand),
  fx as (select h.mes, cl.sede_id from p4_core.hechos_f(c.base_n) h join p4_core.cliente cl using (cliente_id))
  select count(*) into n_vig from (select fx.mes, fx.sede_id, (select count(*) from cat where cat.sede_id = fx.sede_id and fx.mes >= cat.vig_desde and (cat.vig_hasta is null or fx.mes < cat.vig_hasta)) k from fx group by fx.mes, fx.sede_id) z where z.k <> 1;
  insert into p4_core.validacion(cand_id, regla, umbral, observado, estado) values
    (p_cand,'contrato','0 filas fuera de contrato', n_contrato::text, case when n_contrato=0 then 'OK' else 'FALLA' end),
    (p_cand,'unicidad','0 conflictos clave+versión con contenido distinto', n_conf::text, case when n_conf=0 then 'OK' else 'FALLA' end),
    (p_cand,'referencia','0 referencias inexistentes', n_ref::text, case when n_ref=0 then 'OK' else 'FALLA' end),
    (p_cand,'grano','0 claves repetidas con contenido distinto', n_grano::text, case when n_grano=0 then 'OK' else 'FALLA' end),
    (p_cand,'vigencia_solape','0 vigencias solapadas por miembro', n_solape::text, case when n_solape=0 then 'OK' else 'FALLA' end),
    (p_cand,'vigencia_unica','1 versión aplicable por hecho y sede', n_vig::text, case when n_vig=0 then 'OK' else 'FALLA' end),
    (p_cand,'duplicados_exactos','se omiten (informativo)', n_dup::text, 'INFO');
  if n_contrato>0 then fallas := fallas||'contrato '; end if;
  if n_conf>0 then fallas := fallas||'unicidad '; end if;
  if n_ref>0 then fallas := fallas||'referencia '; end if;
  if n_grano>0 then fallas := fallas||'grano '; end if;
  if n_solape>0 or n_vig>0 then fallas := fallas||'vigencia '; end if;
  if fallas = '' then
    update p4_cand.cand set estado = 'VALIDADO', causa = null where cand_id = p_cand;
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado) values (c.op_id, c.huella, c.lote, p_cand, c.base_n, c.intento, clock_timestamp(), 'VALIDADO');
    return jsonb_build_object('estado','VALIDADO','cand_id',p_cand);
  else
    update p4_cand.cand set estado = 'BLOQUEADO', causa = trim(fallas) where cand_id = p_cand;
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado, causa) values (c.op_id, c.huella, c.lote, p_cand, c.base_n, c.intento, clock_timestamp(), 'BLOQUEADO', 'calidad: '||trim(fallas));
    return jsonb_build_object('estado','BLOQUEADO','cand_id',p_cand,'causa',trim(fallas));
  end if;
end $$;

-- Publicación: un solo punto, con exclusión y verificación del corte base
create function p4_core.publicar(p_op text, p_cand text) returns jsonb language plpgsql as $$
declare c record; r record; v_actual int; v_nuevo int; v_id text; nf int; ni int; nd int; s text;
begin
  select * into c from p4_cand.cand where cand_id = p_cand;
  if not found then raise exception 'candidato inexistente: %', p_cand; end if;
  if c.op_id <> p_op then raise exception 'el candidato % pertenece a otra operación', p_cand; end if;
  -- el mismo ID de operación con otra huella se rechaza
  if exists (select 1 from p4_core.pub_registro where op_id = p_op and huella <> c.huella) then
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado, causa) values (p_op, c.huella, c.lote, p_cand, c.base_n, c.intento, clock_timestamp(), 'RECHAZADO', 'OP_ID_REUTILIZADO con huella distinta');
    return jsonb_build_object('estado','RECHAZADO','causa','OP_ID_REUTILIZADO con huella distinta');
  end if;
  -- reintento o reenvío: se concilia con el registro durable de publicación
  select * into r from p4_core.pub_registro where op_id = p_op;
  if found then
    select corte_id into v_id from p4_core.corte where corte_n = r.corte_n;
    update p4_cand.cand set estado = 'DUPLICADO', causa = 'ya publicado como '||v_id where cand_id = p_cand and estado <> 'PUBLICADO';
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, corte_publicado, intento, fin, estado, causa)
      values (p_op, c.huella, c.lote, p_cand, c.base_n, r.corte_n, c.intento, clock_timestamp(),
              case when r.estado = 'CONFIRMADO' then 'REENVIO_IDENTICO' else 'RECUPERADO' end,
              'el registro durable ya contiene la publicación '||v_id);
    return jsonb_build_object('estado', case when r.estado='CONFIRMADO' then 'REENVIO_IDENTICO' else 'RECUPERADO' end,
                              'corte_publicado', v_id, 'visible', (select corte_id from p4_core.corte where corte_n=(select corte_n from p4_core.publicado)));
  end if;
  if c.estado = 'BLOQUEADO' then
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, intento, fin, estado, causa) values (p_op, c.huella, c.lote, p_cand, c.base_n, c.intento, clock_timestamp(), 'NO_PUBLICADO', 'candidato bloqueado por calidad: '||c.causa);
    return jsonb_build_object('estado','NO_PUBLICADO','causa','bloqueado por calidad: '||c.causa,'visible',(select corte_id from p4_core.corte where corte_n=(select corte_n from p4_core.publicado)));
  end if;
  if c.estado <> 'VALIDADO' then raise exception 'el candidato % está en estado % y no puede publicarse', p_cand, c.estado; end if;
  -- exclusión y verificación del corte base
  select corte_n into v_actual from p4_core.publicado where id = 1 for update;
  if v_actual <> c.base_n then
    update p4_cand.cand set estado = 'OBSOLETO', causa = 'base C'||c.base_n||' distinta del corte publicado C'||v_actual where cand_id = p_cand;
    insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, corte_publicado, intento, fin, estado, causa)
      values (p_op, c.huella, c.lote, p_cand, c.base_n, v_actual, c.intento, clock_timestamp(), 'BASE_OBSOLETA', 'base C'||c.base_n||' distinta del corte publicado C'||v_actual);
    return jsonb_build_object('estado','BASE_OBSOLETA','corte_base',c.base_n,'corte_publicado_actual',v_actual);
  end if;
  select max(corte_n) + 1 into v_nuevo from p4_core.corte;
  insert into p4_core.corte(corte_n, corte_id, base_n, op_id, huella, lotes) values (v_nuevo, 'C'||v_nuevo, c.base_n, p_op, c.huella, array[c.lote]);
  insert into p4_core.fact_fact select factura_id, version, cliente_id, mes, fecha_emision, monto, huella_fila, v_nuevo, p_op from p4_cand.cand_fact where cand_id = p_cand on conflict (factura_id, version) do nothing;
  get diagnostics nf = row_count;
  insert into p4_core.fact_inter select evento_id, version, cliente_id, fecha_evento, tipo, huella_fila, v_nuevo, p_op from p4_cand.cand_inter where cand_id = p_cand on conflict (evento_id, version) do nothing;
  get diagnostics ni = row_count;
  for s in select distinct sede_id from p4_cand.cand_sede where cand_id = p_cand loop
    update p4_core.sede_version set conocido_hasta = v_nuevo where sede_id = s and conocido_hasta is null;
    insert into p4_core.sede_version(sede_id, region, segmento_id, vig_desde, vig_hasta, conocido_desde)
      select sede_id, region, segmento_id, vig_desde, vig_hasta, v_nuevo from p4_cand.cand_sede where cand_id = p_cand and sede_id = s;
  end loop;
  insert into p4_bi.snap_kpi select v_nuevo, mes, segmento_id, ingresos, reclamos, clientes from p4_core.agg(v_nuevo, v_nuevo);
  insert into p4_bi.snap_detalle select v_nuevo, factura_id, version, cliente_id, mes, segmento_id, monto from p4_core.detalle_en(v_nuevo);
  update p4_core.publicado set corte_n = v_nuevo where id = 1 and corte_n = c.base_n;
  insert into p4_core.pub_registro(op_id, huella, cand_id, corte_n, estado) values (p_op, c.huella, p_cand, v_nuevo, 'PUBLICADO_SIN_CONFIRMAR');
  update p4_cand.cand set estado = 'PUBLICADO' where cand_id = p_cand;
  insert into p4_core.operacion_log(op_id, huella, lote, cand_id, corte_base, corte_publicado, intento, fin, estado, causa)
    values (p_op, c.huella, c.lote, p_cand, c.base_n, v_nuevo, c.intento, clock_timestamp(), 'PUBLICADO', 'filas de hechos nuevas: '||(nf+ni));
  return jsonb_build_object('estado','PUBLICADO','corte_publicado','C'||v_nuevo,'corte_base',c.base_n,'filas_hechos_nuevas',nf+ni);
end $$;

create function p4_core.confirmar(p_op text) returns jsonb language plpgsql as $$
declare r record; begin
  update p4_core.pub_registro set estado = 'CONFIRMADO', confirmado_en = clock_timestamp() where op_id = p_op returning * into r;
  if not found then raise exception 'operación sin publicación: %', p_op; end if;
  insert into p4_core.operacion_log(op_id, huella, corte_publicado, fin, estado) values (p_op, r.huella, r.corte_n, clock_timestamp(), 'CONFIRMADO');
  return jsonb_build_object('estado','CONFIRMADO','corte_publicado','C'||r.corte_n); end $$;

-- Orquestador: publica y confirma; con p_interrumpir termina antes de confirmar (confirmación perdida simulada)
create function p4_core.ejecutar(p_op text, p_cand text, p_interrumpir boolean default false) returns jsonb language plpgsql as $$
declare j jsonb; begin
  j := p4_core.publicar(p_op, p_cand);
  if j->>'estado' = 'PUBLICADO' then
    if p_interrumpir then
      insert into p4_core.operacion_log(op_id, fin, estado, causa) values (p_op, clock_timestamp(), 'INTERRUMPIDO', 'el proceso terminó después de publicar y antes de confirmar el éxito');
      return j || jsonb_build_object('confirmacion','PERDIDA');
    end if;
    return j || p4_core.confirmar(p_op);
  elsif j->>'estado' = 'RECUPERADO' then
    return j || p4_core.confirmar(p_op);
  end if;
  return j; end $$;

-- Snapshot de C0 para la capa de consumo
insert into p4_bi.snap_kpi select 0, mes, segmento_id, ingresos, reclamos, clientes from p4_core.agg(0,0);
insert into p4_bi.snap_detalle select 0, factura_id, version, cliente_id, mes, segmento_id, monto from p4_core.detalle_en(0);
-- alta del corte base en el registro durable: se publica con la hora de C0 y se confirma al instalar el protocolo
insert into p4_core.pub_registro(op_id, huella, cand_id, corte_n, estado, publicado_en, confirmado_en)
select 'OP-C0', huella, 'C0', 0, 'CONFIRMADO', publicado_en, clock_timestamp() from p4_core.corte where corte_n = 0;
