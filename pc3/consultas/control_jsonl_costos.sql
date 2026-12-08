-- Control JSON Lines frente a la base, consumo de recursos y escenarios de costos
select archivo, lineas_jsonl, filas_raw, dif_filas, lineas_con_error, contenido_igual from tel_ctl.v_control_jsonl order by es_prueba_errores, lote, intento;
select round(disco_mb) disco_mb, uso_free_pct, semaforo from tel_ctl.v_consumo_recursos;
select escenario, filas_por_mes, disco_mb_final, plan_requerido, egreso_gb_mes, costo_total_usd_mes from tel_ctl.escenario_costos order by factor_volumen;
