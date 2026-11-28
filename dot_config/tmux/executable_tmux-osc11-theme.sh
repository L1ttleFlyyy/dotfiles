#!/usr/bin/env bash
set -eu

# Fallback for terminals that never push light/dark to tmux (no DEC mode 2031,
# e.g. Konsole; KDE bug 514293): at attach, ask for the terminal's own
# background with OSC 11 and pick the theme from its luminance. It follows the
# terminal, not the desktop setting (a Konsole profile need not match it).
#
# tmux answers a pane's OSC 11 with the attached client's background; a pane in
# a detached session gets no answer, so the query runs in a short-lived window
# of the client's session ($1). A run-shell job cannot ask itself: the client
# tty belongs to tmux, which would swallow the reply.

session=${1:?session}
out="$(mktemp)"
trap 'rm -f "$out"' EXIT

# The pane prints the reply (ESC ] 11 ; rgb:RRRR/GGGG/BBBB ST) to $out.
tmux new-window -d -t "$session:" -n osc11 \
    "stty -echo -icanon min 0 time 10; printf '\033]11;?\033\\\\'; IFS= read -r -d '\\' -t 1 r; printf '%s' \"\$r\" > '$out'"
for _ in $(seq 20); do
    [ -s "$out" ] && break
    sleep 0.1
done

rgb="$(grep -o 'rgb:[0-9a-fA-F]*/[0-9a-fA-F]*/[0-9a-fA-F]*' "$out")" || exit 0
IFS=/ read -r r g b <<<"${rgb#rgb:}"
# Rec. 709 luma on the top byte of each channel.
theme="$(awk -v r=$((16#${r:0:2})) -v g=$((16#${g:0:2})) -v b=$((16#${b:0:2})) \
    'BEGIN { print (0.2126*r + 0.7152*g + 0.0722*b > 127.5) ? "light" : "dark" }')"

[ "$(tmux show -gv @client_theme_current 2>/dev/null)" = "$theme" ] && exit 0
exec bash "$HOME/.config/tmux/tmux-client-theme.sh" "$theme"
