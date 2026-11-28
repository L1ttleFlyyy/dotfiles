# Auto-Theme Architecture

Dark/light theme sync across zsh, nvim, tmux, and PowerShell.

## Source Of Truth

The source of truth is the visible client theme, not a shared file:

- Outside tmux, the terminal emulator answers OSC 11.
- Inside tmux 3.6+, tmux answers OSC 11 from its pane background.
- tmux keeps that pane background in sync with `#{client_theme}`.

There is no `~/.config/colortheme/theme` statefile. A global file cannot model
two tmux servers or terminals with different themes.

## Components

### tmux

tmux owns theme state for each tmux server.

- `client-light-theme` and `client-dark-theme` hooks receive outer terminal
  theme changes.
- `client-attached` initializes from `#{client_theme}`, covering a client that
  was absent while the theme flipped.
- `@client_theme_current` stores the current server-local theme. Each hook tests
  it and sets it in the same tmux command queue, so the test-and-set is atomic
  and overlapping events cannot both kick off a re-source.
- There is deliberately no `client-active` hook. The light/dark notification is
  pushed by the terminal (DEC mode 2031) whether or not it is focused, so focus
  changes carry no new information — they only produced bursts of concurrent
  re-sources, which raced inside tpm and surfaced as `tpm returned 1`.

Terminals without DEC mode 2031 (Konsole) leave `#{client_theme}` empty. For
them `client-attached[2]` runs `tmux-osc11-theme.sh`, which asks the terminal's
background with OSC 11 once per attach and picks light/dark by luminance, so it
follows the terminal itself, not the desktop setting (a Konsole profile need not
match it; the XDG portal answered "light" for a dark Konsole). The query runs in
a short-lived window of the client's session: a `run-shell` or `#(...)` job has
no tty of its own (the client tty belongs to tmux), and a pane in a detached
session gets no answer. No live updates for these terminals: a theme flip shows
at the next attach.

### Pane background vs. OSC 11 proxying

`window-style` and `window-active-style` were originally set to the selected
theme background, so that applications inside tmux could read the theme back out
of tmux's OSC 11 response. They are now unconditionally `bg=default`, so panes
inherit the outer terminal background instead — this is what keeps a transparent
nvim and blank shell space seamless when the host terminal's theme is neither
catppuccin nor gruvbox.

These two goals looked in conflict, but with `bg=default` tmux answers a pane's
OSC 11 with the attached client's own background (checked in tmux 3.8 under
Konsole: a dark profile answered `rgb:2424/2727/3a3a` while the tmux theme was
light). Which client answers when several are attached is unchecked.

### nvim

nvim sends OSC 11 on startup/focus/resume and applies the response:

- Outside tmux, the response comes from the terminal emulator.
- Inside tmux, the response comes from tmux's synced pane background.

nvim sends one bounded synchronous startup query before applying the first
colorscheme. This preserves the useful handoff behavior that the old statefile
provided, without storing a global theme. If the startup query does not answer
quickly, nvim falls back to dark and later `TermResponse` events still correct
the theme.

nvim does not read or write theme state on disk.

### zsh

zsh does not detect, read, or write theme state. It inherits terminal colors.

### PowerShell

Reads Windows app theme directly with `Get-WindowsAppsTheme` at startup.

## Data Flow

```
Terminal/client theme changes
    |
    +-- tmux client_theme hooks --> set @client_theme_current (atomic)
    |                              re-source tmux.conf in this server
    |
    +-- nvim OSC 11 query --------> terminal or tmux response
                                   apply colorscheme
```

## Important Constraints

- Do not use a global statefile for light/dark theme. Two terminals or tmux
  servers can legitimately have different themes at the same time.
- Do not rely on DCS-wrapped OSC 11 passthrough for queries. tmux passthrough
  forwards output to the outer terminal, but the terminal's response is not
  reliably routed back to the originating pane.
- Do not move OSC 11 probing into tmux background jobs. They do not have the
  interactive tty needed for reliable terminal queries.
- Multiple tmux servers can now differ. Multiple clients attached to the same
  tmux server still share tmux's global pane/status theme, so the latest active
  client wins within that server.
