-- Funciones del flujo de carga, control y KPI (exportadas de Supabase, proyecto bi-si807u-telecom)

CREATE OR REPLACE FUNCTION tel_ctl.cargar_lote(p_lote text, p_intento integer DEFAULT 1, p_hasta text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare v_corte int; v_pub int; v_lotes text[]; v_fuente text; v_orig record; v_h text; v_ident boolean := true; v_n int;
        v_f jsonb; v_i jsonb; v_pubres jsonb; v_prev text;
begin
  -- 0) un solo publicador a la vez: candado de transacción; si está ocupado no espera ni toca nada
  if not pg_try_advisory_xact_lock(807,1) then
    insert into tel_ctl.bloqueo_log(lote,intento,resultado,corte_visible_al_momento)
    values (p_lote,p_intento,'PUBLICADOR_OCUPADO',(select c.corte_id from tel_ctl.publicado p join tel_ctl.corte c using(corte_n)));
    return jsonb_build_object('estado','PUBLICADOR_OCUPADO','detalle','hay otra carga publicando; reintentar después',
      'corte_publicado',(select c.corte_id from tel_ctl.publicado p join tel_ctl.corte c using(corte_n)));
  end if;
  -- 1) mismo lote e intento ya registrado
  select estado into v_prev from tel_ctl.lote_log where lote=p_lote and intento=p_intento order by lote_log_id limit 1;
  if v_prev like 'REENVIO%' then
    return jsonb_build_object('estado','REENVIO_SIN_NUEVO_CORTE','detalle','intento ya registrado','resultado',v_prev);
  end if;
  -- 2) reenvío de un lote ya publicado (otro intento previo publicado)
  if v_prev is null and exists (select 1 from tel_ctl.lote_log l join tel_ctl.corte c on c.corte_n=l.corte_n
        where l.lote=p_lote and l.intento<>p_intento and l.estado='OK' and c.estado='PUBLICADO') then
    for v_fuente in select unnest(array['facturacion','interacciones']) loop
      select * into v_orig from tel_ctl.lote_log where fuente=v_fuente and lote=p_lote and intento<>p_intento and estado='OK' order by intento limit 1;
      v_h := tel_ctl.huella_lote(v_fuente,p_lote,p_intento);
      if v_fuente='facturacion' then select count(*) into v_n from tel_raw.raw_facturacion where lote=p_lote and intento=p_intento::text;
      else select count(*) into v_n from tel_raw.raw_interacciones where lote=p_lote and intento=p_intento::text; end if;
      if v_h is distinct from v_orig.huella then v_ident:=false; end if;
      insert into tel_ctl.lote_log(fuente,lote,intento,corte_n,estado,filas_leidas,omitidas,huella)
      values (v_fuente,p_lote,p_intento,v_orig.corte_n,case when v_h is not distinct from v_orig.huella then 'REENVIO_IDENTICO' else 'REENVIO_DIFERENTE' end,v_n,v_n,v_h);
    end loop;
    return jsonb_build_object('estado','REENVIO_SIN_NUEVO_CORTE','identico',v_ident,
      'accion',case when v_ident then 'verificacion_solo_lectura_sin_cambios' else 'revisar_diferencias_manualmente' end,
      'corte_publicado',(select c.corte_id from tel_ctl.publicado p join tel_ctl.corte c using(corte_n)));
  end if;
  -- 3) lote ya publicado con el mismo intento
  if exists (select 1 from tel_ctl.lote_log l join tel_ctl.corte c on c.corte_n=l.corte_n
        where l.lote=p_lote and l.intento=p_intento and l.estado='OK' and c.estado='PUBLICADO') then
    return jsonb_build_object('estado','YA_PUBLICADO','corte_publicado',(select c.corte_id from tel_ctl.publicado p join tel_ctl.corte c using(corte_n)));
  end if;
  -- 4) corte candidato (nuevo o reanudado)
  select corte_n into v_pub from tel_ctl.publicado where id=1;
  select corte_n into v_corte from tel_ctl.corte where estado='CANDIDATO' and p_lote = any(lotes) order by corte_n desc limit 1;
  if v_corte is null then
    select lotes into v_lotes from tel_ctl.corte where corte_n=v_pub;
    insert into tel_ctl.corte(corte_n,corte_id,lotes)
    select coalesce(max(corte_n),0)+1, 'C'||coalesce(max(corte_n),0), coalesce(v_lotes,'{}'::text[])||p_lote from tel_ctl.corte
    returning corte_n into v_corte;
  end if;
  v_f := tel_ctl.preparar_facturacion(p_lote,p_intento,v_corte);
  if p_hasta='facturacion' then
    return jsonb_build_object('estado','DETENIDO_TRAS_FACTURACION','corte_n',v_corte,'facturacion',v_f);
  end if;
  v_i := tel_ctl.preparar_interacciones(p_lote,p_intento,v_corte);
  v_pubres := tel_ctl.publicar(v_corte);
  return jsonb_build_object('estado',v_pubres->>'estado','corte_n',v_corte,'corte_id',(select corte_id from tel_ctl.corte where corte_n=v_corte),
     'facturacion',v_f,'interacciones',v_i);
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.comparar_kpi(p_corte integer)
 RETURNS TABLE(filas_calculadas integer, filas_esperadas integer, filas_con_diferencia integer, faltantes integer, sobrantes integer)
 LANGUAGE sql
 STABLE
AS $function$
with a as (select * from tel_curated.kpi(p_corte)),
e as (select * from tel_ctl.kpi_esperado where corte=(select corte_id from tel_ctl.corte where corte_n=p_corte)),
j as (select a.*, e.k1 ek1, e.k2 ek2, e.k3 ek3, e.k4 ek4, e.k5 ek5, e.k6 ek6, e.mes emes, a.mes amis
      from a full join e on e.mes=a.mes and e.region=a.region)
select (select count(*) from a)::int, (select count(*) from e)::int,
  (select count(*) from j where mes is not null and emes is not null and (
     abs(k1_ingresos-ek1)>0.0051 or k2_clientes<>ek2 or abs(round(k3_arpu,4)-ek3)>0.00011
     or (k4_var_mom is null)<>(ek4 is null) or abs(coalesce(round(k4_var_mom,4),0)-coalesce(ek4,0))>0.00011
     or abs(round(k5_reclamos_x1000,4)-ek5)>0.00011 or abs(coalesce(round(k6_churn_mensual,4),0)-coalesce(ek6,0))>0.00011))::int,
  (select count(*) from j where mes is null)::int, (select count(*) from j where emes is null)::int
$function$;

CREATE OR REPLACE FUNCTION tel_ctl.huella_lote(p_fuente text, p_lote text, p_intento integer)
 RETURNS text
 LANGUAGE plpgsql
AS $function$
declare h text;
begin
  if p_fuente='facturacion' then
    select md5(coalesce(string_agg(x,'|' order by x),'')) into h from (
      select concat_ws(';',factura_id,cliente_id,mes_facturacion,fecha_emision,plan_id,monto,moneda,version) x
      from tel_raw.raw_facturacion where lote=p_lote and intento=p_intento::text) s;
  else
    select md5(coalesce(string_agg(x,'|' order by x),'')) into h from (
      select concat_ws(';',evento_id,cliente_id,fecha_evento,tipo,canal,motivo,duracion_min,resuelto,fecha_resolucion,version) x
      from tel_raw.raw_interacciones where lote=p_lote and intento=p_intento::text) s;
  end if;
  return h;
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.preparar_dimensiones()
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare n_c int; n_s int;
begin
  insert into tel_trusted.cliente
  select cliente_id, nullif(fecha_alta,'')::date, nullif(edad,'')::int, nullif(genero,''), nullif(ingreso_anual,'')::numeric,
    nullif(educacion,''), nullif(estado_civil,''), nullif(dependientes,'')::int, nullif(contrato,''), nullif(metodo_pago,''),
    nullif(facturacion_digital,''), nullif(puntaje_crediticio,'')::int, nullif(canal_venta,''), sede_id,
    nullif(fecha_baja,'')::date, nullif(churn,'')::smallint
  from tel_raw.dim_cliente on conflict do nothing;
  get diagnostics n_c = row_count;
  insert into tel_trusted.sede_hist
  select sede_sk::int, sede_id, sede_nombre, region, vigente_desde::date, nullif(vigente_hasta,'')::date
  from tel_raw.dim_sede_hist on conflict do nothing;
  get diagnostics n_s = row_count;
  return jsonb_build_object('clientes_insertados',n_c,'sedes_insertadas',n_s);
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.preparar_facturacion(p_lote text, p_intento integer, p_corte integer)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare v_prev jsonb; v_leidas int; v_rech int; v_ins int; v_act int; v_omit int; v_h text;
begin
  select jsonb_build_object('fuente','facturacion','leidas',filas_leidas,'insertadas',insertadas,'actualizadas',actualizadas,
         'omitidas',omitidas,'rechazadas',rechazadas,'huella',huella,'estado_prep','YA_PREPARADA')
    into v_prev from tel_ctl.lote_log where fuente='facturacion' and lote=p_lote and intento=p_intento and estado='OK';
  if v_prev is not null then return v_prev; end if;
  drop table if exists _pf; drop table if exists _pn;
  create temp table _pf on commit drop as
  select r.factura_id, nullif(r.version,'')::int as version, r.lote, r.cliente_id, nullif(r.mes_facturacion,'')::date as mes_facturacion,
         nullif(r.fecha_emision,'')::date as fecha_emision, r.plan_id, nullif(r.monto,'')::numeric as monto, r.moneda,
         nullif(r.fecha_carga,'')::timestamp as fecha_carga,
         case when nullif(r.monto,'') is null or nullif(r.monto,'')::numeric <= 0 then 'MONTO_NO_POSITIVO'
              when c.cliente_id is null then 'CLIENTE_INEXISTENTE' end as motivo
  from tel_raw.raw_facturacion r left join tel_trusted.cliente c on c.cliente_id=r.cliente_id
  where r.lote=p_lote and r.intento=p_intento::text;
  select count(*), count(*) filter (where motivo is not null) into v_leidas, v_rech from _pf;
  insert into tel_ctl.rechazo(corte_n,fuente,lote,intento,clave,motivo)
  select p_corte,'facturacion',p_lote,p_intento,factura_id||'#v'||version,motivo from _pf where motivo is not null;
  create temp table _pn on commit drop as
  select distinct on (p.factura_id,p.version) p.*,
         exists (select 1 from tel_trusted.facturacion_v t where t.factura_id=p.factura_id) as ya_existia
  from _pf p
  where p.motivo is null and not exists (select 1 from tel_trusted.facturacion_v t where t.factura_id=p.factura_id and t.version=p.version)
  order by p.factura_id, p.version;
  insert into tel_trusted.facturacion_v
  select factura_id,version,lote,cliente_id,mes_facturacion,fecha_emision,plan_id,monto,moneda,p_corte,fecha_carga from _pn
  on conflict do nothing;
  select count(*) filter (where not ya_existia), count(*) filter (where ya_existia) into v_ins, v_act from _pn;
  v_omit := v_leidas - v_rech - v_ins - v_act;
  v_h := tel_ctl.huella_lote('facturacion',p_lote,p_intento);
  insert into tel_ctl.lote_log(fuente,lote,intento,corte_n,estado,filas_leidas,insertadas,actualizadas,omitidas,rechazadas,huella)
  values ('facturacion',p_lote,p_intento,p_corte,'OK',v_leidas,v_ins,v_act,v_omit,v_rech,v_h);
  return jsonb_build_object('fuente','facturacion','leidas',v_leidas,'insertadas',v_ins,'actualizadas',v_act,'omitidas',v_omit,'rechazadas',v_rech,'huella',v_h,'estado_prep','PREPARADA');
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.preparar_interacciones(p_lote text, p_intento integer, p_corte integer)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare v_prev jsonb; v_leidas int; v_rech int; v_ins int; v_act int; v_omit int; v_h text;
begin
  select jsonb_build_object('fuente','interacciones','leidas',filas_leidas,'insertadas',insertadas,'actualizadas',actualizadas,
         'omitidas',omitidas,'rechazadas',rechazadas,'huella',huella,'estado_prep','YA_PREPARADA')
    into v_prev from tel_ctl.lote_log where fuente='interacciones' and lote=p_lote and intento=p_intento and estado='OK';
  if v_prev is not null then return v_prev; end if;
  drop table if exists _pi; drop table if exists _pin;
  create temp table _pi on commit drop as
  select r.evento_id, nullif(r.version,'')::int as version, r.lote, r.cliente_id, nullif(r.fecha_evento,'')::date as fecha_evento,
         r.tipo, r.canal, r.motivo, nullif(r.duracion_min,'')::numeric as duracion_min, nullif(r.resuelto,'') as resuelto,
         nullif(r.fecha_resolucion,'')::date as fecha_resolucion, nullif(r.fecha_carga,'')::timestamp as fecha_carga,
         case when c.cliente_id is null then 'CLIENTE_INEXISTENTE'
              when nullif(r.fecha_evento,'')::date < c.fecha_alta then 'EVENTO_ANTERIOR_A_ALTA' end as motivo_rechazo
  from tel_raw.raw_interacciones r left join tel_trusted.cliente c on c.cliente_id=r.cliente_id
  where r.lote=p_lote and r.intento=p_intento::text;
  select count(*), count(*) filter (where motivo_rechazo is not null) into v_leidas, v_rech from _pi;
  insert into tel_ctl.rechazo(corte_n,fuente,lote,intento,clave,motivo)
  select p_corte,'interacciones',p_lote,p_intento,evento_id||'#v'||version,motivo_rechazo from _pi where motivo_rechazo is not null;
  create temp table _pin on commit drop as
  select distinct on (p.evento_id,p.version) p.*,
         exists (select 1 from tel_trusted.interaccion_v t where t.evento_id=p.evento_id) as ya_existia
  from _pi p
  where p.motivo_rechazo is null and not exists (select 1 from tel_trusted.interaccion_v t where t.evento_id=p.evento_id and t.version=p.version)
  order by p.evento_id, p.version;
  insert into tel_trusted.interaccion_v
  select evento_id,version,lote,cliente_id,fecha_evento,tipo,canal,motivo,duracion_min,resuelto,fecha_resolucion,p_corte,fecha_carga from _pin
  on conflict do nothing;
  select count(*) filter (where not ya_existia), count(*) filter (where ya_existia) into v_ins, v_act from _pin;
  v_omit := v_leidas - v_rech - v_ins - v_act;
  v_h := tel_ctl.huella_lote('interacciones',p_lote,p_intento);
  insert into tel_ctl.lote_log(fuente,lote,intento,corte_n,estado,filas_leidas,insertadas,actualizadas,omitidas,rechazadas,huella)
  values ('interacciones',p_lote,p_intento,p_corte,'OK',v_leidas,v_ins,v_act,v_omit,v_rech,v_h);
  return jsonb_build_object('fuente','interacciones','leidas',v_leidas,'insertadas',v_ins,'actualizadas',v_act,'omitidas',v_omit,'rechazadas',v_rech,'huella',v_h,'estado_prep','PREPARADA');
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.publicar(p_corte integer)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
declare v_lotes text[]; v_ok boolean := true; v_n bigint; v_falt int;
begin
  select lotes into v_lotes from tel_ctl.corte where corte_n=p_corte;
  delete from tel_ctl.control_resultado where corte_n=p_corte;
  select count(*) into v_falt from unnest(v_lotes) l cross join (values ('facturacion'),('interacciones')) f(fuente)
   where not exists (select 1 from tel_ctl.lote_log g where g.lote=l and g.fuente=f.fuente and g.estado='OK');
  insert into tel_ctl.control_resultado(corte_n,control,bloqueante,ok,detalle)
  values (p_corte,'COMPLETITUD_FUENTES',true,v_falt=0,'fuentes_faltantes='||v_falt);
  if v_falt>0 then v_ok:=false; end if;
  select count(*) into v_n from (
    select cliente_id from tel_trusted.facturacion_v where corte_n<=p_corte union all
    select cliente_id from tel_trusted.interaccion_v where corte_n<=p_corte) x
   where not exists (select 1 from tel_trusted.cliente c where c.cliente_id=x.cliente_id);
  insert into tel_ctl.control_resultado(corte_n,control,bloqueante,ok,detalle) values (p_corte,'INTEGRIDAD_REFERENCIAL_CLIENTE',true,v_n=0,'huerfanos='||v_n);
  if v_n>0 then v_ok:=false; end if;
  select count(*) into v_n from tel_trusted.facturacion_v where corte_n<=p_corte and monto<=0;
  insert into tel_ctl.control_resultado(corte_n,control,bloqueante,ok,detalle) values (p_corte,'DOMINIO_MONTO_POSITIVO',true,v_n=0,'violaciones='||v_n);
  if v_n>0 then v_ok:=false; end if;
  select count(*) into v_n from tel_trusted.sede_hist a join tel_trusted.sede_hist b
    on a.sede_id=b.sede_id and a.sede_sk<b.sede_sk
   and a.vigente_desde < coalesce(b.vigente_hasta,'9999-12-31') and b.vigente_desde < coalesce(a.vigente_hasta,'9999-12-31');
  insert into tel_ctl.control_resultado(corte_n,control,bloqueante,ok,detalle) values (p_corte,'SCD2_SIN_SOLAPAMIENTO',true,v_n=0,'solapes='||v_n);
  if v_n>0 then v_ok:=false; end if;
  if v_ok then
    update tel_ctl.corte set estado='PUBLICADO', publicado_en=now() where corte_n=p_corte;
    update tel_ctl.publicado set corte_n=p_corte where id=1;
    return jsonb_build_object('estado','PUBLICADO','corte_n',p_corte,'corte_id',(select corte_id from tel_ctl.corte where corte_n=p_corte));
  else
    update tel_ctl.corte set estado='BLOQUEADO' where corte_n=p_corte;
    return jsonb_build_object('estado','BLOQUEADO','corte_n',p_corte);
  end if;
end $function$;

CREATE OR REPLACE FUNCTION tel_ctl.validar_contrato(p_fuente text, p_version text, p_schema text, p_tabla text)
 RETURNS text
 LANGUAGE plpgsql
AS $function$
declare v_falt text[]; v_sobr text[]; v_est text; v_n int;
begin
  select coalesce(array_agg(c.columna order by c.posicion),'{}') into v_falt
    from tel_ctl.contrato c where c.fuente=p_fuente and c.version=p_version and c.obligatoria
     and not exists(select 1 from information_schema.columns i where i.table_schema=p_schema and i.table_name=p_tabla and i.column_name=c.columna);
  select coalesce(array_agg(i.column_name order by i.ordinal_position),'{}') into v_sobr
    from information_schema.columns i where i.table_schema=p_schema and i.table_name=p_tabla
     and not exists(select 1 from tel_ctl.contrato c where c.fuente=p_fuente and c.version=p_version and c.columna=i.column_name);
  v_est := case when cardinality(v_falt)=0 and cardinality(v_sobr)=0 then 'ACEPTADO' else 'RECHAZADO' end;
  execute format('select count(*) from %I.%I',p_schema,p_tabla) into v_n;
  insert into tel_ctl.contrato_resultado(fuente,version_contrato,objeto,estado,faltantes,sobrantes,filas_en_cuarentena)
    values(p_fuente,p_version,p_schema||'.'||p_tabla,v_est,v_falt,v_sobr,case when v_est='RECHAZADO' then v_n else 0 end);
  return v_est;
end $function$;

CREATE OR REPLACE FUNCTION tel_curated.kpi(p_corte integer)
 RETURNS TABLE(corte_id text, mes date, region text, k1_ingresos numeric, k2_clientes integer, k3_arpu numeric, k4_var_mom numeric, k5_reclamos_x1000 numeric, k6_churn_mensual numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'tel_curated', 'tel_trusted', 'tel_ctl', 'pg_catalog'
AS $function$
with fv as (
  select distinct on (factura_id) factura_id, cliente_id, mes_facturacion, monto
  from tel_trusted.facturacion_v where corte_n<=p_corte order by factura_id, version desc),
fr as (
  select fv.mes_facturacion as mes, s.region, fv.cliente_id, fv.monto
  from fv join tel_trusted.cliente c on c.cliente_id=fv.cliente_id
  join tel_trusted.sede_hist s on s.sede_id=c.sede_id
   and (fv.mes_facturacion + interval '1 month' - interval '1 day')::date >= s.vigente_desde
   and ((fv.mes_facturacion + interval '1 month' - interval '1 day')::date < s.vigente_hasta or s.vigente_hasta is null)),
k as (select mes, region, sum(monto) as k1, count(distinct cliente_id) as k2 from fr group by 1,2),
iv as (
  select distinct on (evento_id) evento_id, cliente_id, fecha_evento, tipo
  from tel_trusted.interaccion_v where corte_n<=p_corte order by evento_id, version desc),
rc as (
  select date_trunc('month',iv.fecha_evento)::date as mes, s.region, count(*) as n
  from iv join tel_trusted.cliente c on c.cliente_id=iv.cliente_id
  join tel_trusted.sede_hist s on s.sede_id=c.sede_id and iv.fecha_evento >= s.vigente_desde
   and (iv.fecha_evento < s.vigente_hasta or s.vigente_hasta is null)
  where iv.tipo='reclamo' group by 1,2),
meses as (select distinct mes from k),
ch as (
  select m.mes, s.region, count(*) as act,
         count(*) filter (where c.fecha_baja is not null and c.fecha_baja < (m.mes + interval '1 month')::date) as baj
  from meses m
  join tel_trusted.cliente c on c.fecha_alta < m.mes and (c.fecha_baja is null or c.fecha_baja >= m.mes)
  join tel_trusted.sede_hist s on s.sede_id=c.sede_id
   and (m.mes + interval '1 month' - interval '1 day')::date >= s.vigente_desde
   and ((m.mes + interval '1 month' - interval '1 day')::date < s.vigente_hasta or s.vigente_hasta is null)
  group by 1,2)
select (select e.corte_id from tel_ctl.corte e where e.corte_n=p_corte), k.mes, k.region, k.k1, k.k2::int,
       k.k1/k.k2,
       k.k1/nullif(lag(k.k1) over (partition by k.region order by k.mes),0) - 1,
       coalesce(rc.n,0)::numeric/k.k2*1000,
       ch.baj::numeric/nullif(ch.act,0)
from k left join rc on rc.mes=k.mes and rc.region=k.region
       left join ch on ch.mes=k.mes and ch.region=k.region
order by k.region, k.mes
$function$;

CREATE OR REPLACE FUNCTION tel_curated.refrescar_kpi_publicado()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'tel_ctl', 'tel_curated'
AS $function$
declare n integer;
begin
  delete from tel_curated.kpi_publicado;
  insert into tel_curated.kpi_publicado
  select k.corte_id, p.corte_n, c.publicado_en, k.mes, k.region, k.k1_ingresos, k.k2_clientes,
         k.k3_arpu, k.k4_var_mom, k.k5_reclamos_x1000, k.k6_churn_mensual
  from tel_ctl.publicado p
  join tel_ctl.corte c using (corte_n)
  cross join lateral tel_curated.kpi(p.corte_n) k
  where p.corte_n is not null;
  get diagnostics n = row_count;
  return n;
end $function$;
