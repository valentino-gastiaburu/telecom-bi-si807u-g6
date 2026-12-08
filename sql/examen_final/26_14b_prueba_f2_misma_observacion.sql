
create or replace function ef_ds.predictor_conocido(p_cliente text, p_t timestamp, p_k timestamp, p_campo text) returns numeric language sql stable as $$
  select case p_campo
    when 'sin_factura_mes_anterior' then
      (not exists (select 1 from ef_ds.fact_fact_disp f where f.cliente_id = p_cliente and f.disponible <= p_k
                   and f.mes = (date_trunc('month', p_t) - interval '1 month')::date))::int
    when 'reclamos_abiertos_mes' then
      (select count(*) from (select distinct on (evento_id) * from ef_ds.fact_inter_disp i
         where i.cliente_id = p_cliente and i.disponible <= p_k and i.tipo = 'reclamo'
           and i.fecha_evento >= (date_trunc('month', p_t) - interval '1 month')::date and i.fecha_evento < date_trunc('month', p_t)::date
         order by evento_id, version desc) z
       where not coalesce(z.fecha_resolucion < p_k::date, false))
  end::numeric $$;
comment on function ef_ds.predictor_conocido is 'Recalcula un predictor de la observación (cliente, instante t) con lo conocido hasta k; k = t da el valor correcto.';

create or replace function ef_ctl.prueba_f2_v2() returns table(caso text, observacion text, conocido_al timestamp, valor numeric, valor_en_conjunto numeric, lectura text)
language sql stable as $$
  select 'M2 · sin_factura_mes_anterior · factura F0000000011202607 (julio, 51,72) cargada tarde en L1', 'CUST0000000011 @ 2026-08-05', k,
         ef_ds.predictor_conocido('CUST0000000011', timestamp '2026-08-05 06:00', k, 'sin_factura_mes_anterior'),
         (select sin_factura_m1::int from ef_ds.m2_obs where dataset_id = 'DS-M2-v2-C4' and cliente_id = 'CUST0000000011' and instante = '2026-08-05 06:00'),
         case when k = timestamp '2026-08-05 06:00' then 'Conocido en el instante: sin factura de julio (se conserva)' else 'Con lo cargado el 2026-09-05 la factura existiría: se excluye de la observación anterior' end
  from unnest(array[timestamp '2026-08-05 06:00', timestamp '2026-09-05 06:00']) k
  union all
  select 'M2 · reclamos_abiertos_mes · reclamo E00011449 (2026-07-02), resolución del 2026-07-03 cargada en L1', 'CUST0000004589 @ 2026-08-05', k,
         ef_ds.predictor_conocido('CUST0000004589', timestamp '2026-08-05 06:00', k, 'reclamos_abiertos_mes'),
         (select reclamos_abiertos from ef_ds.m2_obs where dataset_id = 'DS-M2-v2-C4' and cliente_id = 'CUST0000004589' and instante = '2026-08-05 06:00'),
         case when k = timestamp '2026-08-05 06:00' then 'Conocido en el instante: reclamo abierto (se conserva)' else 'Con lo cargado el 2026-09-05 figuraría resuelto: se excluye de la observación anterior' end
  from unnest(array[timestamp '2026-08-05 06:00', timestamp '2026-09-05 06:00']) k
  union all
  select 'M1 · historia de ingresos · S05 junio 2026', 'S05 @ origen 2026-08-05', v.origen, round(v.ingreso, 2),
         (select round(ingreso, 2) from ef_ds.m1_vintage where dataset_id = 'DS-M1-v1-C4' and sede_id = 'S05' and mes = '2026-06-01' and origen = '2026-08-05 06:00'),
         case when v.origen = timestamp '2026-08-05 06:00' then 'Valor que usa el ajuste del origen 2026-08-05' else 'Revisión posterior: no entra en el ajuste del origen 2026-08-05' end
  from ef_ds.m1_vintage v where v.dataset_id = 'DS-M1-v1-C4' and v.sede_id = 'S05' and v.mes = '2026-06-01' and v.origen in ('2026-08-05 06:00', '2026-11-05 06:00')
  order by 1, 3 $$;
