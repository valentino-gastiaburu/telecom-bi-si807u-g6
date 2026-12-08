-- PC4 · 21 consultas de aceptación (T1 a T8). Solo lectura.
-- T1 · Historia: la clave compartida y el registro de control en cada corte
select n as corte, d.factura_id, d.version, d.monto, d.segmento_id
from generate_series(0,2) n, lateral p4_core.detalle_en(n) d
where d.factura_id in ('F0000000008202609','F0000000003202609') order by 2,1;

-- T2/T3/T4 · Bitácora, registro durable y estado de candidatos
select * from p4_core.operacion_log order by log_id;
select * from p4_core.pub_registro order by corte_n;
select cand_id, op_id, lote, base_n, intento, estado, causa from p4_cand.cand order by creado;
select cand_id, regla, observado, estado from p4_core.validacion order by cand_id, val_id;

-- T5 · Conciliación: valores esperados (cálculo independiente) frente a la capa de consumo
select e.corte_hechos, e.corte_catalogo, e.mes, e.segmento_id, e.ingresos esperado, a.ingresos sql, e.ingresos - a.ingresos dif, e.reclamos esperado_rec, a.reclamos sql_rec
from p4_in.esperado e join lateral p4_core.agg(e.corte_hechos, e.corte_catalogo) a on a.mes = e.mes and a.segmento_id = e.segmento_id
order by 1,2,3,4;
-- T5 · Puente C1 a C2 (cuadra por segmento y en total)
select * from p4_core.puente(1,2) order by medida, mes, segmento_id;
select medida, sum(efecto_hechos) b_menos_a, sum(efecto_reclasificacion) c_menos_b, sum(variacion_total) c_menos_a from p4_core.puente(1,2) group by 1;

-- T6 · Acceso por perfil (requiere: grant p4_supervisor, p4_restringido to postgres;)
select * from p4_core.prueba_acceso();

-- T7 · Metas, medición y equivalencia
select * from p4_perf.meta order by meta_id;
select consulta, perfil, estrategia, count(*) reps, round(percentile_cont(0.5) within group (order by ms)::numeric,1) mediana_ms, round(max(ms),1) max_ms
from p4_perf.medicion where rep > 0 group by 1,2,3 order by 1,2,3;
select * from p4_perf.refresco order by ref_id;
select * from p4_perf.equivalencia();

-- T8 · Disponibilidad temporal al instante de publicación de C1
select cliente_id, monto_mes, factura_id, version_usada, corte_monto, correccion_posterior_excluida, segmento_conocido, corte_catalogo, y_reclamo_mes_siguiente
from p4_core.historico_pred((select publicado_en from p4_core.corte where corte_id='C1'))
where cliente_id in ('CUST0000000003','CUST0000000008');
select * from p4_core.dd_campo;
