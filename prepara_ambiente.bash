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

if grep -q $'\r' "${AQUI}/config.bash"; then
    echo "ERRO: config.bash foi salvo no formato do Windows. Corrija com: sed -i 's/\r\$//' config.bash"; exit 1
fi
if ! bash -n "${AQUI}/config.bash" 2>/dev/null; then
    echo "ERRO: config.bash tem erro de escrita, em geral uma aspa que não foi fechada. Veja o que mudou: git diff config.bash"; exit 1
fi
if [ -s "${AQUI}/area.conf" ] && ! grep -qx "DIR_AREA=\"${AREA}\"" "${AQUI}/area.conf"; then
    echo "ERRO: area.conf já aponta para outra área. Apague-o se quiser trocar:"; cat "${AQUI}/area.conf"; exit 1
fi
printf 'DIR_AREA="%s"\nDIR_SOFT="%s"\n' "${AREA}" "${SOFT}" > "${AQUI}/area.conf"
source "${AQUI}/config.bash"      # caminhos de entrada e saída

PROGRAMAS="DIR_BUILD_MPAS OBS2IODA OBS_ERRTABLE"
ENTRADA_JACI="DIR_GFS_JACI DIR_OBS_JACI"
ENTRADA="DIR_GFS DIR_GEFS DIR_PREPBUFR48 DIR_IODA DIR_IODA_AVIAO DIR_SATBIAS_BASE FILE_BASE"
SAIDA="DIR_INIT_GLOBAL DIR_PREV_GLOBAL DIR_ENS_INIT DIR_ENS_PREV DIR_LOC_BASE DIR_CICLO"
mostra() { local v; for v in "$@"; do printf '  %-18s %s\n' "${v}" "${!v}"; done; }

# --- 0. Todo caminho de config.bash é completo (começa com /) e sem espaços? ---
ERROS=0
for v in ${PROGRAMAS} ${ENTRADA_JACI} ${ENTRADA} ${SAIDA}; do
    case "${!v}" in
        *[[:space:]]*|[!/]*|"") echo "ERRO: ${v} está com valor inválido em config.bash: \"${!v}\""; ERROS=1 ;;
    esac
done
[ ${ERROS} -eq 0 ] || { echo 'O certo é: NOME="/caminho/completo" (sem espaço em volta do =). Veja a Parte 3 do README'; exit 1; }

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
echo "PROGRAMAS";                                    mostra ${PROGRAMAS}
echo "ENTRADA (já existe no JACI)";                  mostra ${ENTRADA_JACI}
echo "ENTRADA (baixada ou convertida pelo pacote)";  mostra ${ENTRADA}
echo "SAÍDA";                                        mostra ${SAIDA}
echo "Espaço livre: $(df -h --output=avail "${DIR_ENS_PREV}" | tail -1)"
[ -r "${DIR_GFS_JACI}" ] || echo "AVISO: sem leitura em ${DIR_GFS_JACI}; o GFS será baixado da internet"
[ -r "${DIR_OBS_JACI}" ] || echo "AVISO: sem leitura em ${DIR_OBS_JACI}; peça acesso, as observações vêm de lá"
echo "Próximo passo: ajuste as datas em config.bash e rode: bash roda_tudo.bash confere"
