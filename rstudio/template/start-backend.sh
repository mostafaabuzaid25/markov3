#!/bin/bash
mkdir -p "$TMPDIR/rstudio-server" "$APP_STORE/rstudio"
# rsession.sh is managed — always rewrite so the R env wiring stays
# current across image updates (older stores carry a version without it).
[ -f "$APP_STORE/rstudio/.Renviron" ] || \
    echo "R_LIBS_SITE=${R_LIBS_SITE:-}" > "$APP_STORE/rstudio/.Renviron"
printf '#!/usr/bin/env bash\nexport R_HOME=/opt/rshiny/lib/R\nexport LD_LIBRARY_PATH=/opt/rshiny/lib/R/lib:/opt/rshiny/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}\nexport PATH=/opt/rshiny/bin:$PATH\nexec /usr/lib/rstudio-server/bin/rsession "$@"\n' \
    > "$APP_STORE/rstudio/rsession.sh"
chmod 755 "$APP_STORE/rstudio/rsession.sh"
export R_ENVIRON_USER="$APP_STORE/rstudio/.Renviron"
exec /usr/lib/rstudio-server/bin/rserver \
    --server-user "$USER" --server-data-dir "$TMPDIR/rstudio-server" \
    --www-port "$BACKEND_PORT" --auth-none 0 \
    --auth-pam-helper-path /opt/rstudio_auth --auth-encrypt-password 0 \
    --rsession-path "$APP_STORE/rstudio/rsession.sh"
