
create table if not exists ef_ml.m2_ajuste(etiqueta text primary key, matriz text, lambda float8, b float8[], iteraciones int, run_id text, creado timestamptz default clock_timestamp());
comment on table ef_ml.m2_ajuste is 'Coeficientes de cada candidato de M2 (λ = 0, 100, 1000) ajustado sobre la matriz M2-sel';
comment on table ef_ml.m2_prep is 'Transformaciones ajustadas con entrenamiento: medianas de imputación, desviaciones, índices y regla de muestreo';
