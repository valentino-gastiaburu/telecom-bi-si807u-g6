-- PC4 · 23 reproducción del paquete en un entorno limpio y prueba con sesiones separadas (2026-12-06)
-- Paso 0: generar e instalar el paquete con otro prefijo de esquemas:
--   python3 reproducir.py --prefijo p4v --salida instalar_p4v.sql   (scripts 01 a 05, 07 y 08)
--   ejecutar instalar_p4v.sql en el editor SQL (o con psql). Crea p4v_in, p4v_cand, p4v_core y p4v_bi desde tel_trusted.
-- Cada bloque de abajo se ejecuta como una llamada separada (una conexión distinta por bloque).

-- Bitácora de sesiones (identificador de proceso y de transacción de cada paso)
create table p4v_core.traza_sesion(id bigserial primary key, prueba text, sesion text, paso text,
  pid int default pg_backend_pid(), txid bigint default txid_current_if_assigned(), t timestamptz default clock_timestamp(), detalle jsonb);

-- Bloque 1: los dos equipos preparan y validan sobre la misma base C0
select p4v_core.preparar('L1-i1','OP-L1','L1',0,1), p4v_core.preparar('L2-i1','OP-L2','L2',0,1);
select p4v_core.validar('L1-i1'), p4v_core.validar('L2-i1');

-- Bloque 2, sesión A: publica L1 y mantiene la transacción abierta 8 s antes de confirmarla
begin;
insert into p4v_core.traza_sesion(prueba, sesion, paso) values ('T2','A (equipo L1)','inicia publicación de L1-i1');
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T2','A (equipo L1)','publicar devuelve (bloqueo tomado, sin commit)', p4v_core.ejecutar('OP-L1','L1-i1');
select pg_sleep(8);
insert into p4v_core.traza_sesion(prueba, sesion, paso) values ('T2','A (equipo L1)','commit');
commit;

-- Bloque 3, sesión B: intenta publicar L2 preparado sobre C0
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) values ('T2','B (equipo L2)','pide publicar L2-i1 (base C0)', jsonb_build_object('corte_publicado_visto', (select corte_n from p4v_core.publicado)));
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T2','B (equipo L2)','respuesta', p4v_core.ejecutar('OP-L2','L2-i1');   -- BASE_OBSOLETA

-- Bloque 4, sesión B: reproceso sobre C1
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T2','B (equipo L2)','reprocesa L2 sobre C1 (intento 2)', p4v_core.preparar('L2-i2','OP-L2','L2',1,2);
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T2','B (equipo L2)','valida L2-i2', p4v_core.validar('L2-i2');

-- Bloque 5, sesión R: lector con corte fijado en C1 (identificador de corte en cada objeto de consumo)
select p4v_bi.fijar_corte('C1');
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle)
select 'T3','R (lector)','lectura 1 con corte fijado C1', jsonb_build_object(
 'puntero_publicado', (select corte_n from p4v_core.publicado), 'v_corte_visible', (select corte_id from p4v_bi.v_corte_visible),
 'v_kpi_cortes', (select string_agg(distinct corte_id, ',') from p4v_bi.v_kpi), 'v_detalle_cortes', (select string_agg(distinct corte_id, ',') from p4v_bi.v_detalle),
 'ingresos', (select sum(ingresos) from p4v_bi.v_kpi), 'reclamos', (select sum(reclamos) from p4v_bi.v_kpi),
 'filas_detalle', (select count(*) from p4v_bi.v_detalle), 'ingresos_detalle', (select sum(monto) from p4v_bi.v_detalle));

-- Bloque 6, sesión P: publica L2-i2 y pierde la confirmación
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T3','P (publicador L2)','publica L2-i2 y pierde la confirmación', p4v_core.ejecutar('OP-L2','L2-i2', true);

-- Bloque 7, sesión R: segunda lectura con corte fijado y lectura sin fijar (mismo bloque de consultas que el bloque 5)

-- Bloque 8, sesión P2: reintento con el mismo identificador (conteos antes y después)
insert into p4v_core.traza_sesion(prueba, sesion, paso, detalle) select 'T3','P2 (reintento)','reintento con el mismo op_id', p4v_core.ejecutar('OP-L2','L2-i2');   -- RECUPERADO y CONFIRMADO

-- Bloque 9: reenvío de L1, L3 inválido y LX
select p4v_core.preparar('L1-i2','OP-L1','L1',2,2); select p4v_core.validar('L1-i2'); select p4v_core.ejecutar('OP-L1','L1-i2');   -- REENVIO_IDENTICO
select p4v_core.preparar('L3-i1','OP-L3','L3',2,1); select p4v_core.validar('L3-i1'); select p4v_core.ejecutar('OP-L3','L3-i1');   -- BLOQUEADO, NO_PUBLICADO
select p4v_core.preparar('LX-i0','OP-L1','LX',2,1);                                                                             -- RECHAZADO (OP_ID_REUTILIZADO)
select p4v_core.preparar('LX-i1','OP-LX','LX',2,1); select p4v_core.validar('LX-i1');                                           -- BLOQUEADO (unicidad)

-- Bloque 10: comparación con el entorno original (esperado: 0 filas solo en un lado para cada objeto)
select 'fact_fact' obj, (select count(*) from (select * from p4_core.fact_fact except select * from p4v_core.fact_fact) a) solo_original,
       (select count(*) from (select * from p4v_core.fact_fact except select * from p4_core.fact_fact) b) solo_reproduccion
union all select 'fact_inter', (select count(*) from (select * from p4_core.fact_inter except select * from p4v_core.fact_inter) a), (select count(*) from (select * from p4v_core.fact_inter except select * from p4_core.fact_inter) b)
union all select 'sede_version', (select count(*) from (select * from p4_core.sede_version except select * from p4v_core.sede_version) a), (select count(*) from (select * from p4v_core.sede_version except select * from p4_core.sede_version) b)
union all select 'snap_kpi', (select count(*) from (select * from p4_bi.snap_kpi except select * from p4v_bi.snap_kpi) a), (select count(*) from (select * from p4v_bi.snap_kpi except select * from p4_bi.snap_kpi) b)
union all select 'snap_detalle', (select count(*) from (select * from p4_bi.snap_detalle except select * from p4v_bi.snap_detalle) a), (select count(*) from (select * from p4v_bi.snap_detalle except select * from p4_bi.snap_detalle) b)
union all select 'bitacora', (select count(*) from (select log_id, op_id, cand_id, corte_base, corte_publicado, estado, causa from p4_core.operacion_log except select log_id, op_id, cand_id, corte_base, corte_publicado, estado, causa from p4v_core.operacion_log) a),
                             (select count(*) from (select log_id, op_id, cand_id, corte_base, corte_publicado, estado, causa from p4v_core.operacion_log except select log_id, op_id, cand_id, corte_base, corte_publicado, estado, causa from p4_core.operacion_log) b)
union all select 'puente C1-C2', (select count(*) from (select * from p4_core.puente(1,2) except select * from p4v_core.puente(1,2)) a), (select count(*) from (select * from p4v_core.puente(1,2) except select * from p4_core.puente(1,2)) b);

-- Limpieza del entorno de verificación (cuando ya no se necesite):
-- drop schema p4v_bi, p4v_core, p4v_cand, p4v_in cascade;
