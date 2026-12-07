# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

if [[ $- != *i* || ${_moon_rabbit_bash_loaded-} == 1 ]] || ! builtin shopt -q promptvars; then
    return
fi
case $(builtin declare -p PS1 2>/dev/null) in
    'declare -r'*) return ;;
esac

# P marks the prompt at its existing cursor position.
PS1='\[\e]133;P;k=i;aid='"$$"'\a\]'"${PS1-}"
_moon_rabbit_bash_loaded=1

# Bash 4.4 added PS0, which runs before the command with no DEBUG trap.
if (( BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 4) )); then
    case $(builtin declare -p PS0 2>/dev/null) in
        'declare -r'*) return ;;
    esac
    PS0='\e]133;C;aid='"$$"'\a'"${PS0-}"
    PS1='\[\e]133;D;$?;aid='"$$"'\a\]'"$PS1"
fi
