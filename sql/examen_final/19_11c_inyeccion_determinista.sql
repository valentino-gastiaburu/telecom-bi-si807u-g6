
do $do$ declare src text; begin
  select pg_get_functiondef('ef_ctl.preparar_salida(text,text,text,timestamp,text,text)'::regprocedure) into src;
  src := replace(src, $a$delete from cand_pred where cand_id = c and abs(hashtext(entidad)) % 10 = 0;$a$,
    $b$delete from cand_pred where cand_id = c and (entidad, horizonte) in (select entidad, horizonte from cand_pred where cand_id = c order by entidad, horizonte limit greatest(1, (select count(*) from cand_pred where cand_id = c) / 10));$b$);
  src := replace(src, $a$update cand_pred set valor = null where cand_id = c and abs(hashtext(entidad)) % 50 = 0;$a$,
    $b$update cand_pred set valor = null where cand_id = c and (entidad, horizonte) in (select entidad, horizonte from cand_pred where cand_id = c order by entidad, horizonte limit greatest(1, (select count(*) from cand_pred where cand_id = c) / 50));$b$);
  src := replace(src, $a$insert into cand_pred select * from cand_pred where cand_id = c and abs(hashtext(entidad)) % 50 = 0;$a$,
    $b$insert into cand_pred select * from cand_pred where cand_id = c and (entidad, horizonte) in (select entidad, horizonte from cand_pred where cand_id = c order by entidad, horizonte limit greatest(1, (select count(*) from cand_pred where cand_id = c) / 50));$b$);
  if position('hashtext' in src) > 0 then raise exception 'reemplazo incompleto'; end if;
  execute src;
end $do$;
