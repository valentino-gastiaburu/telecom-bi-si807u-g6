# Guía del tablero en Looker Studio (publicado y con acceso autorizado)
**Atajo: reutilizar el tablero de la PC3.** El rol `rol_bi_lector` de la conexión existente ya es miembro de `p4_supervisor` (`grant p4_supervisor to rol_bi_lector;`). En el informe existente se agregan fuentes de datos con la misma conexión y las vistas `p4_bi.*`, y nuevas páginas; solo falta el rol restringido (`sql/15_roles_tablero.sql`, solo `looker_restringido`).
1. En Supabase: Connect → Session pooler. Anotar host, puerto y usuario `looker_supervisor.<ref-del-proyecto>` (no copiar contraseñas a ningún documento).
2. Looker Studio → Crear → Fuente de datos → PostgreSQL. Ingresar host, puerto, base `postgres`, usuario y la contraseña que usted definió. Activar SSL.
3. Crear **dos conjuntos** de fuentes: uno con `looker_supervisor` y otro con `looker_restringido`. Tablas por fuente: `p4_bi.v_kpi`, `p4_bi.v_detalle`, `p4_bi.v_puente` y `p4_bi.v_corte_visible`.
4. Página 1, KPI y corte: control del corte visible (`v_corte_visible`), seis KPI (K1 ingresos, K2 clientes, K3 ARPU = ingresos / clientes, K4 variación mensual de K1, K5 `reclamos_x1000`, K6 churn de la PC3), serie mensual por segmento, filtro de segmento.
5. Página 2, puente: tabla de `v_puente` (A_cierre_referencia, B_cambio_hechos, C_cierre_revisado, B_menos_A, C_menos_B, C_menos_A) por mes y segmento, con total.
6. Página 3, detalle: `v_detalle` con la factura y su versión; navegación desde el mes (clic en el período) al detalle, con el filtro de segmento, sin cambiar el corte.
7. Duplicar el informe para el perfil restringido (cambiar las fuentes a las del rol `looker_restringido`). Comprobar que solo aparece SEG-NORTE.
8. Compartir: acceso por enlace solo para el profesor y los integrantes (no público). Verificar que ninguna página muestra el nombre de la organización de Supabase, el host ni usuarios.
9. Capturas sugeridas: corte visible, puente, detalle, y la vista del perfil restringido con SEG-CENTRO vacío.
