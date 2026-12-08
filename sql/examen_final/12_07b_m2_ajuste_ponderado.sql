
create table if not exists ef_ml.m2_prep(modelo_id text primary key, prep jsonb, creado timestamptz default clock_timestamp());
alter table ef_ml.m2_x add column if not exists peso float8 not null default 1;
drop function if exists ef_ml.m2_ajustar(text, float8, float8[], int, float8);
drop function if exists ef_ml.m2_puntuar(text, float8[]);

-- Matriz reducida: subconjunto de predictores y muestreo caso-control reproducible en entrenamiento
-- (todas las bajas; no bajas con abs(hashtext(cliente_id||instante||semilla)) % k = 0, peso k)
create or replace function ef_ml.m2_reducir(p_base text, p_matriz text, p_idx int[], p_k int, p_semilla int) returns bigint language plpgsql as $$
declare v_n bigint; begin
  delete from ef_ml.m2_x where modelo_id = p_matriz;
  insert into ef_ml.m2_x(modelo_id, cliente_id, instante, particion, segmento_id, y, x, peso)
  select p_matriz, cliente_id, instante, particion, segmento_id, y, array(select x[i] from unnest(p_idx) with ordinality u(i, o) order by o),
         case when particion = 'entrenamiento' and y = 0 then p_k else 1 end
  from ef_ml.m2_x
  where modelo_id = p_base
    and (particion <> 'entrenamiento' or y = 1 or abs(hashtext(cliente_id || instante::text || p_semilla::text)) % p_k = 0);
  get diagnostics v_n = row_count; return v_n; end $$;

create or replace function ef_ml.m2_ajustar(p_matriz text, p_traza text, p_lambda float8, p_sd float8[], p_iter int default 12, p_tol float8 default 1e-7)
returns float8[] language plpgsql as $$
declare n int := array_length(p_sd,1); b float8[] := array_fill(0::float8, array[n]); eta text; aggs text; ii int; jj int; k int;
  v float8[]; g float8[]; h float8[]; d float8[]; it int; ll float8; ll_prev float8 := null; pen float8;
begin
  select string_agg(format('x[%s]*$1[%s]', q.c, q.c), '+') into eta from generate_series(1, n) q(c);
  select string_agg(q.a, ',' order by q.o) into aggs from (
    select s.c o, format('sum(peso * (y - pr) * x[%s])', s.c) a from generate_series(1, n) s(c)
    union all select 1000 + s1.c*100 + s2.c, format('sum(peso * pr * (1 - pr) * x[%s] * x[%s])', s1.c, s2.c) from generate_series(1, n) s1(c), generate_series(1, n) s2(c) where s2.c >= s1.c
    union all select 99999, 'sum(peso * (y * ln(greatest(pr,1e-12)) + (1 - y) * ln(greatest(1 - pr,1e-12))))') q;
  delete from ef_ml.m2_traza where modelo_id = p_traza;
  for it in 1..p_iter loop
    execute format('select array[%s]::float8[] from (select y, x, peso, 1 / (1 + exp(-greatest(-30, least(30, %s)))) pr from ef_ml.m2_x where modelo_id = %L and particion = ''entrenamiento'') s', aggs, eta, p_matriz)
      into v using b;
    g := v[1:n]; k := n; h := array_fill(0::float8, array[n, n]);
    for ii in 1..n loop for jj in ii..n loop k := k + 1; h[ii][jj] := v[k]; h[jj][ii] := v[k]; end loop; end loop;
    ll := v[k + 1]; pen := 0;
    for ii in 2..n loop
      g[ii] := g[ii] - 2 * p_lambda * p_sd[ii]^2 * b[ii]; h[ii][ii] := h[ii][ii] + 2 * p_lambda * p_sd[ii]^2; pen := pen + p_lambda * (p_sd[ii] * b[ii])^2; end loop;
    d := ef_ml.resolver(h, g);
    for ii in 1..n loop b[ii] := b[ii] + d[ii]; end loop;
    insert into ef_ml.m2_traza values (p_traza, it, ll - pen, (select max(abs(z)) from unnest(d) z));
    exit when ll_prev is not null and abs(ll - ll_prev) < p_tol * abs(ll_prev);
    ll_prev := ll;
  end loop;
  return b; end $$;

create or replace function ef_ml.m2_puntuar(p_matriz text, p_modelo text, p_b float8[]) returns bigint language plpgsql as $$
declare eta text; v_n bigint; begin
  select string_agg(format('x[%s]*%s', q.c, p_b[q.c]), '+') into eta from generate_series(1, array_length(p_b,1)) q(c);
  delete from ef_ml.m2_score where modelo = p_modelo;
  execute format('insert into ef_ml.m2_score select %L, cliente_id, instante, particion, segmento_id, y, 1 / (1 + exp(-greatest(-30, least(30, %s)))) from ef_ml.m2_x where modelo_id = %L', p_modelo, eta, p_matriz);
  get diagnostics v_n = row_count; return v_n; end $$;
