#!/usr/bin/env python3
"""Calculo independiente de KPIs por corte (C0..C3) a partir de los CSV. Uso: kpi_esperado.py <csv_dir>"""
import sys, pandas as pd, numpy as np
d = sys.argv[1]
cli = pd.read_csv(f"{d}/dim_cliente.csv", parse_dates=["fecha_alta", "fecha_baja"])
sede = pd.read_csv(f"{d}/dim_sede_hist.csv", parse_dates=["vigente_desde", "vigente_hasta"])
fb = pd.read_csv(f"{d}/raw_facturacion.csv", parse_dates=["mes_facturacion"])
eb = pd.read_csv(f"{d}/raw_interacciones.csv", parse_dates=["fecha_evento", "fecha_resolucion"])
ok = set(cli.cliente_id)
alta = cli.set_index("cliente_id").fecha_alta
def region_en(cliente_ids, fecha):  # sede SCD2: desde inclusivo, hasta exclusivo
    s = cli.set_index("cliente_id").sede_id
    m = pd.DataFrame({"sede_id": s.loc[cliente_ids].values, "f": fecha.values})
    m = m.merge(sede, on="sede_id")
    m = m[(m.f >= m.vigente_desde) & (m.vigente_hasta.isna() | (m.f < m.vigente_hasta))]
    return m.region.values
def vigentes(df, clave, validez):
    df = df[validez].drop_duplicates(subset=[c for c in df.columns if c not in ("intento", "fecha_carga")])
    return df.sort_values("version").groupby(clave).tail(1)
res = []
for k, corte in enumerate(["C0", "C1", "C2", "C3"]):
    lotes = [f"L{i}" for i in range(k + 1)]
    b = fb[fb.lote.isin(lotes)]
    b = vigentes(b, "factura_id", (b.monto > 0) & b.monto.notna() & b.cliente_id.isin(ok))
    b = b.assign(region=region_en(b.cliente_id, b.mes_facturacion + pd.offsets.MonthEnd(0)))
    e = eb[eb.lote.isin(lotes)]
    e = e.assign(a=e.cliente_id.map(alta))
    e = vigentes(e, "evento_id", e.cliente_id.isin(ok) & (e.fecha_evento >= e.a))
    e = e.assign(mes=e.fecha_evento.dt.to_period("M").dt.to_timestamp(), region=region_en(e.cliente_id, e.fecha_evento))
    k1 = b.groupby(["mes_facturacion", "region"]).agg(K1_ingresos=("monto", "sum"), K2_clientes=("cliente_id", "nunique")).reset_index()
    k1 = k1.rename(columns={"mes_facturacion": "mes"})
    k1["K3_arpu"] = k1.K1_ingresos / k1.K2_clientes
    k1 = k1.sort_values(["region", "mes"])
    k1["K4_var_mom"] = k1.groupby("region").K1_ingresos.pct_change()
    rc = e[e.tipo == "reclamo"].groupby(["mes", "region"]).size().rename("reclamos").reset_index()
    k1 = k1.merge(rc, how="left", on=["mes", "region"]).fillna({"reclamos": 0})
    k1["K5_reclamos_x1000"] = k1.reclamos / k1.K2_clientes * 1000
    # K6: churn mensual por region de la sede vigente a fin de mes (usa CRM, no depende del corte)
    ch = []
    for mes in k1.mes.unique():
        ini = pd.Timestamp(mes)
        act = cli[(cli.fecha_alta < ini) & (cli.fecha_baja.isna() | (cli.fecha_baja >= ini))]
        baj = act[(act.fecha_baja.notna()) & (act.fecha_baja < ini + pd.offsets.MonthBegin(1))]
        for df_, n in ((act, "act"), (baj, "baj")):
            r = region_en(df_.cliente_id, pd.Series([ini + pd.offsets.MonthEnd(0)] * len(df_)))
            ch.append(pd.DataFrame({"mes": ini, "region": r, n: 1}).groupby(["mes", "region"]).sum().reset_index())
    a = pd.concat([c for c in ch[0::2]]); bj = pd.concat([c for c in ch[1::2]])
    c6 = a.merge(bj, how="left", on=["mes", "region"]).fillna(0)
    c6["K6_churn_mensual"] = c6.baj / c6.act
    k1 = k1.merge(c6[["mes", "region", "K6_churn_mensual"]], how="left", on=["mes", "region"])
    k1.insert(0, "corte", corte)
    res.append(k1.drop(columns="reclamos"))
r = pd.concat(res)
r["mes"] = r.mes.dt.strftime("%Y-%m-%d")
r.round(4).to_csv(f"{d}/kpi_esperado_por_corte.csv", index=False)
print(r.groupby("corte").K1_ingresos.sum().round(2))
