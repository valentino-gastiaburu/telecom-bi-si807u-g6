
do $do$ declare src text; begin
  select pg_get_functiondef('ef_ds.m2_instante(text,text,date,timestamp)'::regprocedure) into src;
  src := replace(src,
    $a$count(*) filter (where tipo='reclamo' and not coalesce(fecha_resolucion < t::date, false)) ab$a$,
    $b$count(*) filter (where tipo='reclamo' and fecha_evento >= (m - interval '1 month')::date and fecha_evento < m and not coalesce(fecha_resolucion < t::date, false)) ab$b$);
  if position('fecha_evento >= (m - interval' in src) = 0 then raise exception 'reemplazo no aplicado'; end if;
  execute src;
end $do$;
comment on column ef_ds.m2_obs.reclamos_abiertos is 'Reclamos con evento en el mes cerrado anterior al instante y sin resolución conocida antes del instante.';
