# Kiosk session for ChatOSS — xfwm4 + xfsettingsd only, no panel/desktop/
# session manager (menus, launchers, appfinder = escape vectors). The app
# runs in the foreground under `wait`; closing it ends the session.

# Remove stale display config — xfsettingsd/xfwm4 read monitors.xml and
# xfce4's displays.xml from the EFFECTIVE XDG_CONFIG_HOME (script.sh
# redirects it to the scratch app root, not ~/.config). A stale profile
# shrinks the workarea so "maximized" windows fill only part of the screen.
_XDG_CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
rm -f "${_XDG_CFG}/monitors.xml" \
      "${_XDG_CFG}/xfce4/xfconf/xfce-perchannel-xml/displays.xml" \
      "${HOME}/.config/monitors.xml"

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

# Restore normal xfwm4 behaviour — a previous lockdown wrote empty
# button_layout/borderless_maximize into the PERSISTENT xfconf (XDG_CONFIG_HOME
# is redirected to scratch), which survives sessions. Reset to defaults.
(
  sleep 2
  xfconf-query -c xfwm4 -p /general/button_layout -s "O|SHMC" 2>/dev/null \
    || xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "O|SHMC" 2>/dev/null
  xfconf-query -c xfwm4 -p /general/borderless_maximize -s false 2>/dev/null
  xfconf-query -c xfwm4 -p /general/easy_click -s "Alt" 2>/dev/null
  xfconf-query -c xfwm4 -p /general/workspace_count -s 4 2>/dev/null
) &

# Window manager (needed for any windows to be managed/decorated)
xfwm4 &
sleep 1

# Watchdog: keep every real window maximized — re-applies each pass so an
# unmaximized window snaps back (≥400px wide so small dialogs float).
# Restarts xfwm4 if it dies (without a WM, wmctrl maximize is a no-op and
# windows float at natural size with no decorations).
(
  while true; do
    pgrep -x xfwm4 >/dev/null 2>&1 || xfwm4 --compositor=off >/dev/null 2>&1 &
    while read -r wid _desk _x _y w _h _rest; do
      [ -z "$wid" ] && continue
      [ "${w:-0}" -lt 400 ] && continue
      wmctrl -i -r "$wid" -b add,maximized_vert,maximized_horz 2>/dev/null
    done < <(wmctrl -lG 2>/dev/null)
    sleep 2
  done
) &

# Foreground app — when it exits, the session (and Slurm job) ends.
exec "${CHATOSS_LAUNCHER:?CHATOSS_LAUNCHER not set by script.sh}"
