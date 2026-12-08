
create or replace function ef_ctl.iniciar_corrida(p_flujo text, p_param jsonb, p_corte int, p_modelo text default null, p_entorno text default 'produccion')
returns text language plpgsql as $$
declare r text := 'EF-' || to_char(clock_timestamp() at time zone 'America/Lima','YYYYMMDD-HH24MISS-MS') || '-' || upper(p_flujo);
begin
  insert into ef_ctl.corrida(run_id, flujo, parametros, corte_entrada, modelo_version, entorno) values (r, p_flujo, p_param, p_corte, p_modelo, p_entorno);
  return r; end $$;
create or replace function ef_ctl.etapa_ini(p_run text, p_etapa text, p_orden int, p_entrada text default null) returns void language sql as $$
  insert into ef_ctl.etapa(run_id, etapa, orden, entrada) values (p_run, p_etapa, p_orden, p_entrada) $$;
create or replace function ef_ctl.etapa_fin(p_run text, p_etapa text, p_estado text, p_salida text, p_filas bigint, p_detalle jsonb default null) returns void language sql as $$
  update ef_ctl.etapa set fin = clock_timestamp(), estado = p_estado, salida = p_salida, filas = p_filas, detalle = p_detalle
  where run_id = p_run and etapa = p_etapa $$;
create or replace function ef_ctl.cerrar_corrida(p_run text, p_estado text, p_detalle jsonb default null) returns void language sql as $$
  update ef_ctl.corrida set terminado = clock_timestamp(), estado = p_estado, detalle = coalesce(p_detalle, detalle) where run_id = p_run $$;

create table if not exists ef_ds.m1_vintage(
  dataset_id text not null references ef_ds.dataset, origen timestamp not null, sede_id text not null, mes date not null,
  ingreso numeric not null, facturas int not null, primary key (dataset_id, origen, sede_id, mes));
create table if not exists ef_ds.m1_obs(
  dataset_id text not null references ef_ds.dataset, sede_id text not null, origen timestamp not null, h int not null,
  mes_obj date not null, segmento_obj text, particion text not null, y numeric, confirmada timestamp,
  primary key (dataset_id, sede_id, origen, h));

create or replace function ef_ds.particion_m1(p_origen timestamp) returns text language sql immutable as $$
  select case when p_origen <  timestamp '2026-01-05 06:00' then 'historia'
              when p_origen <= timestamp '2026-05-05 06:00' then 'validacion'
              when p_origen <= timestamp '2026-07-05 06:00' then 'embargo'
              when p_origen <= timestamp '2026-10-05 06:00' then 'prueba'
              else 'inferencia' end $$;

create or replace function ef_ds.construir_m1(p_run text, p_version int, p_corte int default 4)
returns text language plpgsql as $$
declare d text := 'DS-M1-v' || p_version || '-C' || p_corte; t timestamp; t_corte timestamp; n bigint; h text; q text;
begin
  select max(fecha_carga) into t_corte from tel_trusted.facturacion_v where corte_n <= p_corte;
  q := 'ef_ds.construir_m1 · vintage = sum(monto) de ef_ds.facturas_en(origen) por sede (tel_trusted.cliente.sede_id) y mes < mes(origen); '
    || 'y = ingreso del mes objetivo conocido en ef_ds.cierre(mes_obj); particion = ef_ds.particion_m1(origen)';
  delete from ef_ds.m1_obs where dataset_id = d; delete from ef_ds.m1_vintage where dataset_id = d; delete from ef_ds.dataset where dataset_id = d;
  insert into ef_ds.dataset(dataset_id, tarea, version, corte_n, consulta, consulta_huella, run_id, notas)
  values (d, 'M1', p_version, p_corte, q, encode(extensions.digest(q,'sha256'),'hex'), p_run,
          'Unidad sede-mes; origen = cierre mensual; horizonte 1 a 3 meses; corte de datos ' || t_corte);
  for t in select ef_ds.cierre(m::date) from generate_series(date '2025-01-01', date '2026-10-01', interval '1 month') m
           where ef_ds.cierre(m::date) <= t_corte loop
    insert into ef_ds.m1_vintage
    select d, t, c.sede_id, f.mes, sum(f.monto), count(*)
    from ef_ds.facturas_en(t) f join tel_trusted.cliente c using (cliente_id)
    where f.mes < date_trunc('month', t)::date
    group by c.sede_id, f.mes;
  end loop;
  insert into ef_ds.m1_obs
  select d, s.sede_id, o.origen, hh, (date_trunc('month', o.origen) + (hh - 1) * interval '1 month')::date,
         ef_ds.segmento_de(s.sede_id, ((date_trunc('month', o.origen) + hh * interval '1 month') - interval '1 day')::date),
         ef_ds.particion_m1(o.origen), y.ingreso, case when y.ingreso is not null then y.origen end
  from (select distinct origen from ef_ds.m1_vintage where dataset_id = d) o
  cross join (select distinct sede_id from tel_trusted.cliente) s
  cross join generate_series(1,3) hh
  left join ef_ds.m1_vintage y on y.dataset_id = d and y.sede_id = s.sede_id
        and y.mes = (date_trunc('month', o.origen) + (hh - 1) * interval '1 month')::date
        and y.origen = ef_ds.cierre((date_trunc('month', o.origen) + (hh - 1) * interval '1 month')::date)
  where ef_ds.particion_m1(o.origen) <> 'historia';
  select count(*), encode(extensions.digest(string_agg(concat_ws('|', sede_id, origen, h, mes_obj, segmento_obj, particion, y), ';' order by sede_id, origen, h),'sha256'),'hex')
    into n, h from ef_ds.m1_obs where dataset_id = d;
  update ef_ds.dataset set filas = n, huella = h,
    instante_desde = (select min(origen) from ef_ds.m1_obs where dataset_id = d),
    instante_hasta = (select max(origen) from ef_ds.m1_obs where dataset_id = d) where dataset_id = d;
  return d; end $$;
