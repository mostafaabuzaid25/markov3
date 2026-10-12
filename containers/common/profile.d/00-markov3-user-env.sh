# 00-markov3-user-env.sh — user environment for ALL shells (login + app)
# in every Markov3 OOD container.
export USER="${USER:-$(id -un 2>/dev/null || echo unknown)}"
export LOGNAME="${LOGNAME:-$USER}"
export HOME="${HOME:-$(getent passwd "$USER" 2>/dev/null | cut -d: -f6 || echo /tmp)}"
export SHELL=/bin/bash
export LANG=C.UTF-8
export MARKOV3_SCRATCH="/scratch/markov3/users/$USER"
export SCRATCH="$MARKOV3_SCRATCH"
export OOD_APP_STORE="$MARKOV3_SCRATCH/apps/${MARKOV3_APP_NAME:-app}"
# interactive niceties (prompt, aliases, user rc)
[ -n "$PS1" ] && [ -f /etc/markov3/bashrc ] && . /etc/markov3/bashrc
