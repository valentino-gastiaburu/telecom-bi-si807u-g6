-- PC4 · 20 guion de fallos y secuencia de validación (Anexo A). Ejecutar con 01..09 aplicados y 06 (valores esperados) ya generado.
-- Cada bloque indica el estado esperado. Ejecutar de a una sentencia por vez para conservar el orden de la bitácora.

-- 1) Candidatos L1 y L2 sobre C0 (se solapan)
select p4_core.preparar('L1-i1','OP-L1','L1',0,1);   -- PREPARADO
select p4_core.preparar('L2-i1','OP-L2','L2',0,1);   -- PREPARADO
select p4_core.validar('L1-i1');                     -- VALIDADO
select p4_core.validar('L2-i1');                     -- VALIDADO

-- 2) Publicar L1 -> C1; L2 detecta base obsoleta
select p4_core.ejecutar('OP-L1','L1-i1');            -- PUBLICADO C1 + CONFIRMADO
select p4_core.ejecutar('OP-L2','L2-i1');            -- BASE_OBSOLETA (base C0, publicado C1)

-- 3) Reproceso de L2 sobre C1 (intento 2); lector con corte fijado en C1; interrupción tras publicar C2
select p4_core.preparar('L2-i2','OP-L2','L2',1,2);   -- PREPARADO
select p4_core.validar('L2-i2');                     -- VALIDADO
select * from p4_core.prueba_lector('C1','OP-L2','L2-i2', true);  -- publica C2 y pierde la confirmación; el lector sigue en C1

-- 4) Reintento con el mismo ID de operación: recupera, no crea otro corte
select p4_core.ejecutar('OP-L2','L2-i2');            -- RECUPERADO + CONFIRMADO (C2)

-- 5) Reenvío de L1 (conserva C1 como corte publicado y C2 como visible)
select p4_core.preparar('L1-i2','OP-L1','L1',2,2);
select p4_core.validar('L1-i2');
select p4_core.ejecutar('OP-L1','L1-i2');            -- REENVIO_IDENTICO

-- 6) L3 inválido (vigencias solapadas): se bloquea y C2 sigue visible
select p4_core.preparar('L3-i1','OP-L3','L3',2,1);
select p4_core.validar('L3-i1');                     -- BLOQUEADO (vigencia)
select p4_core.ejecutar('OP-L3','L3-i1');            -- NO_PUBLICADO

-- 7) Reutilización de ID con huella distinta y conflicto de unicidad
select p4_core.preparar('LX-i0','OP-L1','LX',2,1);   -- RECHAZADO (OP_ID_REUTILIZADO)
select p4_core.preparar('LX-i1','OP-LX','LX',2,1);
select p4_core.validar('LX-i1');                     -- BLOQUEADO (unicidad)

-- 8) Estado final
select * from p4_core.corte order by corte_n;        -- C0, C1, C2
select * from p4_core.pub_registro order by corte_n; -- OP-C0, OP-L1, OP-L2 CONFIRMADO
select * from p4_core.operacion_log order by log_id; -- 23 entradas
