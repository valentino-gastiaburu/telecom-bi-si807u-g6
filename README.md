# Telecom · BI y analítica predictiva en la nube

**SI807U · Sistema de Inteligencia de Negocios · Grupo 6, sección U · ciclo 2026-B**
Examen final integrador: operación de BI y analítica predictiva en la nube.

Integrantes: Cheddi Valentino Gastiaburú Quinteros (20222658G), Ronald Enrique Gomez Melchor (20210139J), Manuel Adolfo Vargas Zarzosa (20220130E).
Profesor: Dr. Ing. Hilario Aradiel Castañeda.

La solución integra la PC3 (ingesta por lotes, cortes publicados y seis KPI) y la PC4 (publicación concurrente, corrección histórica y acceso por perfil) con dos modelos publicados en la nube:

- **M1** pronostica el ingreso mensual de cada sede a 1, 2 y 3 meses (decisión D3).
- **M2** estima el riesgo de baja de cada cliente en el mes y el siguiente (decisión D1).

| Componente | Servicio | Ubicación |
|---|---|---|
| Base de datos, cómputo y modelos | Supabase (PostgreSQL 17), proyecto `rdxjejtjuujbpjqvcgov`, región sa-east-1 | Esquemas `tel_*` (PC3), `p4_*` (PC4), `ef_*` (examen) |
| Tablero | Vercel + Supabase Auth | https://telecom-bi-si807u-g6.vercel.app |
| Código y evidencias | GitHub | este repositorio |

## Estructura

| Carpeta | Contenido |
|---|---|
| `sql/examen_final/` | Los 28 scripts del examen en el orden en que se ejecutaron. Cada uno es el texto guardado en `ef_ctl.script` al ejecutarse; `MANIFIESTO.csv` trae su huella SHA-256 (verificada al exportar), fecha y duración |
| `tablero/` | Aplicación web del tablero (HTML, CSS y JavaScript sin compilación) |
| `bitacoras/` | Corridas, etapas, pruebas F1 a F9, mediciones, alertas, umbrales, publicaciones, modelos, métricas, conjuntos y lotes, exportados de la base en CSV |
| `pc3/` | Paquete reproducible de la PC3 |
| `pc4/` | Paquete reproducible de la PC4 (versión corregida), con su generador de instalación y la verificación en entorno limpio |
| `informe/` | Informe del examen (Word y PDF) y PC4 corregida |

## Requisitos

- Un proyecto de Supabase (PostgreSQL 17; el plan gratuito alcanza) con las extensiones `pgcrypto` y `pg_cron` disponibles.
- Python 3 para los generadores de la PC3 y el instalador de la PC4.
- Una cuenta de Vercel para el tablero (sitio estático, sin paso de compilación).
- Ningún secreto se versiona. La clave del tablero (`tablero/config.js`) es la clave publicable del proyecto: el acceso lo decide la seguridad por filas, no la clave.

## Cómo reproducir

1. **PC3.** Seguir `pc3/README.md`: esquemas, carga de los lotes L0 a L3 y publicación del corte C3 (`tel_ctl.corte`, `corte_n` = 4).
2. **PC4.** Seguir `pc4/README.md`: scripts 01 a 15 y la secuencia de validación. Para verificar en un entorno limpio: `python3 pc4/reproducir.py --prefijo p4v` y el script 23.
3. **Examen.** Ejecutar `sql/examen_final/` en el orden del manifiesto (en el editor SQL o con `psql -f`). Cada script es idempotente respecto de su huella cuando se ejecuta con `ef_ctl.ejecutar_script(nombre, sql)`.
4. **Corridas.** Las corridas de preparación, entrenamiento, evaluación, inferencia, publicación y monitoreo se lanzan con las funciones de `ef_ctl` y `ef_ml` que crean los scripts; cada corrida deja su `run_id` en `ef_ctl.corrida` y sus etapas en `ef_ctl.etapa` (ver `bitacoras/`).
5. **Tablero.** Publicar `tablero/` en Vercel como sitio estático (https://telecom-bi-si807u-g6.vercel.app). Las cuentas de acceso se crean en Supabase Auth (correo y contraseña) y se les asigna un perfil en `ef_bi.usuario_perfil` (`p4_supervisor` o `p4_restringido`); ver la sección Cuentas y permisos.
6. **Verificación.** Las consultas del Anexo D del informe reproducen cada resultado citado.

## Parámetros principales

| Parámetro | Valor |
|---|---|
| Corte de entrada | C3 de la PC3 (`corte_n` = 4, carga del 2026-11-05) |
| Instante de inferencia | 2026-11-05 06:00 (hora de Lima) |
| M1 | Tendencia lineal local, ventana de 9 meses; validación 2026-01 a 05, prueba 2026-08 a 10 |
| M2 | Regresión logística con penalización L2 (λ = 1000), 13 predictores, umbral 0,05377 (capacidad de contacto del 15 %) |
| Umbrales de monitoreo | `ef_ctl.umbral` (exportado en `bitacoras/ef_ctl_umbral.csv`) |

## Cuentas y permisos

Cuentas de evaluación del tablero (https://telecom-bi-si807u-g6.vercel.app). El correo no recibe mensajes: las cuentas están confirmadas en la base.

| Cuenta | Contraseña | Perfil | Alcance |
|---|---|---|---|
| supervisor@telecom-g6.pe | 12345678 | `p4_supervisor` | Las 5 regiones (SEG-*), detalle por cliente, vista PC4 completa y exportación CSV |
| restringido@telecom-g6.pe | 12345678 | `p4_restringido` | Solo SEG-NORTE; las demás regiones no aparecen en ninguna vista |

Un usuario sin perfil asignado ve 0 filas y la función `tablero_meta` rechaza la sesión.

| Capa | Permiso |
|---|---|
| Tablero (navegador) | Solo clave publicable; todo acceso pasa por Supabase Auth y las funciones `public.tablero_*` (revocadas a `anon` y `public`, concedidas a `authenticated`) |
| Filas | Seguridad por filas con `ef_bi.segmentos_permitidos()`: une el rol de base de datos (`pg_has_role`) y el perfil de `ef_bi.usuario_perfil` según `auth.uid()` |
| Escritura | Solo `tablero_registrar` (SECURITY DEFINER, exige perfil) inserta en `ef_ctl.uso_tablero`; el resto de funciones son de solo lectura (SECURITY INVOKER) |
| Publicación de salidas | Solo `ef_out.*` mediante el protocolo preparar, validar, publicar; el puntero `ef_out.puntero` se cambia únicamente con bloqueo `FOR UPDATE` |
| Administración | Consola de Supabase y Vercel de la cuenta propietaria del proyecto; ninguna clave de servicio se versiona |

## Contratos de entrada y salida de los modelos

**M1 (pronóstico de ingresos por sede y mes, horizontes 1 a 3).**

- Entrada: `ef_ds.m1_vintage` (dataset_id, origen, sede_id, mes, ingreso, facturas), construida solo con hechos conocidos al `origen` del corte; observaciones y partición en `ef_ds.m1_obs`. Disponibilidad por campo en `ef_ds.disponibilidad`.
- Artefacto: `ef_ml.modelo` y `ef_ml.m1_coef` (a, b, w, escala, n por sede y origen).
- Salida candidata y publicada: (tarea, modelo_id, entidad = sede_id, segmento_id, instante, horizonte, objetivo = mes pronosticado, valor = ingreso pronosticado, marca) en `ef_out.cand_pred` y `ef_out.pred_pub`.

**M2 (clasificación de clientes con riesgo, capacidad de contacto del 15 %).**

- Entrada: `ef_ds.m2_obs` (cliente_id, instante, segmento_id y 13 predictores de contrato, pago, facturación, edad, puntaje, ingreso, plan, variación de monto, reclamos, soporte y consultas, todos disponibles al instante) y `ef_ds.m2_etiqueta` (y, confirmada, madura).
- Artefacto: `ef_ml.modelo`, `ef_ml.m2_prep` (preparación) y `ef_ml.m2_ajuste` (coeficientes, λ, iteraciones).
- Salida candidata y publicada: (tarea, modelo_id, entidad = cliente_id, segmento_id, instante, valor = probabilidad, marca = 1 si supera el umbral 0,05377) en `ef_out.cand_pred` y `ef_out.pred_pub`.

Ambas salidas se publican con su huella (`ef_out.publicacion.huella_salida`) y el tablero solo lee la publicación vigente que apunta `ef_out.puntero`.

## Limitaciones conocidas

- La lista de Retención del tablero se pide a la base con el tope de 1 000 filas por solicitud de la interfaz de datos. Con el perfil supervisor, el tope se alcanza antes de recorrer las cinco regiones (la pantalla muestra Centro y Lima); el conteo completo por región sale de `ef_bi.v_riesgo_baja`. El perfil restringido (388 filas) no alcanza el tope. Corrección prevista: leer la lista por páginas (`range`) en `tablero/app.js`.
- Las capturas del tablero con ambos perfiles están en `tablero/capturas/`.

## Evidencias en la nube

- Corridas y etapas: `ef_ctl.corrida`, `ef_ctl.etapa`.
- Pruebas de aceptación F1 a F9: `ef_ctl.prueba`.
- Publicaciones y puntero: `ef_out.publicacion`, `ef_out.puntero`.
- Monitoreo: `ef_ctl.medicion`, `ef_ctl.alerta`.
- Uso del tablero (selecciones registradas y exportaciones): `ef_ctl.uso_tablero`.
- Scripts ejecutados con su huella: `ef_ctl.script`.

## Limpieza

Los esquemas `ef_*` y el entorno de verificación `p4v_*` se eliminan con `drop schema … cascade` desde el editor SQL; las cuentas del tablero se eliminan desde Authentication en la consola de Supabase. El proyecto de Vercel se elimina desde su configuración.
