-- PC4 · 10 estructura de rendimiento (migración p4_rendimiento_estructura). Volumen: datos completos de la PC3 (tel_trusted).
create schema if not exists p4_perf;
create view p4_perf.fact_fact as select factura_id, version, cliente_id, mes_facturacion mes, fecha_emision, monto, null::text huella_fila, corte_n conocido_desde, lote op_id from tel_trusted.facturacion_v;
create view p4_perf.fact_inter as select evento_id, version, cliente_id, fecha_evento, tipo, null::text huella_fila, corte_n conocido_desde, lote op_id from tel_trusted.interaccion_v;
create view p4_perf.cliente as select cliente_id, sede_id from tel_trusted.cliente;
create table p4_perf.sede_version(sede_id text not null, region text not null, segmento_id text not null, vig_desde date not null, vig_hasta date, conocido_desde int not null, conocido_hasta int);
insert into p4_perf.sede_version
  select sede_id, region, case region when 'Norte' then 'SEG-NORTE' when 'Centro' then 'SEG-CENTRO' else 'SEG-'||upper(region) end, vigente_desde, vigente_hasta, 1, null from tel_trusted.sede_hist;
-- rectificación retroactiva conocida desde el último corte (C3 de la PC3 = corte 4): Trujillo pasa a Centro desde 2026-09-01
update p4_perf.sede_version set conocido_hasta = 4 where sede_id = 'S05' and vig_hasta is null;
insert into p4_perf.sede_version values ('S05','Norte','SEG-NORTE','2020-01-01','2026-09-01',4,null),('S05','Centro','SEG-CENTRO','2026-09-01',null,4,null);

create function p4_perf.hechos_f(n int) returns setof p4_perf.fact_fact language sql stable as $$
  select distinct on (factura_id) * from p4_perf.fact_fact where conocido_desde <= n order by factura_id, version desc $$;
create function p4_perf.hechos_i(n int) returns setof p4_perf.fact_inter language sql stable as $$
  select distinct on (evento_id) * from p4_perf.fact_inter where conocido_desde <= n order by evento_id, version desc $$;
create function p4_perf.cat_en(n int) returns setof p4_perf.sede_version language sql stable as $$
  select * from p4_perf.sede_version where conocido_desde <= n and (conocido_hasta is null or n < conocido_hasta) $$;
create function p4_perf.agg(p_hechos int, p_cat int)
returns table(mes date, segmento_id text, ingresos numeric, reclamos int, clientes int) language sql stable as $$
  with f as (
    select h.mes, s.segmento_id, h.monto, h.cliente_id from p4_perf.hechos_f(p_hechos) h
    join p4_perf.cliente c using (cliente_id)
    join p4_perf.cat_en(p_cat) s on s.sede_id = c.sede_id and h.mes >= s.vig_desde and (s.vig_hasta is null or h.mes < s.vig_hasta)),
  fa as (select f.mes, f.segmento_id, sum(f.monto) ingresos, count(distinct f.cliente_id) clientes from f group by 1,2),
  i as (
    select date_trunc('month', e.fecha_evento)::date mes, s.segmento_id, count(*) reclamos from p4_perf.hechos_i(p_hechos) e
    join p4_perf.cliente c using (cliente_id)
    join p4_perf.cat_en(p_cat) s on s.sede_id = c.sede_id and e.fecha_evento >= s.vig_desde and (s.vig_hasta is null or e.fecha_evento < s.vig_hasta)
    where e.tipo = 'reclamo' group by 1,2)
  select coalesce(fa.mes, i.mes), coalesce(fa.segmento_id, i.segmento_id), coalesce(fa.ingresos,0), coalesce(i.reclamos,0)::int, coalesce(fa.clientes,0)::int
  from fa full join i on fa.mes = i.mes and fa.segmento_id = i.segmento_id $$;
create function p4_perf.detalle_en(n int)
returns table(factura_id text, version int, cliente_id text, mes date, segmento_id text, monto numeric) language sql stable as $$
  select h.factura_id, h.version, h.cliente_id, h.mes, s.segmento_id, h.monto
  from p4_perf.hechos_f(n) h join p4_perf.cliente c using (cliente_id)
  join p4_perf.cat_en(n) s on s.sede_id = c.sede_id and h.mes >= s.vig_desde and (s.vig_hasta is null or h.mes < s.vig_hasta) $$;
create function p4_perf.puente_d(p_ant int, p_nue int, p_segs text[])
returns table(mes date, segmento_id text, medida text, a numeric, b numeric, c numeric) language sql stable as $$
  with a as (select * from p4_perf.agg(p_ant,p_ant)), b as (select * from p4_perf.agg(p_nue,p_ant)), c as (select * from p4_perf.agg(p_nue,p_nue)),
  k as (select mes, segmento_id from a union select mes, segmento_id from b union select mes, segmento_id from c)
  select k.mes, k.segmento_id, 'ingresos',
    coalesce((select ingresos from a where a.mes=k.mes and a.segmento_id=k.segmento_id),0), coalesce((select ingresos from b where b.mes=k.mes and b.segmento_id=k.segmento_id),0), coalesce((select ingresos from c where c.mes=k.mes and c.segmento_id=k.segmento_id),0)
  from k where k.segmento_id = any(p_segs) $$;

-- Alternativa optimizada: agregación materializada por (corte de hechos, corte de catálogo)
create table p4_perf.agg_mat(corte_hechos int not null, corte_catalogo int not null, mes date not null, segmento_id text not null, ingresos numeric not null, reclamos int not null, clientes int not null, primary key (corte_hechos, corte_catalogo, mes, segmento_id));
create function p4_perf.refrescar() returns interval language plpgsql as $$
declare t0 timestamptz := clock_timestamp(); p record; begin
  truncate p4_perf.agg_mat;
  for p in select * from (values (3,3),(4,3),(4,4)) v(h,c) loop
    insert into p4_perf.agg_mat select p.h, p.c, mes, segmento_id, ingresos, reclamos, clientes from p4_perf.agg(p.h, p.c);
  end loop;
  return clock_timestamp() - t0; end $$;
alter table p4_perf.agg_mat enable row level security;
create policy p_mat on p4_perf.agg_mat for select to p4_supervisor, p4_restringido using (segmento_id in (select a.segmento_id from p4_bi.acceso a where a.rol = current_user));
grant usage on schema p4_perf to p4_supervisor, p4_restringido;
grant select on p4_perf.agg_mat to p4_supervisor, p4_restringido;

-- Consultas representativas: total por período, puente por segmento y detalle de registros
create function p4_perf.q1_d(p_segs text[]) returns table(mes date, ingresos numeric, reclamos bigint) language sql stable as $$
  select a.mes, sum(a.ingresos), sum(a.reclamos) from p4_perf.agg(4,4) a where a.segmento_id = any(p_segs) group by a.mes order by a.mes $$;
create function p4_perf.q1_o(p_segs text[]) returns table(mes date, ingresos numeric, reclamos bigint) language sql stable as $$
  select a.mes, sum(a.ingresos), sum(a.reclamos) from p4_perf.agg_mat a where a.corte_hechos=4 and a.corte_catalogo=4 and a.segmento_id = any(p_segs) group by a.mes order by a.mes $$;
create function p4_perf.q2_d(p_segs text[]) returns table(mes date, segmento_id text, a numeric, b numeric, c numeric) language sql stable as $$
  select p.mes, p.segmento_id, p.a, p.b, p.c from p4_perf.puente_d(3,4,p_segs) p order by 1,2 $$;
create function p4_perf.q2_o(p_segs text[]) returns table(mes date, segmento_id text, a numeric, b numeric, c numeric) language sql stable as $$
  select k.mes, k.segmento_id,
    coalesce((select x.ingresos from p4_perf.agg_mat x where x.corte_hechos=3 and x.corte_catalogo=3 and x.mes=k.mes and x.segmento_id=k.segmento_id),0),
    coalesce((select x.ingresos from p4_perf.agg_mat x where x.corte_hechos=4 and x.corte_catalogo=3 and x.mes=k.mes and x.segmento_id=k.segmento_id),0),
    coalesce((select x.ingresos from p4_perf.agg_mat x where x.corte_hechos=4 and x.corte_catalogo=4 and x.mes=k.mes and x.segmento_id=k.segmento_id),0)
  from (select distinct m.mes, m.segmento_id from p4_perf.agg_mat m) k where k.segmento_id = any(p_segs) order by 1,2 $$;
create function p4_perf.q3(p_segs text[]) returns table(factura_id text, version int, cliente_id text, mes date, monto numeric) language sql stable as $$
  select d.factura_id, d.version, d.cliente_id, d.mes, d.monto from p4_perf.detalle_en(4) d where d.segmento_id = any(p_segs) and d.segmento_id = 'SEG-NORTE' and d.mes = date '2026-10-01' order by d.factura_id $$;

-- Metas y presupuesto fijados antes de medir
create table p4_perf.meta(meta_id serial primary key, indicador text not null, valor text not null, fijada timestamptz not null default clock_timestamp());
insert into p4_perf.meta(indicador, valor) values
 ('latencia mediana por consulta, total por período y puente por segmento', '<= 400 ms'),
 ('latencia mediana, detalle de registros', '<= 800 ms'),
 ('latencia máxima por combinación', '<= 2 veces la meta de la mediana'),
 ('costo adicional mensual', '0,00 USD (se mantiene el plan gratuito)'),
 ('almacenamiento de la alternativa', '<= 5 MB'),
 ('tiempo de refresco de la alternativa', '<= 30 s');
create table p4_perf.medicion(med_id bigserial primary key, estrategia text not null, consulta text not null, perfil text not null, rep int not null, orden int not null, ms numeric not null, filas bigint not null, medido timestamptz not null default clock_timestamp());
create table p4_perf.refresco(ref_id serial primary key, duracion_ms numeric not null, bytes bigint not null, filas bigint not null, medido timestamptz not null default clock_timestamp());
