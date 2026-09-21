# Kiosk session for ChatOSS — modeled on the matlab/mathematica/paraview
# session pattern (xfwm4 + xfsettingsd, no xfce4-session/panel). There is
# no panel, desktop, or appfinder: the app IS the session. When it exits,
# this script returns and the OOD session ends.

export SEND_256_COLORS_TO_REMOTE=1
export $(dbus-launch)

xfwm4 --compositor=off --sm-client-disable &
xsetroot -solid "#D3D3D3"
xfsettingsd --sm-client-disable &

# Remove keyboard shortcuts that could launch other applications
# (Alt+F2 appfinder, custom terminal bindings, etc.)
(
  sleep 4
  xfconf-query -c xfce4-keyboard-shortcuts -l -v 2>/dev/null \
    | awk '/\/custom\// && $2 ~ /xfce4-popup|terminal|xterm|appfinder|exo-open/ {print $1}' \
    | while read -r prop; do
        xfconf-query -c xfce4-keyboard-shortcuts -p "$prop" -r -R 2>/dev/null
      done
) &

# Launch ChatOSS; a watchdog keeps each real window maximized
# (>=400px wide so small dialogs stay floating).
"${CHATOSS_LAUNCHER}" &
APP_PID=$!
(
  declare -A SEEN
  while kill -0 "$APP_PID" 2>/dev/null; do
    while read -r wid _desk _x _y w _rest; do
      case "$w" in ''|*[!0-9]*) continue;; esac
      [ "$w" -lt 400 ] && continue
      [ -n "${SEEN[$wid]:-}" ] && continue
      SEEN[$wid]=1
      wmctrl -i -r "$wid" -b add,maximized_vert,maximized_horz 2>/dev/null
    done < <(wmctrl -lG 2>/dev/null)
    sleep 1
  done
) &

wait "$APP_PID"
