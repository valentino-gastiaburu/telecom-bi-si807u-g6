
create or replace function ef_ml.evaluar_prueba_m1(p_run text) returns jsonb language plpgsql as $$
declare v jsonb := ef_ml.verificar_protocolo('M1','M1-v1.0'); begin
  delete from ef_ml.m1_pred where dataset_id = 'DS-M1-v1-C4' and modelo = 'M1-v1.0';
  insert into ef_ml.m1_pred select dataset_id, 'M1-v1.0', sede_id, origen, h, mes_obj, yhat from ef_ml.m1_pred where dataset_id = 'DS-M1-v1-C4' and modelo = 'CAND_w9_lin';
  insert into ef_ml.metrica(tarea, modelo, es_referencia, particion, ventana, poblacion, segmento, horizonte, metrica, valor, n, run_id)
  with e as (
    select x.* from ef_ml.m1_error x where x.dataset_id = 'DS-M1-v1-C4' and x.particion = 'prueba' and x.modelo in ('M1-v1.0','REF_PERSISTENCIA','REF_ESTACIONAL')
      and (select count(*) from ef_ml.m1_error z where z.dataset_id = x.dataset_id and z.sede_id = x.sede_id and z.origen = x.origen and z.h = x.h
           and z.modelo in ('M1-v1.0','REF_PERSISTENCIA','REF_ESTACIONAL')) = 3),
  g as (select modelo, h, 'TOTAL'::text seg, abs_err, error, ape from e union all select modelo, h, segmento_id, abs_err, error, ape from e),
  a as (select modelo, h, seg, round(avg(abs_err),2) mae, round(sqrt(avg(error^2)),2) rmse, round(avg(ape)*100,3) mape, count(*) n from g group by 1,2,3)
  select 'M1', a.modelo, a.modelo like 'REF_%', 'prueba', 'orígenes 2026-08-05 a 2026-10-05; meses objetivo ago-oct 2026',
         '12 sedes, etiqueta madura, misma población para modelo y referencias', a.seg, a.h, m.metrica, m.valor, a.n, p_run
  from a cross join lateral (values ('MAE', a.mae), ('RMSE', a.rmse), ('MAPE_pct', a.mape)) m(metrica, valor);
  return v; end $$;

create or replace function ef_ml.evaluar_prueba_m2(p_run text) returns jsonb language plpgsql as $$
declare v jsonb := ef_ml.verificar_protocolo('M2','M2-v1.0');
  u_m float8 := (select (artefacto->>'umbral')::float8 from ef_ml.modelo where modelo_id = 'M2-v1.0');
  u_r float8 := (select umbral from ef_ml.metrica where tarea = 'M2' and modelo = 'REF_REGLA' and particion = 'validacion' order by met_id desc limit 1);
begin
  insert into ef_ml.metrica(tarea, modelo, es_referencia, particion, ventana, poblacion, segmento, metrica, valor, n, umbral, run_id)
  select 'M2', s.modelo, s.modelo = 'REF_REGLA', 'prueba', 'instantes 2026-07-05 a 2026-09-05; bajas jul-oct 2026', 'clientes activos elegibles, etiqueta madura',
         e.segmento, m.metrica, m.valor, e.n, s.u, p_run
  from (values ('M2-v1.0', u_m), ('REF_REGLA', u_r)) s(modelo, u),
  lateral ef_ml.m2_evaluar(s.modelo, 'prueba', s.u) e,
  lateral (values ('captura_pct', e.captura_pct), ('precision_pct', e.precision_pct), ('pct_contacto', e.pct_contacto), ('lift', e.lift),
                  ('vp', e.vp::numeric), ('fp', e.fp::numeric), ('fn', e.fn::numeric), ('vn', e.vn::numeric), ('tasa_base_pct', e.tasa_base_pct)) m(metrica, valor);
  return v || jsonb_build_object('umbral_modelo', u_m, 'umbral_regla', u_r); end $$;
