-- PC4 · 02 línea base C0 (migración p4_c0_desde_pc3). Prerrequisito: esquema tel_trusted de la PC3 con corte C3 publicado.
-- C0 = subconjunto trazable del último corte válido de la PC3 (C3 = corte_n 4 en tel_ctl.corte, publicado 2026-11-23 03:56:38 UTC)
-- Parámetros: corte de la PC3 (corte_n <= 4), sedes S04, S05, S10; meses ago-oct 2026
insert into p4_core.cliente select cliente_id, sede_id from tel_trusted.cliente where sede_id in ('S04','S05','S10');

insert into p4_core.sede_version(sede_id, region, segmento_id, vig_desde, vig_hasta, conocido_desde)
select sede_id, region, case region when 'Norte' then 'SEG-NORTE' else 'SEG-CENTRO' end, vigente_desde, null, 0
from tel_trusted.sede_hist where sede_id in ('S04','S05','S10') and vigente_hasta is null;

insert into p4_core.fact_fact(factura_id, version, cliente_id, mes, fecha_emision, monto, huella_fila, conocido_desde, op_id)
select f.factura_id, f.version, f.cliente_id, f.mes_facturacion, f.fecha_emision, f.monto,
       md5(concat_ws('|', f.cliente_id, f.mes_facturacion, f.monto)), 0, 'OP-C0'
from (select distinct on (factura_id) * from tel_trusted.facturacion_v where corte_n <= 4 order by factura_id, version desc) f
join p4_core.cliente c using (cliente_id)
where f.mes_facturacion between '2026-08-01' and '2026-10-01';

insert into p4_core.fact_inter(evento_id, version, cliente_id, fecha_evento, tipo, huella_fila, conocido_desde, op_id)
select i.evento_id, i.version, i.cliente_id, i.fecha_evento, i.tipo,
       md5(concat_ws('|', i.cliente_id, i.fecha_evento, i.tipo)), 0, 'OP-C0'
from (select distinct on (evento_id) * from tel_trusted.interaccion_v where corte_n <= 4 order by evento_id, version desc) i
join p4_core.cliente c using (cliente_id)
where i.fecha_evento between '2026-08-01' and '2026-10-31';

insert into p4_core.corte(corte_n, corte_id, base_n, op_id, huella, lotes)
values (0, 'C0', null, 'OP-C0', md5('C0:derivado de PC3 C3'), array['L0']);
insert into p4_core.publicado values (1, 0);
insert into p4_core.operacion_log(op_id, huella, lote, corte_base, corte_publicado, intento, fin, estado, causa)
values ('OP-C0', md5('C0:derivado de PC3 C3'), 'L0', null, 0, 1, clock_timestamp(), 'CONFIRMADO', 'C0 derivado del corte C3 de la PC3 (sedes S04, S05, S10; ago-oct 2026)');
