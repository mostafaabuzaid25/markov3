#!/bin/bash
export JULIA_DEPOT_PATH="${JULIA_DEPOT_PATH:-$APP_STORE/julia-depot:/opt/pluto/pluto-depot}"
mkdir -p "$APP_STORE/julia-depot"
exec /opt/pluto/bin/julia -e "
using Pluto
Pluto.run(host = \"127.0.0.1\",
          port = parse(Int, ENV[\"BACKEND_PORT\"]),
          launch_browser = false,
          require_secret_for_open_links = false,
          require_secret_for_access = false)"
