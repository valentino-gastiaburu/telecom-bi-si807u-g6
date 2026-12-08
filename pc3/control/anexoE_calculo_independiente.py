"""Calculo independiente del Anexo E (PC3 SI807U) - sin SQL, solo Python.

Aplica las reglas del protocolo y produce, por corte (C0..C3) y mes:
total bruto (K1), total devuelto y total neto (K2).
"""
import csv
from collections import defaultdict
from decimal import Decimal

# Fuente 1: (lote, linea, fecha, sede, prod, canal, version, importe)
VENTAS = [
    ("L0", "V01", "2026-01-10", "S1", "P1", "WEB", 1, "100.00"),
    ("L0", "V02", "2026-02-10", "S1", "P1", "WEB", 1, "120.00"),
    ("L0", "V03", "2026-03-10", "S1", "P2", "TIENDA", 1, "80.00"),
    ("L0", "V04", "2026-03-12", "S2", "P1", "WEB", 1, "40.00"),
    ("L1", "V04", "2026-03-12", "S2", "P1", "WEB", 2, "50.00"),
    ("L1", "V05", "2026-03-20", "S1", "P2", "WEB", 1, "30.00"),
    ("L1", "V05", "2026-03-20", "S1", "P2", "WEB", 1, "30.00"),  # duplicado exacto
    ("L1", "V06", "2026-03-21", "S2", "P1", "WEB", 1, "-5.00"),  # invalido
    ("L3", "V07", "2026-03-25", "S2", "P2", "TIENDA", 1, "20.00"),
]
# Fuente 2: (lote, evento, linea, fecha_dev, importe)
DEVOLUCIONES = [
    ("L0", "D01", "V02", "2026-02-15", "10.00"),
    ("L0", "D02", "V02", "2026-02-16", "5.00"),
    ("L0", "D03", "V04", "2026-03-15", "8.00"),
    ("L2", "D04", "V02", "2026-02-20", "4.00"),
    ("L3", "D05", "V07", "2026-03-26", "5.00"),
]
# Fuente 3: (sede, region, desde, hasta) ; inicio inclusivo, fin exclusivo
SEDES = [
    ("S1", "Norte", "2026-01-01", "2026-03-01"),
    ("S1", "Centro", "2026-03-01", None),
    ("S2", "Sur", "2026-01-01", None),
]
CORTES = {"C0": ["L0"], "C1": ["L0", "L1"], "C2": ["L0", "L1", "L2"],
          "C3": ["L0", "L1", "L2", "L3"]}
MESES = ["2026-01", "2026-02", "2026-03"]


def ventas_vigentes(lotes):
    """Version valida mas alta por Linea; omite duplicados; rechaza importes <= 0."""
    mejores, rechazadas, omitidas = {}, [], []
    vistos = set()
    for fila in VENTAS:
        if fila[0] not in lotes:
            continue
        lote, linea, fecha, sede, prod, canal, ver, imp = fila
        clave_exacta = (lote, ) + fila[1:]
        if clave_exacta in vistos:
            omitidas.append(fila)
            continue
        vistos.add(clave_exacta)
        if Decimal(imp) <= 0:
            rechazadas.append(fila)
            continue
        if linea not in mejores or ver > mejores[linea][6]:
            mejores[linea] = fila
    return mejores, rechazadas, omitidas


def devoluciones_validas(lotes, ventas):
    """Cada devolucion debe referir a una linea valida del corte candidato."""
    return [d for d in DEVOLUCIONES
            if d[0] in lotes and Decimal(d[4]) > 0 and d[2] in ventas]


def region(sede, fecha):
    for s, r, desde, hasta in SEDES:
        if s == sede and desde <= fecha and (hasta is None or fecha < hasta):
            return r
    raise ValueError(f"sin region para {sede} {fecha}")


def calcular(corte):
    lotes = CORTES[corte]
    ventas, _, _ = ventas_vigentes(lotes)
    devs = devoluciones_validas(lotes, ventas)
    bruto, devuelto = defaultdict(Decimal), defaultdict(Decimal)
    for f in ventas.values():
        bruto[f[2][:7]] += Decimal(f[7])
    for d in devs:
        devuelto[d[3][:7]] += Decimal(d[4])
    return {m: (bruto[m], devuelto[m], bruto[m] - devuelto[m]) for m in MESES}


if __name__ == "__main__":
    filas = []
    for c in CORTES:
        for m, (b, d, n) in calcular(c).items():
            filas.append((c, m, f"{b:.2f}", f"{d:.2f}", f"{n:.2f}"))
    with open("/home/claude/pc3_bi/control/anexoE_esperado.csv", "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["corte", "mes", "k1_bruto", "devuelto", "k2_neto"])
        w.writerows(filas)
    for f in filas:
        print(*f, sep="\t")
    # Conciliacion de L1 (Anexo E, C1)
    v0, _, _ = ventas_vigentes(["L0"])
    v1, rech, omit = ventas_vigentes(["L0", "L1"])
    print("\nL1: filas recibidas = 4 ; omitidas =", len(omit), "; rechazadas =", len(rech),
          "; actualizadas = 1 (V04 v1->v2) ; insertadas = 1 (V05)")
    print("ventas validas C0 =", len(v0), "-> C1 =", len(v1))
    print("region D04 a la fecha de devolucion:", region("S1", "2026-02-20"))
