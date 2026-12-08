# Paquete reproducible · SI807U · Grupo 6 (ciclo 2026-II)

Cheddi Valentino Gastiaburú Quinteros, Ronald Enrique Gomez Melchor, Manuel Adolfo Vargas Zarzosa.

Plataforma: Supabase (PostgreSQL), proyecto `bi-si807u-telecom`, región sa-east-1. Tablero: Looker Studio. Enlace: https://datastudio.google.com/reporting/38a257b6-2fc5-49bf-a55b-8d643004867c

## Contenido
- `generador/generar_dataset.py`: reconstruye el conjunto de datos anonimizado con semilla fija (SEED = 807). `kpi_esperado.py`: cálculo independiente de los KPI.
- `generador/convertir_a_jsonl.py` y `jsonl/`: fuente de interacciones en JSON Lines (5 archivos, 59 030 líneas) y verificación de ida y vuelta contra el CSV.
- `sql/`: `00_esquemas_y_tablas.sql` (esquemas, tablas, estado inicial y rol de lectura) y `30_funciones_supabase.sql` (carga por lote, controles, publicación, KPI y refresco del tablero). La secuencia del Anexo E usa esquemas ae_* con las mismas funciones.
- `control/`: cálculo independiente del Anexo E y su resultado esperado, más la bitácora de pruebas.
- `contratos/`: contratos de datos v1.0.
- `consultas/verificacion.sql`: consultas de verificación, umbrales, oportunidad y granularidad.
- `generador/verificar_jsonl.py`: valida los JSON Lines contra el contrato (13 campos, 8 obligatorios, tipos) y calcula conteo y suma de huellas; resultados en `resultados/verificacion_jsonl.csv` y `resultados/verificacion_jsonl_errores_prueba.csv` (archivo de seis líneas con defectos conocidos).
- `sql/40_correcciones_pc3.sql`: control de JSON Lines, candado de publicación y bitácora de bloqueos, matriz de conciliación de tres fuentes, consumo de recursos y escenarios de costos.
- `consultas/p9_concurrencia.sql` (dos publicadores simultáneos, para dos pestañas de la consola), `consultas/matriz_p6.sql` y `consultas/control_jsonl_costos.sql`.
- `resultados/resumen.md` y `capturas/`: resultados y evidencias.

## Pasos
1. Crear el proyecto en Supabase y ejecutar `sql/00_esquemas_y_tablas.sql` y luego `sql/30_funciones_supabase.sql`. Registrar los contratos (`contratos/contratos_v1.0.md`) en `tel_ctl.contrato`.
2. Generar los datos: `python generador/generar_dataset.py` (mismos datos con la misma semilla) y cargar los CSV en `tel_raw`.
3. Cargar por lote: `select tel_ctl.cargar_lote('L0',1);` y repetir con L1, L2 y L3. Un reenvío usa intento 2; una carga interrumpida se reanuda con el mismo lote.
4. Calcular los KPI con `tel_curated.kpi(corte)` y refrescar el tablero con `select tel_curated.refrescar_kpi_publicado();`.
5. Anexo E: replicar las funciones sobre esquemas ae_* y comparar con `control/anexoE_esperado.csv` (`python control/anexoE_calculo_independiente.py`).
6. Tablero: conectar Looker Studio con el rol `rol_bi_lector` y la consulta `select * from tel_curated.kpi_publicado`.
7. Verificar con `consultas/verificacion.sql`, `consultas/matriz_p6.sql` y `consultas/control_jsonl_costos.sql`.
8. Cargar `resultados/verificacion_jsonl.csv` en `tel_ctl.control_jsonl` (`sql/40_correcciones_pc3.sql`) y repetir el procedimiento de `consultas/p9_concurrencia.sql` en dos pestañas (resultado del 30-11-2026 en `capturas/C-25.png` a `C-27.png`).

Nota: el plan gratuito de Supabase pausa el proyecto tras una semana sin actividad; restaurarlo desde la consola antes de ejecutar los pasos.

No se incluyen contraseñas. El rol de lectura solo accede a `tel_curated`.

## Parámetros y prerrequisitos
- Cuenta de Supabase (plan gratuito alcanza), Python 3.10 o superior con pandas y numpy, y un cliente PostgreSQL (psql o el editor SQL de Supabase).
- Parámetros: nombre del proyecto, región (sa-east-1), semilla del generador (807) y lotes L0 a L3.
- Períodos revisados para la vista de diagnóstico: `consultas/revisiones.sql`.

## Limpieza de recursos
1. En Looker Studio, quitar el acceso compartido del informe y eliminar la fuente de datos.
2. En Supabase, `drop schema tel_raw, tel_trusted, tel_curated, tel_ctl cascade;` y `drop role rol_bi_lector;`.
3. Pausar o eliminar el proyecto desde Settings, General, Pause project o Delete project.
