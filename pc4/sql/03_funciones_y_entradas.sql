-- PC4 · 03 entradas controladas y funciones de lectura (migración p4_funciones_lectura_y_entradas)
alter table p4_cand.cand drop constraint if exists cand_op_id_key;

-- Entradas controladas (escenario del Anexo A, definido antes de ejecutar)
create table p4_in.in_fact(lote text not null, factura_id text not null, version int not null, cliente_id text, mes date, fecha_emision date, monto numeric(12,2), motivo text not null);
create table p4_in.in_inter(lote text not null, evento_id text not null, version int not null, cliente_id text, fecha_evento date, tipo text, motivo text not null);
create table p4_in.in_sede(lote text not null, sede_id text not null, region text not null, segmento_id text not null, vig_desde date not null, vig_hasta date, motivo text not null);

insert into p4_in.in_fact values
 ('L1','F0000000008202609',2,'CUST0000000008','2026-09-01','2026-09-05',164.13,'L1: actualización válida de la clave compartida (+50,00 sobre 114,13)'),
 ('L1','P4-F-0001',1,'CUST0000000002','2026-10-01','2026-10-03',120.00,'L1: alta válida de factura en la sede Piura (Norte)'),
 ('L2','F0000000008202609',3,'CUST0000000008','2026-09-01','2026-09-05',204.13,'L2: versión posterior de la clave compartida (+90,00 sobre 114,13)'),
 ('LX','F0000000008202609',2,'CUST0000000008','2026-09-01','2026-09-05',999.99,'LX: misma clave y versión que L1 con contenido distinto (conflicto)');
insert into p4_in.in_inter values
 ('L2','P4-E-0001',1,'CUST0000000008','2026-10-12','reclamo','L2: alta válida de un reclamo en el otro hecho (cliente de Trujillo)');
insert into p4_in.in_sede values
 ('L2','S05','Norte','SEG-NORTE','2020-01-01','2026-09-01','L2: rectificación retroactiva: Trujillo pertenece a Centro desde el 2026-09-01'),
 ('L2','S05','Centro','SEG-CENTRO','2026-09-01',null,'L2: rectificación retroactiva: Trujillo pertenece a Centro desde el 2026-09-01'),
 ('L3','S10','Centro','SEG-CENTRO','2020-01-01',null,'L3: vigencia original de Huancayo'),
 ('L3','S10','Centro','SEG-CENTRO','2026-10-01',null,'L3: vigencia que se solapa con la anterior (lote inválido)');

-- Lectura por corte (eje de conocimiento)
create function p4_core.hechos_f(n int) returns setof p4_core.fact_fact language sql stable as $$
  select distinct on (factura_id) * from p4_core.fact_fact where conocido_desde <= n order by factura_id, version desc $$;
create function p4_core.hechos_i(n int) returns setof p4_core.fact_inter language sql stable as $$
  select distinct on (evento_id) * from p4_core.fact_inter where conocido_desde <= n order by evento_id, version desc $$;
create function p4_core.cat_en(n int) returns setof p4_core.sede_version language sql stable as $$
  select * from p4_core.sede_version where conocido_desde <= n and (conocido_hasta is null or n < conocido_hasta) $$;

-- Escenario por hechos conocidos en p_hechos y catálogo conocido en p_cat (eje de negocio dentro del catálogo)
create function p4_core.agg(p_hechos int, p_cat int)
returns table(mes date, segmento_id text, ingresos numeric, reclamos int, clientes int) language sql stable as $$
  with f as (
    select h.mes, s.segmento_id, h.monto, h.cliente_id
    from p4_core.hechos_f(p_hechos) h
    join p4_core.cliente c using (cliente_id)
    join p4_core.cat_en(p_cat) s on s.sede_id = c.sede_id and h.mes >= s.vig_desde and (s.vig_hasta is null or h.mes < s.vig_hasta)),
  fa as (select f.mes, f.segmento_id, sum(f.monto) ingresos, count(distinct f.cliente_id) clientes from f group by 1,2),
  i as (
    select date_trunc('month', e.fecha_evento)::date mes, s.segmento_id, count(*) reclamos
    from p4_core.hechos_i(p_hechos) e
    join p4_core.cliente c using (cliente_id)
    join p4_core.cat_en(p_cat) s on s.sede_id = c.sede_id and e.fecha_evento >= s.vig_desde and (s.vig_hasta is null or e.fecha_evento < s.vig_hasta)
    where e.tipo = 'reclamo' group by 1,2)
  select coalesce(fa.mes, i.mes), coalesce(fa.segmento_id, i.segmento_id),
         coalesce(fa.ingresos,0), coalesce(i.reclamos,0)::int, coalesce(fa.clientes,0)::int
  from fa full join i on fa.mes = i.mes and fa.segmento_id = i.segmento_id $$;

-- Detalle por corte (hechos y catálogo conocidos en n)
create function p4_core.detalle_en(n int)
returns table(factura_id text, version int, cliente_id text, mes date, segmento_id text, monto numeric) language sql stable as $$
  select h.factura_id, h.version, h.cliente_id, h.mes, s.segmento_id, h.monto
  from p4_core.hechos_f(n) h join p4_core.cliente c using (cliente_id)
  join p4_core.cat_en(n) s on s.sede_id = c.sede_id and h.mes >= s.vig_desde and (s.vig_hasta is null or h.mes < s.vig_hasta) $$;
