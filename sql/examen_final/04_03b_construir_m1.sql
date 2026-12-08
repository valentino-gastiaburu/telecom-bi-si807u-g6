
create or replace function ef_ds.construir_m1(p_run text, p_version int, p_corte int default 4)
returns text language plpgsql as $$
declare d text := 'DS-M1-v' || p_version || '-C' || p_corte; t timestamp; t_corte timestamp; v_n bigint; v_h text; q text;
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
  select count(*), encode(extensions.digest(string_agg(concat_ws('|', o.sede_id, o.origen, o.h, o.mes_obj, o.segmento_obj, o.particion, o.y), ';' order by o.sede_id, o.origen, o.h),'sha256'),'hex')
    into v_n, v_h from ef_ds.m1_obs o where o.dataset_id = d;
  update ef_ds.dataset set filas = v_n, huella = v_h,
    instante_desde = (select min(origen) from ef_ds.m1_obs where dataset_id = d),
    instante_hasta = (select max(origen) from ef_ds.m1_obs where dataset_id = d) where dataset_id = d;
  return d; end $$;
