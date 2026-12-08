
create table if not exists ef_ml.m1_pred(
  dataset_id text not null, modelo text not null, sede_id text not null, origen timestamp not null, h int not null,
  mes_obj date not null, yhat numeric, primary key (dataset_id, modelo, sede_id, origen, h));
create table if not exists ef_ml.m1_coef(
  modelo_id text not null, origen timestamp not null, sede_id text not null, a numeric not null, b numeric not null,
  w int not null, escala text not null, n int not null, primary key (modelo_id, origen, sede_id));

-- Índice de mes relativo al origen: -1 = último mes cerrado, 0 = mes del origen (h = 1)
create or replace function ef_ml.k_mes(p_mes date, p_origen timestamp) returns int language sql immutable as $$
  select ((extract(year from p_mes) - extract(year from p_origen)) * 12 + extract(month from p_mes) - extract(month from p_origen))::int $$;

-- Ajuste por mínimos cuadrados en la ventana de w meses conocida en cada origen (entrenamiento = historia previa al origen)
create or replace function ef_ml.m1_ajustar(p_dataset text, p_w int, p_escala text)
returns table(origen timestamp, sede_id text, a numeric, b numeric, n int) language sql stable as $$
  select v.origen, v.sede_id,
         regr_intercept(case when p_escala='log' then ln(v.ingreso) else v.ingreso end, ef_ml.k_mes(v.mes, v.origen))::numeric,
         regr_slope(case when p_escala='log' then ln(v.ingreso) else v.ingreso end, ef_ml.k_mes(v.mes, v.origen))::numeric,
         count(*)::int
  from ef_ds.m1_vintage v
  where v.dataset_id = p_dataset and ef_ml.k_mes(v.mes, v.origen) between -p_w and -1
  group by v.origen, v.sede_id having count(*) = p_w $$;

-- Pronósticos del modelo con una configuración
create or replace function ef_ml.m1_pronosticar(p_dataset text, p_w int, p_escala text, p_etiqueta text) returns bigint language plpgsql as $$
declare v_n bigint; begin
  delete from ef_ml.m1_pred where dataset_id = p_dataset and modelo = p_etiqueta;
  insert into ef_ml.m1_pred
  select p_dataset, p_etiqueta, o.sede_id, o.origen, o.h, o.mes_obj,
         round(case when p_escala='log' then exp(f.a + f.b * (o.h - 1)) else f.a + f.b * (o.h - 1) end, 2)
  from ef_ds.m1_obs o join ef_ml.m1_ajustar(p_dataset, p_w, p_escala) f using (origen, sede_id)
  where o.dataset_id = p_dataset;
  get diagnostics v_n = row_count; return v_n; end $$;

-- Referencias: persistencia (último mes conocido) y estacional (mismo mes del año anterior conocido en el origen)
create or replace function ef_ml.m1_referencias(p_dataset text) returns bigint language plpgsql as $$
declare v_n bigint; begin
  delete from ef_ml.m1_pred where dataset_id = p_dataset and modelo in ('REF_PERSISTENCIA','REF_ESTACIONAL');
  insert into ef_ml.m1_pred
  select p_dataset, 'REF_PERSISTENCIA', o.sede_id, o.origen, o.h, o.mes_obj, v.ingreso
  from ef_ds.m1_obs o left join ef_ds.m1_vintage v on v.dataset_id = o.dataset_id and v.origen = o.origen and v.sede_id = o.sede_id
       and ef_ml.k_mes(v.mes, v.origen) = -1
  where o.dataset_id = p_dataset;
  insert into ef_ml.m1_pred
  select p_dataset, 'REF_ESTACIONAL', o.sede_id, o.origen, o.h, o.mes_obj, v.ingreso
  from ef_ds.m1_obs o left join ef_ds.m1_vintage v on v.dataset_id = o.dataset_id and v.origen = o.origen and v.sede_id = o.sede_id
       and v.mes = (o.mes_obj - interval '12 month')::date
  where o.dataset_id = p_dataset;
  select count(*) into v_n from ef_ml.m1_pred where dataset_id = p_dataset and modelo like 'REF_%'; return v_n; end $$;

-- Errores por partición, horizonte y segmento (solo etiquetas maduras y misma población para todos)
create or replace view ef_ml.m1_error as
  select o.dataset_id, p.modelo, o.particion, o.h, o.segmento_obj as segmento_id, o.sede_id, o.origen, o.mes_obj,
         o.y, p.yhat, p.yhat - o.y as error, abs(p.yhat - o.y) as abs_err, abs(p.yhat - o.y) / nullif(o.y,0) as ape
  from ef_ds.m1_obs o join ef_ml.m1_pred p using (dataset_id, sede_id, origen, h)
  where o.y is not null and p.yhat is not null;
