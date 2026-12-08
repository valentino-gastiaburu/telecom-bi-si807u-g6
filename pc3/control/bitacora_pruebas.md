# Bitácora de pruebas (Supabase, proyecto bi-si807u-telecom)

| Prueba | Caso | Resultado | Evidencia |
|---|---|---|---|
| P1 línea base | Anexo E, C0 | ene 100/0/100, feb 120/15/105, mar 120/8/112 | capturas/C-01.png |
| P2 incremental | Anexo E, L1 | 1 insertada, 1 actualizada, 1 omitida, 1 rechazada | capturas/C-02.png |
| P3 reenvío | Anexo E, L1 intento 2 | REENVIO_IDEMPOTENTE, sin corte nuevo | capturas/C-03.png |
| P4 revisión histórica | Anexo E, L2 | feb neto 101; D04 en Norte | capturas/C-04.png |
| P8 interrupción | Anexo E, L3 | C3 candidato, BI lee C2; tras reintento C3 único | capturas/C-05.png, C-06.png |
| P1–P4, P8 | datos de la operadora | cumplidas | capturas/C-07 a C-13.png |
| P5 esquema | datos de la operadora | rechazo con motivo y corte conservado | capturas/C-14.png |
| P6 conciliación | datos de la operadora | 22 de 22 meses, dif. 0,00 | capturas/C-15.png |
| P7 accesos | datos de la operadora | rol BI lee curated, no raw | capturas/C-16.png, C-17.png |
| Control JSON Lines | 5 archivos, 59 030 líneas | 59 030 filas en la base, 0 diferencias, contenido igual; archivo de prueba con 5 defectos de 6 líneas: 5 detectadas | resultados/verificacion_jsonl.csv; capturas/C-21.png |
| Un solo publicador (P9) | candado en cargar_lote, dos pestañas el 30-11-2026 | A mantuvo el candado 25 s; B (L3) recibió PUBLICADOR_OCUPADO; bitácora de bloqueos con 1 intento y corte visible C3; puntero en C3 después | capturas/C-25.png, C-26.png, C-27.png |
| P6 tres fuentes | K1 y K2, C3 | independiente = SQL = vista en 110 de 110; tablero verificado en 1 combinación (oct 2026, Lima) | consultas/matriz_p6.sql; capturas/C-24.png |
| Costos | consumo y escenarios | 137 MB de 500 MB (27,4 %, verde); escenarios x1 a x100: 0 a 29,61 USD al mes | consultas/control_jsonl_costos.sql; capturas/C-22.png, C-23.png |
