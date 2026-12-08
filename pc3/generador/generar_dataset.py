#!/usr/bin/env python3
"""Generador determinista del caso Telecom (SI807U PC3/PC4/final).
Uso: python3 generar_dataset.py <carpeta_salida>
Semilla fija: misma salida siempre. Solo requiere numpy y pandas.
Esquema de clientes inspirado en Kaggle 'Customer Churn Prediction Dataset 1M' (isandeep06).
Todo lo demas (facturacion, interacciones, sedes, planes, lotes) es sintetico.
"""
import sys, os, hashlib
import numpy as np
import pandas as pd

SEED = 807
N_CLI = 20000
OBS_INI, OBS_FIN = pd.Timestamp("2025-01-01"), pd.Timestamp("2026-10-31")
MESES = pd.date_range(OBS_INI, OBS_FIN, freq="MS")           # 22 meses
LOTES = ["L0", "L1", "L2", "L3"]
FECHA_CARGA = {"L0": "2026-08-05 06:00:00", "L1": "2026-09-05 06:00:00",
               "L2": "2026-10-05 06:00:00", "L3": "2026-11-05 06:00:00"}
rng = np.random.default_rng(SEED)
out = sys.argv[1] if len(sys.argv) > 1 else "salida"
os.makedirs(out, exist_ok=True)


def lote_natural(ts):
    m = pd.Timestamp(ts).to_period("M")
    if m <= pd.Period("2026-07"): return 0
    return {pd.Period("2026-08"): 1, pd.Period("2026-09"): 2, pd.Period("2026-10"): 3}[m]


# ---------------------------------------------------------------- sedes (SCD2)
sedes_base = [  # sede_id, nombre, region inicial
    ("S01", "Lima Centro", "Lima"), ("S02", "Lima Este", "Lima"), ("S03", "Lima Sur", "Lima"),
    ("S04", "Piura", "Norte"), ("S05", "Trujillo", "Norte"), ("S06", "Chiclayo", "Norte"),
    ("S07", "Arequipa", "Sur"), ("S08", "Cusco", "Sur"), ("S09", "Tacna", "Sur"),
    ("S10", "Huancayo", "Centro"), ("S11", "Ayacucho", "Centro"), ("S12", "Iquitos", "Oriente")]
reorg = {"S06": "Centro", "S11": "Sur", "S09": "Centro"}      # reasignaciones el 2026-03-01
filas = []
for sid, nom, reg in sedes_base:
    if sid in reorg:
        filas.append((sid, nom, reg, "2020-01-01", "2026-03-01"))
        filas.append((sid, nom, reorg[sid], "2026-03-01", None))
    else:
        filas.append((sid, nom, reg, "2020-01-01", None))
dim_sede = pd.DataFrame(filas, columns=["sede_id", "sede_nombre", "region", "vigente_desde", "vigente_hasta"])
dim_sede.insert(0, "sede_sk", range(1, len(dim_sede) + 1))
dim_sede.to_csv(f"{out}/dim_sede_hist.csv", index=False)

# ---------------------------------------------------------------- planes y servicios
dim_plan = pd.DataFrame([
    ("P01", "Movil Basico", "movil", 29.0, 5, 300), ("P02", "Movil Plus", "movil", 49.0, 20, 1000),
    ("P03", "Movil Max", "movil", 79.0, 60, 3000), ("P04", "Hogar Internet", "hogar", 59.0, 0, 0),
    ("P05", "Hogar Plus", "hogar", 89.0, 0, 0), ("P06", "Combo Hogar+Movil", "combo", 119.0, 30, 1500),
    ("P07", "Combo Premium", "combo", 159.0, 80, 5000), ("P08", "Empresarial", "empresa", 199.0, 150, 9999)],
    columns=["plan_id", "plan_nombre", "plan_tipo", "tarifa_mensual", "gb_incluidos", "minutos_incluidos"])
dim_plan.to_csv(f"{out}/dim_plan.csv", index=False)
dim_servicio = pd.DataFrame([
    ("SV1", "Telefonia movil"), ("SV2", "Internet"), ("SV3", "Seguridad en linea"), ("SV4", "Respaldo en linea"),
    ("SV5", "Proteccion de equipo"), ("SV6", "Soporte tecnico"), ("SV7", "TV en streaming"),
    ("SV8", "Peliculas en streaming")], columns=["servicio_id", "servicio_nombre"])
dim_servicio.to_csv(f"{out}/dim_servicio.csv", index=False)

# ---------------------------------------------------------------- clientes
ids = np.arange(1, N_CLI + 1)
cid = np.array([f"CUST{i:010d}" for i in ids])
dias_alta = (pd.Timestamp("2026-10-15") - pd.Timestamp("2023-01-01")).days
alta = pd.Timestamp("2023-01-01") + pd.to_timedelta(rng.integers(0, dias_alta, N_CLI), unit="D")
edad = rng.integers(18, 80, N_CLI)
genero = np.where(rng.random(N_CLI) < 0.5, "Female", "Male")
ingreso = np.round(15000 + rng.random(N_CLI) ** 2 * 85000, 2)
educ = rng.choice(["high_school", "bachelor", "master", "phd"], N_CLI, p=[.35, .40, .20, .05])
civil = rng.choice(["single", "married", "divorced", "widowed"], N_CLI, p=[.38, .45, .12, .05])
depend = rng.integers(0, 4, N_CLI)
contrato = rng.choice(["month_to_month", "one_year", "two_year"], N_CLI, p=[.55, .25, .20])
pago = rng.choice(["electronic_check", "mailed_check", "bank_transfer", "credit_card"], N_CLI, p=[.35, .15, .25, .25])
digital = np.where(rng.random(N_CLI) < .6, "Yes", "No")
score = rng.integers(300, 850, N_CLI).astype(float)
score[rng.random(N_CLI) < .03] = np.nan
canal_venta = rng.choice(["tienda", "web", "call_center", "distribuidor"], N_CLI, p=[.35, .30, .20, .15])
sede_id = rng.choice([s[0] for s in sedes_base], N_CLI,
                     p=np.array([.16, .10, .08, .08, .09, .07, .10, .08, .05, .07, .05, .07]))
quejoso = rng.gamma(2.0, 0.5, N_CLI)                              # propension a reclamar

# abandono: riesgo mensual dependiente de contrato y propension a reclamar
h = (0.004 + np.where(contrato == "month_to_month", .016, 0) - np.where(contrato == "two_year", .002, 0)
     + 0.006 * np.minimum(quejoso, 3) + np.where(pago == "electronic_check", .004, 0))
h = np.clip(h, 0.002, 0.08)
primer_mes = np.maximum(alta.to_period("M").to_timestamp(), OBS_INI)
n_meses_vida = ((OBS_FIN.year - primer_mes.year) * 12 + OBS_FIN.month - primer_mes.month) + 1
u = rng.random(N_CLI)
k = np.floor(np.log(1 - u) / np.log(1 - h)).astype(int)          # mes (desde el 2do) en que se va
k = k + 1
abandona = k < n_meses_vida
baja_mes = primer_mes + pd.to_timedelta(0, unit="D")
baja_mes = pd.DatetimeIndex([pm + pd.DateOffset(months=int(kk)) if ab else pd.NaT
                             for pm, kk, ab in zip(primer_mes, k, abandona)])
baja_dia = rng.integers(0, 28, N_CLI)
fecha_baja = pd.DatetimeIndex([bm + pd.Timedelta(days=int(d)) if pd.notna(bm) else pd.NaT
                               for bm, d in zip(baja_mes, baja_dia)])

# plan inicial segun ingreso/azar
plan_ini = np.where(ingreso > 70000, rng.choice(["P03", "P05", "P06", "P07", "P08"], N_CLI),
                    rng.choice(["P01", "P02", "P04", "P05", "P06"], N_CLI))
dim_cliente = pd.DataFrame({
    "cliente_id": cid, "fecha_alta": alta.date if False else alta.strftime("%Y-%m-%d"),
    "edad": edad, "genero": genero, "ingreso_anual": ingreso, "educacion": educ, "estado_civil": civil,
    "dependientes": depend, "contrato": contrato, "metodo_pago": pago, "facturacion_digital": digital,
    "puntaje_crediticio": score, "canal_venta": canal_venta, "sede_id": sede_id,
    "fecha_baja": fecha_baja.strftime("%Y-%m-%d"), "churn": abandona.astype(int)})
dim_cliente.loc[~abandona, "fecha_baja"] = ""
dim_cliente.to_csv(f"{out}/dim_cliente.csv", index=False, float_format="%.0f")

# ---------------------------------------------------------------- historial de plan (SCD2)
plan_ids = list(dim_plan.plan_id)
rows = []
for i in range(N_CLI):
    desde = alta[i]
    plan = plan_ini[i]
    fin_vida = fecha_baja[i] if abandona[i] else OBS_FIN
    n_cambios = rng.choice([0, 1, 2], p=[.72, .22, .06])
    fechas = []
    if n_cambios:
        lo = max(OBS_INI + pd.DateOffset(months=1), (alta[i] + pd.DateOffset(months=2)).to_period("M").to_timestamp())
        meses_disp = pd.date_range(lo, fin_vida - pd.DateOffset(months=1), freq="MS")
        if len(meses_disp) >= n_cambios:
            fechas = sorted(rng.choice(meses_disp, n_cambios, replace=False))
    for f in fechas:
        rows.append((cid[i], plan, desde.strftime("%Y-%m-%d"), pd.Timestamp(f).strftime("%Y-%m-%d")))
        j = plan_ids.index(plan) + rng.choice([-1, 1])
        plan = plan_ids[min(max(j, 0), len(plan_ids) - 1)]
        desde = pd.Timestamp(f)
    rows.append((cid[i], plan, desde.strftime("%Y-%m-%d"), None))
hist_plan = pd.DataFrame(rows, columns=["cliente_id", "plan_id", "vigente_desde", "vigente_hasta"])
hist_plan.insert(0, "plan_hist_sk", range(1, len(hist_plan) + 1))
hist_plan.to_csv(f"{out}/hist_plan_cliente.csv", index=False)

# ---------------------------------------------------------------- puente cliente-servicio (N:M con vigencia)
pb = []
for i in range(N_CLI):
    t = dim_plan.set_index("plan_id").loc[plan_ini[i], "plan_tipo"]
    svs = []
    if t in ("movil", "combo", "empresa"): svs.append("SV1")
    if t in ("hogar", "combo", "empresa"): svs.append("SV2")
    if "SV2" in svs:
        for sv, p in zip(["SV3", "SV4", "SV5", "SV6", "SV7", "SV8"], [.35, .40, .38, .33, .42, .42]):
            if rng.random() < p: svs.append(sv)
    hasta = fecha_baja[i].strftime("%Y-%m-%d") if abandona[i] else None
    for sv in svs:
        d = alta[i]
        if sv not in ("SV1", "SV2") and rng.random() < .3:
            d = alta[i] + pd.Timedelta(days=int(rng.integers(30, 400)))
            if d > (fecha_baja[i] if abandona[i] else OBS_FIN): d = alta[i]
        pb.append((cid[i], sv, d.strftime("%Y-%m-%d"), hasta))
puente = pd.DataFrame(pb, columns=["cliente_id", "servicio_id", "vigente_desde", "vigente_hasta"])
puente.to_csv(f"{out}/puente_cliente_servicio.csv", index=False)

# ---------------------------------------------------------------- dim_tiempo
f = pd.date_range("2023-01-01", "2026-12-31", freq="D")
dim_tiempo = pd.DataFrame({"fecha": f.strftime("%Y-%m-%d"), "anio": f.year, "trimestre": f.quarter, "mes": f.month,
                           "mes_inicio": f.to_period("M").to_timestamp().strftime("%Y-%m-%d"),
                           "semana_iso": f.isocalendar().week.values, "dia_semana": f.dayofweek + 1,
                           "es_fin_de_mes": f.is_month_end.astype(int)})
dim_tiempo.to_csv(f"{out}/dim_tiempo.csv", index=False)

# ---------------------------------------------------------------- verdad de facturacion
cli = pd.DataFrame({"cliente_id": cid, "alta": alta, "baja": fecha_baja, "contrato": contrato})
cm = cli.merge(pd.DataFrame({"mes": MESES}), how="cross")
cm["fin_mes"] = cm.mes + pd.offsets.MonthEnd(0)
fin_vida = cm.baja.fillna(OBS_FIN + pd.Timedelta(days=1))
cm = cm[(cm.fin_mes >= cm.alta) & (cm.mes <= fin_vida)].copy()
hp = hist_plan.copy()
hp["desde"] = pd.to_datetime(hp.vigente_desde)
cm = cm.sort_values("fin_mes")
cm = pd.merge_asof(cm, hp.sort_values("desde")[["cliente_id", "plan_id", "desde"]],
                   left_on="fin_mes", right_on="desde", by="cliente_id", direction="backward")
cm = cm.merge(dim_plan[["plan_id", "tarifa_mensual"]], on="plan_id")
desc = cm.contrato.map({"month_to_month": 0, "one_year": .05, "two_year": .10})
exceso = np.where(rng.random(len(cm)) < .25, rng.exponential(6, len(cm)), 0)
cm["monto"] = np.round(cm.tarifa_mensual * (1 - desc) + exceso, 2)
cm = cm.sort_values(["cliente_id", "mes"]).reset_index(drop=True)
cm["factura_id"] = "F" + cm.cliente_id.str[4:] + cm.mes.dt.strftime("%Y%m")
cm["lote_nat"] = cm.mes.map(lote_natural)


def anomalias_comunes(df, p_tarde, p_dup, p_inval, col_inval):
    """Devuelve df con columna lote asignada + filas duplicadas. Cada fila: lote entero."""
    df = df.copy()
    df["lote"] = df.lote_nat
    tarde = (rng.random(len(df)) < p_tarde) & (df.lote_nat < 3)
    df.loc[tarde, "lote"] = [rng.integers(l + 1, 4) for l in df.loc[tarde, "lote_nat"]]
    df["version"] = 1
    df["invalido"] = False
    return df


# ---- facturacion
fb = anomalias_comunes(cm, .02, .01, .004, "monto")
true_monto = fb.monto.copy()
inval = rng.random(len(fb)) < .004
fb.loc[inval, "monto"] = np.where(rng.random(inval.sum()) < .5, 0.0, -fb.loc[inval, "monto"].abs())
extra = []
# correcciones (v2) de filas validas o de las invalidas (70%)
corr = ((rng.random(len(fb)) < .015) & ~inval) | (inval & (rng.random(len(fb)) < .7))
for idx in fb.index[corr & (fb.lote < 3)]:
    r = fb.loc[idx].copy()
    r["lote"] = rng.integers(int(r.lote) + 1, 4)
    r["version"] = 2
    r["monto"] = true_monto[idx] if inval[idx] else round(true_monto[idx] * float(rng.choice([.9, .95, 1.05, 1.1])), 2)
    extra.append(r)
# huerfanos (cliente inexistente)
n_h = int(len(fb) * .002)
h_idx = rng.choice(fb.index, n_h, replace=False)
for idx in h_idx:
    r = fb.loc[idx].copy()
    r["cliente_id"] = f"CUST{rng.integers(900000, 999999):010d}"
    r["factura_id"] = "F" + r.cliente_id[4:] + r.mes.strftime("%Y%m")
    extra.append(r)
fb = pd.concat([fb, pd.DataFrame(extra)], ignore_index=True)
dup = fb.sample(frac=.01, random_state=SEED)
fb = pd.concat([fb, dup], ignore_index=True)
fb["fecha_emision"] = (fb.mes + pd.offsets.MonthEnd(0)).dt.strftime("%Y-%m-%d")
fb["mes_facturacion"] = fb.mes.dt.strftime("%Y-%m-%d")
fb["moneda"] = "PEN"
fb["lote"] = fb.lote.astype(int).map(lambda i: LOTES[i])
fb["intento"] = 1
# reenvio idempotente del lote L2 (intento 2, contenido identico)
l2 = fb[fb.lote == "L2"].copy(); l2["intento"] = 2
fb = pd.concat([fb, l2], ignore_index=True)
fb["fecha_carga"] = fb.lote.map(FECHA_CARGA)
fb.loc[fb.intento == 2, "fecha_carga"] = "2026-10-06 06:00:00"
cols_fb = ["lote", "intento", "fecha_carga", "factura_id", "cliente_id", "mes_facturacion", "fecha_emision",
           "plan_id", "monto", "moneda", "version"]
fb = fb[cols_fb].sort_values(["lote", "intento", "factura_id", "version"]).reset_index(drop=True)
fb.to_csv(f"{out}/raw_facturacion.csv", index=False)

# ---------------------------------------------------------------- interacciones
lam = (0.06 + 0.10 * np.minimum(quejoso, 3))
cm2 = cm[["cliente_id", "mes", "alta", "baja", "lote_nat"]].copy()
cm2["i"] = cm2.cliente_id.str[4:].astype(int) - 1
mult = np.ones(len(cm2))
pre = cm2.baja.notna() & (cm2.baja - cm2.mes <= pd.Timedelta(days=62))
mult[pre.values] = 3.0                                             # mas contacto antes de irse
cm2["n"] = rng.poisson(lam[cm2.i.values] * mult)
ev = cm2.loc[cm2.index.repeat(cm2.n)].copy()
fin = ev.baja.fillna(OBS_FIN)
span = np.minimum((ev.mes + pd.offsets.MonthEnd(0) - ev.mes).dt.days.values + 1,
                  ((fin - ev.mes).dt.days.values + 1).clip(1))
ev["fecha_evento"] = ev.mes + pd.to_timedelta((rng.random(len(ev)) * span).astype(int), unit="D")
ev["fecha_evento"] = np.maximum(ev.fecha_evento, ev.alta)
ev["tipo"] = rng.choice(["llamada_soporte", "reclamo", "consulta"], len(ev), p=[.55, .30, .15])
ev["canal"] = rng.choice(["telefono", "app", "tienda", "web"], len(ev), p=[.45, .25, .15, .15])
ev["motivo"] = rng.choice(["facturacion", "red", "equipo", "plan", "otro"], len(ev), p=[.32, .30, .15, .13, .10])
ev["duracion_min"] = np.round(rng.lognormal(1.6, .6, len(ev)), 1)
rec = ev.tipo == "reclamo"
res_dias = np.where(rec, np.ceil(rng.exponential(2.0, len(ev))), 0)
ev["fecha_resolucion"] = ev.fecha_evento + pd.to_timedelta(res_dias, unit="D")
ev.loc[~rec, "fecha_resolucion"] = pd.NaT
ev["lote_nat"] = ev.fecha_evento.map(lote_natural)
ev = ev.reset_index(drop=True)
ev["evento_id"] = [f"E{j:08d}" for j in range(1, len(ev) + 1)]
eb = anomalias_comunes(ev, .03, .01, .005, None)
eb["resuelto"] = np.where(rec.values, 1, np.nan)
# invalidos: fecha anterior al alta
inv_e = rng.random(len(eb)) < .005
eb.loc[inv_e, "fecha_evento"] = eb.loc[inv_e, "alta"] - pd.Timedelta(days=15)
# reclamos que primero llegan abiertos y luego se actualizan (v2)
first_open = (eb.tipo == "reclamo").values & (rng.random(len(eb)) < .3) & (eb.lote.values < 3) & ~inv_e
extra = eb[first_open].copy()
extra["lote"] = [rng.integers(l + 1, 4) for l in extra.lote]
extra["version"] = 2
eb.loc[first_open, "fecha_resolucion"] = pd.NaT
eb.loc[first_open, "resuelto"] = 0
eb = pd.concat([eb, extra], ignore_index=True)
dup = eb.sample(frac=.01, random_state=SEED + 1)
eb = pd.concat([eb, dup], ignore_index=True)
eb["lote"] = eb.lote.astype(int).map(lambda i: LOTES[i])
eb["intento"] = 1
l2 = eb[eb.lote == "L2"].copy(); l2["intento"] = 2
eb = pd.concat([eb, l2], ignore_index=True)
eb["fecha_carga"] = eb.lote.map(FECHA_CARGA)
eb.loc[eb.intento == 2, "fecha_carga"] = "2026-10-06 06:00:00"
eb["fecha_evento"] = pd.to_datetime(eb.fecha_evento).dt.strftime("%Y-%m-%d")
eb["fecha_resolucion"] = pd.to_datetime(eb.fecha_resolucion).dt.strftime("%Y-%m-%d").fillna("")
eb["resuelto"] = eb.resuelto.map(lambda x: "" if pd.isna(x) else int(x))
cols_eb = ["lote", "intento", "fecha_carga", "evento_id", "cliente_id", "fecha_evento", "tipo", "canal", "motivo",
           "duracion_min", "resuelto", "fecha_resolucion", "version"]
eb = eb[cols_eb].sort_values(["lote", "intento", "evento_id", "version"]).reset_index(drop=True)
eb.to_csv(f"{out}/raw_interacciones.csv", index=False)

# ---------------------------------------------------------------- manifiesto de lotes (huella idempotente)
def huella(df, cols):
    s = "\n".join(sorted("|".join(map(str, r)) for r in df[cols].itertuples(index=False)))
    return hashlib.md5(s.encode()).hexdigest()

man = []
for fuente, df, claves in [("facturacion", fb, [c for c in cols_fb if c not in ("intento", "fecha_carga")]),
                           ("interacciones", eb, [c for c in cols_eb if c not in ("intento", "fecha_carga")])]:
    for (l, it), g in df.groupby(["lote", "intento"]):
        man.append((fuente, l, it, g.fecha_carga.iloc[0], len(g), huella(g, claves)))
pd.DataFrame(man, columns=["fuente", "lote", "intento", "fecha_carga", "filas", "huella_md5"]).to_csv(
    f"{out}/ctl_lotes.csv", index=False)

# ---------------------------------------------------------------- prueba P5: lote con esquema roto
p5 = fb[fb.lote == "L3"].head(50).rename(columns={"monto": "importe"}).drop(columns=["moneda"])
p5.to_csv(f"{out}/prueba_P5_facturacion_esquema_invalido.csv", index=False)
print("OK", {f: len(pd.read_csv(f"{out}/{f}")) for f in sorted(os.listdir(out))})
