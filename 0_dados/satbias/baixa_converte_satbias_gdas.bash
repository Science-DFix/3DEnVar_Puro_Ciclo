#!/bin/bash
# ==============================================================================
# baixa_converte_satbias_gdas.bash
#
# Baixa a correção de viés de radiância do GDAS operacional (NOAA, bucket público
# na AWS) e converte para o formato IODA do VarBC do JEDI, para o INÍCIO de um
# período de ciclagem (cold start).
#
# POR QUE ESTE ARQUIVO É NECESSÁRIO
#   O AMSU-A mede radiância, e a diferença entre o medido e o simulado pelo CRTM tem uma parte
#   sistemática (calibração do sensor, ângulo de visada, erros do modelo de radiação). A análise
#   supõe observação sem viés: sem correção, esse erro vira aquecimento ou resfriamento falso.
#   No VarBC, o viés é uma soma de preditores (constante, ângulo, gradiente térmico, emissividade)
#   cujos coeficientes são ajustados pela própria análise. Para isso, o 1º ciclo precisa de:
#     satbias_<sensor>.nc4     coeficientes iniciais e a variância deles (o "prior" do VarBC)
#     <sensor>_tlapmean.txt    média por canal usada no preditor de gradiente térmico (lapseRate)
#   Começar de zero exigiria dias ou semanas de ciclo até os coeficientes se ajustarem. O GDAS
#   operacional já os tem ajustados, por sensor e canal. Por isso eles são baixados.
#   Eles mudam com o tempo e com o satélite: use os da data do 1º ciclo e não copie os de um
#   sensor para outro. Do 2º ciclo em diante, entra o satbias que saiu da análise anterior.
#
# Regra: para o cold start do ciclo C, usa-se o GDAS de C - 6 h, porque o
# gdas.tHHz.abias de um ciclo é o viés atualizado naquela análise e serve de
# entrada para o ciclo seguinte.
#   2026010200 -> gdas.20260101/18/atmos/gdas.t18z.abias(+_pc)
#   2026011800 -> gdas.20260117/18/atmos/gdas.t18z.abias(+_pc)
#
# Uso:
#   bash baixa_converte_satbias_gdas.bash 2026010200 2026011800
#   (aceita qualquer ciclo AAAAMMDDHH)
#
# Saída: ${SAIDA_BASE}/<ciclo>/satbias_<sensor>.nc4 e <sensor>_tlapmean.txt
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SENSORES="${SENSORES:-amsua_metop-b amsua_metop-c}"
SAIDA_BASE="${SAIDA_BASE:-${SCRIPT_DIR}}"
MOLDE="${MOLDE:-${SCRIPT_DIR}/molde_satbias_amsua.nc4}"   # satbias IODA que o JEDI já lê
URL="https://noaa-gfs-bdp-pds.s3.amazonaws.com"

[ $# -ge 1 ] || { echo "Uso: bash $0 AAAAMMDDHH [AAAAMMDDHH ...]"; exit 1; }
[ -f "${MOLDE}" ] || { echo "ERRO: molde não encontrado: ${MOLDE}"; exit 1; }
mkdir -p "${SAIDA_BASE}/gdas_abias_original"

for CICLO in "$@"; do
    ANT=$(date -u -d "${CICLO:0:4}-${CICLO:4:2}-${CICLO:6:2} ${CICLO:8:2}:00:00 UTC 6 hours ago" +%Y%m%d%H)
    D=${ANT:0:8}; H=${ANT:8:2}
    echo "== ciclo ${CICLO}: usando GDAS ${D} ${H}Z"
    for f in abias abias_pc; do
        out="${SAIDA_BASE}/gdas_abias_original/gdas.${D}.t${H}z.${f}"
        curl -sf --retry 3 --max-time 600 -o "${out}" \
             "${URL}/gdas.${D}/${H}/atmos/gdas.t${H}z.${f}" \
            || { echo "ERRO ao baixar gdas.${D}/${H}/atmos/gdas.t${H}z.${f}"; exit 1; }
        echo "   baixado $(basename "${out}") ($(stat -c %s "${out}") bytes)"
    done
    python3 "${SCRIPT_DIR}/gdas_abias_para_ioda.py" \
        --abias "${SAIDA_BASE}/gdas_abias_original/gdas.${D}.t${H}z.abias" \
        --pc    "${SAIDA_BASE}/gdas_abias_original/gdas.${D}.t${H}z.abias_pc" \
        --molde "${MOLDE}" --sensores ${SENSORES} \
        --saida "${SAIDA_BASE}/${CICLO}"
done
