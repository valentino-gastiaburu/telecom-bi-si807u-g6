
-- Regla de disponibilidad (tiempo de negocio, America/Lima, timestamp local)
create or replace function ef_ds.disp(p_lote text, p_carga timestamp, p_fecha date) returns timestamp
language sql immutable as $$
  select case when p_lote = 'L0'
              then least((date_trunc('month', p_fecha) + interval '1 month 4 days 6 hours')::timestamp, p_carga)
              else p_carga end $$;
comment on function ef_ds.disp is 'L0 (extracto histórico): disponible al cierre mensual (día 5 del mes siguiente, 06:00). L1-L3: fecha_carga del lote.';

create or replace function ef_ds.cierre(p_mes date) returns timestamp language sql immutable as $$
  select (date_trunc('month', p_mes) + interval '1 month 4 days 6 hours')::timestamp $$;
comment on function ef_ds.cierre is 'Instante de cierre del mes: día 5 del mes siguiente a las 06:00 (carga mensual).';

create or replace view ef_ds.fact_fact_disp as
  select factura_id, version, cliente_id, mes_facturacion as mes, monto, lote, corte_n, fecha_carga,
         ef_ds.disp(lote, fecha_carga, mes_facturacion) as disponible
  from tel_trusted.facturacion_v;
create or replace view ef_ds.fact_inter_disp as
  select evento_id, version, cliente_id, fecha_evento, tipo, resuelto, fecha_resolucion, lote, corte_n, fecha_carga,
         ef_ds.disp(lote, fecha_carga, fecha_evento) as disponible
  from tel_trusted.interaccion_v;

-- Versión vigente de cada factura según lo conocido en el instante t
create or replace function ef_ds.facturas_en(t timestamp)
returns table(factura_id text, version int, cliente_id text, mes date, monto numeric, disponible timestamp)
language sql stable as $$
  select distinct on (factura_id) factura_id, version, cliente_id, mes, monto, disponible
  from ef_ds.fact_fact_disp where disponible <= t order by factura_id, version desc $$;
create or replace function ef_ds.interacciones_en(t timestamp)
returns table(evento_id text, version int, cliente_id text, fecha_evento date, tipo text, fecha_resolucion date, disponible timestamp)
language sql stable as $$
  select distinct on (evento_id) evento_id, version, cliente_id, fecha_evento, tipo, fecha_resolucion, disponible
  from ef_ds.fact_inter_disp where disponible <= t order by evento_id, version desc $$;

-- Región (segmento) de una sede en una fecha de negocio (SCD2 heredado de la PC3)
create or replace function ef_ds.segmento_de(p_sede text, p_fecha date) returns text language sql stable as $$
  select g.segmento_id from tel_trusted.sede_hist s join ef_ctl.segmento g on g.region = s.region
  where s.sede_id = p_sede and p_fecha >= s.vigente_desde and (p_fecha < s.vigente_hasta or s.vigente_hasta is null) $$;
