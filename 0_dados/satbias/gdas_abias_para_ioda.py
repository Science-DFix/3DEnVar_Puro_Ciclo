#!/usr/bin/env python3
"""gdas_abias_para_ioda.py — converte a correção de viés de radiância do GSI/GDAS
(gdas.tHHz.abias + gdas.tHHz.abias_pc) para o formato IODA lido pelo VarBC do JEDI,
sem precisar do iodaconv (satbias2ioda.x).

Usa como MOLDE um satbias IODA que o JEDI já lê (mesmos grupos, dimensões e
atributos) e substitui apenas os valores. Gera também o arquivo tlapmean.

Formato GSI (write em radinfo):
  abias   : jch sensor canal tlapmean tsum count  + 12 coeficientes (2 linhas)
  abias_pc: jch sensor canal nobs_usadas          + 12 variâncias  (2 linhas)
Ordem dos 12 preditores do GSI (= satbias_converter.yaml do tutorial MPAS-JEDI):
  constant, sensorZenithAngle, cloudWaterContent, lapseRate_order_2, lapseRate,
  cosineOfLatitudeTimesOrbitNode, sineOfLatitude, emissivityJacobian,
  sensorScanAngle_order_4, sensorScanAngle_order_3, sensorScanAngle_order_2,
  sensorScanAngle

Uso:
  python3 gdas_abias_para_ioda.py --abias gdas.20260101.t18z.abias \
      --pc gdas.20260101.t18z.abias_pc --molde satbias_amsua_metop-b.nc4 \
      --sensores amsua_metop-b amsua_metop-c --saida ioda/2026010200
"""
import argparse
import os
import re
import shutil

import h5py
import numpy as np

PREDITORES = [
    "constant", "sensorZenithAngle", "cloudWaterContent", "lapseRate_order_2",
    "lapseRate", "cosineOfLatitudeTimesOrbitNode", "sineOfLatitude",
    "emissivityJacobian", "sensorScanAngle_order_4", "sensorScanAngle_order_3",
    "sensorScanAngle_order_2", "sensorScanAngle",
]
NUM = r"[-+]?\d*\.?\d+(?:[EeDd][-+]?\d+)?"


def le_gsi(arquivo, n_cab):
    """Lê blocos 'jch sensor canal <n_cab números>' + 12 valores.
    Retorna {sensor: {canal: (cabecalho[n_cab], valores[12])}}."""
    tok = open(arquivo).read().split()
    out, i = {}, 0
    while i < len(tok):
        if (re.fullmatch(r"\d+", tok[i]) and i + 2 < len(tok)
                and not re.fullmatch(NUM, tok[i + 1]) and re.fullmatch(r"\d+", tok[i + 2])):
            sensor, canal = tok[i + 1], int(tok[i + 2])
            cab = [float(x.replace("D", "E")) for x in tok[i + 3:i + 3 + n_cab]]
            vals = [float(x.replace("D", "E")) for x in tok[i + 3 + n_cab:i + 15 + n_cab]]
            out.setdefault(sensor, {})[canal] = (cab, vals)
            i += 15 + n_cab
        else:
            i += 1
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--abias", required=True)
    ap.add_argument("--pc", required=True)
    ap.add_argument("--molde", required=True, help="satbias IODA existente (estrutura)")
    ap.add_argument("--sensores", nargs="+", required=True)
    ap.add_argument("--saida", required=True)
    a = ap.parse_args()
    os.makedirs(a.saida, exist_ok=True)

    coef = le_gsi(a.abias, 3)     # tlapmean, tsum, count
    var = le_gsi(a.pc, 1)         # nobs usadas

    for s in a.sensores:
        if s not in coef or s not in var:
            raise SystemExit(f"ERRO: {s} ausente em {a.abias} ou {a.pc}")
        out = os.path.join(a.saida, f"satbias_{s}.nc4")
        shutil.copyfile(a.molde, out)
        with h5py.File(out, "r+") as h:
            canais = h["Channel"][:]
            for k, p in enumerate(PREDITORES):
                c = np.array([coef[s][int(ch)][1][k] for ch in canais], dtype="f4")
                e = np.array([var[s][int(ch)][1][k] for ch in canais], dtype="f4")
                h[f"BiasCoefficients/{p}"][0, :] = c
                h[f"BiasCoefficientErrors/{p}"][0, :] = e
            h["numberObservationsUsed"][0, :] = np.array(
                [int(round(var[s][int(ch)][0][0])) for ch in canais], dtype="i4")
        with open(os.path.join(a.saida, f"{s}_tlapmean.txt"), "w") as fh:
            for ch in canais:
                fh.write(f"{s} {int(ch)} {coef[s][int(ch)][0][0]:.6E}\n")
        nobs = [int(round(var[s][int(ch)][0][0])) for ch in canais]
        print(f"OK {out}  nobs/canal={nobs}")


if __name__ == "__main__":
    main()
