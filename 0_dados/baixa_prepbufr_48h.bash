#!/bin/bash
# ==============================================================================
# baixa_prepbufr_48h.bash — Download do PrepBUFR GDAS ".nr.48h" (com ACARS/AMDAR)
# Cluster Jaci (CPTEC/INPE)
#
# Fonte: NSF NCAR GDEX, dataset d337000 (https://gdex.ucar.edu/datasets/d337000/)
#   https://data.gdex.ucar.edu/d337000/prep48h/AAAA/prepbufr.gdas.AAAAMMDD.tHHz.nr.48h
# Acesso público, sem login.
#
# Por que: o gdas.tHHz.prepbufr.nr do arquivo operacional (datainput/obs_prepbufr,
# links para /oper/dados/...) sai do BUFR_REMOREST sem os dados restritos — em
# 2026010500 tem AIRCAR = 0 e AIRCFT = 1820. O ".nr.48h" é o mesmo PrepBUFR liberado
# após o embargo de 48 h das aeronaves: AIRCAR = 337790 e AIRCFT = 59849 no mesmo ciclo.
# (O tar diário tarfiles/AAAA/prepbufr.AAAAMMDD.nr.tar.gz do d337000 é idêntico ao .nr
#  do CPTEC — não usar.)
#
# Destino (não toca no arquivo operacional):
#   SOURCE/datainput/obs_prepbufr_48h/AAAA/MM/DD/gdas.tHHz.prepbufr.nr.48h
# mesmo layout de datainput/obs_prepbufr (para a conversão basta trocar DIR_INPUT e o
# nome do arquivo).
#
# Uso:
#   bash baixa_prepbufr_48h.bash                          # períodos padrão (abaixo)
#   bash baixa_prepbufr_48h.bash 2026010500 2026010818    # intervalo YYYYMMDDHH
# Arquivos já baixados e íntegros são pulados (pode rodar de novo à vontade).
# ==============================================================================

# ==============================================================================
# CONFIGURAÇÃO
# ==============================================================================
# Períodos padrão: ciclos 02/00Z–08/00Z e 18/00Z–24/00Z, com 1 dia de folga antes
PERIODOS=("2026010100 2026010818" "2026011700 2026012418")
PASSO_H=6

URL_BASE="https://data.gdex.ucar.edu/d337000/prep48h"
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
DIR_DEST="${DIR_PREPBUFR48}"
LOG="${DIR_DEST}/log_download_$(date +%Y%m%d_%H%M%S).txt"
TENTATIVAS=3

if [ $# -ge 2 ]; then
    PERIODOS=("$1 $2")
fi

# ==============================================================================
# FUNÇÕES
# ==============================================================================
mkdir -p "$DIR_DEST"
log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

# avança YYYYMMDDHH em N horas (via epoch, em UTC)
avanca() { date -u -d "@$(( $(date -u -d "${1:0:8} ${1:8:2}:00 UTC" +%s) + $2*3600 ))" +%Y%m%d%H; }

if command -v curl >/dev/null 2>&1; then
    tamanho_remoto() { curl -s -I -L --connect-timeout 30 --max-time 120 --retry 3 "$1" | tr -d '\r' | awk 'tolower($1)=="content-length:"{v=$2} END{print v+0}'; }
    baixa()          { curl -s -L --fail --connect-timeout 30 --retry 2 -o "$2" "$1"; }
elif command -v wget >/dev/null 2>&1; then
    tamanho_remoto() { wget -q --spider -S --timeout=120 --tries=3 "$1" 2>&1 | awk 'tolower($1)=="content-length:"{v=$2} END{print v+0}'; }
    baixa()          { wget -q --timeout=120 -O "$2" "$1"; }
else
    echo "ERRO: nem curl nem wget disponíveis"; exit 1
fi

# confere se começa com "BUFR" (os arquivos do GDEX têm bytes nulos de preenchimento
# depois do último "7777"; a integridade é dada pelo tamanho igual ao do servidor)
eh_bufr() {
    [ "$(head -c 4 "$1" 2>/dev/null)" = "BUFR" ]
}

# ==============================================================================
# LOOP PRINCIPAL
# ==============================================================================
log "=== Download PrepBUFR .nr.48h (GDEX d337000) -> ${DIR_DEST}"
N_OK=0; N_PULO=0; N_ERRO=0; ERROS=""

for periodo in "${PERIODOS[@]}"; do
    read INI FIM <<< "$periodo"
    log "--- período ${INI} a ${FIM}"
    C=$INI
    while [ "$C" -le "$FIM" ]; do
        A=${C:0:4}; M=${C:4:2}; D=${C:6:2}; H=${C:8:2}
        URL="${URL_BASE}/${A}/prepbufr.gdas.${A}${M}${D}.t${H}z.nr.48h"
        DIR="${DIR_DEST}/${A}/${M}/${D}"
        ARQ="${DIR}/gdas.t${H}z.prepbufr.nr.48h"
        mkdir -p "$DIR"

        # tamanho no servidor (HEAD); o GDEX às vezes não responde ao HEAD mesmo com o
        # arquivo disponível -> nesse caso baixa assim mesmo e valida pelo código de saída
        # do download e pela assinatura BUFR
        REMOTO=$(tamanho_remoto "$URL")
        if [ "$REMOTO" -le 0 ]; then
            log "  .. ${C}: servidor não informou o tamanho; baixando assim mesmo"
        fi

        if [ -s "$ARQ" ] && eh_bufr "$ARQ" && { [ "$REMOTO" -le 0 ] || [ "$(stat -c %s "$ARQ")" -eq "$REMOTO" ]; }; then
            log "  == ${C}: já existe e está íntegro ($(stat -c %s "$ARQ") bytes) — pulado"
            N_PULO=$((N_PULO+1))
            C=$(avanca $C $PASSO_H); continue
        fi

        OK=0
        for t in $(seq 1 $TENTATIVAS); do
            rm -f "${ARQ}.part"
            if baixa "$URL" "${ARQ}.part" && eh_bufr "${ARQ}.part" && \
               { [ "$REMOTO" -le 0 ] || [ "$(stat -c %s "${ARQ}.part")" -eq "$REMOTO" ]; }; then
                mv -f "${ARQ}.part" "$ARQ"; OK=1; break
            fi
            log "  .. ${C}: tentativa ${t} falhou, repetindo"
            sleep 5
        done

        if [ $OK -eq 1 ]; then
            log "  -> ${C}: ok ($(stat -c %s "$ARQ") bytes, md5 $(md5sum < "$ARQ" | cut -c1-32))"
            N_OK=$((N_OK+1))
        else
            rm -f "${ARQ}.part"
            log "  !! ${C}: ERRO após ${TENTATIVAS} tentativas"
            N_ERRO=$((N_ERRO+1)); ERROS="$ERROS $C"
        fi

        C=$(avanca $C $PASSO_H)
    done
done

log "=== Fim: ${N_OK} baixados, ${N_PULO} já existiam, ${N_ERRO} com erro${ERROS:+ (${ERROS# })}"
log "    Log: ${LOG}"
[ $N_ERRO -eq 0 ]
