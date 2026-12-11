// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

let accessibilityLongQuestion =
    String(repeating: "Review the migration and its rollback plan. ", count: 35)
    + "Which compatibility window should we announce?"

let accessibilityShellScript = #"""
    printf '\033]0;Accessibility fixture\007fixture ready\nreview target 314159\n'
    while IFS= read -r command; do
        case "$command" in
            scrollback)
                printf 'scrollback target 271828\n'
                for i in {1..100}; do printf 'fixture line %s\n' "$i"; done ;;
            blocked) printf '\033]7501;state=blocked\007\ninput requested\n' ;;
            question)
                printf '\033]7501;state=blocked:kind=question:msg=S2VlcCB0aGUgb2xkIEFQSSBmaWVsZD8=\007\ninput requested\n' ;;
            long-question|expiring-question)
                printf '\033]7501;state=blocked:kind=question:msg=%s\007\ninput requested\n' '\#(Data(accessibilityLongQuestion.utf8).base64EncodedString())'
                if [[ "$command" == expiring-question ]]; then
                    IFS= read -r -t 30 ignored
                    printf '\033]7501;state=idle\007\ninput acknowledged\n'
                fi ;;
            idle) printf '\033]7501;state=idle\007\ninput acknowledged\n' ;;
            *) printf 'fixture received %s\n' "$command" ;;
        esac
    done
    """#
