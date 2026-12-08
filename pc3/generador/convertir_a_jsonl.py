"""Convierte la fuente de interacciones de CSV a JSON Lines (un objeto JSON por línea, un archivo por lote e intento)
y comprueba la ida y vuelta (JSONL -> CSV) contra el CSV original.
Uso: python convertir_a_jsonl.py entrada.csv carpeta_salida
"""
import csv, json, sys, os, collections

NUM = {"duracion_min": float, "version": int, "intento": int}

def tipar(k, v):
    if v == "": return None
    return NUM[k](v) if k in NUM else v

def a_jsonl(csv_in, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    grupos = collections.defaultdict(list)
    with open(csv_in, newline="", encoding="utf-8") as f:
        r = csv.DictReader(f); cols = r.fieldnames
        for row in r:
            grupos[(row["lote"], row["intento"])].append(row)
    for (lote, intento), filas in sorted(grupos.items()):
        with open(f"{out_dir}/interacciones_{lote}_i{intento}.jsonl", "w", encoding="utf-8") as g:
            for row in filas:
                g.write(json.dumps({k: tipar(k, row[k]) for k in cols}, ensure_ascii=False) + "\n")
    return cols, grupos

def verificar(out_dir, cols, grupos):
    def texto(k, v):
        if v is None: return ""
        if k == "duracion_min": return repr(v)
        return str(v)
    ok = tot = 0
    for (lote, intento), filas in grupos.items():
        with open(f"{out_dir}/interacciones_{lote}_i{intento}.jsonl", encoding="utf-8") as g:
            vueltas = [{k: texto(k, d[k]) for k in cols} for d in map(json.loads, g)]
        for a, b in zip(filas, vueltas):
            tot += 1
            ok += all(a[k] == b[k] or (k == "duracion_min" and a[k] != "" and float(a[k]) == float(b[k])) for k in cols)
        assert len(filas) == len(vueltas)
    return ok, tot

if __name__ == "__main__":
    cols, grupos = a_jsonl(sys.argv[1], sys.argv[2])
    ok, tot = verificar(sys.argv[2], cols, grupos)
    print(f"archivos: {len(grupos)}; filas: {tot}; ida y vuelta iguales: {ok}")
    for (lote, intento), filas in sorted(grupos.items()):
        print(f"  interacciones_{lote}_i{intento}.jsonl: {len(filas)} líneas")
