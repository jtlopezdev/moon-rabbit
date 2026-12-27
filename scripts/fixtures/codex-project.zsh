# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

# Run through the bundled history hook and the normal login search path.
export PATH="$HOME/bin:/usr/bin:/bin"
{
    builtin pwd -P
    whence -p codex
    if [[ -o login && -o interactive && $precmd_functions == *_moon_rabbit_zsh_precmd* ]]; then
        print login-hook
    fi
} > "$HOME/login-$$"

# Put a line outside the viewport before the TUI enters its alternate buffer.
print project-scrollback
repeat 80 print
# Only the middle two lines belong in the shared selection.
print private-sentinel
print 'cache miss'
print 'retry later'
print private-sentinel
PROMPT='shell[%?]> '

# Capture the actual sibling input, including stray control keys. A final z
# sent to this pane after Codex exits lets the test wait for all prior bytes.
capture() {
    local mode=$(/bin/stty -g) letter
    /bin/stty raw -echo
    : > "$HOME/bytes"
    printf 'draft> '
    while IFS= read -rk1 letter; do
        printf '%s' "$letter" >> "$HOME/bytes"
        [[ "$letter" == z ]] && break
        printf '%s' "$letter"
    done
    /bin/stty "$mode"
    printf '\nreader-done\n'
}
