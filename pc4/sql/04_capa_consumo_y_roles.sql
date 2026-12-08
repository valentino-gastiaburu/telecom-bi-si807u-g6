-- PC4 · 04 capa de consumo y roles (migración p4_capa_consumo_y_roles). Las políticas se reemplazan en 14_politicas.sql.
create table p4_bi.snap_kpi(corte_n int not null, mes date not null, segmento_id text not null, ingresos numeric not null, reclamos int not null, clientes int not null, primary key (corte_n, mes, segmento_id));
create table p4_bi.snap_detalle(corte_n int not null, factura_id text not null, version int not null, cliente_id text not null, mes date not null, segmento_id text not null, monto numeric not null, primary key (corte_n, factura_id));
create table p4_bi.acceso(rol text not null, segmento_id text not null references p4_core.segmento, primary key (rol, segmento_id));

do $$ begin
  if not exists (select 1 from pg_roles where rolname='p4_supervisor') then create role p4_supervisor nologin; end if;
  if not exists (select 1 from pg_roles where rolname='p4_restringido') then create role p4_restringido nologin; end if;
end $$;
insert into p4_bi.acceso values ('p4_supervisor','SEG-NORTE'),('p4_supervisor','SEG-CENTRO'),('p4_restringido','SEG-NORTE');

alter table p4_bi.snap_kpi enable row level security;
alter table p4_bi.snap_detalle enable row level security;
alter table p4_bi.acceso enable row level security;
create policy p_kpi on p4_bi.snap_kpi for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where a.rol = current_user));
create policy p_det on p4_bi.snap_detalle for select to p4_supervisor, p4_restringido
  using (segmento_id in (select a.segmento_id from p4_bi.acceso a where a.rol = current_user));
create policy p_acc on p4_bi.acceso for select to p4_supervisor, p4_restringido using (rol = current_user);

-- corte efectivo: el fijado por la sesión o, si no hay, el último publicado
create function p4_bi.corte_efectivo() returns int language sql stable security definer set search_path = p4_core, pg_temp as $$
  select coalesce(nullif(current_setting('p4.corte', true), '')::int, (select corte_n from p4_core.publicado where id = 1)) $$;
create function p4_bi.fijar_corte(p_corte_id text) returns text language plpgsql security definer set search_path = p4_core, pg_temp as $$
declare v int; begin
  select corte_n into v from p4_core.corte where corte_id = p_corte_id;
  if v is null then raise exception 'corte inexistente: %', p_corte_id; end if;
  perform set_config('p4.corte', v::text, false); return p_corte_id; end $$;
create function p4_bi.soltar_corte() returns void language sql as $$ select set_config('p4.corte','',false)::text::void $$;

create view p4_bi.v_corte_visible as
  select c.corte_id, c.corte_n, c.publicado_en from p4_core.corte c where c.corte_n = p4_bi.corte_efectivo();
create view p4_bi.v_kpi with (security_invoker = true) as
  select c.corte_id, k.corte_n, k.mes, k.segmento_id, k.ingresos, k.reclamos, k.clientes,
         case when k.clientes > 0 then round(k.reclamos * 1000.0 / k.clientes, 2) end as reclamos_x1000
  from p4_bi.snap_kpi k join p4_bi.v_corte_visible c on c.corte_n = k.corte_n;
create view p4_bi.v_detalle with (security_invoker = true) as
  select c.corte_id, d.corte_n, d.factura_id, d.version, d.cliente_id, d.mes, d.segmento_id, d.monto
  from p4_bi.snap_detalle d join p4_bi.v_corte_visible c on c.corte_n = d.corte_n;
create function p4_bi.exportar_detalle(p_segmento text default null) returns setof p4_bi.v_detalle language sql stable as $$
  select * from p4_bi.v_detalle where p_segmento is null or segmento_id = p_segmento $$;

grant usage on schema p4_bi to p4_supervisor, p4_restringido;
grant select on p4_bi.snap_kpi, p4_bi.snap_detalle, p4_bi.acceso, p4_bi.v_corte_visible, p4_bi.v_kpi, p4_bi.v_detalle to p4_supervisor, p4_restringido;
grant execute on function p4_bi.fijar_corte(text), p4_bi.soltar_corte(), p4_bi.corte_efectivo(), p4_bi.exportar_detalle(text) to p4_supervisor, p4_restringido;
-- sin permisos sobre p4_core, p4_cand ni p4_in
revoke all on schema p4_core, p4_cand, p4_in from public;
