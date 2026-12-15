#!/bin/bash
# ==============================================================================
# run_mpas_atmosphere.bash — Ungrib + Init MPAS-A
# Cluster: Jaci (CPTEC/INPE)
# Chamado por: master_run.bash
#
# MODIFICAÇÃO 2026-08-12:
#   - Adicionado fallback de GFS: tenta repositório oficial IOPER primeiro,
#     depois cai para o backup local.
# ==============================================================================

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
# --- Caminhos fixos ---
DIR_DATAOUT="${DIR_INIT_GLOBAL}"
DIR_DATAIN_GFS="${DIR_GFS}"
DIR_GFS_OFICIAL="${DIR_GFS_JACI}"
FILE_BASE_INI="${FILE_BASE}"
DIR_WPS="${DIR_SOFT}/WPS"
ENV_ALL="${DIR_SOFT}/env_wrf_wps.bash"

#DIR_EXE e PRECISION vêm do master_run.bash
DIR_EXE=${DIR_EXE:-"${DIR_SOFT}/build-mpich/bin"}
PRECISION=${PRECISION:-"double"}

# --- Ambiente ---
source "$ENV_ALL"

# --- Validação ---
if [ -z "$TIMESTAMP" ]; then
    echo "ERRO: TIMESTAMP não definido."
    exit 1
fi

ano=${TIMESTAMP:0:4}
mes=${TIMESTAMP:4:2}
dia=${TIMESTAMP:6:2}
hora=${TIMESTAMP:8:2}
start_date="${ano}-${mes}-${dia}_${hora}:00:00"
start_date_for_date="${ano}-${mes}-${dia} ${hora}:00:00"
end_date=$(date -d "${start_date_for_date} 2 days" "+%Y-%m-%d_%H:%M:%S")

WORK_DIR="${DIR_DATAOUT}/${TIMESTAMP}"
NP_RUN=${NP:-256}

echo "--- Init [${PRECISION}]: $TIMESTAMP | start: ${start_date} | end: ${end_date} ---"

mkdir -p "$WORK_DIR" && cd "$WORK_DIR" || exit 1

# ==============================================================================
# CHECKUP: Verifica se o init.nc já existe e está completo
# ==============================================================================
INIT_FILE="${WORK_DIR}/x1.163842.init.nc"

if [ -f "${INIT_FILE}" ] && [ -s "${INIT_FILE}" ]; then
    if ncdump -h "${INIT_FILE}" &>/dev/null; then
        echo "============================================================"
        echo "  INIT JÁ EXISTE E ESTÁ VÁLIDO: ${INIT_FILE}"
        echo "  PULANDO ETAPA DE INITIALIZATION..."
        echo "============================================================"
        ls -lh "${INIT_FILE}"
        echo ""
        echo "Dimensões:"
        ncdump -h "${INIT_FILE}" | grep -E "dimensions:|nCells|nVertLevels" | head -5
        exit 0
    else
        echo "AVISO: Arquivo init.nc encontrado mas parece corrompido."
        echo "Removendo e recriando..."
        rm -f "${INIT_FILE}"
    fi
fi

# find_gfs_source está em config.bash (o passo gfs usa a mesma função)

# ==============================================================================
# BUSCA DA FONTE GFS
# ==============================================================================
echo "--- Verificando disponibilidade de GFS para ${TIMESTAMP} ---"

GFS_RESULT=$(find_gfs_source "$TIMESTAMP")
GFS_STATUS=$?

if [ $GFS_STATUS -ne 0 ] || [ "$GFS_RESULT" == "NONE" ]; then
    echo "================================================================"
    echo " ERRO: Nenhuma fonte de GFS disponível para ${TIMESTAMP}"
    echo " Oficial: ${DIR_GFS_OFICIAL}/${ano}/${mes}/${dia}/${hora}"
    echo " Backup:  ${DIR_DATAIN_GFS}/${TIMESTAMP}"
    echo "================================================================"
    exit 1
fi

GFS_SOURCE=$(echo "$GFS_RESULT" | cut -d: -f1)
GFS_DIR=$(echo "$GFS_RESULT" | cut -d: -f2)
GFS_PREFIX=$(echo "$GFS_RESULT" | cut -d: -f3)

N_GFS=$(ls ${GFS_DIR}/${GFS_PREFIX}.f*.grib2 2>/dev/null | wc -l)
echo "  Fonte: ${GFS_SOURCE} | Dir: ${GFS_DIR} | Arquivos: ${N_GFS}"

# --- Links ---
ln -sf "${DIR_WPS}/ungrib.exe" .
ln -sf "${DIR_WPS}/link_grib.csh" .
ln -sf "${DIR_WPS}/ungrib/Variable_Tables/Vtable.GFS" Vtable
ln -sf "${FILE_BASE_INI}/60km/x1.163842.grid.nc" .
ln -sf "${FILE_BASE_INI}/60km/x1.163842.static.nc" .
ln -sf "${FILE_BASE_INI}/60km/x1.163842.graph.info.part.${NP_RUN}" .
ln -sf "${DIR_EXE}/mpas_init_atmosphere" init_atmosphere_model

# --- namelist.wps ---
cp "${FILE_BASE_INI}/namelist.wps" .
sed -i "s/^[[:space:]]*start_date[[:space:]]*=.*/ start_date = '${start_date}',/" namelist.wps
sed -i "s/^[[:space:]]*end_date[[:space:]]*=.*/ end_date   = '${end_date}',/"   namelist.wps

# --- Ungrib: usa a melhor fonte disponível ---
echo "--- Executando ungrib.exe (fonte: ${GFS_SOURCE}) ---"
./link_grib.csh "${GFS_DIR}/${GFS_PREFIX}.f*.grib2"

if [ ! -f "namelist.wps" ]; then
    echo "ERRO: namelist.wps não encontrado"
    exit 1
fi
./ungrib.exe > log.ungrib.out 2>&1

NFILE=$(ls FILE:* 2>/dev/null | wc -l)
if [ "$NFILE" -eq 0 ]; then
    echo "ERRO: ungrib não gerou arquivos FILE:*"
    tail -10 log.ungrib.out
    exit 1
fi
echo "ungrib OK — ${NFILE} arquivos FILE:* gerados (fonte: ${GFS_SOURCE})"

mkdir -p met_data
mv FILE:* met_data/
ln -sf met_data/FILE:* .

# --- namelist.init_atmosphere ---
cp "${FILE_BASE_INI}/namelist.init_atmosphere" .
sed -i "s/^[[:space:]]*config_start_time[[:space:]]*=.*/ config_start_time = '${start_date}',/" namelist.init_atmosphere
sed -i "s/^[[:space:]]*config_stop_time[[:space:]]*=.*/ config_stop_time  = '${start_date}',/" namelist.init_atmosphere

# --- streams.init_atmosphere ---
cp "${FILE_BASE_INI}/streams.init_atmosphere" .

# --- Execução ---
ulimit -s unlimited
echo "Rodando init_atmosphere_model [${PRECISION}] com ${NP_RUN} processos..."
mpiexec -n ${NP_RUN} -iface hsn0 -bind-to core -launcher fork ./init_atmosphere_model

if [ $? -eq 0 ]; then
    echo "--- Init SUCESSO: $TIMESTAMP [${PRECISION}] (GFS: ${GFS_SOURCE}) ---"

    if [ -f "${INIT_FILE}" ] && [ -s "${INIT_FILE}" ]; then
        echo "init.nc gerado com sucesso:"
        ls -lh "${INIT_FILE}"
    else
        echo "ERRO: init.nc não foi gerado ou está vazio!"
        exit 1
    fi

    exit 0
else
    echo "--- Init ERRO: $TIMESTAMP [${PRECISION}] ---"
    tail -20 log.init_atmosphere.0000.out 2>/dev/null
    exit 1
fi
