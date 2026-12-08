#!/usr/bin/env python3
"""Genera el guion de instalación de la PC4 para un entorno limpio.

Uso:
    python3 reproducir.py --prefijo p4v --salida instalar_p4v.sql

Concatena los scripts de sql/ en el orden del README y, si el prefijo no es p4,
renombra los esquemas p4_in, p4_cand, p4_core, p4_bi y p4_perf a <prefijo>_*,
y la variable de sesión p4.corte a <prefijo>.corte. Los perfiles p4_supervisor
y p4_restringido no se renombran: son los mismos en cualquier entorno.
El archivo resultante se ejecuta en el editor SQL de Supabase o con psql.
"""
import argparse
import pathlib
import re

ORDEN_BASE = ['01_estructura.sql', '02_c0_desde_pc3.sql', '03_funciones_y_entradas.sql',
              '04_capa_consumo_y_roles.sql', '05_publicacion_concurrente.sql',
              '07_prueba_lector.sql', '08_puente.sql']
ORDEN_COMPLETO = ORDEN_BASE[:5] + ['06_calculo_independiente.sql'] + ORDEN_BASE[5:] + [
    '09_prueba_acceso.sql', '10_rendimiento_estructura.sql', '11_rendimiento_medicion.sql',
    '12_rendimiento_equivalencia.sql', '13_disponibilidad_temporal.sql',
    '14_politicas_y_puente_publicado.sql']


def transformar(sql: str, prefijo: str) -> str:
    if prefijo == 'p4':
        return sql
    sql = re.sub(r'\bp4_(in|cand|core|bi|perf)\b', prefijo + r'_\1', sql)
    return sql.replace("'p4.corte'", f"'{prefijo}.corte'")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--prefijo', default='p4', help='prefijo de los esquemas (p4 = entorno original)')
    ap.add_argument('--completo', action='store_true', help='incluye cálculo esperado, acceso y rendimiento')
    ap.add_argument('--salida', default='instalar.sql')
    a = ap.parse_args()
    base = pathlib.Path(__file__).parent / 'sql'
    orden = ORDEN_COMPLETO if a.completo else ORDEN_BASE
    partes = [f'-- Instalación de la PC4 con prefijo {a.prefijo} (scripts: {", ".join(orden)})']
    for nombre in orden:
        partes.append(f'\n-- ===== {nombre} =====\n' + transformar((base / nombre).read_text(), a.prefijo))
    pathlib.Path(a.salida).write_text('\n'.join(partes))
    print(f'{a.salida}: {len(orden)} scripts')


if __name__ == '__main__':
    main()
