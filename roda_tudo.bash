#!/bin/bash
# ==============================================================================
# roda_tudo.bash — Roda os passos em sequência, esperando cada job terminar.
# Passo já concluído é pulado; se parar, corrija o erro e rode de novo.
#
#   bash roda_tudo.bash confere                        # só mostra o que está pronto
#   bash roda_tudo.bash gefs                           # roda só um passo (ou vários: gefs prepara)
#   nohup bash roda_tudo.bash > roda_tudo.log 2>&1 &   # roda tudo o que falta (no nó de login)
# ==============================================================================
PASSOS="gfs obs satbias global gefs prepara preve localizacao ciclo"

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/config.bash"
cd "${DIR_REPO}" || exit 1
PREV_COLD="${DIR_PREV_GLOBAL}/${RODADA_COLD}"

tem()     { local f; for f in "$@"; do [ -s "$f" ] || return 1; done; }
status0() { grep -q "status = 0" "$1" 2>/dev/null; }

# --- O que define cada passo como concluído (previsão do membro pronta dispensa o que vem antes dela) ---
bg_ok()   { tem "$(arq_bg "$1" "$2")"; }
init_ok() { bg_ok "$1" "$2" || tem "$(arq_init "$1" "$2")"; }
gefs_ok() { init_ok "$1" "$2" || tem "$(arq_gefs "$1" "$2" a)" "$(arq_gefs "$1" "$2" b)"; }
datas_sem() { local d m; for d in ${DATAS_ENS}; do for m in ${LISTA_MEMBROS}; do "$1" "$d" "$m" || { echo "$d"; break; }; done; done; }   # datas com algum membro faltando

ok_global()      { local h; tem "${DIR_INIT_GLOBAL}/${RODADA_COLD}/x1.163842.init.nc" || return 1
                   grep -q "Forecast OK" "${PREV_COLD}/tempo.log" 2>/dev/null || return 1
                   for h in 21 24 27; do tem "${PREV_COLD}/mpasout.$(data_mpas "$(avanca_h "${RODADA_COLD}" +${h})").00.00.nc" || return 1; done; }
ok_gfs()         { ok_global || find_gfs_source "${RODADA_COLD}" >/dev/null; }
ok_obs()         { local c; for c in ${CICLOS}; do obs_ioda_ok "${c}" && obs_aviao_ok "${c}" || return 1; done; }
ok_satbias()     { tem "${DIR_SATBIAS_BASE}/${CICLO_INICIO}"/{satbias_amsua_metop-{b,c}.nc4,amsua_metop-{b,c}_tlapmean.txt}; }
ok_gefs()        { [ -z "$(datas_sem gefs_ok)" ]; }
ok_prepara()     { [ -z "$(datas_sem init_ok)" ]; }
ok_preve()       { [ -z "$(datas_sem bg_ok)" ]; }
ok_localizacao() { status0 "${DIR_LOC}/run_bumploc.log" && [ "$(ls "${DIR_LOC}"/diag_60km_nicas*.nc 2>/dev/null | wc -l)" -eq $(( 2 * NP_DA + 1 )) ]; }
ok_ciclo()       { status0 "${DIR_CICLO}/CyclingDA_3DEnS_FGAT/${CICLO_FIM}/mpasjedi_3dens_fgat_${CICLO_FIM}.log"; }

# --- Como rodar cada passo ---
roda_gfs()         { bash 0_dados/baixa_gfs_global.bash "${RODADA_COLD}"; }
roda_obs()         { bash 0_dados/baixa_prepbufr_48h.bash "${CICLO_INICIO}" "${CICLO_FIM}" || return 1
                     ( source "${DIR_SOFT}/env_wrf_wps.bash" >/dev/null 2>&1
                       for c in ${CICLOS}; do
                           export HORAS="${c:8:2}"      # só a hora do ciclo
                           obs_ioda_ok "${c}"  || bash 0_dados/converte_obs2ioda.bash "${c}" "${c}"
                           obs_aviao_ok "${c}" || FONTE=48h ERRTAB=producao bash 0_dados/converte_obs2ioda_errtutorial.bash "${c}" "${c}"
                           obs_ioda_ok "${c}" && obs_aviao_ok "${c}" || echo "FALTAM observações em ${c}"
                       done ); }
roda_satbias()     { ( source "${DIR_SOFT}/env_wrf_wps.bash" >/dev/null 2>&1; SAIDA_BASE="${DIR_SATBIAS_BASE}" bash 0_dados/satbias/baixa_converte_satbias_gdas.bash "${CICLO_INICIO}" ); }
roda_global()      { submete "${FILA}" 1_mpas_global submete_jaci.pbs; }
roda_gefs()        { bash 0_dados/baixa_gefs.bash $(datas_sem gefs_ok); }
roda_prepara()     { submete_membros prepara ENS_PREP; }
roda_preve()       { submete_membros preve ENS_PREV; }
roda_localizacao() { submete "${FILA}" 3_localizacao submete_bumploc.pbs; }
roda_ciclo()       { submete "${FILA_CICLO}" 4_ciclo_3denvar submete_jedi_3dens_fgat.pbs; }

submete() {   # submete fila pasta arquivo [opções do qsub]
    local id fila="$1" pasta="$2" arq="$3"; shift 3
    id=$(cd "${pasta}" && qsub -q "${fila}" "$@" "${arq}") && espera "${id}"
}
submete_membros() {   # um job em array, com um índice (um nó) por data
    local n; n=$(echo ${DATAS_ENS} | wc -w); [ "${n}" -ge 2 ] || n=2
    submete "${FILA}" 2_gefs submete_membros.pbs -N "$2" -J "1-${n}%${NOS_ENS}" -v "ETAPA=$1" -o "$2.^array_index^.out"
}

# Job terminou = 3 consultas seguidas sem achá-lo (uma falha isolada do qstat não conta)
espera() {
    local falhas=0
    echo "  esperando job $1"
    while [ ${falhas} -lt 3 ]; do
        if qstat "$1" >/dev/null 2>&1; then falhas=0; else falhas=$(( falhas + 1 )); fi
        sleep "${PAUSA:-20}"
    done
}

echo "Área: ${DIR_AREA}"
echo "Ciclo: ${CICLO_INICIO} a ${CICLO_FIM} | ${MEMBROS} membros, $(echo ${DATAS_ENS} | wc -w) datas do GEFS"

MODO="$1"
[ $# -eq 0 ] || [ "${MODO}" = "confere" ] || PASSOS="$*"
for p in ${PASSOS}; do declare -F "ok_${p}" >/dev/null || { echo "ERRO: passo desconhecido: ${p}"; exit 1; }; done

# Não submete em cima de um job deste sistema que ainda está na fila
if [ "${MODO}" != "confere" ]; then
    NA_FILA=$(qstat -u "${USER}") || { echo "ERRO: qstat não respondeu"; exit 1; }
    if echo "${NA_FILA}" | grep -E "MPAS_Seq|ENS_PRE|BUMPLOC|JEDI_3DEN"; then
        echo "ERRO: os jobs acima ainda estão na fila; espere terminarem"; exit 1
    fi
fi

for p in ${PASSOS}; do
    if ok_${p}; then echo "[${p}] pronto"; continue; fi
    if [ "${MODO}" = "confere" ]; then echo "[${p}] FALTA"; continue; fi
    echo "[${p}] rodando — $(date)"
    roda_${p} && ok_${p} || { echo "ERRO no passo ${p}: veja a mensagem acima e o log do passo (README)"; exit 1; }
    echo "[${p}] OK — $(date)"
done
