
insert into ef_ctl.protocolo(tarea, metrica_principal, criterio_aceptacion, segmento_critico, decision, usuario, momento, restricciones, huella)
select tarea, mp, ca, sc, de, us, mo, re, encode(extensions.digest(concat_ws('|',tarea,mp,ca,sc,de,us,mo,re),'sha256'),'hex') from (values
('M1',
 'MAE en soles por horizonte (h = 1, 2 y 3 meses) del ingreso mensual por sede medido al primer cierre del mes objetivo; secundarias: MAPE y RMSE.',
 'M1 se usa si, en la prueba reservada (orígenes 2026-08-05 a 2026-10-05), su MAE es menor que el de la mejor referencia (persistencia o estacional) en cada horizonte con etiqueta madura y, en el segmento crítico, no supera al de la mejor referencia. Si no, queda experimental y el tablero muestra la referencia.',
 'SEG-NORTE',
 'D3 · Ajustar precio u oferta de planes (K1, K3, K4)',
 'Gerente Comercial',
 'Día 5 de cada mes, tras la carga y publicación del cierre del mes anterior; horizonte de 1 a 3 meses.',
 'Disponibilidad: solo datos con fecha disponible menor o igual al origen. Acceso: supervisor todas las regiones, perfil restringido solo su segmento. Costo: 0 USD (cómputo dentro de Postgres del plan gratuito). Frecuencia: mensual.'),
('M2',
 'Captura (recall) de bajas dentro de la lista de contacto cuando se contacta al 15 % de los clientes activos elegibles del mes (capacidad del equipo de retención); umbral de puntaje fijado en validación. Secundarias: precisión, lift y matriz de confusión.',
 'M2 se usa si, en la prueba reservada (instantes 2026-07-05 a 2026-09-05), su captura supera a la de la regla operativa (contrato mes a mes, priorizando menor antigüedad) en al menos 5 puntos porcentuales con el mismo volumen de contacto y no es menor en el segmento crítico. Si no, queda experimental y se mantiene la regla.',
 'SEG-LIMA',
 'D1 · Priorizar la campaña de retención del mes (K6 churn mensual)',
 'Jefe de Retención',
 'Día 5 de cada mes, tras la carga del cierre; la lista se trabaja durante el mes del instante.',
 'Costo del error: una baja no contactada pierde cerca de 12 meses de ARPU (unos 950 soles) y un contacto innecesario cuesta la oferta (unos 30 soles), por eso se prioriza la captura dentro de la capacidad. Disponibilidad: predictores con fecha disponible menor o igual al instante. Acceso: perfiles por segmento heredados de la PC4. Costo de cómputo: 0 USD. Frecuencia: mensual.')
) v(tarea, mp, ca, sc, de, us, mo, re);
