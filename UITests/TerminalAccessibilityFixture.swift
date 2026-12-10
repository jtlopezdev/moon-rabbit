// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

let accessibilityShellScript = #"""
    printf '\033]0;Accessibility fixture\007fixture ready\nreview target 314159\n'
    while IFS= read -r command; do
        case "$command" in
            scrollback)
                printf 'scrollback target 271828\n'
                for i in {1..100}; do printf 'fixture line %s\n' "$i"; done ;;
            blocked) printf '\033]7501;state=blocked\007\ninput requested\n' ;;
            idle) printf '\033]7501;state=idle\007\ninput acknowledged\n' ;;
            *) printf 'fixture received %s\n' "$command" ;;
        esac
    done
    """#
