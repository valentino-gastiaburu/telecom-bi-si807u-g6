-- P9 (procedimiento): dos publicadores simultáneos. Resultado esperado: un solo corte visible y una carga rechazada por ocupación.
-- Abrir DOS pestañas del editor SQL de la consola de Supabase, del mismo proyecto.
-- PESTAÑA A (ejecutar primero; mantiene el candado 25 s):
select tel_ctl.probar_bloqueo(25);
-- PESTAÑA B (ejecutar de inmediato, mientras A sigue corriendo):
select tel_ctl.cargar_lote('L3',1);
--   Esperado en B: {"estado":"PUBLICADOR_OCUPADO", ... "corte_publicado":"C3"}
-- Verificación después (en cualquier pestaña):
select * from tel_ctl.bloqueo_log order by id desc limit 5;                 -- aparece el intento rechazado
select c.corte_id from tel_ctl.publicado p join tel_ctl.corte c using(corte_n); -- un solo corte visible: C3
select count(*) from tel_ctl.corte where estado='PUBLICADO' and corte_n=(select corte_n from tel_ctl.publicado); -- 1
