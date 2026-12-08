-- PC4 · 11 medición (migración p4_rendimiento_medicion). Una repetición de calentamiento (rep 0) y orden alternado entre estrategias.
create function p4_perf.medir(p_consulta text, p_perfil text, p_reps int) returns int language plpgsql as $$
declare segs text[]; r int; e text; est text[]; ord int; t timestamptz; n bigint; fn text;
begin
  segs := case p_perfil when 'supervisor' then array['SEG-NORTE','SEG-CENTRO'] else array['SEG-NORTE'] end;
  for r in 0..p_reps loop
    est := case when r % 2 = 1 then array['directa','optimizada'] else array['optimizada','directa'] end;
    ord := 0;
    foreach e in array est loop
      ord := ord + 1;
      fn := case p_consulta when 'Q1' then case e when 'directa' then 'q1_d' else 'q1_o' end
                            when 'Q2' then case e when 'directa' then 'q2_d' else 'q2_o' end
                            else 'q3' end;
      t := clock_timestamp();
      execute 'select count(*) from p4_perf.'||fn||'($1)' into n using segs;
      insert into p4_perf.medicion(estrategia, consulta, perfil, rep, orden, ms, filas)
        values (e, p_consulta, p_perfil, r, ord, extract(epoch from clock_timestamp() - t)*1000, n);
    end loop;
  end loop;
  return p_reps; end $$;
-- Uso: select p4_perf.refrescar(); select p4_perf.medir('Q1','supervisor',7); (repetir para Q2, Q3 y perfil restringido)
-- Resumen: select consulta, perfil, estrategia, percentile_cont(0.5) within group (order by ms) mediana, max(ms) maximo
--          from p4_perf.medicion where rep > 0 group by 1,2,3 order by 1,2,3;
