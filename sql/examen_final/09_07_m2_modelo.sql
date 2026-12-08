
create table if not exists ef_ml.m2_x(
  modelo_id text not null, cliente_id text not null, instante timestamp not null, particion text not null,
  segmento_id text, y smallint, x float8[] not null, primary key (modelo_id, cliente_id, instante));
create table if not exists ef_ml.m2_score(
  modelo text not null, cliente_id text not null, instante timestamp not null, particion text not null,
  segmento_id text, y smallint, score float8 not null, primary key (modelo, cliente_id, instante));
create table if not exists ef_ml.m2_traza(modelo_id text, iter int, loglik float8, paso float8, registrado timestamptz default clock_timestamp());

create or replace function ef_ml.m2_nombres() returns text[] language sql immutable as $$
  select array['intercepto','ln_antiguedad','contrato_mes_a_mes','contrato_un_anio','pago_cheque_electronico','factura_digital',
   'edad','puntaje','ln_ingreso_anual','dependientes','demografia_faltante','tarifa_plan','plan_combo','plan_hogar','plan_movil',
   'cambios_plan_6m','ln_monto_mes_anterior','sin_factura_mes_anterior','variacion_monto','reclamos_90d','soporte_90d','consultas_90d',
   'reclamos_abiertos_mes','canal_web','canal_tienda','canal_call_center','seg_lima','seg_norte','seg_sur','seg_centro'] $$;

create or replace function ef_ml.m2_vector(o ef_ds.m2_obs, m jsonb) returns float8[] language sql immutable as $$
  select array[1, ln(1 + o.antig_meses), (o.contrato='month_to_month')::int, (o.contrato='one_year')::int,
   (o.metodo_pago='electronic_check')::int, o.fact_digital::int,
   coalesce(o.edad, (m->>'edad')::float8), coalesce(o.puntaje, (m->>'puntaje')::float8),
   ln(1 + coalesce(o.ingreso_anual, (m->>'ingreso_anual')::float8)), coalesce(o.dependientes, (m->>'dependientes')::float8),
   (o.edad is null or o.puntaje is null or o.ingreso_anual is null or o.dependientes is null)::int,
   coalesce(o.tarifa, (m->>'tarifa')::float8), (o.plan_tipo='combo')::int, (o.plan_tipo='hogar')::int, (o.plan_tipo='movil')::int,
   least(o.cambios_plan_6m, 3), ln(1 + coalesce(o.monto_m1, 0)), o.sin_factura_m1::int, greatest(-1, least(1, coalesce(o.var_monto, 0))),
   least(o.reclamos_90d, 5), least(o.soporte_90d, 5), least(o.consultas_90d, 5), least(o.reclamos_abiertos, 3),
   (o.canal='web')::int, (o.canal='tienda')::int, (o.canal='call_center')::int,
   (o.segmento_id='SEG-LIMA')::int, (o.segmento_id='SEG-NORTE')::int, (o.segmento_id='SEG-SUR')::int, (o.segmento_id='SEG-CENTRO')::int]::float8[] $$;

create or replace function ef_ml.resolver(a float8[], g float8[]) returns float8[] language plpgsql immutable as $$
declare n int := array_length(g,1); i int; j int; k int; piv int; t float8; f float8; z float8[] := array_fill(0::float8, array[n]);
begin
  for k in 1..n loop
    piv := k; for i in k+1..n loop if abs(a[i][k]) > abs(a[piv][k]) then piv := i; end if; end loop;
    if piv <> k then
      for j in 1..n loop t := a[k][j]; a[k][j] := a[piv][j]; a[piv][j] := t; end loop;
      t := g[k]; g[k] := g[piv]; g[piv] := t; end if;
    for i in k+1..n loop
      f := a[i][k] / a[k][k];
      for j in k..n loop a[i][j] := a[i][j] - f * a[k][j]; end loop;
      g[i] := g[i] - f * g[k]; end loop;
  end loop;
  for i in reverse n..1 loop
    t := g[i]; for j in i+1..n loop t := t - a[i][j] * z[j]; end loop; z[i] := t / a[i][i]; end loop;
  return z; end $$;

create or replace function ef_ml.m2_preparar(p_modelo text, p_dataset text) returns jsonb language plpgsql as $$
declare med jsonb; sd float8[]; begin
  select jsonb_build_object(
    'edad', percentile_cont(0.5) within group (order by edad), 'puntaje', percentile_cont(0.5) within group (order by puntaje),
    'ingreso_anual', percentile_cont(0.5) within group (order by ingreso_anual), 'dependientes', percentile_cont(0.5) within group (order by dependientes),
    'tarifa', percentile_cont(0.5) within group (order by tarifa))
  into med from ef_ds.m2_obs where dataset_id = p_dataset and particion = 'entrenamiento';
  delete from ef_ml.m2_x where modelo_id = p_modelo;
  insert into ef_ml.m2_x
  select p_modelo, o.cliente_id, o.instante, o.particion, o.segmento_id, e.y, ef_ml.m2_vector(o, med)
  from ef_ds.m2_obs o join ef_ds.m2_etiqueta e using (dataset_id, cliente_id, instante) where o.dataset_id = p_dataset;
  select array_agg(s order by i) into sd from (
    select i, coalesce(stddev_samp(x[i]), 0) s from ef_ml.m2_x, generate_subscripts(x, 1) i
    where modelo_id = p_modelo and particion = 'entrenamiento' group by i) q;
  return jsonb_build_object('medianas', med, 'sd', to_jsonb(sd)); end $$;

create or replace function ef_ml.m2_ajustar(p_modelo text, p_lambda float8, p_sd float8[], p_iter int default 12, p_tol float8 default 1e-6)
returns float8[] language plpgsql as $$
declare n int := array_length(p_sd,1); b float8[] := array_fill(0::float8, array[n]); eta text; aggs text; i int; j int; k int;
  v float8[]; g float8[]; h float8[]; d float8[]; it int; ll float8; ll_prev float8 := null; pen float8;
begin
  select string_agg(format('x[%s]*$1[%s]', i, i), '+') into eta from generate_series(1, n) i;
  select string_agg(a, ',' order by o) into aggs from (
    select i o, format('sum((y - pr) * x[%s])', i) a from generate_series(1, n) i
    union all select 1000 + i*100 + j, format('sum(pr * (1 - pr) * x[%s] * x[%s])', i, j) from generate_series(1, n) i, generate_series(1, n) j where j >= i
    union all select 99999, 'sum(y * ln(greatest(pr,1e-12)) + (1 - y) * ln(greatest(1 - pr,1e-12)))') q;
  for it in 1..p_iter loop
    execute format('select array[%s]::float8[] from (select y, x, 1 / (1 + exp(-greatest(-30, least(30, %s)))) pr from ef_ml.m2_x where modelo_id = %L and particion = ''entrenamiento'') s', aggs, eta, p_modelo)
      into v using b;
    g := v[1:n]; k := n; h := array_fill(0::float8, array[n, n]);
    for i in 1..n loop for j in i..n loop k := k + 1; h[i][j] := v[k]; h[j][i] := v[k]; end loop; end loop;
    ll := v[k + 1]; pen := 0;
    for i in 2..n loop
      g[i] := g[i] - 2 * p_lambda * p_sd[i]^2 * b[i]; h[i][i] := h[i][i] + 2 * p_lambda * p_sd[i]^2; pen := pen + p_lambda * (p_sd[i] * b[i])^2; end loop;
    d := ef_ml.resolver(h, g);
    for i in 1..n loop b[i] := b[i] + d[i]; end loop;
    insert into ef_ml.m2_traza values (p_modelo, it, ll - pen, (select max(abs(z)) from unnest(d) z));
    exit when ll_prev is not null and abs(ll - ll_prev) < p_tol * abs(ll_prev);
    ll_prev := ll;
  end loop;
  return b; end $$;

create or replace function ef_ml.m2_puntuar(p_modelo text, p_b float8[]) returns bigint language plpgsql as $$
declare eta text; v_n bigint; begin
  select string_agg(format('x[%s]*%s', i, p_b[i]), '+') into eta from generate_series(1, array_length(p_b,1)) i;
  delete from ef_ml.m2_score where modelo = p_modelo;
  execute format('insert into ef_ml.m2_score select %L, cliente_id, instante, particion, segmento_id, y, 1 / (1 + exp(-greatest(-30, least(30, %s)))) from ef_ml.m2_x where modelo_id = %L', p_modelo, eta, p_modelo);
  get diagnostics v_n = row_count; return v_n; end $$;

create or replace function ef_ml.m2_referencia(p_dataset text) returns bigint language plpgsql as $$
declare v_n bigint; begin
  delete from ef_ml.m2_score where modelo = 'REF_REGLA';
  insert into ef_ml.m2_score
  select 'REF_REGLA', o.cliente_id, o.instante, o.particion, o.segmento_id, e.y,
         (o.contrato = 'month_to_month')::int + 1.0 / (2 + o.antig_meses)
  from ef_ds.m2_obs o join ef_ds.m2_etiqueta e using (dataset_id, cliente_id, instante) where o.dataset_id = p_dataset;
  get diagnostics v_n = row_count; return v_n; end $$;

create or replace function ef_ml.m2_evaluar(p_modelo text, p_particion text, p_umbral float8)
returns table(segmento text, n bigint, contactados bigint, pct_contacto numeric, vp bigint, fp bigint, fn bigint, vn bigint,
              captura_pct numeric, precision_pct numeric, tasa_base_pct numeric, lift numeric) language sql stable as $$
  with s as (select coalesce(segmento_id,'?') seg, y, (score >= p_umbral) c from ef_ml.m2_score
             where modelo = p_modelo and particion = p_particion and y is not null),
  g as (select 'TOTAL' seg, y, c from s union all select seg, y, c from s)
  select seg, count(*), count(*) filter (where c), round(avg(c::int) * 100, 2),
    count(*) filter (where c and y = 1), count(*) filter (where c and y = 0), count(*) filter (where not c and y = 1), count(*) filter (where not c and y = 0),
    round(count(*) filter (where c and y = 1)::numeric / nullif(count(*) filter (where y = 1), 0) * 100, 2),
    round(count(*) filter (where c and y = 1)::numeric / nullif(count(*) filter (where c), 0) * 100, 2),
    round(avg(y) * 100, 2),
    round((count(*) filter (where c and y = 1)::numeric / nullif(count(*) filter (where c), 0)) / nullif(avg(y), 0), 2)
  from g group by seg order by seg = 'TOTAL' desc, seg $$;

create or replace function ef_ml.m2_umbral(p_modelo text, p_capacidad float8 default 0.15) returns float8 language sql stable as $$
  select percentile_cont(1 - p_capacidad) within group (order by score) from ef_ml.m2_score where modelo = p_modelo and particion = 'validacion' $$;
