
create table if not exists ef_ds.m2_obs(
  dataset_id text not null references ef_ds.dataset, cliente_id text not null, instante timestamp not null, mes_inst date not null,
  particion text not null, sede_id text not null, segmento_id text,
  antig_meses int, contrato text, metodo_pago text, fact_digital boolean, canal text,
  edad int, puntaje int, ingreso_anual numeric, dependientes int,
  plan_tipo text, tarifa numeric, cambios_plan_6m int,
  monto_m1 numeric, monto_prev2 numeric, var_monto numeric, sin_factura_m1 boolean,
  reclamos_90d int, soporte_90d int, consultas_90d int, reclamos_abiertos int,
  primary key (dataset_id, cliente_id, instante));
create table if not exists ef_ds.m2_etiqueta(
  dataset_id text not null, cliente_id text not null, instante timestamp not null,
  y smallint, confirmada timestamp not null, madura boolean not null,
  primary key (dataset_id, cliente_id, instante));
comment on table ef_ds.m2_etiqueta is 'Etiquetas separadas de los predictores: baja en el mes del instante o el siguiente; confirmada al cierre del mes siguiente.';

create or replace function ef_ds.particion_m2(p_mes date) returns text language sql immutable as $$
  select case when p_mes <= date '2026-01-01' then 'entrenamiento'
              when p_mes =  date '2026-02-01' then 'embargo'
              when p_mes <= date '2026-05-01' then 'validacion'
              when p_mes =  date '2026-06-01' then 'embargo'
              when p_mes <= date '2026-09-01' then 'prueba'
              when p_mes =  date '2026-10-01' then 'sin_etiqueta'
              else 'inferencia' end $$;

create or replace function ef_ds.m2_instante(p_run text, d text, m date, t_corte timestamp) returns bigint language plpgsql as $$
declare t timestamp := ef_ds.cierre((m - interval '1 month')::date); dm date := (m - interval '1 day')::date; v_n bigint;
begin
  insert into ef_ds.m2_obs
  with pob as (
    select c.* from tel_trusted.cliente c
    where c.fecha_alta < m and (c.fecha_baja is null or c.fecha_baja >= m)),
  fv as (
    select distinct on (factura_id) factura_id, cliente_id, mes, monto from ef_ds.fact_fact_disp
    where disponible <= t and mes >= (m - interval '3 month')::date and mes < m order by factura_id, version desc),
  fm as (
    select cliente_id, sum(monto) filter (where mes = (m - interval '1 month')::date) m1,
           sum(monto) filter (where mes < (m - interval '1 month')::date) / 2.0 p2
    from fv group by cliente_id),
  iv as (
    select distinct on (evento_id) evento_id, cliente_id, fecha_evento, tipo, fecha_resolucion from ef_ds.fact_inter_disp
    where disponible <= t and fecha_evento > (t::date - 180) and fecha_evento <= t::date order by evento_id, version desc),
  im as (
    select cliente_id,
      count(*) filter (where tipo='reclamo' and fecha_evento > t::date - 90) r90,
      count(*) filter (where tipo='llamada_soporte' and fecha_evento > t::date - 90) s90,
      count(*) filter (where tipo='consulta' and fecha_evento > t::date - 90) c90,
      count(*) filter (where tipo='reclamo' and not coalesce(fecha_resolucion < t::date, false)) ab
    from iv group by cliente_id),
  hp as (
    select h.cliente_id, h.plan_id, h.vigente_desde::date desde, nullif(h.vigente_hasta,'')::date hasta from tel_raw.hist_plan_cliente h),
  pv as (
    select distinct on (hp.cliente_id) hp.cliente_id, p.plan_tipo, p.tarifa_mensual::numeric tarifa
    from hp join tel_raw.dim_plan p using (plan_id)
    where hp.desde <= dm and (hp.hasta is null or hp.hasta > dm) order by hp.cliente_id, hp.desde desc),
  pc as (select cliente_id, count(*) n from hp where desde > dm - 180 and desde <= dm group by cliente_id)
  select d, p.cliente_id, t, m, ef_ds.particion_m2(m), p.sede_id, ef_ds.segmento_de(p.sede_id, dm),
         (extract(year from age(m, p.fecha_alta))*12 + extract(month from age(m, p.fecha_alta)))::int,
         p.contrato, p.metodo_pago, p.facturacion_digital = 'Yes', p.canal_venta,
         p.edad, p.puntaje_crediticio, p.ingreso_anual, p.dependientes,
         pv.plan_tipo, pv.tarifa, coalesce(pc.n, 0),
         fm.m1, fm.p2, case when fm.p2 > 0 and fm.m1 is not null then fm.m1 / fm.p2 - 1 end, fm.m1 is null,
         coalesce(im.r90,0), coalesce(im.s90,0), coalesce(im.c90,0), coalesce(im.ab,0)
  from pob p left join fm using (cliente_id) left join im using (cliente_id)
  left join pv using (cliente_id) left join pc using (cliente_id);
  get diagnostics v_n = row_count;
  insert into ef_ds.m2_etiqueta
  select d, o.cliente_id, t,
         case when ef_ds.cierre((m + interval '1 month')::date) <= t_corte
              then (c.fecha_baja is not null and c.fecha_baja < (m + interval '2 month')::date)::int end,
         ef_ds.cierre((m + interval '1 month')::date), ef_ds.cierre((m + interval '1 month')::date) <= t_corte
  from ef_ds.m2_obs o join tel_trusted.cliente c using (cliente_id)
  where o.dataset_id = d and o.instante = t;
  return v_n; end $$;

create or replace function ef_ds.construir_m2(p_run text, p_version int, p_corte int default 4) returns text language plpgsql as $$
declare d text := 'DS-M2-v' || p_version || '-C' || p_corte; m date; t_corte timestamp; q text; v_n bigint; v_h text;
begin
  select max(fecha_carga) into t_corte from tel_trusted.facturacion_v where corte_n <= p_corte;
  q := 'ef_ds.construir_m2 / ef_ds.m2_instante · población activa al instante; predictores con disponible <= instante; '
    || 'etiqueta = baja en [mes, mes+2) confirmada en ef_ds.cierre(mes+1); particion = ef_ds.particion_m2(mes)';
  delete from ef_ds.m2_etiqueta where dataset_id = d; delete from ef_ds.m2_obs where dataset_id = d; delete from ef_ds.dataset where dataset_id = d;
  insert into ef_ds.dataset(dataset_id, tarea, version, corte_n, consulta, consulta_huella, run_id, notas)
  values (d, 'M2', p_version, p_corte, q, encode(extensions.digest(q,'sha256'),'hex'), p_run,
          'Unidad cliente-mes; instante = cierre del mes anterior; horizonte 2 meses; corte de datos ' || t_corte);
  for m in select g::date from generate_series(date '2025-04-01', (date_trunc('month', t_corte))::date, interval '1 month') g loop
    perform ef_ds.m2_instante(p_run, d, m, t_corte);
  end loop;
  select count(*), encode(extensions.digest(string_agg(concat_ws('|', o.cliente_id, o.instante, o.antig_meses, o.contrato, o.tarifa, o.monto_m1, o.reclamos_90d, o.reclamos_abiertos, e.y), ';' order by o.cliente_id, o.instante),'sha256'),'hex')
    into v_n, v_h from ef_ds.m2_obs o join ef_ds.m2_etiqueta e using (dataset_id, cliente_id, instante) where o.dataset_id = d;
  update ef_ds.dataset set filas = v_n, huella = v_h,
    instante_desde = (select min(instante) from ef_ds.m2_obs where dataset_id = d),
    instante_hasta = (select max(instante) from ef_ds.m2_obs where dataset_id = d) where dataset_id = d;
  return d; end $$;
