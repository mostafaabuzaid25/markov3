#!/bin/bash
# vnc-loading.sh <AppName> <ready-window-regex>
# Fullscreen "Starting <App>…" window for VNC kiosk sessions; closes
# automatically when a window matching <regex> is mapped via wmctrl.
# Runs on DISPLAY (must be set). Returns when the real window appears.
APP="${1:-application}"
MATCH="${2:-.}"

close_loading() { [ -n "${LOAD_PID:-}" ] && kill "$LOAD_PID" 2>/dev/null; }
trap close_loading EXIT

# NOTE: the loading window's own title must NOT contain the app name —
# the readiness grep would match it and declare the app ready early.
LOAD_TITLE="Markov3 session"
if command -v zenity >/dev/null 2>&1; then
    zenity --info --no-wrap --title="$LOAD_TITLE" \
        --text="<span size='x-large'>Starting ${APP}…</span>\n\nPreparing the graphical environment.\nThis window closes automatically." \
        --width=520 --height=200 >/dev/null 2>&1 &
    LOAD_PID=$!
elif command -v xmessage >/dev/null 2>&1; then
    xmessage -center -title "$LOAD_TITLE" \
        "Starting ${APP}...  Preparing the graphical environment." \
        -buttons "" >/dev/null 2>&1 &
    LOAD_PID=$!
fi

for i in $(seq 1 600); do
    if wmctrl -l 2>/dev/null | grep -qiE "$MATCH"; then
        close_loading
        exit 0
    fi
    sleep 0.5
done
close_loading
exit 1
