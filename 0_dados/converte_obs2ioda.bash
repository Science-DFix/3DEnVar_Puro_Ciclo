#!/bin/bash
# ==============================================================================
# converte_obs2ioda.bash — Conversão de BUFR/PrepBUFR para IODA-HDF5
# Cluster Jaci (CPTEC/INPE)
#
# Converte todos os tipos disponíveis nos diretórios do GDAS:
#   prepbufr      → aircraft, ascat, profiler, satwind, sfc, sondes
#   satwnd        → satwnd (AMVs GOES/AVHRR/VIIRS/LEOGEO)
#   1bamua        → amsua_metop-a/b/c, amsua_n15/n18/n19/n20 (o que existir)
#   esmhs         → mhs_metop-a/b/c, mhs_n18/n19
#   atms          → atms_npp, atms_n20/n21
#   mtiasi        → iasi_metop-a/b/c  (requer SpcCoeff IASI)
#   crisf4        → cris_npp, cris_n20/n21  (requer SpcCoeff CrIS)
#   gpsro         → gnssro
#   airsev        → amsua_aqua
#
# Uso:
#   bash converte_obs2ioda.bash
#   bash converte_obs2ioda.bash 2026010100 2026010500  ← intervalo específico
# ==============================================================================

echo "============================================"
echo "  OBS2IODA — Conversão BUFR → IODA HDF5"
echo "============================================"

# ==============================================================================
# CONFIGURAÇÃO — edite aqui
# ==============================================================================
ANO_INI=2026
ANO_FIM=2026
MES_INI=01
MES_FIM=01
DIA_INI=11
DIA_FIM=11
HORAS="${HORAS:-00 06 12 18}"   # horas sinóticas a converter

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
# Caminhos
DIR_SCR="${DIR_SOURCE}/scripts"
DIR_OUT="${DIR_IODA}"
DIR_INPUT="${DIR_OBS_JACI}"
IODA_BIN="${OBS2IODA}"
CRTM_FIX="${DIR_SOFT}/build-mpich/test_data/3.1.1/fix_REL-3.1.1.2/fix"

# ==============================================================================
# ARGUMENTOS (opcional: DATA_INI DATA_FIM no formato YYYYMMDDHH)
# ==============================================================================
if [ $# -ge 1 ]; then
    DATA_INI="$1"
    ANO_INI="${DATA_INI:0:4}"
    MES_INI="${DATA_INI:4:2}"
    DIA_INI="${DATA_INI:6:2}"
    H_INI="${DATA_INI:8:2}"
fi
if [ $# -ge 2 ]; then
    DATA_FIM="$2"
    ANO_FIM="${DATA_FIM:0:4}"
    MES_FIM="${DATA_FIM:4:2}"
    DIA_FIM="${DATA_FIM:6:2}"
fi

# ==============================================================================
# VERIFICA EXECUTÁVEL
# ==============================================================================
[ -x "$IODA_BIN" ] || { echo "ERRO: obs2ioda_v3 não encontrado: $IODA_BIN"; exit 1; }

# ==============================================================================
# FUNÇÕES
# ==============================================================================
log() { echo "[$(date '+%H:%M:%S')] $*"; }

link_crtm_coeff() {
    # IASI — requer SpcCoeff IASI 616 canais
    for sat in metop-a metop-b metop-c; do
        SRC="${CRTM_FIX}/SpcCoeff/Little_Endian/iasi616_${sat}.SpcCoeff.bin"
        [ -f "$SRC" ] && ln -sf "$SRC" "iasi_${sat}.SpcCoeff.bin" 2>/dev/null || true
    done

    # CrIS FSR 431 canais (arquivo crisf4)
    for sat in npp n20 n21; do
        SRC="${CRTM_FIX}/SpcCoeff/Little_Endian/cris-fsr431_${sat}.SpcCoeff.bin"
        [ -f "$SRC" ] && ln -sf "$SRC" "cris_${sat}.SpcCoeff.bin" 2>/dev/null || true
    done
}

converter() {
    local file_in="$1"
    local desc="$2"

    if [ ! -f "$file_in" ]; then
        log "  -- Não encontrado: $(basename $file_in)  ($desc)"
        return
    fi

    log "  -> Convertendo: $(basename $file_in)  ($desc)"
    ln -sf "$file_in" .

    "$IODA_BIN" "$(basename $file_in)" 2>/dev/null
    STATUS=$?
    if [ $STATUS -ne 0 ]; then
        log "  !! ERRO na conversão de $(basename $file_in) (status=$STATUS)"
    fi
}

# ==============================================================================
# LOOP PRINCIPAL
# ==============================================================================
TOTAL_OK=0
TOTAL_SKIP=0

for ano in $(seq $ANO_INI $ANO_FIM); do
for mes in $(seq -f "%02g" $MES_INI $MES_FIM); do
for dia in $(seq -f "%02g" $DIA_INI $DIA_FIM); do
for hora in $HORAS; do

    DATA_STR="${ano}${mes}${dia}${hora}"
    HHZ="t${hora}z"
    INPUT_DIR="${DIR_INPUT}/${ano}/${mes}/${dia}"
    WORK_DIR="${DIR_OUT}/${DATA_STR}"

    if [ ! -d "$INPUT_DIR" ]; then
        log "AVISO: diretório não existe: $INPUT_DIR"
        continue
    fi

    log ""
    log "========== ${DATA_STR} =========="
    mkdir -p "$WORK_DIR"
    cd "$WORK_DIR" || continue

    # Link do executável
    ln -sf "$IODA_BIN" ./obs2ioda_v3
    ln -sf "${OBS_ERRTABLE}" obs_errtable
    # Symlinks dos coeficientes CRTM para IASI e CrIS
    link_crtm_coeff

    # --------------------------------------------------------------------------
    # 1. PrepBUFR — convencional: aircraft, ascat, sfc, sondes, satwind, profiler
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.prepbufr.nr" "convencional"

    # --------------------------------------------------------------------------
    # 2. Satwind BUFR — AMVs adicionais (GOES/AVHRR/VIIRS/LEOGEO)
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.satwnd.tm00.bufr_d" "satwind AMVs"

    # --------------------------------------------------------------------------
    # 3. AMSU-A (1bamua) — MetOp-A/B/C, NOAA-15/18/19 (o que estiver no arquivo)
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.1bamua.tm00.bufr_d" "AMSU-A"

    # --------------------------------------------------------------------------
    # 4. ATMS — NOAA-20, N21, Suomi-NPP
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.atms.tm00.bufr_d" "ATMS"

    # --------------------------------------------------------------------------
    # 5. MHS (esmhs) — MetOp-A/B/C, NOAA-18/19
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.esmhs.tm00.bufr_d" "MHS"

    # --------------------------------------------------------------------------
    # 6. IASI (mtiasi) — MetOp-A/B/C  [requer SpcCoeff iasi616_*.bin]
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.mtiasi.tm00.bufr_d" "IASI MetOp"

    # --------------------------------------------------------------------------
    # 7. CrIS FSR (crisf4) — NPP, NOAA-20, N21  [requer SpcCoeff cris-fsr431_*.bin]
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.crisf4.tm00.bufr_d" "CrIS FSR"

    # --------------------------------------------------------------------------
    # 8. GNSSRO (gpsro) — todos os satélites GNSS radio occultation
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.gpsro.tm00.bufr_d.nr" "GNSSRO"

    # --------------------------------------------------------------------------
    # 9. AIRS/AQUA AMSU-A (airsev)
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.airsev.tm00.bufr_d" "AIRS/AQUA AMSU-A"

    # --------------------------------------------------------------------------
    # 10. HIRS-4 (1bhrs4) — NOAA-18/19, MetOp-A/B
    # --------------------------------------------------------------------------
    converter "${INPUT_DIR}/gdas.${HHZ}.1bhrs4.tm00.bufr_d" "HIRS-4"

    # Limpeza — remove symlinks mas mantém os .h5 gerados
    find . -maxdepth 1 -type l -delete

    # Lista o que foi gerado
    N_H5=$(ls *.h5 2>/dev/null | wc -l)
    log "  >> Gerados: ${N_H5} arquivos .h5 em ${WORK_DIR}"
    ls *.h5 2>/dev/null | sed 's/^/     /'

    TOTAL_OK=$(( TOTAL_OK + N_H5 ))

    cd "$DIR_OUT" || exit 1

done
done
done
done

echo ""
echo "============================================"
echo "  Conversão finalizada"
echo "  Total de arquivos .h5 gerados: ${TOTAL_OK}"
echo "============================================"
