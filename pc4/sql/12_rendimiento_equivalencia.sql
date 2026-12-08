-- PC4 · 12 equivalencia directa frente a optimizada (migración p4_rendimiento_equivalencia). Tolerancia: igualdad exacta.
create function p4_perf.equivalencia() returns table(perfil text, corte_hechos int, corte_catalogo int, filas_directa bigint, filas_optimizada bigint, claves_distintas bigint, dif_max_ingresos numeric, dif_max_reclamos int, resultado text)
language plpgsql as $$
declare p text; h int; c int; segs text[]; nd bigint; nm bigint; kd bigint; di numeric; dr int;
begin
  create temp table if not exists t_d(mes date, segmento_id text, ingresos numeric, reclamos int) on commit drop;
  create temp table if not exists t_m(mes date, segmento_id text, ingresos numeric, reclamos int) on commit drop;
  grant all on t_d, t_m to p4_supervisor, p4_restringido;
  foreach p in array array['p4_supervisor','p4_restringido'] loop
    segs := case p when 'p4_supervisor' then array['SEG-NORTE','SEG-CENTRO'] else array['SEG-NORTE'] end;
    for h, c in select * from (values (3,3),(4,3),(4,4)) v(h,c) loop
      truncate t_d; truncate t_m;
      insert into t_d select a.mes, a.segmento_id, a.ingresos, a.reclamos from p4_perf.agg(h, c) a where a.segmento_id = any(segs);
      execute 'set local role '||p;
      insert into t_m select x.mes, x.segmento_id, x.ingresos, x.reclamos from p4_perf.agg_mat x where x.corte_hechos = h and x.corte_catalogo = c;
      execute 'reset role';
      select count(*) into nd from t_d; select count(*) into nm from t_m;
      select count(*), coalesce(max(abs(coalesce(d.ingresos,0) - coalesce(m.ingresos,0))),0), coalesce(max(abs(coalesce(d.reclamos,0) - coalesce(m.reclamos,0))),0)
        into kd, di, dr from t_d d full join t_m m on d.mes = m.mes and d.segmento_id = m.segmento_id
        where d.mes is null or m.mes is null or d.ingresos <> m.ingresos or d.reclamos <> m.reclamos;
      perfil := p; corte_hechos := h; corte_catalogo := c; filas_directa := nd; filas_optimizada := nm; claves_distintas := kd; dif_max_ingresos := di; dif_max_reclamos := dr;
      resultado := case when nd = nm and kd = 0 then 'EQUIVALENTE' else 'DIFERENTE' end;
      return next;
    end loop;
  end loop;
end $$;
