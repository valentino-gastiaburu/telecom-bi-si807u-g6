"""Verifica los archivos JSON Lines de interacciones contra el contrato v1.0 y calcula, por archivo, los mismos
controles que se contrastan en Supabase contra tel_raw.raw_interacciones (conteo de filas y suma de huellas).
Uso: python verificar_jsonl.py carpeta_jsonl [--salida resultado.csv]
Controles por línea: JSON válido, exactamente 13 campos, 8 obligatorios no nulos, tipos (version e intento enteros,
duracion_min numérica). Una línea con error se cuenta y se reporta; no se omite en silencio."""
import json, sys, glob, os, hashlib, csv

CAMPOS = ["lote","intento","fecha_carga","evento_id","cliente_id","fecha_evento","tipo","canal","motivo",
          "duracion_min","resuelto","fecha_resolucion","version"]
OBLIG = ["lote","intento","fecha_carga","evento_id","cliente_id","fecha_evento","tipo","version"]
HUELLA = CAMPOS[3:]  # los 10 campos de negocio, en el orden de tel_ctl.huella_lote

def texto(k, v):
    return "%.1f" % v if k == "duracion_min" else str(v)

def verificar(ruta):
    n = err_json = err_campos = err_oblig = err_tipo = 0
    suma = 0
    claves_vistas = set()
    with open(ruta, encoding="utf-8") as f:
        for linea in f:
            n += 1
            try:
                d = json.loads(linea)
            except ValueError:
                err_json += 1; continue
            if not isinstance(d, dict) or set(d) != set(CAMPOS):
                err_campos += 1; continue
            if any(d[k] is None or d[k] == "" for k in OBLIG):
                err_oblig += 1; continue
            if not isinstance(d["version"], int) or not isinstance(d["intento"], int) or \
               (d["duracion_min"] is not None and not isinstance(d["duracion_min"], (int, float))):
                err_tipo += 1; continue
            x = ";".join(texto(k, d[k]) for k in HUELLA if d[k] is not None)
            suma += int(hashlib.md5(x.encode()).hexdigest()[:8], 16)
            claves_vistas.add(d["evento_id"])
    errores = err_json + err_campos + err_oblig + err_tipo
    return dict(archivo=os.path.basename(ruta), lineas=n, lineas_validas=n - errores, err_json=err_json,
                err_campos=err_campos, err_obligatorios=err_oblig, err_tipos=err_tipo, suma_huella=suma)

if __name__ == "__main__":
    filas = [verificar(p) for p in sorted(glob.glob(os.path.join(sys.argv[1], "*.jsonl")))]
    for r in filas:
        print(r)
    if "--salida" in sys.argv:
        with open(sys.argv[sys.argv.index("--salida") + 1], "w", newline="") as g:
            w = csv.DictWriter(g, fieldnames=list(filas[0])); w.writeheader(); w.writerows(filas)
