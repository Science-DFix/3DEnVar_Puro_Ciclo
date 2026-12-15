#!/bin/bash
# ==============================================================================
# setup_cycle_3dens_fgat.bash — Configura 3DEnVar Puro + 3D-FGAT
# ==============================================================================

CICLO_ATUAL="$1"
WIN_BEGIN="$2"
BG_DIR="$3"
DA_DIR="$4"
IS_COLD_START="$5"
CYCLE_FREQ_H="$6"
USE_SFC="$7"
USE_AIRCRAFT="$8"
USE_SONDES="$9"
USE_SATWIND="${10}"
USE_SATWND="${11}"
USE_GNSSRO="${12}"
USE_AMSUA_METOP_B="${13}"
USE_AMSUA_METOP_C="${14}"
NINNER="${15}"
NP="${16}"
GRAPH_NP="${17:-${NP}}"
BUMP_NP="${18:-${NP}}"
ENSEMBLE="${19}"
DIR_ENS="${20}"
DIR_BUMPLOC="${21}"
DIR_SATBIAS="${22}"
DIR_DA="${23}"

PRECISION="${PRECISION:-single}"
BUMP_NP_PAD=$(printf "%06d" "${BUMP_NP}")

ANO="${CICLO_ATUAL:0:4}"; MES="${CICLO_ATUAL:4:2}"; DIA="${CICLO_ATUAL:6:2}"; CC="${CICLO_ATUAL:8:2}"

# --- Matemática dos Tempos FGAT ---
CICLO_MINUS3=$(date -u -d "${ANO}-${MES}-${DIA} ${CC}:00:00 UTC -3 hours" "+%Y%m%d%H")
CICLO_PLUS3=$(date -u -d "${ANO}-${MES}-${DIA} ${CC}:00:00 UTC +3 hours" "+%Y%m%d%H")
CICLO_PREV=$(date -u -d "${ANO}-${MES}-${DIA} ${CC}:00:00 UTC -${CYCLE_FREQ_H} hours" "+%Y%m%d%H")

DATE_FILE_MINUS3="${CICLO_MINUS3:0:4}-${CICLO_MINUS3:4:2}-${CICLO_MINUS3:6:2}_${CICLO_MINUS3:8:2}.00.00"
DATE_FILE_MID="${ANO}-${MES}-${DIA}_${CC}.00.00"
DATE_FILE_PLUS3="${CICLO_PLUS3:0:4}-${CICLO_PLUS3:4:2}-${CICLO_PLUS3:6:2}_${CICLO_PLUS3:8:2}.00.00"

DATE_YAML_MINUS3="${CICLO_MINUS3:0:4}-${CICLO_MINUS3:4:2}-${CICLO_MINUS3:6:2}T${CICLO_MINUS3:8:2}:00:00Z"
DATE_YAML_MID="${ANO}-${MES}-${DIA}T${CC}:00:00Z"
DATE_YAML_PLUS3="${CICLO_PLUS3:0:4}-${CICLO_PLUS3:4:2}-${CICLO_PLUS3:6:2}T${CICLO_PLUS3:8:2}:00:00Z"
DATE_NML="${ANO}-${MES}-${DIA}_${CC}:00:00"

# Ensemble logic
ENS_DIR_CICLO="${CICLO_PREV}"
ENS_BG_DATE="${ANO}-${MES}-${DIA}_${CC}.00.00"
ENS_DATE_YAML="${DATE_YAML_MID}"

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
if [ "${PRECISION}" = "double" ]; then DIR_BUILD="${DIR_SOFT}/build-mpich"; else DIR_BUILD="${DIR_BUILD_MPAS}"; fi
DIR_PHYSICS="${DIR_BUILD}/_deps/mpas_data-src/atmosphere/physics_wrf/files"
CRTM_DIR="${DIR_BUILD}/test_data/3.1.1/fix_REL-3.1.1.2/fix"
DIR_OBS="${DIR_IODA}/${CICLO_ATUAL}"
# Aeronaves: PrepBUFR ".nr.48h" do GDEX (com ACARS/AMDAR); o resto vem de ioda_obs.
# Arquivo de observação ausente = bloco fora do YAML.
DIR_OBS_AIRCRAFT="${DIR_IODA_AVIAO}/${CICLO_ATUAL}"
OBSOP_MAP="${DIR_SOFT}/mpas-bundle-3.0.2/mpas-jedi/test/testinput/obsop_name_map.yaml"

# Campos fixos da malha (altitude, máscara...): qualquer init.nc serve; usa o da rodada livre
STATIC_NC="${DIR_INIT_GLOBAL}/${RODADA_COLD}/x1.163842.init.nc"
[ -s "${STATIC_NC}" ] || { echo "ERRO: falta ${STATIC_NC}" >&2; exit 1; }

GRAPH="${FILE_BASE}/60km/x1.163842.graph.info.part.${GRAPH_NP}"
cd "$DA_DIR"

ln -sf "$GRAPH" "./x1.163842.graph.info.part.${GRAPH_NP}"
ln -sf "$STATIC_NC" "./x1.163842.invariant.nc"
INPUT_MPASIN="mpasin.${DATE_FILE_MID}.nc"

# Links de Física
for f in "${DIR_PHYSICS}"/*.TBL "${DIR_PHYSICS}"/VERSION "${DIR_PHYSICS}"/COMPATIBILITY; do [ -e "$f" ] && ln -sf "$f" ./; done
for f in "${DIR_PHYSICS}"/*DATA; do case "$(basename "$f")" in RRTMG*) ;; *) [ -e "$f" ] && ln -sf "$f" ./ ;; esac; done
[ "${PRECISION}" = "double" ] && RRTMG_SUFFIX=".DBL" || RRTMG_SUFFIX=""
for tbl in RRTMG_SW_DATA RRTMG_LW_DATA; do ln -sf "${DIR_PHYSICS}/${tbl}${RRTMG_SUFFIX}" "./${tbl}"; done

# Links da Trajetória FGAT (3 backgrounds)
ln -sf "${BG_DIR}/mpasout.${DATE_FILE_MINUS3}.nc" ./bg_minus3.nc
ln -sf "${BG_DIR}/mpasout.${DATE_FILE_MID}.nc"    ./bg_mid.nc
ln -sf "${BG_DIR}/mpasout.${DATE_FILE_PLUS3}.nc"  ./bg_plus3.nc

ln -sf "./bg_mid.nc" "./${INPUT_MPASIN}"
ln -sf "./bg_mid.nc" "./mpasout.${DATE_FILE_MID}.nc"
ln -sf "./bg_mid.nc" "./templateFields.163842.nc"
ln -sf "./bg_mid.nc" "./bg.${DATE_FILE_MID}.nc"
ln -sf "./bg_mid.nc" "./background.nc"
ln -sf "./bg_mid.nc" "./ensemble.nc"
cp -f  "./bg_mid.nc" "./an_fgat.${DATE_FILE_MID}.nc"

mkdir -p bumploc
for f in "${DIR_BUMPLOC}"/diag_60km_nicas*.nc; do [ -e "$f" ] && ln -sf "$f" ./bumploc/; done

# OBS Links e CRTM
[ "$USE_SFC"           = "true" ] && [ -f "${DIR_OBS}/sfc_obs_${CICLO_ATUAL}.h5"            ] && ln -sf "${DIR_OBS}/sfc_obs_${CICLO_ATUAL}.h5"            ./
[ "$USE_AIRCRAFT"      = "true" ] && [ -f "${DIR_OBS_AIRCRAFT}/aircraft_obs_${CICLO_ATUAL}.h5"       ] && ln -sf "${DIR_OBS_AIRCRAFT}/aircraft_obs_${CICLO_ATUAL}.h5"       ./
[ "$USE_SONDES"        = "true" ] && [ -f "${DIR_OBS}/sondes_obs_${CICLO_ATUAL}.h5"         ] && ln -sf "${DIR_OBS}/sondes_obs_${CICLO_ATUAL}.h5"         ./
[ "$USE_SATWIND"       = "true" ] && [ -f "${DIR_OBS}/satwind_obs_${CICLO_ATUAL}.h5"        ] && ln -sf "${DIR_OBS}/satwind_obs_${CICLO_ATUAL}.h5"        ./
[ "$USE_SATWND"        = "true" ] && [ -f "${DIR_OBS}/satwnd_obs_${CICLO_ATUAL}.h5"         ] && ln -sf "${DIR_OBS}/satwnd_obs_${CICLO_ATUAL}.h5"         ./
[ "$USE_GNSSRO"        = "true" ] && [ -f "${DIR_OBS}/gnssro_obs_${CICLO_ATUAL}.h5"         ] && ln -sf "${DIR_OBS}/gnssro_obs_${CICLO_ATUAL}.h5"         ./
[ "$USE_AMSUA_METOP_B" = "true" ] && [ -f "${DIR_OBS}/amsua_metop-b_obs_${CICLO_ATUAL}.h5" ] && ln -sf "${DIR_OBS}/amsua_metop-b_obs_${CICLO_ATUAL}.h5" ./
[ "$USE_AMSUA_METOP_C" = "true" ] && [ -f "${DIR_OBS}/amsua_metop-c_obs_${CICLO_ATUAL}.h5" ] && ln -sf "${DIR_OBS}/amsua_metop-c_obs_${CICLO_ATUAL}.h5" ./

if [ "$USE_AMSUA_METOP_B" = "true" ] || [ "$USE_AMSUA_METOP_C" = "true" ]; then
    mkdir -p ./crtm
    ln -sf "${CRTM_DIR}/CloudCoeff/Little_Endian/CloudCoeff.bin" ./crtm/ 2>/dev/null || true
    ln -sf "${CRTM_DIR}/AerosolCoeff/Little_Endian/AerosolCoeff.bin" ./crtm/ 2>/dev/null || true
    ln -sf "${CRTM_DIR}/EmisCoeff/MW_Water/Little_Endian/FASTEM6.MWwater.EmisCoeff.bin" ./crtm/ 2>/dev/null || true
    if [ "$USE_AMSUA_METOP_B" = "true" ]; then
        ln -sf "${CRTM_DIR}/SpcCoeff/Little_Endian/amsua_metop-b.SpcCoeff.bin" ./crtm/ 2>/dev/null || true
        ln -sf "${CRTM_DIR}/TauCoeff/ODPS/Little_Endian/amsua_metop-b.TauCoeff.bin" ./crtm/ 2>/dev/null || ln -sf "${CRTM_DIR}/TauCoeff/Little_Endian/amsua_metop-b.TauCoeff.bin" ./crtm/ 2>/dev/null || true
    fi
    if [ "$USE_AMSUA_METOP_C" = "true" ]; then
        ln -sf "${CRTM_DIR}/SpcCoeff/Little_Endian/amsua_metop-c.SpcCoeff.bin" ./crtm/ 2>/dev/null || true
        ln -sf "${CRTM_DIR}/TauCoeff/ODPS/Little_Endian/amsua_metop-c.TauCoeff.bin" ./crtm/ 2>/dev/null || ln -sf "${CRTM_DIR}/TauCoeff/Little_Endian/amsua_metop-c.TauCoeff.bin" ./crtm/ 2>/dev/null || true
    fi
fi

if [ "$USE_AMSUA_METOP_B" = "true" ]; then
    ln -sf "${DIR_SATBIAS}/amsua_metop-b_tlapmean.txt" ./amsua_metop-b_tlapse.txt
    ln -sf "${DIR_SATBIAS}/satbias_amsua_metop-b.nc4"  ./satbias_amsua_metop-b_prior.nc4
    SATBIAS_B_PREV="${DIR_DA}/${CICLO_PREV}/obsout/satbias_amsua_metop-b_out.nc4"
    if [ "$IS_COLD_START" = "false" ] && [ -f "${SATBIAS_B_PREV}" ]; then ln -sf "${SATBIAS_B_PREV}" ./satbias_amsua_metop-b.nc4; else ln -sf "${DIR_SATBIAS}/satbias_amsua_metop-b.nc4" ./satbias_amsua_metop-b.nc4; fi
fi

if [ "$USE_AMSUA_METOP_C" = "true" ]; then
    ln -sf "${DIR_SATBIAS}/amsua_metop-c_tlapmean.txt" ./amsua_metop-c_tlapse.txt
    ln -sf "${DIR_SATBIAS}/satbias_amsua_metop-c.nc4"  ./satbias_amsua_metop-c_prior.nc4
    SATBIAS_C_PREV="${DIR_DA}/${CICLO_PREV}/obsout/satbias_amsua_metop-c_out.nc4"
    if [ "$IS_COLD_START" = "false" ] && [ -f "${SATBIAS_C_PREV}" ]; then ln -sf "${SATBIAS_C_PREV}" ./satbias_amsua_metop-c.nc4; else ln -sf "${DIR_SATBIAS}/satbias_amsua_metop-c.nc4" ./satbias_amsua_metop-c.nc4; fi
fi
ln -sf "$OBSOP_MAP" ./obsop_name_map.yaml

cat > keptvars.yaml << 'KEPTEOF'
fields: [re_cloud, re_ice, re_snow, cldfrac, lai, u10, v10, q2, t2m, pressure_p, pressure, pressure_base, surface_pressure, rho, theta, temperature, relhum, spechum, u, uReconstructZonal, uReconstructMeridional, stream_function, velocity_potential, landmask, xice, snowc, znt, skintemp, ivgtyp, isltyp, snowh, vegfra, smois, tslb, vorticity, w]
KEPTEOF
[ -f "${DIR_BUILD}/mpas-jedi/test/geovars.yaml" ] && cp "${DIR_BUILD}/mpas-jedi/test/geovars.yaml" ./geovars.yaml

# Namelist e Streams FGAT
[ "$IS_COLD_START" = "true" ] && DA_CYCLING="false" || DA_CYCLING="true"
cat > namelist.atmosphere << NMEOF
&nhyd_model
    config_dt = 360
    config_start_time = '${DATE_NML}'
    config_run_duration = '0_0${CYCLE_FREQ_H}:00:00'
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
    config_do_DAcycling = ${DA_CYCLING}
/
&physics
    config_sst_update = false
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
<immutable_stream name="invariant" type="input" filename_template="x1.163842.invariant.nc" io_type="pnetcdf,cdf5" input_interval="initial_only" />
<immutable_stream name="input" type="input" filename_template="mpasin.\$Y-\$M-\$D_\$h.\$m.\$s.nc" io_type="pnetcdf,cdf5" input_interval="initial_only" />
<immutable_stream name="da_state" type="input;output" filename_template="mpasout.\$Y-\$M-\$D_\$h.\$m.\$s.nc" packages="jedi_da" io_type="pnetcdf,cdf5" input_interval="initial_only" output_interval="0_0${CYCLE_FREQ_H}:00:00" />
<stream name="background" type="input;output" io_type="pnetcdf,cdf5" filename_template="background.nc" input_interval="initial_only" output_interval="0_0${CYCLE_FREQ_H}:00:00" clobber_mode="overwrite"><file name="stream_list.atmosphere.background"/></stream>
<stream name="analysis" type="output" io_type="pnetcdf,cdf5" filename_template="an_fgat.\$Y-\$M-\$D_\$h.\$m.\$s.nc" output_interval="0_0${CYCLE_FREQ_H}:00:00" clobber_mode="overwrite"><file name="stream_list.atmosphere.analysis"/></stream>
<stream name="ensemble" type="input;output" io_type="pnetcdf,cdf5" filename_template="ensemble.nc" input_interval="initial_only" output_interval="0_0${CYCLE_FREQ_H}:00:00" clobber_mode="overwrite"><file name="stream_list.atmosphere.ensemble"/></stream>
<stream name="output" type="none" filename_template="output.nc" output_interval="none" />
<stream name="diagnostics" type="none" filename_template="diagnostics.nc" output_interval="none" />
</streams>
STEOF

cat > stream_list.atmosphere.background << 'SLEOF'
cldfrac
ivgtyp
isltyp
lai
landmask
pressure_base
pressure_p
re_cloud
re_ice
re_snow
rho
scalars
skintemp
smois
snowc
snowh
znt
t2m
surface_pressure
theta
tslb
u
u10
uReconstructZonal
uReconstructMeridional
v10
vegfra
w
xice
SLEOF

cat > stream_list.atmosphere.analysis << 'SLEOF'
pressure_p
rho
scalars
surface_pressure
theta
u
uReconstructZonal
uReconstructMeridional
SLEOF

cat > stream_list.atmosphere.ensemble << 'SLEOF'
pressure_base
pressure_p
scalars
surface_pressure
theta
uReconstructZonal
uReconstructMeridional
SLEOF

# Membros do Ensemble
MEMBER_FILES=()
MEMBER_IDS=""
MEMBER_SKIPPED=""
for mdir in $(ls -1d ${DIR_ENS}/${ENS_DIR_CICLO}/e* 2>/dev/null | sort); do
    [ -d "${mdir}" ] || continue
    mid=$(basename "${mdir}")
    mfile="${mdir}/bg.${ENS_BG_DATE}.nc"
    if [ -s "${mfile}" ] || { [ -L "${mfile}" ] && [ -s "$(readlink -e "${mfile}" 2>/dev/null)" ]; }; then
        MEMBER_FILES+=("${mfile}")
        MEMBER_IDS="${MEMBER_IDS} ${mid}"
    else
        MEMBER_SKIPPED="${MEMBER_SKIPPED} ${mid}"
        continue
    fi
    [ ${#MEMBER_FILES[@]} -ge ${ENSEMBLE} ] && break
done
N_ENS=${#MEMBER_FILES[@]}
[ ${N_ENS} -eq 0 ] && { echo "ERRO: Nenhum membro válido em ${DIR_ENS}/${ENS_DIR_CICLO}" >&2; exit 1; }
[ -n "${MEMBER_SKIPPED}" ] && echo "setup_cycle_3dens_fgat: membros PULADOS:${MEMBER_SKIPPED}"

cat > "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDYAML
# ==============================================================================
# 3DEnVar Puro + 3D-FGAT — ciclo ${CICLO_ATUAL}
# B = B_ensemble (${N_ENS} membros) + BUMPLOC
# ==============================================================================
_obs space: &ObsSpace
  io pool:
    max pool size: 10
  distribution:
    name: RoundRobin

_obs error diagonal: &ObsErrorDiagonal
  covariance model: diagonal

_get values: &GetValues
  nnearest: 3
  time interpolation: linear

_multi iteration filter: &multiIterationFilter
  apply at iterations: 0,1,2,3,4,5

_iteration: &iterationConfig
  geometry:
    nml_file: ./namelist.atmosphere
    streams_file: ./streams.atmosphere
    deallocate non-da fields: true
    interpolation type: unstructured
  gradient norm reduction: 1e-3

_member: &memberConfig
  date: ${ENS_DATE_YAML}
  state variables: &incvars [spechum,surface_pressure,temperature,uReconstructMeridional,uReconstructZonal]
  stream name: ensemble

output:
  filename: ./an_fgat.\$Y-\$M-\$D_\$h.\$m.\$s.nc
  stream name: analysis

variational:
  minimizer:
    algorithm: DRPCG
  iterations:
  - <<: *iterationConfig
    diagnostics:
      departures: ombg
    ninner: ${NINNER}
  - <<: *iterationConfig
    ninner: ${NINNER}

final:
  diagnostics:
    departures: oman

cost function:
  cost type: 3D-FGAT
  time window:
    begin: '${WIN_BEGIN}'
    length: PT${CYCLE_FREQ_H}H
  model:
    name: PseudoModel
    tstep: PT3H
    state variables: &stvars
    - spechum
    - surface_pressure
    - temperature
    - uReconstructMeridional
    - uReconstructZonal
    - theta
    - rho
    - u
    - qv
    - pressure
    - landmask
    - xice
    - snowc
    - skintemp
    - ivgtyp
    - isltyp
    - snowh
    - vegfra
    - u10
    - v10
    - lai
    - smois
    - tslb
    - pressure_p
    states:
    - date: '${DATE_YAML_MID}'
      filename: "./bg_mid.nc"
      state variables: *stvars
    - date: '${DATE_YAML_PLUS3}'
      filename: "./bg_plus3.nc"
      state variables: *stvars
  jb evaluation: false
  geometry:
    nml_file: ./namelist.atmosphere
    streams_file: ./streams.atmosphere
    deallocate non-da fields: true
    interpolation type: unstructured
  analysis variables: *incvars
  background:
    state variables: *stvars
    filename: ./bg_minus3.nc
    date: '${DATE_YAML_MINUS3}'
  background error:
    covariance model: ensemble
    localization:
      localization method: SABER
      saber central block:
        saber block name: BUMP_NICAS
        active variables: *incvars
        read:
          io:
            # A strategy tem de ser a mesma da calibração (3_localizacao): duplicated
            files prefix: ./bumploc/diag_60km
          drivers:
            multivariate strategy: duplicated
            read local nicas: true
          model:
            level for 2d variables: last
    members:
ENDYAML

for mf in "${MEMBER_FILES[@]}"; do
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDMEMBER
      - <<: *memberConfig
        filename: ${mf}
ENDMEMBER
done

# Abaixo, a lista de observações e blocos do CRTM
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDYAML2
  observations:
    observers:
ENDYAML2

if [ "$USE_SFC" = "true" ] && [ -f "./sfc_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: SfcPCorrected
        obsdatain:
          engine:
            type: H5File
            obsfile: ./sfc_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_sfc.h5
        simulated variables: [stationPressure]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: SfcPCorrected
        da_psfc_scheme: UKMO
      linear obs operator:
        name: Identity
        observation alias file: obsop_name_map.yaml
      get values:
        <<: *GetValues
      obs filters:
      - filter: PreQC
        maxvalue: 3
      - filter: Difference Check
        reference: MetaData/stationElevation
        value: GeoVaLs/surface_altitude
        threshold: 200.0
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_AIRCRAFT" = "true" ] && [ -f "./aircraft_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: Aircraft
        obsdatain:
          engine:
            type: H5File
            obsfile: ./aircraft_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_aircraft.h5
        simulated variables: [airTemperature, windEastward, windNorthward]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: VertInterp
        observation alias file: obsop_name_map.yaml
      get values:
        <<: *GetValues
      obs filters:
      - filter: PreQC
        maxvalue: 3
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_SONDES" = "true" ] && [ -f "./sondes_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: Radiosonde
        obsdatain:
          engine:
            type: H5File
            obsfile: ./sondes_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_sondes.h5
        simulated variables: [airTemperature, windEastward, windNorthward, specificHumidity]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: VertInterp
        observation alias file: obsop_name_map.yaml
      get values:
        <<: *GetValues
      obs filters:
      - filter: PreQC
        maxvalue: 3
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_SATWIND" = "true" ] && [ -f "./satwind_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: Satwind
        obsdatain:
          engine:
            type: H5File
            obsfile: ./satwind_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_satwind.h5
        simulated variables: [windEastward, windNorthward]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: VertInterp
      get values:
        <<: *GetValues
      obs filters:
      - filter: PreQC
        maxvalue: 3
      - filter: Perform Action
        filter variables:
        - name: windEastward
        - name: windNorthward
        action:
          name: assign error
          error function:
            name: ObsFunction/ObsErrorModelStepwiseLinear
            options:
              xvar:
                name: MetaData/pressure
              xvals: [100000,95000,80000,65000,60000,55000,50000,45000,40000,35000,30000,25000,20000,15000,10000]
              errors: [1.4,1.5,1.6,1.8,1.9,2.0,2.1,2.3,2.6,2.8,3.0,3.2,2.7,2.4,2.1]
      - filter: Bounds Check
        filter variables:
        - name: windEastward
        - name: windNorthward
        test variables:
        - name: ObsErrorData/windEastward
        - name: ObsErrorData/windNorthward
        minvalue: 0.0
        maxvalue: 200.0
      - filter: Gaussian Thinning
        horizontal_mesh: 145.0
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_SATWND" = "true" ] && [ -f "./satwnd_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: Satwnd
        obsdatain:
          engine:
            type: H5File
            obsfile: ./satwnd_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_satwnd.h5
        simulated variables: [windEastward, windNorthward]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: VertInterp
      get values:
        <<: *GetValues
      obs filters:
      - filter: PreQC
        maxvalue: 3
      - filter: Perform Action
        filter variables:
        - name: windEastward
        - name: windNorthward
        action:
          name: assign error
          error function:
            name: ObsFunction/ObsErrorModelStepwiseLinear
            options:
              xvar:
                name: MetaData/pressure
              xvals: [100000,95000,80000,65000,60000,55000,50000,45000,40000,35000,30000,25000,20000,15000,10000]
              errors: [1.4,1.5,1.6,1.8,1.9,2.0,2.1,2.3,2.6,2.8,3.0,3.2,2.7,2.4,2.1]
      - filter: Bounds Check
        filter variables:
        - name: windEastward
        - name: windNorthward
        test variables:
        - name: ObsErrorData/windEastward
        - name: ObsErrorData/windNorthward
        minvalue: 0.0
        maxvalue: 200.0
      - filter: Gaussian Thinning
        horizontal_mesh: 145.0
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_GNSSRO" = "true" ] && [ -f "./gnssro_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: GnssroRefNCEP
        obsdatain:
          engine:
            type: H5File
            obsfile: ./gnssro_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_gnssro.h5
        simulated variables: [atmosphericRefractivity]
      obs error: *ObsErrorDiagonal
      obs operator:
        name: GnssroRefNCEP
        obs options:
          use_compress: 0
      get values:
        <<: *GetValues
      obs filters:
      - filter: Domain Check
        where:
        - variable:
            name: MetaData/height
          minvalue: 0.0
          maxvalue: 30000.0
        - variable:
            name: MetaData/earthRadiusCurvature
          minvalue: 6250000.0
          maxvalue: 6450000.0
        - variable:
            name: MetaData/geoidUndulation
          minvalue: -200.0
          maxvalue: 200.0
      - filter: ROobserror
        filter variables:
        - name: atmosphericRefractivity
        errmodel: NCEP
        <<: *multiIterationFilter
      - filter: Background Check
        threshold: 3.0
        <<: *multiIterationFilter
ENDOBS
fi

if [ "$USE_AMSUA_METOP_B" = "true" ] && [ -f "./amsua_metop-b_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: amsua_metop-b
        obsdatain:
          engine:
            type: H5File
            obsfile: ./amsua_metop-b_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_amsua_metop-b.h5
        simulated variables: [brightnessTemperature]
        channels: 5,6,9
      obs error: *ObsErrorDiagonal
      obs operator:
        name: CRTM
        Absorbers: [H2O, O3, CO2]
        SurfaceWindGeoVars: uv
        linear obs operator:
          Absorbers: [H2O, O3]
        obs options:
          Sensor_ID: amsua_metop-b
          EndianType: little_endian
          CoefficientPath: ./crtm/
      get values:
        <<: *GetValues
      obs bias:
        input file: ./satbias_amsua_metop-b.nc4
        output file: ./obsout/satbias_amsua_metop-b_out.nc4
        variational bc:
          predictors:
          - name: constant
          - name: lapseRate
            order: 2
            tlapse: &amsua_metop_b_tlapse ./amsua_metop-b_tlapse.txt
          - name: lapseRate
            tlapse: *amsua_metop_b_tlapse
          - name: emissivityJacobian
          - name: sensorScanAngle
            order: 4
          - name: sensorScanAngle
            order: 3
          - name: sensorScanAngle
            order: 2
          - name: sensorScanAngle
        covariance:
          minimal required obs number: 20
          variance range: [1.0e-6, 10.0]
          step size: 1.0e-4
          largest analysis variance: 10000.0
          prior:
            input file: ./satbias_amsua_metop-b_prior.nc4
            inflation:
              ratio: 1.1
              ratio for small dataset: 2.0
      obs filters:
      - filter: PreQC
        maxvalue: 0
      - filter: Bounds Check
        filter variables:
        - name: brightnessTemperature
          channels: 5,6,9
        minvalue: 100.0
        maxvalue: 500.0
      - filter: Background Check
        filter variables:
        - name: brightnessTemperature
          channels: 5,6,9
        threshold: 3.0
        <<: *multiIterationFilter
      - filter: Gaussian Thinning
        horizontal_mesh: 145.0
ENDOBS
fi

if [ "$USE_AMSUA_METOP_C" = "true" ] && [ -f "./amsua_metop-c_obs_${CICLO_ATUAL}.h5" ]; then
cat >> "3dens_fgat_${CICLO_ATUAL}.yaml" << ENDOBS
    - obs space:
        <<: *ObsSpace
        name: amsua_metop-c
        obsdatain:
          engine:
            type: H5File
            obsfile: ./amsua_metop-c_obs_${CICLO_ATUAL}.h5
        obsdataout:
          engine:
            type: H5File
            obsfile: ./obsout/obsout_amsua_metop-c.h5
        simulated variables: [brightnessTemperature]
        channels: 5,6,7,8,9
      obs error: *ObsErrorDiagonal
      obs operator:
        name: CRTM
        Absorbers: [H2O, O3, CO2]
        SurfaceWindGeoVars: uv
        linear obs operator:
          Absorbers: [H2O, O3]
        obs options:
          Sensor_ID: amsua_metop-c
          EndianType: little_endian
          CoefficientPath: ./crtm/
      get values:
        <<: *GetValues
      obs bias:
        input file: ./satbias_amsua_metop-c.nc4
        output file: ./obsout/satbias_amsua_metop-c_out.nc4
        variational bc:
          predictors:
          - name: constant
          - name: lapseRate
            order: 2
            tlapse: &amsua_metop_c_tlapse ./amsua_metop-c_tlapse.txt
          - name: lapseRate
            tlapse: *amsua_metop_c_tlapse
          - name: emissivityJacobian
          - name: sensorScanAngle
            order: 4
          - name: sensorScanAngle
            order: 3
          - name: sensorScanAngle
            order: 2
          - name: sensorScanAngle
        covariance:
          minimal required obs number: 20
          variance range: [1.0e-6, 10.0]
          step size: 1.0e-4
          largest analysis variance: 10000.0
          prior:
            input file: ./satbias_amsua_metop-c_prior.nc4
            inflation:
              ratio: 1.1
              ratio for small dataset: 2.0
      obs filters:
      - filter: PreQC
        maxvalue: 0
      - filter: Bounds Check
        filter variables:
        - name: brightnessTemperature
          channels: 5,6,7,8,9
        minvalue: 100.0
        maxvalue: 500.0
      - filter: Background Check
        filter variables:
        - name: brightnessTemperature
          channels: 5,6,7,8,9
        threshold: 3.0
        <<: *multiIterationFilter
      - filter: Gaussian Thinning
        horizontal_mesh: 145.0
ENDOBS
fi
