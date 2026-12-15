#!/bin/bash
# ==============================================================================
# tmrsh_wrap.bash (2026-10-04) — ponte entre o mpiexec (MPICH/hydra) e o pbs_tmrsh.
# Nos nós aux o home não é compartilhado, então o ssh entre nós não funciona.
# O pbs_tmrsh (PBS Pro) abre processos nos nós do PRÓPRIO job sem ssh, mas não
# aceita as opções de ssh/rsh que o hydra acrescenta (-x, -q, -o ..., -p ...).
# Este script remove essas opções e chama: pbs_tmrsh <host> bash -c '<comando...>'
# Uso: mpiexec ... -launcher ssh -launcher-exec <este script> ...
# Registro dos argumentos recebidos (para depuração): /tmp/tmrsh_wrap_$USER.log
# ==============================================================================
echo "$(date +%T) args: $*" >> /tmp/tmrsh_wrap_${USER}.log 2>/dev/null
while [ $# -gt 0 ]; do
  case "$1" in
    -o|-p|-l|-i|-F|-E|-b|-c|-m) shift 2 ;;   # opções com valor
    -*) shift ;;                              # opções simples (-x, -q, -T, -n ...)
    *) break ;;
  esac
done
# O hydra manda o comando já citado para um shell remoto (ex.: "/caminho/hydra_pmi_proxy"),
# como o ssh faria; o pbs_tmrsh executa sem shell, então o comando passa por bash -c.
host="$1"; shift
exec /opt/pbs/bin/pbs_tmrsh "$host" /bin/bash -c "$*"
