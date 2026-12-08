
create or replace function ef_ml.verificar_protocolo(p_tarea text, p_modelo text) returns jsonb language plpgsql as $$
declare pr timestamptz; me timestamptz; prev bigint; begin
  select declarado_en into pr from ef_ctl.protocolo where tarea = p_tarea;
  select entrenado_en into me from ef_ml.modelo where modelo_id = p_modelo;
  select count(*) into prev from ef_ml.metrica where tarea = p_tarea and particion = 'prueba';
  if pr is null then raise exception 'Protocolo de % no declarado', p_tarea; end if;
  if pr >= me then raise exception 'Protocolo de % declarado después del modelo', p_tarea; end if;
  return jsonb_build_object('protocolo_declarado', pr, 'modelo_registrado', me, 'aperturas_previas_prueba', prev); end $$;

create or replace function ef_ml.evaluar_prueba_m1(p_run text) returns jsonb language plpgsql as $$
declare v jsonb := ef_ml.verificar_protocolo('M1','M1-v1.0'); begin
  delete from ef_ml.m1_pred where dataset_id = 'DS-M1-v1-C4' and modelo = 'M1-v1.0';
  insert into ef_ml.m1_pred select dataset_id, 'M1-v1.0', sede_id, origen, h, mes_obj, yhat from ef_ml.m1_pred where dataset_id = 'DS-M1-v1-C4' and modelo = 'CAND_w9_lin';
  insert into ef_ml.metrica(tarea, modelo, es_referencia, particion, ventana, poblacion, segmento, horizonte, metrica, valor, n, run_id)
  with e as (
    select * from ef_ml.m1_error x where dataset_id = 'DS-M1-v1-C4' and particion = 'prueba' and modelo in ('M1-v1.0','REF_PERSISTENCIA','REF_ESTACIONAL')
      and (select count(*) from ef_ml.m1_error z where z.dataset_id = x.dataset_id and z.sede_id = x.sede_id and z.origen = x.origen and z.h = x.h
           and z.modelo in ('M1-v1.0','REF_PERSISTENCIA','REF_ESTACIONAL')) = 3),
  g as (select modelo, h, 'TOTAL' seg, abs_err, error, ape from e union all select modelo, h, segmento_id, abs_err, error, ape from e)
  select 'M1', modelo, modelo like 'REF_%', 'prueba', 'orígenes 2026-08-05 a 2026-10-05; meses objetivo ago-oct 2026',
         '12 sedes, etiqueta madura, misma población para modelo y referencias', seg, h, m.metrica, m.valor, count(*) over (partition by modelo, h, seg, m.metrica), p_run
  from (select modelo, h, seg, round(avg(abs_err),2) mae, round(sqrt(avg(error^2)),2) rmse, round(avg(ape)*100,3) mape, count(*) n from g group by 1,2,3) a
  cross join lateral (values ('MAE', a.mae), ('RMSE', a.rmse), ('MAPE_pct', a.mape), ('n', a.n::numeric)) m(metrica, valor)
  join g on false or true where false;
  return v; end $$;
