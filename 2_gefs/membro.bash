#!/bin/bash
# ==============================================================================
# membro.bash — Uma etapa de um membro. Chamado por submete_membros.pbs.
#   bash membro.bash prepara 2026010118 01    # GEFS -> ungrib -> x1.163842.init.nc
#   bash membro.bash preve   2026010118 01    # previsão de 6 h -> bg.<+6h>.nc
# O que já está pronto é pulado.
# ==============================================================================
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../config.bash"
ETAPA="$1"; DATA="$2"; M="$3"
DIR_BUILD="${DIR_BUILD_MPAS}"
DIR_PHYSICS="${DIR_BUILD}/_deps/mpas_data-src/atmosphere/physics_wrf/files"
INICIO="$(data_mpas "${DATA}"):00:00"
INIT=$(arq_init "${DATA}" "${M}")
BG=$(arq_bg "${DATA}" "${M}")

[ -s "${BG}" ] && { echo "e${M}: previsão já existe"; exit 0; }
mkdir -p "$(dirname "${INIT}")" && cd "$(dirname "${INIT}")" || exit 1
ln -sf "${FILE_BASE}/60km/x1.163842.graph.info.part.${NP_MEMBRO}" .
roda() { mpiexec -n "${NP_MEMBRO}" -iface hsn0 -bind-to core -launcher fork "$1"; }

# ==============================================================================
prepara() {
    [ -s "${INIT}" ] && { echo "e${M}: init já existe"; return 0; }

    # --- ungrib ---
    ln -sf "${DIR_SOFT}/WPS/ungrib.exe" "${DIR_SOFT}/WPS/link_grib.csh" .
    ln -sf "${DIR_SOFT}/WPS/ungrib/Variable_Tables/Vtable.GFSENS" Vtable
    cat > namelist.wps << NML
&share
 wrf_core = 'ARW',
 max_dom = 1,
 start_date = '${INICIO}',
 end_date   = '${INICIO}',
 interval_seconds = 21600
/
&ungrib
 out_format = 'WPS',
 prefix = 'GEFS_${M}',
/
&metgrid
 fg_name = 'GEFS_${M}'
/
NML
    rm -f GRIBFILE.*
    cat "$(arq_gefs "${DATA}" "${M}" a)" "$(arq_gefs "${DATA}" "${M}" b)" > gefs_ab.grib2 || return 1
    ./link_grib.csh gefs_ab.grib2
    ./ungrib.exe > log.ungrib 2>&1
    grep -q "Successful completion of ungrib" log.ungrib || { echo "e${M}: ERRO no ungrib"; tail -10 log.ungrib; return 1; }
    rm -f gefs_ab.grib2 GRIBFILE.*

    # --- condição inicial ---
    ln -sf "${DIR_BUILD}/bin/mpas_init_atmosphere" "${FILE_BASE}/60km/x1.163842.static.nc" .
    cat > namelist.init_atmosphere << NML
&nhyd_model
    config_init_case  = 7
    config_start_time = '${INICIO}',
    config_stop_time  = '${INICIO}',
    config_theta_adv_order = 3
    config_coef_3rd_order = 0.25
    config_interface_projection = 'linear_interpolation'
/
&dimensions
    config_nvertlevels   = 55
    config_nsoillevels   = 4
    config_nfglevels     = 38
    config_nfgsoillevels = 4
    config_gocartlevels  = 30
/
&data_sources
    config_met_prefix   = 'GEFS_${M}'
    config_use_spechumd = true
/
&vertical_grid
    config_ztop             = 30000.0
    config_nsmterrain       = 1
    config_smooth_surfaces  = true
    config_dzmin            = 0.3
    config_nsm              = 30
    config_tc_vertical_grid = true
    config_blend_bdy_terrain = false
/
&interpolation_control
    config_extrap_airtemp = 'lapse-rate'
/
&preproc_stages
    config_static_interp     = false
    config_native_gwd_static = false
    config_vertical_grid     = true
    config_met_interp        = true
    config_input_sst         = false
    config_frac_seaice       = true
/
&io
    config_pio_num_iotasks = 0
    config_pio_stride      = 1
/
&decomposition
    config_block_decomp_file_prefix = 'x1.163842.graph.info.part.'
/
NML
    # grava em init_parcial.nc e só renomeia no fim: init.nc presente = init.nc inteiro
    cat > streams.init_atmosphere << 'XML'
<streams>
<immutable_stream name="input"
                  type="input"
                  filename_template="x1.163842.static.nc"
                  input_interval="initial_only" />
<immutable_stream name="output"
                  type="output"
                  filename_template="init_parcial.nc"
                  io_type="pnetcdf,cdf5"
                  packages="initial_conds"
                  output_interval="initial_only" />
</streams>
XML
    rm -f init_parcial.nc log.init_atmosphere.*
    roda ./mpas_init_atmosphere > log.init_mpiexec 2>&1
    grep -q "Finished running the init_atmosphere core" log.init_atmosphere.0000.out 2>/dev/null \
        && mv init_parcial.nc "${INIT}" \
        || { echo "e${M}: ERRO no init_atmosphere"; tail -10 log.init_mpiexec log.init_atmosphere.0000.out; return 1; }
    rm -f GEFS_"${M}":*
    echo "e${M}: init OK"
}

# ==============================================================================
preve() {
    local f t
    [ -s "${INIT}" ] || { echo "e${M}: ERRO, falta ${INIT}"; return 1; }
    ln -sf "${DIR_BUILD}/bin/mpas_atmosphere" .
    ln -sf "${FILE_BASE}/invariant/x1.163842.invariant.nc" invariant.nc
    for f in "${DIR_PHYSICS}"/*.TBL "${DIR_PHYSICS}"/*DATA "${DIR_PHYSICS}"/*.DBL "${DIR_PHYSICS}"/{VERSION,COMPATIBILITY}; do ln -sf "$f" .; done
    cat > namelist.atmosphere << NML
&nhyd_model
    config_dt = 360.0
    config_start_time = '${INICIO}'
    config_run_duration = '0_06:00:00'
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
&restart
    config_do_restart = false
    config_do_DAcycling = false
/
&decomposition
    config_block_decomp_file_prefix = 'x1.163842.graph.info.part.'
/
&physics
    config_physics_suite = 'mesoscale_reference'
    config_radtlw_interval = '00:30:00'
    config_radtsw_interval = '00:30:00'
    config_sst_update = false
    config_sstdiurn_update = false
    config_deepsoiltemp_update = false
    config_bucket_update = 'none'
/
&IAU
    config_IAU_option = 'off'
    config_IAU_window_length_s = 21600.
/
&assimilation
    config_jedi_da = false
/
&io
    config_pio_num_iotasks = 0
    config_pio_stride = 1
/
NML
    # bg_output = restart + vento reconstruído, que a DA lê dos membros
    cat > streams.atmosphere << 'XML'
<streams>
<immutable_stream name="invariant"
                  type="input"
                  filename_template="invariant.nc"
                  io_type="pnetcdf,cdf5"
                  input_interval="initial_only" />
<immutable_stream name="input"
                  type="input"
                  filename_template="x1.163842.init.nc"
                  io_type="pnetcdf,cdf5"
                  input_interval="initial_only" />
<immutable_stream name="restart"
                  type="output"
                  clobber_mode="truncate"
                  filename_template="restart.$Y-$M-$D_$h.$m.$s.nc"
                  io_type="pnetcdf,cdf5"
                  output_interval="0_06:00:00" />
<stream name="bg_output"
        type="output"
        clobber_mode="truncate"
        filename_template="bg_output.$Y-$M-$D_$h.$m.$s.nc"
        io_type="pnetcdf,cdf5"
        output_interval="0_06:00:00" >
    <stream name="restart"/>
    <var name="uReconstructZonal"/>
    <var name="uReconstructMeridional"/>
</stream>
<stream name="output"
        type="none"
        filename_template="history.$Y-$M-$D_$h.$m.$s.nc"
        output_interval="none" >
</stream>
<stream name="diagnostics"
        type="none"
        filename_template="diag.$Y-$M-$D_$h.$m.$s.nc"
        output_interval="none" >
</stream>
</streams>
XML
    for t in 1 2; do    # às vezes o mpiexec falha ao iniciar; tenta de novo uma vez
        rm -f restart.*.nc bg_output.*.nc log.atmosphere.*
        roda ./mpas_atmosphere > log.prev_mpiexec 2>&1
        if grep -q "Finished running the atmosphere core" log.atmosphere.0000.out 2>/dev/null; then
            mkdir -p "$(dirname "${BG}")" && mv "bg_output.$(basename "${BG}" | cut -c4-)" "${BG}" || return 1
            rm -f restart.*.nc bg_output.*.nc "${INIT}" GEFS_"${M}":*    # libera ~8 GB por membro
            echo "e${M}: previsão OK"; return 0
        fi
        echo "e${M}: falhou na tentativa ${t}"; sleep 15
    done
    echo "e${M}: ERRO na previsão"; tail -20 log.prev_mpiexec log.atmosphere.0000.out
    return 1
}

case "${ETAPA}" in prepara|preve) ${ETAPA} ;; *) echo "ERRO: etapa desconhecida: ${ETAPA}"; exit 1 ;; esac
