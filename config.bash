#!/bin/bash
# ==============================================================================
# config.bash — Configuração única (MPAS-A, GEFS, localização e ciclo 3DEnVar-FGAT).
# Lida por todos os scripts. A área de trabalho fica em area.conf, criado por
# prepara_ambiente.bash.
# ==============================================================================
DIR_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -s "${DIR_REPO}/area.conf" ]; then
    echo "ERRO: rode antes: bash prepara_ambiente.bash /lustre/projetos/PROJETO/SEU_DIRETORIO"
    exit 1
fi
source "${DIR_REPO}/area.conf"      # DIR_AREA (sua área) e DIR_SOFT (programas prontos)
export DIR_SOFT DIR_SOURCE="${DIR_AREA}/SOURCE"

# ==============================================================================
# CAMINHOS — confira todos antes de rodar. O padrão é a sua área (DIR_SOURCE), mas cada um
# pode apontar para outro lugar. Depois de mudar, rode de novo o prepara_ambiente.bash.
# ==============================================================================
# --- Programas ---
DIR_BUILD_MPAS="${DIR_SOFT}/build-mpich-single"                  # MPAS-A e MPAS-JEDI, precisão simples
OBS2IODA="${DIR_SOFT}/obs2ioda/build/bin/obs2ioda_v3"            # conversor; pode ser o que você compilou (README)
OBS_ERRTABLE="${DIR_REPO}/0_dados/obs_errtable"                  # erros de observação usados na conversão

# --- ENTRADA: dados que já existem no JACI (só leitura) ---
DIR_GFS_JACI="/p/projetos/ioper/data/external/gfs_0p25"          # AAAA/MM/DD/HH
DIR_OBS_JACI="/oper/dados/dboper/raw/arch/mod/ncep/gdas"         # AAAA/MM/DD

# --- ENTRADA: dados baixados ou convertidos pelo pacote ---
DIR_GFS="${DIR_SOURCE}/datainput/gfs"                            # AAAAMMDDHH; só o que faltar no JACI
DIR_GEFS="${DIR_SOURCE}/datainput/GEFS"                          # AAAA/MM/DD/HH; ~115 GB no período padrão
DIR_PREPBUFR48="${DIR_SOURCE}/datainput/obs_prepbufr_48h"        # AAAA/MM/DD
DIR_IODA="${DIR_SOURCE}/ioda_obs"                                # AAAAMMDDHH
DIR_IODA_AVIAO="${DIR_SOURCE}/ioda_48h_aircraft_errtab_producao" # AAAAMMDDHH
DIR_SATBIAS_BASE="${DIR_SOURCE}/FILE_BASE/satbias_gdas"          # CICLO_INICIO; viés do AMSU-A
FILE_BASE="${DIR_SOURCE}/FILE_BASE"                              # malha, invariant e modelos de namelist

# --- SAÍDA ---
DIR_INIT_GLOBAL="${DIR_SOURCE}/rodadas/MPAS-A"                   # condição inicial da rodada livre
DIR_PREV_GLOBAL="${DIR_SOURCE}/dataout/PREV_MPAS"                # previsão da rodada livre
DIR_ENS_INIT="${DIR_SOURCE}/rodadas/MPAS-Ensemble"               # trabalho dos membros; até ~1,5 TB, esvaziado após a previsão
DIR_ENS_PREV="${DIR_SOURCE}/dataout/PRV_Ensemble"                # previsões dos membros; ~3,7 TB no período padrão
DIR_LOC_BASE="${DIR_SOURCE}/dataout/GEN_BUMPLOC"                 # localização
DIR_CICLO="${DIR_SOURCE}/dataout/JEDI_CYCL_3DENVAR_FGAT"         # análises e previsões do ciclo
# DIR_INIT_GLOBAL e DIR_ENS_INIT têm de estar em disco visível pelos nós de cálculo.

# --- Período do ciclo ---
CICLO_INICIO="2026010200"   # 1ª análise; tem de ser 00Z
CICLO_FIM="2026010800"      # última análise (teste rápido de 2 ciclos: 2026010206)

# --- Ensemble ---
MEMBROS=40                  # até 80: 01-30 = GEFS da hora; 31-60 = de 6 h antes (f006); 61-80 = de 12 h antes (f012)
MEMBROS_POR_NO=8            # 8 x 32 processos = 256 núcleos
NOS_ENS=4                   # nós usados ao mesmo tempo pelos membros (1 data por nó)

# --- Localização (NICAS fixo, Jung et al. 2024) ---
LOC_H="1200.0e3"            # m
LOC_V="6.0e3"               # m

# --- Paralelismo e filas ---
NP_GLOBAL=64                # MPAS-A da rodada livre
NP_MEMBRO=32                # cada membro
NP_DA=64                    # DA, previsão do ciclo e localização. Se mudar, a localização é refeita
FILA="pesqextra"
FILA_CICLO="aux"            # a DA usa ~2,4 TB de memória, em 2 nós

# ==============================================================================
# Daqui para baixo não precisa mudar
# ==============================================================================
avanca_h() { date -u -d "${1:0:8} ${1:8:2}:00 UTC ${2} hours" +%Y%m%d%H; }       # avanca_h 2026010200 -6
lista_datas() { local d="$1"; while [ "$d" -le "$2" ]; do echo -n " $d"; d=$(avanca_h "$d" "+$3"); done; }
data_mpas() { echo "${1:0:4}-${1:4:2}-${1:6:2}_${1:8:2}"; }                      # 2026010200 -> 2026-01-02_00

RODADA_COLD=$(avanca_h "${CICLO_INICIO}" -24)                 # rodada livre que dá o 1º background
CICLOS=$(lista_datas "${CICLO_INICIO}" "${CICLO_FIM}" 6)
DATAS_ENS=$(lista_datas "$(avanca_h "${CICLO_INICIO}" -6)" "$(avanca_h "${CICLO_FIM}" -6)" 6)   # início dos membros: 6 h antes da análise
LISTA_MEMBROS=$(seq -f "%02g" 1 "${MEMBROS}")

DIR_LOC="${DIR_LOC_BASE}/h${LOC_H}_v${LOC_V}_np${NP_DA}"

arq_init() { echo "${DIR_ENS_INIT}/$1/e$2/x1.163842.init.nc"; }                                # data membro
arq_bg()   { echo "${DIR_ENS_PREV}/$1/e$2/bg.$(data_mpas "$(avanca_h "$1" +6)").00.00.nc"; }    # data membro
arq_gefs() { echo "${DIR_GEFS}/${1:0:4}/${1:4:2}/${1:6:2}/${1:8:2}/gep$2.t${1:8:2}z.pgrb2$3.0p50.f000"; }   # data membro a|b

# Encontra o GFS de uma rodada: oficial do JACI -> baixado. Só aceita o conjunto completo
# (f000 a f048, de 3 em 3 h). Escreve ORIGEM:diretório:prefixo.
find_gfs_source() {
    local op dir pref h ts="$1"
    local a="${ts:0:4}" m="${ts:4:2}" d="${ts:6:2}" hh="${ts:8:2}"
    for op in "OFICIAL:${DIR_GFS_JACI}/${a}/${m}/${d}/${hh}:gfs.t${hh}z.pgrb2.0p25" "BACKUP:${DIR_GFS}/${ts}:gfs.0p25.${ts}"; do
        IFS=: read -r _ dir pref <<< "${op}"
        for h in $(seq -f "%03g" 0 3 48); do [ -s "${dir}/${pref}.f${h}.grib2" ] || continue 2; done
        echo "${op}"; return 0
    done
    echo "NONE"; return 1
}

# Observações de um ciclo já convertidas?
obs_ioda_ok() {
    local t
    for t in sfc sondes satwnd gnssro amsua_metop-b amsua_metop-c; do
        [ -s "${DIR_IODA}/$1/${t}_obs_$1.h5" ] || return 1
    done
}
obs_aviao_ok() { [ -s "${DIR_IODA_AVIAO}/$1/aircraft_obs_$1.h5" ]; }
