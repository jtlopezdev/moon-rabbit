# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

typeset _moon_rabbit_zsh_bootstrap=$ZDOTDIR
if [[ ${MOON_RABBIT_ZDOTDIR+x} ]]; then
    export ZDOTDIR=$MOON_RABBIT_ZDOTDIR
else
    unset ZDOTDIR
fi
unset MOON_RABBIT_ZDOTDIR

if [[ -r ${ZDOTDIR-$HOME}/.zshenv && ! ${ZDOTDIR-$HOME}/.zshenv -ef $_moon_rabbit_zsh_bootstrap/.zshenv ]]; then
    builtin source "${ZDOTDIR-$HOME}/.zshenv"
fi
if [[ -o interactive && -o rcs ]]; then
    builtin source "$_moon_rabbit_zsh_bootstrap/history.zsh"
fi
unset _moon_rabbit_zsh_bootstrap
