# Contratos de datos v1.0 (tabla `tel_ctl.contrato`)

Cada contrato define columnas, posición, tipo lógico y si es obligatoria. El control de esquema (P5) rechaza el lote si falta una columna obligatoria.

| Fuente | Versión | Columnas | Obligatorias | Clave de negocio | Regla de versión |
|---|---|---|---|---|---|
| facturacion | v1.0 | 11 | 11 | factura_id | gana la versión mayor |
| interacciones | v1.0 | 13 | 8 (lote, intento, fecha_carga, evento_id, cliente_id, fecha_evento, tipo, version) | evento_id | gana la versión mayor |
| catalogo | v1.0 | 16 | 3 (cliente_id, fecha_alta, sede_id) | cliente_id | última carga |

Consulta para listarlos: `select * from tel_ctl.contrato order by fuente, posicion;`
