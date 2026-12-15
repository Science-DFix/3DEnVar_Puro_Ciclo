#!/bin/bash
# ==============================================================================
# master_3dens_fgat.bash — MPAS-JEDI 3DEnVar Puro + 3D-FGAT | Jaci
# ==============================================================================

# ==============================================================================
# CONFIGURAÇÃO GLOBAL
# ==============================================================================
# CICLO_INICIO, CICLO_FIM, MEMBROS e NP_DA vêm de config.bash
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
CYCLE_FREQ_H=06

NP=${NP_DA}
GRAPH_NP=${NP}
BUMP_NP=${NP}

# --- Ensemble e minimizador ---
ENSEMBLE=${MEMBROS}
NINNER=80              # 2 outer loops de até 80 iterações (Liu et al., 2022; Jung et al., 2024); o 2º está no setup

# --- Observações ---
USE_SFC=true
USE_AIRCRAFT=true
USE_SONDES=true
USE_SATWIND=true
USE_SATWND=true
USE_GNSSRO=true
USE_AMSUA_METOP_B=true   # com VarBC iniciado do GDAS
USE_AMSUA_METOP_C=true   # com VarBC iniciado do GDAS

# --- Opções da previsão ---
USE_IAU=false
USE_SST=false
USE_DIAG=false

# --- Precisão do build ---
PRECISION="${PRECISION:-single}"
export PRECISION          # herdado por setup_cycle_3dens_fgat.bash

# ==============================================================================
# CAMINHOS FIXOS
# ==============================================================================
if [ "${PRECISION}" = "double" ]; then
    DIR_BUILD="${DIR_SOFT}/build-mpich"
else
    DIR_BUILD="${DIR_BUILD_MPAS}"
fi
EXE_DA="${DIR_BUILD}/bin/mpasjedi_variational.x"
EXE_FC="${DIR_BUILD}/bin/mpas_atmosphere"
DIR_PHYSICS="${DIR_BUILD}/_deps/mpas_data-src/atmosphere/physics_wrf/files"

DIR_OBS="${DIR_IODA}"
DIR_OUT="${DIR_CICLO}"
DIR_FC="${DIR_OUT}/CyclingFC_3DEnS_FGAT"
DIR_DA="${DIR_OUT}/CyclingDA_3DEnS_FGAT"
DIR_SCRIPTS="${DIR_REPO}/4_ciclo_3denvar"

# --- Lançador MPI ---
# 1 nó: "-launcher fork" (como antes). 2+ nós no PBS: distribui os NP processos entre
# os nós via pbs_tmrsh (o ssh entre nós aux não funciona: home não compartilhado).
MPI_LAUNCH="-launcher fork"
if [ -n "${PBS_NODEFILE:-}" ] && [ -f "${PBS_NODEFILE}" ]; then
    NNODES=$(sort -u "${PBS_NODEFILE}" | wc -l)
    if [ "${NNODES}" -gt 1 ]; then
        MPI_LAUNCH="-ppn $(( NP / NNODES )) -f ${PBS_NODEFILE} -launcher ssh -launcher-exec ${DIR_SCRIPTS}/tmrsh_wrap.bash"
    fi
fi
# VarBC do AMSU-A: o 1º ciclo parte dos coeficientes do GDAS (passo satbias), que também são o prior;
# nos demais, a entrada é o satbias_out do ciclo anterior.
DIR_SATBIAS="${DIR_SATBIAS_BASE}/${CICLO_INICIO}"
if { [ "${USE_AMSUA_METOP_B}" = "true" ] || [ "${USE_AMSUA_METOP_C}" = "true" ]; } && \
   [ ! -f "${DIR_SATBIAS}/satbias_amsua_metop-b.nc4" -o ! -f "${DIR_SATBIAS}/satbias_amsua_metop-c.nc4" ]; then
    echo "ERRO: satbias do GDAS não encontrado para CICLO_INICIO=${CICLO_INICIO} em ${DIR_SATBIAS}"; exit 1
fi

GRAPH="${FILE_BASE}/60km/x1.163842.graph.info.part.${GRAPH_NP}"
INVARIANT="${FILE_BASE}/invariant/x1.163842.invariant.nc"

DIR_ENS="${DIR_ENS_PREV}"
DIR_BUMPLOC_FIXED="${DIR_LOC}"      # NICAS de 3_localizacao
BUMPLOC_PREFIX="diag_60km_nicas"

OBSOP_MAP="${DIR_SOFT}/mpas-bundle-3.0.2/mpas-jedi/test/testinput/obsop_name_map.yaml"
LOG_GERAL="${DIR_SCRIPTS}/master_3dens_fgat.log"

export GFORTRAN_CONVERT_UNIT='big_endian:101-200'

# ==============================================================================
# FUNÇÕES AUXILIARES
# ==============================================================================
advance_cycle() { date -u -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:8:2}:00:00 UTC +${2} hours" "+%Y%m%d%H"; }
rewind_cycle()  { date -u -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:8:2}:00:00 UTC -${2} hours" "+%Y%m%d%H"; }
fmt_date_file() { echo "${1:0:4}-${1:4:2}-${1:6:2}_${1:8:2}.00.00"; }
fmt_date_yaml() { echo "${1:0:4}-${1:4:2}-${1:6:2}T${1:8:2}:00:00Z"; }
fmt_date_nml()  { echo "${1:0:4}-${1:4:2}-${1:6:2}_${1:8:2}:00:00"; }
fmt_win_begin() { date -u -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:8:2}:00:00 UTC -3 hours" "+%Y-%m-%dT%H:%M:%SZ"; }
calc_run_duration() {
    local h=$1
    if [ "${h}" -ge 24 ]; then
        printf "%d_%02d:00:00" $(( h / 24 )) $(( h % 24 ))
    else
        printf "0_%02d:00:00" "${h}"
    fi
}
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_GERAL"; }

link_physics_tables() {
    local f base src tbl rrtmg_suffix
    for f in "${DIR_PHYSICS}"/*.TBL "${DIR_PHYSICS}"/VERSION "${DIR_PHYSICS}"/COMPATIBILITY; do
        [ -e "$f" ] && ln -sf "$f" ./
    done
    for f in "${DIR_PHYSICS}"/*DATA; do
        [ -e "$f" ] || continue
        base=$(basename "$f")
        case "${base}" in
            RRTMG_SW_DATA|RRTMG_LW_DATA) : ;;
            *) ln -sf "$f" ./ ;;
        esac
    done
    if [ "${PRECISION}" = "double" ]; then rrtmg_suffix=".DBL"; else rrtmg_suffix=""; fi
    for tbl in RRTMG_SW_DATA RRTMG_LW_DATA; do
        src="${DIR_PHYSICS}/${tbl}${rrtmg_suffix}"
        if [ ! -e "${src}" ]; then
            log "ERRO: tabela RRTMG não encontrada para PRECISION=${PRECISION}: ${src}"
            exit 1
        fi
        ln -sf "${src}" "./${tbl}"
    done
}

da_concluido() {
    local dalog="$1" anfile="$2"
    [ -f "$dalog" ] && [ -f "$anfile" ] && [ -s "$anfile" ] && \
    grep -q "OOPS Ending" "$dalog" 2>/dev/null && \
    grep -q "status = 0"  "$dalog" 2>/dev/null
}
fc_concluido() {
    local mpasout="$1" fclog="$2"
    [ -f "$mpasout" ] && [ -s "$mpasout" ] && \
    ! grep -q "CRITICAL ERROR" "$fclog" 2>/dev/null
}
bumploc_disponivel() {
    [ -d "${DIR_BUMPLOC_FIXED}" ] || return 1
    [ "$(ls "${DIR_BUMPLOC_FIXED}"/${BUMPLOC_PREFIX}*.nc 2>/dev/null | wc -l)" -gt 0 ]
}

# ==============================================================================
# VERIFICAÇÕES INICIAIS
# ==============================================================================
mkdir -p "$DIR_FC" "$DIR_DA" "$DIR_SCRIPTS"
> "$LOG_GERAL"

# Duração do FGAT: Previsão de 9h (6h + 3h extras)
FC_DURATION_H=$(( 10#${CYCLE_FREQ_H} + 3 ))
RUN_DURATION=$(calc_run_duration ${FC_DURATION_H})

log "======================================================"
log " MPAS-JEDI 3DEnVar Puro + FGAT — Início: $(date)"
log " Período  : ${CICLO_INICIO} → ${CICLO_FIM}"
log " Freq     : ${CYCLE_FREQ_H}h | NP=${NP} | BUMP_NP=${BUMP_NP}"
log " Precisão : ${PRECISION} | Build: ${DIR_BUILD}"
log " Janela   : ±3h (PT6H) centrada em cada análise"
log " Ensemble : ${ENSEMBLE} membros (sem B estática)"
log " Iters    : 2 outer loops × ${NINNER} inner (máx.; critério gradient norm reduction 1e-3)"
log " MPI      : ${NP} procs | ${MPI_LAUNCH}"
log " FGAT     : Previsões de ${RUN_DURATION} (gera 3 backgrounds a cada 3h)"
log " OBS      : SFC=${USE_SFC} AIRCRAFT=${USE_AIRCRAFT} SONDES=${USE_SONDES}"
log "            SATWIND=${USE_SATWIND} SATWND=${USE_SATWND} GNSSRO=${USE_GNSSRO}"
log "            AMSUA_B=${USE_AMSUA_METOP_B} AMSUA_C=${USE_AMSUA_METOP_C}"
log " CyclingDA: ${DIR_DA}"
log " CyclingFC: ${DIR_FC}"
log " Bumploc  : ${DIR_BUMPLOC_FIXED}"
log "======================================================"

if [ "${PRECISION}" != "single" ] && [ "${PRECISION}" != "double" ]; then
    log "ERRO: PRECISION deve ser 'single' ou 'double' (recebido: '${PRECISION}')"; exit 1
fi
for f in "$EXE_DA" "$EXE_FC" "$INVARIANT" "$GRAPH"; do
    [ -e "$f" ] || { log "ERRO: não encontrado: $f"; exit 1; }
done
if [ "${PRECISION}" = "double" ]; then RRTMG_CHK=".DBL"; else RRTMG_CHK=""; fi
for tbl in RRTMG_SW_DATA RRTMG_LW_DATA; do
    [ -e "${DIR_PHYSICS}/${tbl}${RRTMG_CHK}" ] || { log "ERRO: tabela RRTMG ausente para PRECISION=${PRECISION}: ${DIR_PHYSICS}/${tbl}${RRTMG_CHK}"; exit 1; }
done
log "[PRE-FLIGHT] ✓ Tabelas RRTMG (${PRECISION}) encontradas"

log "[PRE-FLIGHT] Verificando bumploc..."
if bumploc_disponivel; then
    N_BUMP=$(ls "${DIR_BUMPLOC_FIXED}"/${BUMPLOC_PREFIX}*.nc 2>/dev/null | wc -l)
    log "[PRE-FLIGHT] ✓ Bumploc OK: ${N_BUMP} arquivos"
else
    log "[PRE-FLIGHT] ✗ Bumploc AUSENTE: ${DIR_BUMPLOC_FIXED}"; exit 1
fi

log "[PRE-FLIGHT] Verificando ensemble por ciclo..."
PRE_ENS_OK=true
CICLO_CHECK="$CICLO_INICIO"
while true; do
    CICLO_PREV_CHECK=$(rewind_cycle ${CICLO_CHECK} ${CYCLE_FREQ_H})
    ENS_BG_CHECK=$(fmt_date_file ${CICLO_CHECK})
    N=$(ls "${DIR_ENS}/${CICLO_PREV_CHECK}"/e*/bg.${ENS_BG_CHECK}.nc 2>/dev/null | wc -l)
    if [ "${N}" -lt "${ENSEMBLE}" ]; then
        log "[PRE-FLIGHT] ✗ Análise ${CICLO_CHECK}: ${N}/${ENSEMBLE} membros em ${DIR_ENS}/${CICLO_PREV_CHECK} (valid ${ENS_BG_CHECK})"
        PRE_ENS_OK=false
    else
        log "[PRE-FLIGHT] ✓ Análise ${CICLO_CHECK}: ${N} membros (dir ${CICLO_PREV_CHECK}, valid ${CICLO_CHECK})"
    fi
    [ "$CICLO_CHECK" = "$CICLO_FIM" ] && break
    CICLO_CHECK=$(advance_cycle ${CICLO_CHECK} ${CYCLE_FREQ_H})
done
[ "$PRE_ENS_OK" = "false" ] && { log "ERRO: ensemble insuficiente — abortando"; exit 1; }
log "[PRE-FLIGHT] ✓ Todos os recursos disponíveis"
log ""

# ==============================================================================
# COLD START FGAT (Busca dos 3 arquivos)
# ==============================================================================
# [FIX-CS] CORRIGIDO: a lógica anterior usava find() em todas as subpastas de
# PREV_MPAS, resultando em backgrounds de rodadas diferentes (estados
# dinamicamente inconsistentes). Agora calcula UMA ÚNICA rodada de referência
# (PREV_RUN = CICLO_INICIO − 24h, ajustada a 00Z) e busca os 3 backgrounds
# nesse mesmo diretório.
# ==============================================================================
CICLO_INICIO_MINUS3=$(rewind_cycle  ${CICLO_INICIO} 3)
CICLO_INICIO_PLUS3=$(advance_cycle ${CICLO_INICIO} 3)

DATE_FILE_CS_M3=$(fmt_date_file ${CICLO_INICIO_MINUS3})
DATE_FILE_CS_MID=$(fmt_date_file ${CICLO_INICIO})
DATE_FILE_CS_P3=$(fmt_date_file ${CICLO_INICIO_PLUS3})

DIR_COLD_START="${DIR_FC}/cold_start_${CICLO_INICIO}"
mkdir -p "$DIR_COLD_START"
PREV_MPAS_BASE="${DIR_PREV_GLOBAL}"

# [FIX-CS] Rodada de referência: 24h antes, ajustada a 00Z
PREV_RUN=$(date -u -d "${CICLO_INICIO:0:4}-${CICLO_INICIO:4:2}-${CICLO_INICIO:6:2} \
    ${CICLO_INICIO:8:2}:00:00 UTC -24 hours" "+%Y%m%d")00
PREV_RUN_DIR="${PREV_MPAS_BASE}/${PREV_RUN}"

if [ ! -d "${PREV_RUN_DIR}" ]; then
    log "ERRO FATAL: rodada de referência para cold start não encontrada: ${PREV_RUN_DIR}"
    log "  A rodada PREV_MPAS/${PREV_RUN} deve existir com pelo menos 27h de integração."
    exit 1
fi

log "[FIX-CS] Rodada de referência para cold start: ${PREV_RUN_DIR}"

CS_FILES_OK=true
for cs_file in "mpasout.${DATE_FILE_CS_M3}.nc" "mpasout.${DATE_FILE_CS_MID}.nc" "mpasout.${DATE_FILE_CS_P3}.nc"; do
    SRC="${PREV_RUN_DIR}/${cs_file}"
    if [ -f "${SRC}" ]; then
        ln -sf "${SRC}" "${DIR_COLD_START}/${cs_file}"
        log "Cold start: ${cs_file} → ${SRC}"
    else
        log "ERRO: background cold start não encontrado: ${SRC}"
        CS_FILES_OK=false
    fi
done

if [ "$CS_FILES_OK" != "true" ]; then
    log "ERRO FATAL: backgrounds do cold start FGAT incompletos."
    log "  Rodada de referência: ${PREV_RUN_DIR}"
    log "  Necessários (todos desta mesma rodada):"
    log "    mpasout.${DATE_FILE_CS_M3}.nc  (T-3h)"
    log "    mpasout.${DATE_FILE_CS_MID}.nc (T+0h)"
    log "    mpasout.${DATE_FILE_CS_P3}.nc  (T+3h)"
    exit 1
fi

# ==============================================================================
# LOOP DE CYCLING
# ==============================================================================
CICLO_ATUAL="${CICLO_INICIO}"
N_CICLO=0
IS_COLD_START=true

while true; do
    N_CICLO=$(( N_CICLO + 1 ))
    CICLO_NEXT=$(advance_cycle ${CICLO_ATUAL} ${CYCLE_FREQ_H})
    WIN_BEGIN=$(fmt_win_begin ${CICLO_ATUAL})
    DATE_FILE=$(fmt_date_file ${CICLO_ATUAL})

    # Próximo target de FC (+3h do próximo ciclo)
    CICLO_NEXT_PLUS3=$(advance_cycle ${CICLO_NEXT} 3)
    DATE_FILE_NEXT_PLUS3=$(fmt_date_file ${CICLO_NEXT_PLUS3})

    DA_DIR="${DIR_DA}/${CICLO_ATUAL}"
    FC_DIR="${DIR_FC}/${CICLO_ATUAL}"
    DA_LOG="${DA_DIR}/mpasjedi_3dens_fgat_${CICLO_ATUAL}.log"
    AN_FILE="${DA_DIR}/an_fgat.${DATE_FILE}.nc"
    FC_LOG="${FC_DIR}/log.atmosphere.0000.out"
    MPASOUT_NEXT_PLUS3="${FC_DIR}/mpasout.${DATE_FILE_NEXT_PLUS3}.nc"

    if [ "$IS_COLD_START" = "true" ]; then
        BG_DIR="$DIR_COLD_START"
    else
        CICLO_PREV=$(rewind_cycle ${CICLO_ATUAL} ${CYCLE_FREQ_H})
        BG_DIR="${DIR_FC}/${CICLO_PREV}"
    fi

    log ""
    log "══════════════════════════════════════════════════"
    log " CICLO ${N_CICLO}: ${CICLO_ATUAL} | cold=${IS_COLD_START} (Puro Ens + FGAT)"
    log " Janela: ${WIN_BEGIN} → +PT${CYCLE_FREQ_H}H | Previsão: ${RUN_DURATION}"
    log " Backgrounds em: ${BG_DIR}"
    log "══════════════════════════════════════════════════"

    if da_concluido "$DA_LOG" "$AN_FILE" && fc_concluido "$MPASOUT_NEXT_PLUS3" "$FC_LOG"; then
        log "[CHECKUP] DA+FC concluídos — avançando para próximo ciclo"
        IS_COLD_START=false
        CICLO_ATUAL="$CICLO_NEXT"
        continue
    elif da_concluido "$DA_LOG" "$AN_FILE"; then
        log "[CHECKUP] DA ok — FC incompleto, pulando para previsão"
        cd "$DA_DIR"
    else
        log "[DA] Preparando diretório: ${DA_DIR}"
        rm -rf "$DA_DIR"; mkdir -p "${DA_DIR}/obsout"; cd "$DA_DIR"

        bash "${DIR_SCRIPTS}/setup_cycle_3dens_fgat.bash" \
            "$CICLO_ATUAL" "$WIN_BEGIN" "$BG_DIR" "$DA_DIR" \
            "$IS_COLD_START" "$CYCLE_FREQ_H" \
            "$USE_SFC" "$USE_AIRCRAFT" "$USE_SONDES" "$USE_SATWIND" "$USE_SATWND" "$USE_GNSSRO" \
            "$USE_AMSUA_METOP_B" "$USE_AMSUA_METOP_C" \
            "$NINNER" "$NP" "$GRAPH_NP" "$BUMP_NP" \
            "$ENSEMBLE" "$DIR_ENS" "$DIR_BUMPLOC_FIXED" \
            "$DIR_SATBIAS" "$DIR_DA" || { log "ERRO no setup_cycle_3dens_fgat"; exit 1; }

        log "[DA] Rodando 3DEnVar Puro + FGAT (${NP} procs)..."
        t0=$(date +%s)
        ulimit -s unlimited
        mpiexec -n ${NP} -iface hsn0 -bind-to core ${MPI_LAUNCH} \
            "${EXE_DA}" "3dens_fgat_${CICLO_ATUAL}.yaml" > "$DA_LOG" 2>&1
        t1=$(date +%s); dt=$(( t1 - t0 ))

        if ! da_concluido "$DA_LOG" "$AN_FILE"; then
            log "ERRO: DA falhou em $((dt/60))m $((dt%60))s — verifique: $DA_LOG"
            tail -5 "$DA_LOG" | while read l; do log "  $l"; done
            exit 1
        fi
        log "[DA] SUCESSO em $((dt/60))m $((dt%60))s"
    fi

    if [ "$CICLO_ATUAL" = "$CICLO_FIM" ]; then
        log "[FC] Último ciclo — previsão não executada"
        break
    fi

    # ------------------------------------------------------------------
    # PREVISÃO FGAT (9h)
    # ------------------------------------------------------------------
    log "[FC] Preparando previsão FGAT: ${CICLO_ATUAL} → ${CICLO_NEXT} (${RUN_DURATION})"
    mkdir -p "$FC_DIR"
    cd "$FC_DIR"

    ln -sf "$INVARIANT" "./x1.163842.invariant.nc"
    ln -sf "$INVARIANT" "./invariant.nc"
    ln -sf "$GRAPH"     "./x1.163842.graph.info.part.${GRAPH_NP}"

    ln -sf "${DIR_INIT_GLOBAL}/${RODADA_COLD}/x1.163842.init.nc" "./x1.163842.init.nc"

    link_physics_tables

    ln -sf "$AN_FILE" "./mpasin.${DATE_FILE}.nc"
    [ "$IS_COLD_START" = "true" ] && DA_CYCLING_FC="false" || DA_CYCLING_FC="true"
    DATE_NML=$(fmt_date_nml ${CICLO_ATUAL})

    cat > namelist.atmosphere << NMEOF
&nhyd_model
    config_dt = 360
    config_start_time = '${DATE_NML}'
    config_run_duration = '${RUN_DURATION}'
    config_split_dynamics_transport = true
    config_number_of_sub_steps = 2
    config_dynamics_split_steps = 3
    config_horiz_mixing = '2d_smagorinsky'
    config_len_disp = 60000.0
    config_visc4_2dsmag = 0.05
    config_coef_3rd_order = 0.25
    config_epssm = 0.1
    config_smdiv = 0.1
/
&damping
    config_zd = 22000.0
    config_xnutr = 0.2
/
&io
    config_pio_num_iotasks = 0
    config_pio_stride = 1
/
&decomposition
    config_block_decomp_file_prefix = 'x1.163842.graph.info.part.'
/
&restart
    config_do_restart = false
    config_do_DAcycling = ${DA_CYCLING_FC}
/
&physics
    config_sst_update = ${USE_SST}
    config_radtlw_interval = '00:30:00'
    config_radtsw_interval = '00:30:00'
    config_bucket_update = 'none'
    config_physics_suite = 'mesoscale_reference'
/
&soundings
    config_sounding_interval = 'none'
/
&IAU
    config_IAU_option = 'off'
    config_IAU_window_length_s = 21600.
/
&assimilation
    config_jedi_da = true
/
NMEOF

    cat > streams.atmosphere << STEOF
<streams>
<immutable_stream name="invariant" type="input" filename_template="invariant.nc" io_type="pnetcdf,cdf5" input_interval="initial_only" />
<immutable_stream name="input" type="input" filename_template="mpasin.\$Y-\$M-\$D_\$h.\$m.\$s.nc" io_type="pnetcdf,cdf5" input_interval="initial_only" />
<immutable_stream name="da_state" type="output" clobber_mode="truncate" filename_template="mpasout.\$Y-\$M-\$D_\$h.\$m.\$s.nc" packages="jedi_da" io_type="pnetcdf,cdf5" output_interval="0_03:00:00" />
<stream name="output" type="none" filename_template="history.\$Y-\$M-\$D_\$h.\$m.\$s.nc" output_interval="none" />
<stream name="diagnostics" type="none" filename_template="diag.\$Y-\$M-\$D_\$h.\$m.\$s.nc" output_interval="none" />
</streams>
STEOF

    log "[FC] Rodando mpas_atmosphere (${NP} procs)..."
    t0=$(date +%s)
    ulimit -s unlimited
    mpiexec -n ${NP} -iface hsn0 -bind-to core ${MPI_LAUNCH} "${EXE_FC}" > "${FC_DIR}/mpas_fc_fgat_${CICLO_ATUAL}.log" 2>&1
    t1=$(date +%s); dt=$(( t1 - t0 ))

    if ! fc_concluido "$MPASOUT_NEXT_PLUS3" "$FC_LOG"; then
        log "ERRO: Previsão falhou em $((dt/60))m $((dt%60))s"
        grep "CRITICAL ERROR\|FATAL" "$FC_LOG" 2>/dev/null | tail -5 | while read l; do log "  $l"; done
        exit 1
    fi
    log "[FC] SUCESSO em $((dt/60))m $((dt%60))s → ${MPASOUT_NEXT_PLUS3}"

    IS_COLD_START=false
    CICLO_ATUAL="$CICLO_NEXT"
done

log ""
log "======================================================"
log " 3DEnVar Puro + FGAT concluído em: $(date)"
log " Precisão            : ${PRECISION}"
log " Ciclos executados   : ${N_CICLO}"
log " Análises em         : ${DIR_DA}"
log " Previsões em        : ${DIR_FC}"
log "======================================================"
