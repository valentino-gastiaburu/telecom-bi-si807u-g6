
create or replace function ef_bi.segmentos_permitidos() returns setof text language sql stable security invoker as $$
  select a.segmento_id from ef_bi.acceso a
  where pg_has_role(current_user, a.rol, 'member')
     or a.rol = (select u.perfil from ef_bi.usuario_perfil u where u.user_id = (select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid)) $$;
grant select on ef_bi.acceso to p4_supervisor, p4_restringido, authenticated;
alter table ef_bi.usuario_perfil enable row level security;
create policy p_up on ef_bi.usuario_perfil for select using (user_id = (select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid));
grant select on ef_bi.usuario_perfil to authenticated;
alter table ef_ds.m1_vintage enable row level security;
create policy p_vint on ef_ds.m1_vintage for select to p4_supervisor, p4_restringido, authenticated
  using (ef_ds.segmento_de(sede_id, ((mes + interval '1 month') - interval '1 day')::date) in (select ef_bi.segmentos_permitidos()));
grant select on tel_trusted.sede_hist to p4_supervisor, p4_restringido, authenticated;
grant select on ef_ctl.segmento to p4_supervisor, p4_restringido, authenticated;
