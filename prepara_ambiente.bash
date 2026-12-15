#!/bin/bash
# ==============================================================================
# prepara_ambiente.bash — Prepara a sua área no JACI para rodar o sistema.
# Cria os diretórios, liga a malha e os programas já compilados e grava area.conf.
# Pode ser rodado de novo: nada que já existe é sobrescrito.
#
#   bash prepara_ambiente.bash /lustre/projetos/PROJETO/SEU_DIRETORIO
#
# PROJETO é a área do seu projeto (satdas, ioper, ...).
# DIR_SOFT (opcional): onde estão WPS, MPAS-JEDI e obs2ioda compilados.
# Os demais caminhos de entrada e saída são os de config.bash; confira-os antes.
# ==============================================================================
AREA="${1%/}"
SOFT="${DIR_SOFT:-/lustre/projetos/satdas/diego_workdir}"
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${AREA}" in /*) ;; *) echo "Uso: bash $0 /lustre/projetos/PROJETO/SEU_DIRETORIO"; exit 1 ;; esac
[ -d "$(dirname "${AREA}")" ] || { echo "ERRO: a área do projeto não existe: $(dirname "${AREA}")"; exit 1; }
mkdir -p "${AREA}" && [ -w "${AREA}" ] || { echo "ERRO: sem permissão de escrita em ${AREA}"; exit 1; }

if [ -s "${AQUI}/area.conf" ] && ! grep -qx "DIR_AREA=\"${AREA}\"" "${AQUI}/area.conf"; then
    echo "ERRO: area.conf já aponta para outra área. Apague-o se quiser trocar:"; cat "${AQUI}/area.conf"; exit 1
fi
printf 'DIR_AREA="%s"\nDIR_SOFT="%s"\n' "${AREA}" "${SOFT}" > "${AQUI}/area.conf"
source "${AQUI}/config.bash"      # caminhos de entrada e saída

# --- 1. Programas e malha prontos: existem e podem ser lidos? ---
ERROS=0
for f in "${SOFT}"/{env_wrf_wps.bash,WPS/ungrib.exe,WPS/link_grib.csh,WPS/ungrib/Variable_Tables/Vtable.{GFS,GFSENS}} \
         "${DIR_BUILD_MPAS}"/bin/{mpas_init_atmosphere,mpas_atmosphere,mpasjedi_variational.x,mpasjedi_error_covariance_toolbox.x} \
         "${DIR_BUILD_MPAS}/_deps/mpas_data-src/atmosphere/physics_wrf/files/VERSION" \
         "${DIR_BUILD_MPAS}/test_data/3.1.1/fix_REL-3.1.1.2/fix/CloudCoeff/Little_Endian/CloudCoeff.bin" \
         "${SOFT}"/mpas-bundle-3.0.2/mpas-jedi/test/testinput/{obsop_name_map,namelists/geovars,namelists/keptvars}.yaml \
         "${SOFT}"/SOURCE/FILE_BASE/60km/x1.163842.{grid.nc,static.nc,graph.info.part.32,graph.info.part.64} \
         "${SOFT}/SOURCE/FILE_BASE/invariant/x1.163842.invariant.nc" "${OBS_ERRTABLE}"; do
    [ -r "${f}" ] || { echo "FALTA ou sem leitura: ${f}"; ERROS=1; }
done
[ -x "${OBS2IODA}" ] || echo "AVISO: sem obs2ioda em ${OBS2IODA}; compile o seu (README) ou use IODA já prontos"
[ ${ERROS} -eq 0 ] || { echo "ERRO: peça acesso de leitura a ${SOFT} ou aponte DIR_SOFT para outra instalação"; exit 1; }

# --- 2. Diretórios ---
mkdir -p "${DIR_GFS}" "${DIR_GEFS}" "${DIR_PREPBUFR48}" "${DIR_IODA}" "${DIR_IODA_AVIAO}" "${DIR_SATBIAS_BASE}" \
         "${DIR_INIT_GLOBAL}" "${DIR_PREV_GLOBAL}" "${DIR_ENS_INIT}" "${DIR_ENS_PREV}" "${DIR_LOC_BASE}" "${DIR_CICLO}" \
         "${FILE_BASE}"/{60km,invariant,core_atmosphere} || exit 1

# --- 3. Arquivos de base: malha global por link, modelos de namelist por cópia ---
for d in 60km invariant; do
    for f in "${SOFT}/SOURCE/FILE_BASE/${d}"/x1.163842.*; do
        [ -e "${FILE_BASE}/${d}/$(basename "$f")" ] || ln -s "$f" "${FILE_BASE}/${d}/"
    done
done
for f in $(cd "${AQUI}/file_base" && find . -type f); do
    [ -e "${FILE_BASE}/${f}" ] || cp "${AQUI}/file_base/${f}" "${FILE_BASE}/${f}"
done

echo "OK: área pronta"
echo "ENTRADA: GFS ${DIR_GFS_JACI} (o que faltar: ${DIR_GFS})"
echo "         GEFS ${DIR_GEFS}"
echo "         observações ${DIR_OBS_JACI} -> IODA ${DIR_IODA}"
echo "SAÍDA:   membros ${DIR_ENS_PREV}"
echo "         ciclo ${DIR_CICLO}"
echo "Espaço livre: $(df -h --output=avail "${DIR_ENS_PREV}" | tail -1)"
[ -r "${DIR_GFS_JACI}" ] || echo "AVISO: sem leitura em ${DIR_GFS_JACI}; o GFS será baixado da internet"
[ -r "${DIR_OBS_JACI}" ] || echo "AVISO: sem leitura em ${DIR_OBS_JACI}; peça acesso, as observações vêm de lá"
echo "Próximo passo: ajuste as datas em config.bash e rode: bash roda_tudo.bash confere"
