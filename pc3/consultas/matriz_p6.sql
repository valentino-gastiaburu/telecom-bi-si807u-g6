-- Matriz de conciliación K1/K2 del corte C3: resumen y detalle
select count(*) filas, count(*) filter (where coincide) coinciden, max(dif_k1_max) dif_k1_max, max(dif_k2_max) dif_k2_max,
       count(*) filter (where incluye_tablero) filas_con_tablero from tel_ctl.matriz_p6;
select mes, region, k1_independiente, k1_sql, k1_vista, k1_tablero, k2_independiente, k2_sql, k2_vista, k2_tablero, filtros_tablero
from tel_ctl.matriz_p6 order by mes, region;
