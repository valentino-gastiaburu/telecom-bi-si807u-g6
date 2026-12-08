-- PC4 · 06 cálculo independiente (migración p4_calculo_independiente). Valores esperados generados desde las entradas controladas.
create table p4_in.esperado(corte_hechos int not null, corte_catalogo int not null, mes date not null, segmento_id text not null, ingresos numeric not null, reclamos int not null, generado timestamptz not null default clock_timestamp(), primary key (corte_hechos, corte_catalogo, mes, segmento_id));

-- Parte de las filas de C0 y de las entradas controladas; aplica reglas escritas a mano (sin intervalos de vigencia ni funciones de consumo)
create function p4_in.regla_segmento(p_sede text, p_fecha date, p_cat int) returns text language sql immutable as $$
  select case
    when p_sede = 'S05' and p_cat >= 2 and p_fecha >= date '2026-09-01' then 'SEG-CENTRO'
    when p_sede in ('S04','S05') then 'SEG-NORTE'
    else 'SEG-CENTRO' end $$;

create function p4_in.calcular_esperado(p_hechos int, p_cat int) returns void language plpgsql as $$
declare l text; lotes text[] := array['L1','L2'];
begin
  create temp table if not exists tf(factura_id text primary key, version int, cliente_id text, mes date, monto numeric) on commit drop;
  create temp table if not exists te(evento_id text primary key, version int, cliente_id text, fecha_evento date, tipo text) on commit drop;
  truncate tf; truncate te;
  insert into tf select factura_id, version, cliente_id, mes, monto from p4_core.fact_fact where conocido_desde = 0;
  insert into te select evento_id, version, cliente_id, fecha_evento, tipo from p4_core.fact_inter where conocido_desde = 0;
  for i in 1..p_hechos loop
    l := lotes[i];
    update tf set version = e.version, monto = e.monto from p4_in.in_fact e where e.lote = l and e.factura_id = tf.factura_id and e.version > tf.version;
    insert into tf select e.factura_id, e.version, e.cliente_id, e.mes, e.monto from p4_in.in_fact e where e.lote = l and not exists (select 1 from tf t where t.factura_id = e.factura_id);
    insert into te select e.evento_id, e.version, e.cliente_id, e.fecha_evento, e.tipo from p4_in.in_inter e where e.lote = l and not exists (select 1 from te t where t.evento_id = e.evento_id);
  end loop;
  insert into p4_in.esperado(corte_hechos, corte_catalogo, mes, segmento_id, ingresos, reclamos)
  select p_hechos, p_cat, m.mes, m.seg, coalesce(a.ing,0), coalesce(b.rec,0)
  from (select distinct mes, seg from (
          select t.mes, p4_in.regla_segmento(c.sede_id, t.mes, p_cat) seg from tf t join p4_core.cliente c using (cliente_id)
          union select date_trunc('month', e.fecha_evento)::date, p4_in.regla_segmento(c.sede_id, e.fecha_evento, p_cat) from te e join p4_core.cliente c using (cliente_id) where e.tipo='reclamo') u) m
  left join (select t.mes, p4_in.regla_segmento(c.sede_id, t.mes, p_cat) seg, sum(t.monto) ing from tf t join p4_core.cliente c using (cliente_id) group by 1,2) a on a.mes = m.mes and a.seg = m.seg
  left join (select date_trunc('month', e.fecha_evento)::date mes, p4_in.regla_segmento(c.sede_id, e.fecha_evento, p_cat) seg, count(*) rec from te e join p4_core.cliente c using (cliente_id) where e.tipo='reclamo' group by 1,2) b on b.mes = m.mes and b.seg = m.seg;
end $$;

-- Ejecutar ANTES de publicar L1 y L2 (los valores esperados se documentan antes de la secuencia)
select p4_in.calcular_esperado(0,0);
select p4_in.calcular_esperado(1,1);
select p4_in.calcular_esperado(2,1);
select p4_in.calcular_esperado(2,2);
