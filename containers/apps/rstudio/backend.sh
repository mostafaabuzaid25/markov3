#!/bin/bash
mkdir -p "$TMPDIR/rstudio-server" "$APP_STORE/rstudio"
if [ ! -f "$APP_STORE/rstudio/rsession.sh" ]; then
    mkdir -p "$APP_STORE/rstudio"
    echo "R_LIBS_SITE=${R_LIBS_SITE:-}" > "$APP_STORE/rstudio/.Renviron"
    printf '#!/usr/bin/env bash\nexec /usr/lib/rstudio-server/bin/rsession "$@"\n' \
        > "$APP_STORE/rstudio/rsession.sh"
    chmod 755 "$APP_STORE/rstudio/rsession.sh"
fi
export R_ENVIRON_USER="$APP_STORE/rstudio/.Renviron"
exec /usr/lib/rstudio-server/bin/rserver \
    --server-user "$USER" --server-data-dir "$TMPDIR/rstudio-server" \
    --www-port "$BACKEND_PORT" --auth-none 0 \
    --auth-pam-helper-path /opt/rstudio_auth --auth-encrypt-password 0 \
    --rsession-path "$APP_STORE/rstudio/rsession.sh"
