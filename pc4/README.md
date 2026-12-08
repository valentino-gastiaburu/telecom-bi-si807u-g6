# Telecom · PC4 — Operación concurrente y auditoría histórica de BI en la nube
Curso SI 807-U · Grupo 6, sección U · Ciclo 2026-II · Profesor: Dr. Ing. Hilario Aradiel Castañeda

Paquete reproducible de la cuarta práctica. Evoluciona el sistema de la PC3 (Supabase) con dos ejes de tiempo, publicación concurrente por cortes, recuperación de confirmación perdida, puente de variaciones A/B/C, acceso por segmento y comparación de estrategias de consulta.

## Estructura
| Carpeta | Contenido |
|---|---|
| `sql/` | Scripts versionados, en el orden de ejecución (01 a 15, 20 a 23 y 99). Cada uno corresponde a una migración aplicada en el proyecto |
| `reproducir.py` | Genera el guion de instalación con el prefijo de esquemas elegido (`--prefijo p4v` para un entorno de verificación) |
| `bitacora/` | `operacion_log.csv`: las 23 entradas de la bitácora del escenario |
| `resultados/` | Puente C1 a C2, mediciones de rendimiento, prueba de acceso, traza de sesiones de la verificación y conjunto histórico (4 758 filas), en CSV |
| `demo/` | Guion de la demostración (≤ 10 min) y guía del tablero |

## Prerrequisitos
- Proyecto Supabase de la PC3 (`bi-si807u-telecom`, ref `rdxjejtjuujbpjqvcgov`, región sa-east-1, PostgreSQL 17) con los esquemas `tel_trusted` y el corte C3 publicado (`tel_ctl.corte`, `corte_n` = 4). El plan gratuito alcanza.
- Python 3 solo para `reproducir.py` (sin bibliotecas externas).
- Un rol con permiso de crear esquemas y roles (en Supabase, `postgres` desde el editor SQL o migraciones).
- Para el tablero: una cuenta de Looker Studio y los roles de conexión del archivo `sql/15_roles_tablero.sql`.
- Ningún secreto se versiona. Las contraseñas de los roles de conexión las genera cada integrante en su gestor de contraseñas.

## Parámetros
| Parámetro | Valor en el escenario | Dónde |
|---|---|---|
| Sedes de C0 | S04, S05, S10 | `02_c0_desde_pc3.sql` |
| Meses de C0 | 2026-08 a 2026-10 | `02_c0_desde_pc3.sql` |
| Corte base de la PC3 | C3 (`corte_n` ≤ 4 en `tel_trusted`; publicado 2026-11-23 03:56:38 UTC) | `02_c0_desde_pc3.sql` |
| Prefijo de esquemas | `p4` (original) u otro para verificar | `reproducir.py --prefijo` |
| Lotes | L1, L2, L3, LX (entradas controladas con su motivo) | `03_funciones_y_entradas.sql` |
| Meta de latencia | mediana ≤ 400 ms (total y puente), ≤ 800 ms (detalle); máximo ≤ 2 × la meta | `10_rendimiento_estructura.sql` |
| Repeticiones | 7 medidas + 1 de calentamiento por combinación | `11_rendimiento_medicion.sql` |
| Instante de predicción (T8) | publicación de C1 | `21_pruebas_T1_T8.sql` |
| Zona horaria | UTC | todas las marcas de tiempo |

## Cómo reproducir
1. Ejecutar `sql/01` a `sql/09` en orden (estructura, C0, entradas, lectura, consumo, publicación, esperado, lector, puente, acceso). Antes de `09`, ejecutar `grant p4_supervisor, p4_restringido to postgres;`.
2. Ejecutar `sql/10` a `sql/13` (rendimiento y conjunto histórico) y luego `sql/14` (políticas por pertenencia de rol y puente publicado, que depende de `p4_perf`).
3. Ejecutar de a una sentencia `sql/20_secuencia_validacion.sql` (guion de fallos). El estado esperado de cada paso está en el comentario.
4. Ejecutar `sql/21_pruebas_T1_T8.sql` y comparar con `resultados/`.
5. Mediciones: `select p4_perf.refrescar();` y `select p4_perf.medir('Q1','supervisor',7);` (repetir para Q2, Q3 y el perfil `restringido`).
6. Tablero: crear los roles de `sql/15` y seguir `demo/guia_tablero.md`.
7. Verificación: `sql/22_verificacion_observaciones.sql` (consultas V1 a V10, solo lectura).

## Reproducción en un entorno limpio
```
python3 reproducir.py --prefijo p4v --salida instalar_p4v.sql
```
Ejecutar `instalar_p4v.sql` en el editor SQL y luego los bloques de `sql/23_reproduccion_entorno_limpio.sql`, uno por llamada (cada bloque es una sesión). El bloque 10 compara con el original: el 2026-12-06 dio 0 diferencias en 11 objetos. Limpieza: `drop schema p4v_bi, p4v_core, p4v_cand, p4v_in cascade;`

Si se usa la herramienta de migraciones de Supabase, cada archivo puede aplicarse como una migración independiente.

## Evidencias verificables (proyecto `rdxjejtjuujbpjqvcgov`)
- Cortes: C0 11:15:14.697, C1 11:20:41.688, C2 11:20:57.748 (UTC, 2026-11-30), en `p4_core.corte`.
- Operaciones `OP-C0`, `OP-L1`, `OP-L2` confirmadas en `p4_core.pub_registro`.
- Bitácora: `p4_core.operacion_log` (ids 1 a 23) y `bitacora/operacion_log.csv`.
- Mediciones: `p4_perf.medicion` (med_id 1 a 96 el 2026-11-30 y 97 a 192 el 2026-12-06); metas en `p4_perf.meta`.
- Verificación del 2026-12-06: migraciones `p4v_*`, `p4v_core.traza_sesion` (25 pasos) y `p4v_core.operacion_log` (23 entradas).
- Migraciones: `p4_estructura` (20261130111502) a `p4_politicas_por_pertenencia_y_puente_publicado` (20261130114502).

## Permisos y aislamiento
- Los objetos de la práctica viven en `p4_in`, `p4_cand`, `p4_core`, `p4_bi` y `p4_perf`, separados de la PC3.
- `p4_supervisor` y `p4_restringido` (sin inicio de sesión) solo leen `p4_bi` (y la agregación materializada de `p4_perf`). No tienen acceso a `p4_core`, `p4_cand` ni `p4_in`.
- La seguridad por filas usa `segmento_id` estable y `pg_has_role`, de modo que un rol de conexión miembro del perfil hereda la restricción.

## Limitaciones declaradas
- La interrupción de la confirmación es simulada (`p_interrumpir`); no es una caída real del servicio.
- La estrategia directa no cumple la meta de latencia en Q1 ni en Q2 (ver `resultados/rendimiento.csv`).
- El plan gratuito pausa el proyecto tras una semana sin actividad y no incluye copias de seguridad automáticas.

## Limpieza
Ejecutar `sql/99_limpieza.sql` (elimina los esquemas `p4_*` y los perfiles; no toca la PC3). Eliminar antes los roles `looker_*`. Revocar el acceso compartido del tablero y los enlaces del informe.
