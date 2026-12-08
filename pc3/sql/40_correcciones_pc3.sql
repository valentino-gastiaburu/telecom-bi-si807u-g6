-- Objetos agregados al atender las observaciones de la revisión (proyecto bi-si807u-telecom, 2026-11-29)
-- 1) Control de la transformación JSON Lines -> tel_raw.raw_interacciones
create table if not exists tel_ctl.control_jsonl(
  archivo text primary key, lote text not null, intento int not null,
  lineas int not null, lineas_validas int not null, err_json int not null, err_campos int not null,
  err_obligatorios int not null, err_tipos int not null, suma_huella bigint not null,
  es_prueba_errores boolean not null default false, verificado_en timestamptz not null default now());
-- Cargar con: python generador/verificar_jsonl.py jsonl --salida resultados/verificacion_jsonl.csv  (resultados/verificacion_jsonl.csv)
create or replace view tel_ctl.v_control_jsonl as
select c.archivo, c.lote, c.intento, c.lineas as lineas_jsonl, r.n as filas_raw, c.lineas - coalesce(r.n,0) as dif_filas,
       c.lineas_validas, (c.err_json+c.err_campos+c.err_obligatorios+c.err_tipos) as lineas_con_error,
       c.suma_huella as huella_jsonl, r.s as huella_raw, (c.suma_huella = r.s) as contenido_igual, c.es_prueba_errores
from tel_ctl.control_jsonl c
left join (select lote, intento::int intento, count(*) n,
                  sum(('x'||substr(md5(concat_ws(';',evento_id,cliente_id,fecha_evento,tipo,canal,motivo,duracion_min,resuelto,fecha_resolucion,version)),1,8))::bit(32)::bigint) s
            from tel_raw.raw_interacciones group by 1,2) r on r.lote=c.lote and r.intento=c.intento;

-- 2) Un solo publicador a la vez (la función tel_ctl.cargar_lote, en 30_funciones_supabase.sql, toma el candado)
create table if not exists tel_ctl.bloqueo_log(
  id bigserial primary key, intentado_en timestamptz not null default now(), lote text, intento int,
  resultado text not null, corte_visible_al_momento text);
create or replace function tel_ctl.probar_bloqueo(p_segundos int default 20) returns jsonb
language plpgsql as $f$
begin
  if not pg_try_advisory_xact_lock(807,1) then return jsonb_build_object('estado','PUBLICADOR_OCUPADO'); end if;
  perform pg_sleep(p_segundos);
  return jsonb_build_object('estado','CANDADO_LIBERADO','segundos',p_segundos);
end $f$;

-- 3) Matriz de conciliación K1/K2 (independiente, SQL, vista, tablero) del corte C3
create table if not exists tel_ctl.matriz_p6(
  corte_id text not null, mes date not null, region text not null,
  k1_independiente numeric, k1_sql numeric, k1_vista numeric, k2_independiente int, k2_sql int, k2_vista int,
  dif_k1_max numeric, dif_k2_max int, tol_k1 numeric not null default 0.01, tol_k2 int not null default 0,
  coincide boolean, k1_tablero numeric, k2_tablero int, incluye_tablero boolean not null default false,
  filtros_tablero text, generado_en timestamptz not null default now(), primary key (corte_id, mes, region));
delete from tel_ctl.matriz_p6 where corte_id='C3';
insert into tel_ctl.matriz_p6(corte_id,mes,region,k1_independiente,k1_sql,k1_vista,k2_independiente,k2_sql,k2_vista,dif_k1_max,dif_k2_max,coincide)
select 'C3', e.mes, e.region, e.k1, s.k1_ingresos, v.k1_ingresos, e.k2, s.k2_clientes, v.k2_clientes,
  greatest(abs(e.k1-s.k1_ingresos), abs(e.k1-v.k1_ingresos)), greatest(abs(e.k2-s.k2_clientes), abs(e.k2-v.k2_clientes)),
  (abs(e.k1-s.k1_ingresos)<=0.01 and abs(e.k1-v.k1_ingresos)<=0.01 and e.k2=s.k2_clientes and e.k2=v.k2_clientes)
from tel_ctl.kpi_esperado e
join tel_curated.kpi(4) s on s.mes=e.mes and s.region=e.region
join tel_curated.v_kpi v on v.mes=e.mes and v.region=e.region
where e.corte='C3';
-- tercera fuente: lo capturado en el tablero (Figuras C-18 y C-19)
update tel_ctl.matriz_p6 set k1_tablero=399392.48, k2_tablero=5010, incluye_tablero=true,
  filtros_tablero='corte=C3; mes=oct-2026; region=Lima'
where corte_id='C3' and mes=date '2026-10-01' and region='Lima';

-- 4) Consumo de recursos y escenarios de costos
create or replace view tel_ctl.v_consumo_recursos as
select now() as medido_en, pg_database_size(current_database())/1048576.0 as disco_mb, 500.0 as limite_free_mb,
  round(100*pg_database_size(current_database())/1048576.0/500.0,1) as uso_free_pct,
  case when pg_database_size(current_database())/1048576.0/500.0>=0.9 then 'ROJO: migrar a Pro o depurar'
       when pg_database_size(current_database())/1048576.0/500.0>=0.7 then 'AMARILLO: planificar migracion'
       else 'VERDE' end as semaforo;
create table if not exists tel_ctl.escenario_costos(
  escenario text primary key, factor_volumen numeric not null, meses int not null, filas_por_mes bigint not null,
  mb_por_mes numeric not null, disco_mb_final numeric not null, plan_requerido text not null,
  egreso_gb_mes numeric not null, costo_plan_usd numeric not null, exceso_disco_usd numeric not null,
  exceso_egreso_usd numeric not null, costo_total_usd_mes numeric not null, supuestos text not null);
-- Filas: base 143 742 643 bytes; 325 bytes por fila; L3 = 24 048 filas; tarifas de supabase.com/pricing (2026-11-23).
-- Escenarios x1, x5, x20, x100 a 12 meses; egreso estimado 0,5 / 15 / 60 / 300 GB al mes.
