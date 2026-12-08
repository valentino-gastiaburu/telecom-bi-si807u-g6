
create or replace function ef_ctl.prueba_f2() returns table(caso text, instantanea timestamp, clave text, version_usada int, valor text, disponible_desde timestamp, predictor_en_conjunto text, lectura text)
language sql stable as $$
  select 'Factura rectificada tarde', t, 'F0000011260202607', f.version, f.monto::text, f.disponible,
         (select 'monto_m1=' || monto_m1 || ' / monto_prev2=' || coalesce(round(monto_prev2,2)::text,'null') from ef_ds.m2_obs where dataset_id='DS-M2-v2-C4' and cliente_id='CUST0000011260' and instante=t),
         case when f.version = 1 then 'Se usa la v1 (199,00): la rectificación aún no estaba disponible' else 'Desde la carga L2 (2026-10-05) se usa la v2 (218,90)' end
  from unnest(array[timestamp '2026-08-05 06:00', timestamp '2026-09-05 06:00', timestamp '2026-10-05 06:00']) t
  cross join lateral (select * from ef_ds.facturas_en(t) x where x.factura_id = 'F0000011260202607') f
  union all
  select 'Resolución de reclamo cargada tarde', t, 'E00011449', i.version, coalesce('resuelto el ' || i.fecha_resolucion, 'sin resolución conocida'), i.disponible,
         (select 'reclamos_abiertos=' || reclamos_abiertos from ef_ds.m2_obs where dataset_id='DS-M2-v2-C4' and cliente_id='CUST0000004589' and instante=t),
         case when i.version = 1 then 'La resolución del 2026-07-03 se conoce recién el 2026-09-05; al instante cuenta como abierto' else 'Desde la carga L1 se conoce la resolución' end
  from unnest(array[timestamp '2026-08-05 06:00', timestamp '2026-09-05 06:00']) t
  cross join lateral (select * from ef_ds.interacciones_en(t) x where x.evento_id = 'E00011449') i
  union all
  select 'Ingreso mensual revisado (M1)', v.origen, 'S05 · 2026-06', null, round(v.ingreso, 2)::text, v.origen,
         case when v.origen = ef_ds.cierre(date '2026-06-01') then 'etiqueta y = valor al primer cierre' else 'revisión posterior: no cambia la etiqueta' end,
         'La etiqueta del mes es la del primer cierre; las facturas tardías se ven solo en cortes posteriores'
  from ef_ds.m1_vintage v where v.dataset_id = 'DS-M1-v1-C4' and v.sede_id = 'S05' and v.mes = '2026-06-01'
  order by 1, 2 $$;
