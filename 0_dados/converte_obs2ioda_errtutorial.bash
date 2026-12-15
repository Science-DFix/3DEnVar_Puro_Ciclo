#!/bin/bash
# ==============================================================================
# converte_obs2ioda_errtutorial.bash — Conversão BUFR/PrepBUFR -> IODA-HDF5
# com a tabela de erros do tutorial MPAS-JEDI 2026
# Cluster Jaci (CPTEC/INPE)
#
# Baseado em converte_obs2ioda_fix.bash (mesma pasta, intocado). Mesmo binário
# obs2ioda_v3 e mesmos arquivos de entrada; muda só:
#   1) obs_errtable = obs_errtable_tutorial2026 (desta pasta; cópia de
#      mpasjedi_tutorial202608NCAR/obs_bufr/2018041500/obs_errtable, md5
#      361c945388ef8c3574d280ecddec46ad, idêntica à que acompanha o obs2ioda)
#      no lugar de /lustre/.../diego_workdir/obs_errtable (produção, 11/06/2026)
#   2) grava em DIR_OUT=ioda_errtab_tutorial2026 (paralelo a ioda_obs, não
#      sobrescreve nada) -> comparar com ioda_obs/<ciclo>/ (mesmo ciclo)
#   3) por padrão converte só o que usa a tabela de erros: PrepBUFR
#      (sondes, aircraft, sfc, satwind, ascat, profiler) e satwnd (AMVs).
#      Radiâncias e GNSSRO não leem obs_errtable -> TIPOS=todos para incluí-los
#   4) a saída do obs2ioda (stdout+stderr, com a contagem por tipo) vai para
#      log_obs2ioda_<arquivo>.txt em cada ciclo, em vez de /dev/null
#   5) (01/10/2026) FONTE do PrepBUFR selecionável:
#      FONTE=48h   (padrão) -> datainput/obs_prepbufr_48h/AAAA/MM/DD/gdas.tHHz.prepbufr.nr.48h
#                  (GDEX d337000 prep48h, com ACARS/AMDAR; baixado por baixa_prepbufr_48h.bash)
#                  saída em ioda_48h_errtab_tutorial2026
#      FONTE=cptec -> datainput/obs_prepbufr/AAAA/MM/DD/gdas.tHHz.prepbufr.nr (arquivo
#                  operacional), saída em ioda_errtab_tutorial2026 (comportamento anterior)
#      Só o PrepBUFR muda de fonte: satwnd (e radiâncias/GNSSRO com TIPOS=todos) vêm sempre
#      do arquivo do CPTEC, pois o .nr.48h existe só para o PrepBUFR. A tabela de erros é a
#      mesma nos dois casos -> ioda_48h_errtab_tutorial2026 × ioda_errtab_tutorial2026
#      isola o efeito da fonte.
#   6) (01/10/2026, após a avaliação — ver Doc/fontes_observacoes/divergencias_prepbufr_
#      2018_2026.pdf, seção "Avaliação da conversão do .nr.48h") com FONTE=48h o script
#      guarda SÓ aircraft_obs_<ciclo>.h5: o .nr.48h ganha cerca de 400 mil aeronaves/ciclo,
#      mas perde cerca de 75% da massa (T/q) das radiossondas e 41–140 relatórios marítimos;
#      satwind/ascat/vento de sondas são idênticos ao .nr. A mescla é: aircraft do .nr.48h +
#      todos os demais tipos do .nr do CPTEC. Com FONTE=48h o satwnd não é convertido.
#      Saída: ioda_48h_aircraft_errtab_<ERRTAB>/<ciclo>/aircraft_obs_<ciclo>.h5
#      (ioda_48h_errtab_tutorial2026, da rodada de avaliação com todos os tipos, fica intocado)
#   7) ERRTAB=tutorial (padrão, obs_errtable_tutorial2026) | producao (diego_workdir/obs_errtable).
#      Na mescla, as aeronaves devem usar A MESMA tabela dos demais tipos do IODA da DA.
#
# Uso:
#   bash converte_obs2ioda_errtutorial.bash                         # 05/01, 00–18Z, FONTE=48h
#   bash converte_obs2ioda_errtutorial.bash 2026010500 2026010700   # dias 05..07
#   FONTE=cptec bash converte_obs2ioda_errtutorial.bash 2026010500  # PrepBUFR .nr do CPTEC
#   ERRTAB=producao bash converte_obs2ioda_errtutorial.bash 2026010500   # aeronaves c/ tabela de produção
#   TIPOS=todos bash converte_obs2ioda_errtutorial.bash 2026010500
# (as horas convertidas são sempre as de HORAS, como no script original)
# ==============================================================================

echo "============================================"
echo "  OBS2IODA — BUFR -> IODA HDF5 (FONTE=${FONTE:-48h}, ERRTAB=${ERRTAB:-tutorial})"
echo "============================================"

# ==============================================================================
# CONFIGURAÇÃO
# ==============================================================================
ANO_INI=2026
ANO_FIM=2026
MES_INI=01
MES_FIM=01
DIA_INI=05
DIA_FIM=05
HORAS="${HORAS:-00 06 12 18}"
TIPOS=${TIPOS:-convencional}   # convencional | todos
FONTE=${FONTE:-48h}            # 48h | cptec  (fonte do PrepBUFR; 48h -> só aircraft)
ERRTAB=${ERRTAB:-tutorial}     # tutorial | producao  (tabela de erros)

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
# Caminhos
DIR_MAP="${DIR_SOFT}/SOURCE/scripts/mapeamento_obs"
DIR_INPUT="${DIR_OBS_JACI}"        # CPTEC (satwnd etc.)
case "$ERRTAB" in
    tutorial) ERRTABLE="${DIR_MAP}/obs_errtable_tutorial2026"; SUF_ERR="errtab_tutorial2026" ;;
    producao) ERRTABLE="${OBS_ERRTABLE}"; SUF_ERR="errtab_producao" ;;
    *)        echo "ERRO: ERRTAB deve ser tutorial ou producao (recebido: $ERRTAB)"; exit 1 ;;
esac
case "$FONTE" in
    48h)   DIR_INPUT_PB="${DIR_PREPBUFR48}"
           SUFIXO_PB="prepbufr.nr.48h"
           DIR_OUT="${DIR_IODA_AVIAO}"
           SO_AIRCRAFT=1 ;;
    cptec) DIR_INPUT_PB="$DIR_INPUT"
           SUFIXO_PB="prepbufr.nr"
           DIR_OUT="${DIR_SOURCE}/ioda_${SUF_ERR}"
           SO_AIRCRAFT=0 ;;
    *)     echo "ERRO: FONTE deve ser 48h ou cptec (recebido: $FONTE)"; exit 1 ;;
esac
IODA_BIN="${OBS2IODA}"
CRTM_FIX="${DIR_SOFT}/build-mpich/test_data/3.1.1/fix_REL-3.1.1.2/fix"

# ==============================================================================
# ARGUMENTOS (opcional: DATA_INI DATA_FIM no formato YYYYMMDDHH)
# ==============================================================================
if [ $# -ge 1 ]; then
    DATA_INI="$1"
    ANO_INI="${DATA_INI:0:4}"; MES_INI="${DATA_INI:4:2}"; DIA_INI="${DATA_INI:6:2}"
    ANO_FIM="$ANO_INI"; MES_FIM="$MES_INI"; DIA_FIM="$DIA_INI"
fi
if [ $# -ge 2 ]; then
    DATA_FIM="$2"
    ANO_FIM="${DATA_FIM:0:4}"; MES_FIM="${DATA_FIM:4:2}"; DIA_FIM="${DATA_FIM:6:2}"
fi

# ==============================================================================
# VERIFICAÇÕES
# ==============================================================================
[ -x "$IODA_BIN" ] || { echo "ERRO: obs2ioda_v3 não encontrado: $IODA_BIN"; exit 1; }
[ -s "$ERRTABLE" ] || { echo "ERRO: tabela de erros não encontrada: $ERRTABLE"; exit 1; }
mkdir -p "$DIR_OUT"
echo "  obs_errtable : $ERRTABLE ($(md5sum < "$ERRTABLE" | cut -c1-32))"
echo "  saída        : $DIR_OUT"
echo "  tipos        : $TIPOS"
echo "  PrepBUFR     : FONTE=$FONTE -> ${DIR_INPUT_PB}/AAAA/MM/DD/gdas.tHHz.${SUFIXO_PB}"
[ "$SO_AIRCRAFT" -eq 1 ] && echo "  guarda       : só aircraft_obs_<ciclo>.h5 (mescla: aeronaves do .nr.48h + resto do .nr do CPTEC)"

# ==============================================================================
# FUNÇÕES
# ==============================================================================
log() { echo "[$(date '+%H:%M:%S')] $*"; }

link_crtm_coeff() {
    for sat in metop-a metop-b metop-c; do
        SRC="${CRTM_FIX}/SpcCoeff/Little_Endian/iasi616_${sat}.SpcCoeff.bin"
        [ -f "$SRC" ] && ln -sf "$SRC" "iasi_${sat}.SpcCoeff.bin" 2>/dev/null || true
    done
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

    "$IODA_BIN" "$(basename $file_in)" > "log_obs2ioda_$(basename $file_in).txt" 2>&1
    STATUS=$?
    if [ $STATUS -ne 0 ]; then
        log "  !! ERRO na conversão de $(basename $file_in) (status=$STATUS) — ver log_obs2ioda_$(basename $file_in).txt"
    fi
}

# ==============================================================================
# LOOP PRINCIPAL
# ==============================================================================
TOTAL_OK=0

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

    ln -sf "$IODA_BIN" ./obs2ioda_v3
    cp -f "$ERRTABLE" ./obs_errtable      # cópia (não link): fica registrado o que foi usado
    link_crtm_coeff

    # 1. PrepBUFR — convencional: aircraft, ascat, sfc, sondes, satwind, profiler
    converter "${DIR_INPUT_PB}/${ano}/${mes}/${dia}/gdas.${HHZ}.${SUFIXO_PB}" "convencional (FONTE=${FONTE})"

    # 2. Satwind BUFR — AMVs adicionais (GOES/AVHRR/VIIRS/LEOGEO)
    if [ "$SO_AIRCRAFT" -eq 0 ]; then
    converter "${INPUT_DIR}/gdas.${HHZ}.satwnd.tm00.bufr_d" "satwind AMVs"
    fi

    if [ "$TIPOS" = "todos" ] && [ "$SO_AIRCRAFT" -eq 0 ]; then
        converter "${INPUT_DIR}/gdas.${HHZ}.1bamua.tm00.bufr_d"  "AMSU-A"
        converter "${INPUT_DIR}/gdas.${HHZ}.atms.tm00.bufr_d"    "ATMS"
        converter "${INPUT_DIR}/gdas.${HHZ}.esmhs.tm00.bufr_d"   "MHS"
        converter "${INPUT_DIR}/gdas.${HHZ}.mtiasi.tm00.bufr_d"  "IASI MetOp"
        converter "${INPUT_DIR}/gdas.${HHZ}.crisf4.tm00.bufr_d"  "CrIS FSR"
        converter "${INPUT_DIR}/gdas.${HHZ}.gpsro.tm00.bufr_d.nr" "GNSSRO"
        converter "${INPUT_DIR}/gdas.${HHZ}.airsev.tm00.bufr_d"  "AIRS/AQUA AMSU-A"
        converter "${INPUT_DIR}/gdas.${HHZ}.1bhrs4.tm00.bufr_d"  "HIRS-4"
    fi

    # Limpeza — remove symlinks, mantém .h5, logs e a cópia do obs_errtable
    find . -maxdepth 1 -type l -delete

    # FONTE=48h: só as aeronaves entram na mescla; os demais tipos do .nr.48h são removidos
    # (sondas com cerca de 75% menos T/q e menos relatórios marítimos que o .nr do CPTEC)
    if [ "$SO_AIRCRAFT" -eq 1 ]; then
        for f in *_obs_${DATA_STR}.h5; do
            [ -e "$f" ] || continue
            [ "$f" = "aircraft_obs_${DATA_STR}.h5" ] || rm -f "$f"
        done
        [ -s "aircraft_obs_${DATA_STR}.h5" ] || log "  !! aircraft_obs_${DATA_STR}.h5 não foi gerado"
    fi

    N_H5=$(ls *.h5 2>/dev/null | wc -l)
    log "  >> Gerados: ${N_H5} arquivos .h5 em ${WORK_DIR}"
    ls *.h5 2>/dev/null | sed 's/^/     /'
    log "  >> Contagem por tipo (obs2ioda, nrecs/nlocs):"
    grep -h -E '^ +(sondes|aircraft|sfc|satwind|satwnd|ascat|profiler) +[0-9]+ +[0-9]+' log_obs2ioda_*.txt 2>/dev/null | sed 's/^/     /'

    TOTAL_OK=$(( TOTAL_OK + N_H5 ))
    cd "$DIR_OUT" || exit 1

done
done
done
done

echo ""
echo "============================================"
echo "  Conversão finalizada ($(basename "$DIR_OUT"))"
echo "  Total de arquivos .h5 gerados: ${TOTAL_OK}"
echo "  Comparar com: SOURCE/ioda_errtab_tutorial2026/<ciclo>/ (mesma tabela, PrepBUFR do CPTEC) e SOURCE/ioda_obs/<ciclo>/"
echo "============================================"
