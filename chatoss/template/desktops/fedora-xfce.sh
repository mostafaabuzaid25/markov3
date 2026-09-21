# Kiosk session for ChatOSS — xfwm4 + xfsettingsd only, no panel/desktop/
# session manager (menus, launchers, appfinder = escape vectors). The app
# runs in the foreground under `wait`; closing it ends the session.

# Remove any preconfigured monitors
if [[ -f "${HOME}/.config/monitors.xml" ]]; then
  mv "${HOME}/.config/monitors.xml" "${HOME}/.config/monitors.xml.bak"
fi

# Disable startup services
xfconf-query -c xfce4-session -p /startup/ssh-agent/enabled -n -t bool -s false
xfconf-query -c xfce4-session -p /startup/gpg-agent/enabled -n -t bool -s false

# Clear custom keyboard shortcuts so Alt+F2/appfinder/terminal keys can't
# spawn other apps (they'd otherwise be restored from the user's xfconf).
xfconf-query -c xfce4-keyboard-shortcuts -R -r -p /commands/custom 2>/dev/null || true

# Disable useless services on autostart, then add ours
AUTOSTART="${HOME}/.config/autostart"
rm -fr "${AUTOSTART}"    # clean up previous autostarts
mkdir -p "${AUTOSTART}"
for service in "pulseaudio" "rhsm-icon" "spice-vdagent" "tracker-extract" "tracker-miner-apps" "tracker-miner-user-guides" "xfce4-power-manager" "xfce-polkit"; do
  echo -e "[Desktop Entry]\nHidden=true" > "${AUTOSTART}/${service}.desktop"
done

# dbus + settings daemon are needed for the app to render correctly
eval "$(dbus-launch --sh-syntax)" 2>/dev/null || true
xfsettingsd &

# Window manager (needed for any windows to be managed/decorated)
xfwm4 &
sleep 1

# Kiosk lockdown — once xfwm4 registers its xfconf channel:
#  * borderless_maximize → maximized windows lose the titlebar entirely
#    (no close/minimize buttons to click)
#  * empty button_layout → no buttons even if a window is unmaximized
#  * easy_click="" → Alt+drag can't move the window
#  * clear /xfwm4/custom shortcuts → no Alt+F4 close, Alt+space window
#    menu, show-desktop, workspace switching
(
  for i in $(seq 1 30); do
    xfconf-query -c xfwm4 -l >/dev/null 2>&1 && break
    sleep 1
  done
  xfconf-query -c xfwm4 -p /general/borderless_maximize -n -t bool -s true 2>/dev/null
  xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "" 2>/dev/null \
    || xfconf-query -c xfwm4 -p /general/button_layout -s "" 2>/dev/null
  xfconf-query -c xfwm4 -p /general/easy_click -n -t string -s "" 2>/dev/null
  xfconf-query -c xfwm4 -p /general/workspace_count -n -t int -s 1 2>/dev/null
  xfconf-query -c xfce4-keyboard-shortcuts -R -r -p /xfwm4/custom 2>/dev/null
) &

# Watchdog: keep every real window maximized — re-applies each pass so an
# unmaximized window snaps back (≥400px wide so small dialogs float).
(
  while true; do
    while read -r wid _x _y w _h _rest; do
      [ -z "$wid" ] && continue
      [ "${w:-0}" -lt 400 ] && continue
      wmctrl -i -r "$wid" -b add,maximized_vert,maximized_horz 2>/dev/null
    done < <(wmctrl -lG 2>/dev/null)
    sleep 2
  done
) &

# Foreground app — when it exits, the session (and Slurm job) ends.
exec "${CHATOSS_LAUNCHER:?CHATOSS_LAUNCHER not set by script.sh}"
