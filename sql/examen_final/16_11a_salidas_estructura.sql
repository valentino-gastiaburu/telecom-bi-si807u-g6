
create table ef_out.operacion(op_id text primary key, tarea text not null, modelo_id text not null, corte_entrada int not null, instante timestamp not null,
  huella_entrada text not null, estado text not null, cand_id text, pub_n int, intentos int not null default 0,
  creado timestamptz not null default clock_timestamp(), actualizado timestamptz not null default clock_timestamp(), causa text);
create table ef_out.intento(op_id text not null, intento int not null, run_id text, inicio timestamptz not null default clock_timestamp(), fin timestamptz,
  estado text not null, causa text, huella_entrada text, primary key (op_id, intento));
create table ef_out.cand(cand_id text primary key, op_id text not null, tarea text not null, modelo_id text not null, corte_entrada int not null,
  instante timestamp not null, filas int, huella_salida text, estado text not null, validacion jsonb, creado timestamptz not null default clock_timestamp());
create table ef_out.cand_pred(cand_id text not null, tarea text not null, modelo_id text not null, entidad text, segmento_id text, instante timestamp not null,
  horizonte int not null, objetivo date not null, valor numeric, marca boolean);
create table ef_out.publicacion(pub_n serial primary key, tarea text not null, cand_id text, op_id text, modelo_id text not null, corte_entrada int not null,
  instante timestamp not null, filas int not null, huella_salida text not null, origen text not null default 'PUBLICACION', publicado_en timestamptz not null default clock_timestamp());
create table ef_out.pred_pub(pub_n int not null references ef_out.publicacion, tarea text not null, modelo_id text not null, entidad text not null, segmento_id text not null,
  instante timestamp not null, horizonte int not null, objetivo date not null, valor numeric not null, marca boolean, primary key (pub_n, entidad, horizonte));
create table ef_out.puntero(tarea text primary key, pub_n int references ef_out.publicacion, actualizado timestamptz not null default clock_timestamp(), motivo text);
create table ef_out.restauracion(rest_id serial primary key, tarea text not null, desde_pub int, hacia_pub int not null, motivo text not null, alerta_id bigint,
  corte_descriptivo_antes int, corte_descriptivo_despues int, activado_en timestamptz not null default clock_timestamp());
insert into ef_out.puntero(tarea, motivo) values ('M1','inicial'),('M2','inicial');

create table ef_test.operacion (like ef_out.operacion including all);
create table ef_test.intento (like ef_out.intento including all);
create table ef_test.cand (like ef_out.cand including all);
create table ef_test.cand_pred (like ef_out.cand_pred including all);
create table ef_test.publicacion (like ef_out.publicacion including defaults including constraints including indexes);
create sequence ef_test.publicacion_pub_n_seq owned by ef_test.publicacion.pub_n;
alter table ef_test.publicacion alter column pub_n set default nextval('ef_test.publicacion_pub_n_seq');
create table ef_test.pred_pub (like ef_out.pred_pub including all);
alter table ef_test.pred_pub add foreign key (pub_n) references ef_test.publicacion;
create table ef_test.puntero (like ef_out.puntero including all);
alter table ef_test.puntero add foreign key (pub_n) references ef_test.publicacion;
create table ef_test.restauracion (like ef_out.restauracion including defaults including constraints including indexes);
create sequence ef_test.restauracion_rest_id_seq owned by ef_test.restauracion.rest_id;
alter table ef_test.restauracion alter column rest_id set default nextval('ef_test.restauracion_rest_id_seq');
insert into ef_test.puntero(tarea, motivo) values ('M1','inicial'),('M2','inicial');
comment on schema ef_test is 'Entorno aislado: mismas tablas y funciones que ef_out; sin permisos para perfiles BI; se usa para fallos controlados';

-- Selección de entorno: todas las funciones operan sobre las tablas del esquema indicado
create or replace function ef_ctl.usar_entorno(p_entorno text) returns void language plpgsql as $$
begin
  if p_entorno not in ('ef_out','ef_test') then raise exception 'entorno no permitido: %', p_entorno; end if;
  perform set_config('search_path', p_entorno || ', ef_ml, ef_ds, ef_ctl, public, extensions', true); end $$;

-- Huella de la entrada: datos del instante + huella del modelo + corte descriptivo
create or replace function ef_ctl.huella_entrada(p_tarea text, p_instante timestamp, p_modelo text, p_corte int) returns text language sql stable as $$
  select encode(extensions.digest(coalesce(
    case when p_tarea = 'M1' then
      (select string_agg(concat_ws('|', sede_id, mes, ingreso), ';' order by sede_id, mes) from ef_ds.m1_vintage
        where dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p_modelo) and origen = p_instante)
    else
      (select string_agg(concat_ws('|', cliente_id, antig_meses, contrato, metodo_pago, tarifa, cambios_plan_6m, monto_m1, reclamos_90d, soporte_90d, consultas_90d, reclamos_abiertos, canal, segmento_id), ';' order by cliente_id)
        from ef_ds.m2_obs where dataset_id = (select dataset_id from ef_ml.modelo where modelo_id = p_modelo) and instante = p_instante)
    end, '') || '|' || (select huella from ef_ml.modelo where modelo_id = p_modelo) || '|' || p_corte, 'sha256'), 'hex') $$;

-- Puntaje de M2 desde el artefacto registrado (no desde la matriz de entrenamiento)
create or replace function ef_ml.m2_score_artefacto(o ef_ds.m2_obs, art jsonb) returns float8 language sql immutable as $$
  select 1 / (1 + exp(-greatest(-30, least(30, sum(v.xi * (art->'b'->>(v.k - 1))::float8)))))
  from (select u.k, (ef_ml.m2_vector(o, art->'medianas_imputacion'))[(art->'indices_base'->>(u.k - 1))::int] xi
        from generate_series(1, jsonb_array_length(art->'b')) u(k)) v $$;
