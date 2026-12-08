# Guion de la demostración (≤ 10 minutos)
Preparar antes: pestaña 1 con el tablero (perfil supervisor), pestaña 2 con el tablero (perfil restringido), pestaña 3 con el editor SQL de Supabase con `sql/20` abierto. Ocultar credenciales y la contraseña de los roles. Corte visible inicial en C0 solo si se repite la secuencia en un proyecto limpio; si no, mostrar la bitácora ya ejecutada.

| Min | Qué se muestra | Qué se dice (idea central) |
|---|---|---|
| 0:00–0:45 | Diagrama (Figura 1) y el proyecto en la consola | Todo corre en Supabase; esquemas `p4_*` aíslan la práctica; C0 viene del corte C3 de la PC3 |
| 0:45–2:30 | **Publicación concurrente.** `p4_cand.cand` y `operacion_log`: L1 y L2 preparados sobre C0; publicar L1 → C1; L2 → BASE_OBSOLETA | Un solo punto de publicación con bloqueo de fila y verificación del corte base |
| 2:30–4:00 | **Recuperación.** Reproceso de L2 sobre C1 (intento 2); interrupción tras publicar C2; reintento → RECUPERADO; reenvío de L1 → REENVIO_IDENTICO; L3 → BLOQUEADO | El registro durable `pub_registro` evita una segunda publicación; el mismo ID con otra huella se rechaza |
| 4:00–5:00 | **Lector protegido.** Fijar corte C1, publicar C2, volver a leer: mismas cifras; sesión nueva lee C2 | Ambas lecturas usan hechos y catálogo del mismo corte |
| 5:00–6:30 | **Reconstrucción histórica.** Factura F0000000008202609 en C0, C1, C2 (114,13; 164,13; 204,13) y su segmento (NORTE, NORTE, CENTRO); factura de control de Piura estable | Dos ejes de tiempo: la rectificación de S05 no altera lo que se leyó en C0 y C1 |
| 6:30–8:00 | **Puente de variación.** En el tablero, puente C1 a C2 por segmento: B − A = +40,00, C − B = ∓209 775,08, total cero; navegar de período a detalle con el corte fijo | La baja de Norte es reclasificación, no pérdida comercial |
| 8:00–9:15 | **Prueba de acceso.** Perfil restringido (solo SEG-NORTE): totales, detalle y exportación; solicitar SEG-CENTRO → vacío; supervisor ve ambos | La restricción está en la base y usa el identificador estable del segmento |
| 9:15–10:00 | Rendimiento y cierre: directa 5 195 ms frente a optimizada 0,5 ms en el puente; equivalencia 6 de 6; metas incumplidas declaradas | Dos hallazgos y la decisión de cada uno |

Consejos: practicar con cronómetro; si una consulta tarda (la directa del puente tarda unos 5 s), mostrar el resultado ya medido en `p4_perf.medicion`.
