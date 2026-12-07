# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

_moon_rabbit_zsh_preexec() {
    builtin printf '\033]133;C;aid=%s\007' "$$"
}

_moon_rabbit_zsh_precmd() {
    local previous_status=$?
    # P marks the existing prompt position without a fresh line or a job-status reset.
    builtin printf '\033]133;D;%d;aid=%s\007\033]133;P;k=i;aid=%s\007' "$previous_status" "$$" "$$"
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _moon_rabbit_zsh_preexec
add-zsh-hook precmd _moon_rabbit_zsh_precmd
