-- PC4 · 01 estructura (migración p4_estructura, 20261130111502)
create schema if not exists p4_in;
create schema if not exists p4_cand;
create schema if not exists p4_core;
create schema if not exists p4_bi;

create table p4_core.segmento(segmento_id text primary key, nombre text not null);
insert into p4_core.segmento values ('SEG-NORTE','Norte'),('SEG-CENTRO','Centro');

create table p4_core.corte(
  corte_n int primary key, corte_id text unique not null, base_n int,
  op_id text, huella text, lotes text[] not null default '{}',
  publicado_en timestamptz not null default clock_timestamp());
create table p4_core.publicado(id int primary key default 1 check (id=1), corte_n int not null references p4_core.corte);

create table p4_core.cliente(cliente_id text primary key, sede_id text not null);
create table p4_core.sede_version(
  sede_id text not null, region text not null, segmento_id text not null references p4_core.segmento,
  vig_desde date not null, vig_hasta date,            -- eje de negocio [desde, hasta)
  conocido_desde int not null, conocido_hasta int,    -- eje de conocimiento: cortes [desde, hasta)
  primary key (sede_id, vig_desde, conocido_desde));
create table p4_core.fact_fact(
  factura_id text not null, version int not null, cliente_id text not null,
  mes date not null, fecha_emision date, monto numeric(12,2) not null,
  huella_fila text not null, conocido_desde int not null, op_id text,
  primary key (factura_id, version));
create table p4_core.fact_inter(
  evento_id text not null, version int not null, cliente_id text not null,
  fecha_evento date not null, tipo text not null,
  huella_fila text not null, conocido_desde int not null, op_id text,
  primary key (evento_id, version));

-- candidatos (no visibles para los perfiles BI)
create table p4_cand.cand(
  cand_id text primary key, op_id text unique not null, lote text not null,
  base_n int not null, huella text, intento int not null default 1,
  estado text not null default 'PREPARADO', causa text, creado timestamptz not null default clock_timestamp());
create table p4_cand.cand_fact(like p4_core.fact_fact excluding all, cand_id text not null);
create table p4_cand.cand_inter(like p4_core.fact_inter excluding all, cand_id text not null);
create table p4_cand.cand_sede(
  cand_id text not null, sede_id text not null, region text not null, segmento_id text not null,
  vig_desde date not null, vig_hasta date);

-- trazabilidad
create table p4_core.operacion_log(
  log_id bigserial primary key, op_id text not null, huella text, lote text, cand_id text,
  corte_base int, corte_publicado int, intento int, inicio timestamptz not null default clock_timestamp(),
  fin timestamptz, estado text not null, causa text, txid bigint default txid_current());
create table p4_core.pub_registro(
  op_id text primary key, huella text not null, cand_id text not null,
  corte_n int not null references p4_core.corte, estado text not null, publicado_en timestamptz not null default clock_timestamp(),
  confirmado_en timestamptz);
create table p4_core.validacion(
  val_id bigserial primary key, cand_id text not null, regla text not null, umbral text, observado text, estado text not null,
  registrado timestamptz not null default clock_timestamp());
