
-- 17 · API del tablero web (Vercel + Supabase Auth)
-- El tablero consulta solo funciones del esquema public con la sesión del usuario.
-- Las funciones de datos son SECURITY INVOKER: la seguridad por filas de ef_bi, ef_out, ef_ds y p4_bi decide qué ve cada perfil.
-- Solo los metadatos de operación (publicaciones, alertas, umbrales, corridas) se leen con SECURITY DEFINER,
-- y exigen un usuario con perfil asignado.

-- 1. Identidad del usuario: auth.uid() lee el sujeto del token en cualquiera de sus dos formatos
create or replace function ef_bi.segmentos_permitidos() returns setof text language sql stable as $f$
  select a.segmento_id from ef_bi.acceso a
  where pg_has_role(current_user, a.rol, 'member')
     or a.rol = (select u.perfil from ef_bi.usuario_perfil u where u.user_id = auth.uid()) $f$;

drop policy if exists p_up on ef_bi.usuario_perfil;
create policy p_up on ef_bi.usuario_perfil for select using (user_id = auth.uid());

-- 2. La capa de consumo de la PC4 también responde al usuario autenticado, con el mismo mapa de perfiles
grant usage on schema p4_bi to authenticated;
grant select on p4_bi.snap_kpi, p4_bi.snap_detalle, p4_bi.puente_publicado to authenticated;
drop policy if exists p_kpi_auth on p4_bi.snap_kpi;
drop policy if exists p_det_auth on p4_bi.snap_detalle;
drop policy if exists p_pte_auth on p4_bi.puente_publicado;
create policy p_kpi_auth on p4_bi.snap_kpi for select to authenticated using (segmento_id in (select ef_bi.segmentos_permitidos()));
create policy p_det_auth on p4_bi.snap_detalle for select to authenticated using (segmento_id in (select ef_bi.segmentos_permitidos()));
create policy p_pte_auth on p4_bi.puente_publicado for select to authenticated using (segmento_id in (select ef_bi.segmentos_permitidos()));

-- 3. Registro de uso del tablero (evidencia de F8 y F9)
create table if not exists ef_ctl.uso_tablero(
  uso_id bigserial primary key, user_id uuid not null, email text, perfil text,
  vista text not null, filtros jsonb, filas int, nota text, registrado timestamptz not null default clock_timestamp());

-- 4. Funciones del tablero
create or replace function public.tablero_sesion() returns jsonb language sql stable security invoker set search_path = '' as $f$
  select jsonb_build_object(
    'user_id', auth.uid(),
    'email', auth.jwt() ->> 'email',
    'perfil', (select u.perfil from ef_bi.usuario_perfil u where u.user_id = auth.uid()),
    'segmentos', (select coalesce(jsonb_agg(s order by s), '[]'::jsonb) from ef_bi.segmentos_permitidos() s)) $f$;

create or replace function public.tablero_meta() returns jsonb language plpgsql stable security definer set search_path = '' as $f$
begin
  if not exists (select 1 from ef_bi.usuario_perfil u where u.user_id = auth.uid()) then
    raise exception 'usuario sin perfil asignado';
  end if;
  return jsonb_build_object(
    'corte', (select jsonb_build_object('corte_id', c.corte_id, 'corte_n', c.corte_n, 'publicado_en', c.publicado_en)
              from tel_ctl.corte c join tel_ctl.publicado p on p.corte_n = c.corte_n where p.id = 1),
    'publicaciones', (select jsonb_agg(to_jsonb(v) order by v.tarea) from ef_bi.v_publicacion v),
    'alertas', (select jsonb_agg(jsonb_build_object('alerta_id', a.alerta_id, 'tarea', d.tarea, 'indicador', a.indicador,
                  'valor', a.valor, 'umbral', a.umbral, 'accion', a.accion, 'responsable', a.responsable,
                  'estado', a.estado, 'creada_en', a.creada_en, 'atendida_en', a.atendida_en, 'nota', a.nota) order by a.alerta_id)
                from ef_ctl.alerta a join ef_ctl.medicion d using (med_id) where d.detalle ->> 'entorno' = 'ef_out'),
    'umbrales', (select jsonb_agg(to_jsonb(u) order by u.tarea, u.indicador) from ef_ctl.umbral u),
    'corridas', (select jsonb_agg(jsonb_build_object('run_id', r.run_id, 'flujo', r.flujo, 'estado', r.estado, 'entorno', r.entorno,
                  'servicio', r.servicio, 'identidad', r.identidad, 'iniciado', r.iniciado, 'terminado', r.terminado,
                  'etapas', (select jsonb_agg(jsonb_build_object('etapa', e.etapa, 'estado', e.estado, 'filas', e.filas) order by e.orden)
                             from ef_ctl.etapa e where e.run_id = r.run_id)) order by r.iniciado desc)
                 from (select * from ef_ctl.corrida order by iniciado desc limit 15) r));
end $f$;

create or replace function public.tablero_kpi() returns setof ef_bi.kpi_snap language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.kpi_snap order by mes, segmento_id $f$;

create or replace function public.tablero_ingresos() returns setof ef_bi.v_ingresos language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.v_ingresos order by segmento_id, mes, tipo $f$;

create or replace function public.tablero_pronostico() returns setof ef_bi.v_pronostico_sede language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.v_pronostico_sede order by segmento_id, sede_id, horizonte $f$;

create or replace function public.tablero_riesgo(p_segmento text default null, p_solo_contactar boolean default true)
returns setof ef_bi.v_riesgo_baja language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.v_riesgo_baja
  where (p_segmento is null or segmento_id = p_segmento) and (not p_solo_contactar or contactar)
  order by segmento_id, prioridad_en_segmento $f$;

create or replace function public.tablero_cubo(p_mes date) returns setof ef_bi.v_cubo_ingresos language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.v_cubo_ingresos
  where mes = p_mes and corte_n = (select corte_n from tel_ctl.publicado where id = 1)
  order by nivel, segmento_id, sede_id $f$;

create or replace function public.tablero_detalle(p_mes date, p_segmento text, p_sede text default null)
returns setof ef_bi.detalle_factura language sql stable security invoker set search_path = '' as $f$
  select * from ef_bi.detalle_factura
  where mes = p_mes and segmento_id = p_segmento and (p_sede is null or sede_id = p_sede)
    and corte_n = (select corte_n from tel_ctl.publicado where id = 1)
  order by sede_id, factura_id $f$;

create or replace function public.tablero_pc4_kpi() returns setof p4_bi.snap_kpi language sql stable security invoker set search_path = '' as $f$
  select * from p4_bi.snap_kpi order by corte_n, mes, segmento_id $f$;

create or replace function public.tablero_pc4_puente() returns setof p4_bi.puente_publicado language sql stable security invoker set search_path = '' as $f$
  select * from p4_bi.puente_publicado order by medida, mes, segmento_id $f$;

create or replace function public.tablero_pc4_detalle(p_corte int, p_mes date, p_segmento text)
returns setof p4_bi.snap_detalle language sql stable security invoker set search_path = '' as $f$
  select * from p4_bi.snap_detalle where corte_n = p_corte and mes = p_mes and segmento_id = p_segmento order by factura_id $f$;

create or replace function public.tablero_registrar(p_vista text, p_filtros jsonb, p_filas int, p_nota text default null)
returns bigint language plpgsql volatile security definer set search_path = '' as $f$
declare v bigint; v_perfil text;
begin
  select u.perfil into v_perfil from ef_bi.usuario_perfil u where u.user_id = auth.uid();
  if v_perfil is null then raise exception 'usuario sin perfil asignado'; end if;
  insert into ef_ctl.uso_tablero(user_id, email, perfil, vista, filtros, filas, nota)
  values (auth.uid(), auth.jwt() ->> 'email', v_perfil, left(p_vista, 40), p_filtros, p_filas, left(p_nota, 2000))
  returning uso_id into v;
  return v;
end $f$;

-- 5. Permisos: solo usuarios autenticados
do $f$ declare f text; begin
  foreach f in array array['tablero_sesion()', 'tablero_meta()', 'tablero_kpi()', 'tablero_ingresos()', 'tablero_pronostico()',
    'tablero_riesgo(text, boolean)', 'tablero_cubo(date)', 'tablero_detalle(date, text, text)', 'tablero_pc4_kpi()',
    'tablero_pc4_puente()', 'tablero_pc4_detalle(int, date, text)', 'tablero_registrar(text, jsonb, int, text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $f$;
