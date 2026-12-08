
create schema if not exists ef_ds;  comment on schema ef_ds  is 'Examen final: conjuntos históricos para modelado';
create schema if not exists ef_ml;  comment on schema ef_ml  is 'Examen final: registro de modelos y métricas';
create schema if not exists ef_out; comment on schema ef_out is 'Examen final: salidas candidatas y publicadas';
create schema if not exists ef_bi;  comment on schema ef_bi  is 'Examen final: capa de consumo con seguridad por filas';
create schema if not exists ef_test; comment on schema ef_test is 'Examen final: entorno aislado para fallos controlados';

-- Línea base y continuidad (B1)
create table ef_ctl.linea_base(
  item serial primary key, entregable text not null, componente text not null, objeto text not null,
  version text not null, corte text not null, tratamiento text not null check (tratamiento in ('HEREDA','MODIFICA','NUEVO')),
  cambio_examen text, criterio text not null, resultado text, evidencia text);

-- Catálogo de segmentos con identificador estable (compatible con p4_core.segmento)
create table ef_ctl.segmento(segmento_id text primary key, region text not null unique, origen text not null);
insert into ef_ctl.segmento select s.segmento_id, initcap(replace(s.segmento_id,'SEG-','')), 'PC4' from p4_core.segmento s;
insert into ef_ctl.segmento values ('SEG-LIMA','Lima','EF'),('SEG-SUR','Sur','EF'),('SEG-ORIENTE','Oriente','EF')
  on conflict do nothing;

-- Corridas y etapas (B7, F9)
create table ef_ctl.corrida(
  run_id text primary key, flujo text not null, parametros jsonb not null, corte_entrada int,
  modelo_version text, entorno text not null default 'produccion', servicio text not null default 'Supabase Postgres 17 · proyecto rdxjejtjuujbpjqvcgov · sa-east-1',
  identidad text not null default current_user, iniciado timestamptz not null default clock_timestamp(),
  terminado timestamptz, estado text not null default 'EN_CURSO', detalle jsonb);
create table ef_ctl.etapa(
  run_id text not null references ef_ctl.corrida, etapa text not null, orden int not null,
  inicio timestamptz not null default clock_timestamp(), fin timestamptz, estado text not null default 'EN_CURSO',
  entrada text, salida text, filas bigint, detalle jsonb, primary key (run_id, etapa));

-- Protocolo declarado antes de abrir la prueba reservada
create table ef_ctl.protocolo(
  tarea text primary key, metrica_principal text not null, criterio_aceptacion text not null,
  segmento_critico text not null, decision text not null, usuario text not null, momento text not null,
  restricciones text not null, declarado_en timestamptz not null default clock_timestamp(), huella text not null);

-- Pruebas de aceptación (B5)
create table ef_ctl.prueba(
  prueba text not null, intento int not null, entorno text not null, recurso text not null,
  entradas text not null, esperado text not null, observado text not null, estado text not null check (estado in ('CUMPLE','NO_CUMPLE')),
  run_id text, ejecutado_en timestamptz not null default clock_timestamp(), evidencia text,
  primary key (prueba, intento));

-- Monitoreo y alertas (F7)
create table ef_ctl.umbral(indicador text primary key, tarea text not null, operador text not null, valor numeric not null,
  accion text not null, responsable text not null, fijado_en timestamptz not null default clock_timestamp());
create table ef_ctl.medicion(med_id bigserial primary key, run_id text, tarea text not null, indicador text not null,
  valor numeric, medido_en timestamptz not null default clock_timestamp(), detalle jsonb);
create table ef_ctl.alerta(alerta_id bigserial primary key, med_id bigint references ef_ctl.medicion, indicador text not null,
  valor numeric, umbral numeric, accion text not null, responsable text not null, estado text not null default 'ABIERTA',
  creada_en timestamptz not null default clock_timestamp(), atendida_en timestamptz, nota text);

-- Catálogo de disponibilidad temporal (B2)
create table ef_ds.disponibilidad(
  tarea text not null, campo text not null, fuente text not null, unidad text not null,
  fecha_negocio text not null, fecha_disponible text not null, instante_prediccion text not null,
  regla_inclusion text not null, ausencias text not null, primary key (tarea, campo));

-- Manifiesto de conjuntos
create table ef_ds.dataset(
  dataset_id text primary key, tarea text not null, version int not null, corte_n int not null,
  instante_desde timestamptz, instante_hasta timestamptz, consulta text not null, consulta_huella text not null,
  filas bigint, huella text, run_id text, creado timestamptz not null default clock_timestamp(), notas text);

-- Registro de modelos (artefactos versionados)
create table ef_ml.modelo(
  modelo_id text primary key, tarea text not null, tipo text not null, version text not null,
  dataset_id text references ef_ds.dataset, config jsonb not null, artefacto jsonb not null, huella text not null,
  semilla int, dependencias text not null, entrenado_en timestamptz not null default clock_timestamp(),
  run_id text, estado text not null default 'CANDIDATO');
create table ef_ml.metrica(
  met_id bigserial primary key, tarea text not null, modelo text not null, es_referencia boolean not null,
  particion text not null, ventana text not null, poblacion text not null, segmento text not null default 'TOTAL',
  horizonte int, metrica text not null, valor numeric, n bigint, umbral numeric, run_id text,
  calculado_en timestamptz not null default clock_timestamp());
