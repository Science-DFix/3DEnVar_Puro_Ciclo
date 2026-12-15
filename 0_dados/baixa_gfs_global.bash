#!/bin/bash
# ==============================================================================
# baixa_gfs_global.bash — Completa o GFS 0,25° de uma rodada (f000 a f048, de 3 em 3 h).
# O horário que existe no JACI é ligado; só o que falta é baixado. Rode no nó de login.
#
#   bash baixa_gfs_global.bash 2026010100
# ==============================================================================
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
TS="$1"
[ ${#TS} -eq 10 ] || { echo "Uso: bash $0 AAAAMMDDHH"; exit 1; }

# --- CONFIGURAÇÃO DE SAÍDA ---
BASE_OUT="${DIR_GFS}"

# GRIB2 inteiro: começa com "GRIB" e termina com "7777"
grib_ok() { [ "$(head -c 4 "$1" 2>/dev/null)" = "GRIB" ] && [ "$(tail -c 4 "$1")" = "7777" ]; }
ERROS=0

# --- CONFIGURAÇÃO GLOBAL ---
CICLOS="${TS:8:2}"

# --- LOOP DE ANOS ---
for ano in ${TS:0:4}; do
    # --- LOOP DE MESES ---
    for mes in ${TS:4:2}; do
        # --- LOOP DE DIAS ---
        for dia in ${TS:6:2}; do

            ANOMESDIA="${ano}${mes}${dia}"
            
            # --- LOOP DE CICLOS (Correção 1) ---
            for ciclo in $CICLOS; do
                
                # Define o diretório final: LOCAL_SAIDA/anomesdiaciclo
                LOCAL_SAIDA="${BASE_OUT}/${ANOMESDIA}${ciclo}"

                # Cria o diretório se não existir
                mkdir -p "$LOCAL_SAIDA"

                # Configuração das opções do wget
                OPTS="-nv --no-check-certificate"

                # --- LOOP DE PREVISÃO (Correção 2 e 3) ---
                # Usando %03g para garantir os 3 dígitos (000, 003, ..., 072)
                for prev in $(seq -f "%03g" 0 3 48); do

                    ARQ="${LOCAL_SAIDA}/gfs.0p25.${ANOMESDIA}${ciclo}.f${prev}.grib2"
                    grib_ok "${ARQ}" && continue
                    NO_JACI="${DIR_GFS_JACI}/${ano}/${mes}/${dia}/${ciclo}/gfs.t${ciclo}z.pgrb2.0p25.f${prev}.grib2"
                    if grib_ok "${NO_JACI}"; then ln -sf "${NO_JACI}" "${ARQ}"; echo "Do JACI: f${prev}"; continue; fi

                    # URL corrigida para aceitar f000, f099, f102, f120
                    URL="https://pelican-cache.rc.duke.edu:443/ncar/gdex/d084001/${ano}/${ANOMESDIA}/gfs.0p25.${ANOMESDIA}${ciclo}.f${prev}.grib2"

                    echo "----------------------------------------------------------------"
                    echo "Baixando: gfs.0p25.${ANOMESDIA}${ciclo}.f${prev}.grib2"
                    echo "Destino: $LOCAL_SAIDA"

                    # Executa o wget
                    wget $OPTS -O "${ARQ}.part" "$URL"
                    if grib_ok "${ARQ}.part"; then mv "${ARQ}.part" "${ARQ}"; else rm -f "${ARQ}.part"; echo "ERRO: f${prev}"; ERROS=1; fi

                done
            done
        done
    done
done

echo "Processo de download GFS concluído."
exit ${ERROS}
