#!/bin/bash
# ==============================================================================
# baixa_gefs.bash — Baixa o GEFS 0,5° (pgrb2a e pgrb2b) dos membros, por HTTPS.
# ~4,5 GB por data com 40 membros. Rode no nó de login. Repetir só baixa o que falta.
#
# O GEFS tem 30 membros perturbados. Os demais vêm de rodadas anteriores, válidos na mesma hora:
#   01-30: rodada da hora, f000 | 31-60: 6 h antes, f006 | 61-80: 12 h antes, f012
# Todos são gravados com o nome ...f000, numerados em sequência.
#
#   bash baixa_gefs.bash 2026010118 2026010200 ...
# ==============================================================================
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
[ $# -ge 1 ] || { echo "Uso: bash $0 AAAAMMDDHH [AAAAMMDDHH ...]"; exit 1; }
[ "${MEMBROS}" -le 80 ] || { echo "ERRO: MEMBROS vai até 80"; exit 1; }

baixa_um() {   # baixa_um data membro a|b
    local arq lag org m url
    arq=$(arq_gefs "$1" "$2" "$3")
    [ -s "${arq}" ] && return 0
    lag=$(( (10#$2 - 1) / 30 * 6 )); m=$(printf "%02d" $(( (10#$2 - 1) % 30 + 1 )))
    org=$(avanca_h "$1" "-${lag}")
    url="gefs.${org:0:8}/${org:8:2}/atmos/pgrb2${3}p5/gep${m}.t${org:8:2}z.pgrb2${3}.0p50.f$(printf "%03d" ${lag})"
    mkdir -p "$(dirname "${arq}")"
    for base in https://noaa-gefs-pds.s3.amazonaws.com https://storage.googleapis.com/gfs-ensemble-forecast-system; do
        # GRIB2 inteiro: começa com "GRIB" e termina com "7777"
        if curl -sSfL --connect-timeout 30 --retry 2 -o "${arq}.part" "${base}/${url}" \
           && [ "$(head -c 4 "${arq}.part")" = "GRIB" ] && [ "$(tail -c 4 "${arq}.part")" = "7777" ]; then
            mv "${arq}.part" "${arq}"; return 0
        fi
    done
    rm -f "${arq}.part"; echo "ERRO: $1 membro $2 pgrb2$3"; return 1
}

ERROS=0
for TS in "$@"; do
    for M in ${LISTA_MEMBROS}; do
        for T in a b; do
            while [ "$(jobs -rp | wc -l)" -ge 8 ]; do sleep 0.2; done   # 8 downloads por vez
            baixa_um "${TS}" "${M}" "${T}" &
        done
    done
    wait
    N=0; for M in ${LISTA_MEMBROS}; do [ -s "$(arq_gefs "${TS}" "${M}" a)" ] && [ -s "$(arq_gefs "${TS}" "${M}" b)" ] && N=$(( N + 1 )); done
    echo "${TS}: ${N}/${MEMBROS} membros"
    [ ${N} -eq "${MEMBROS}" ] || ERROS=1
done
exit ${ERROS}
