import SwiftTerm
import Testing

@testable import MoonRabbit

@MainActor
enum ProgramBadgeFixture {
    static var shell: ShellLaunchPlan {
        shellFixture(
            #"""
            stty -echo || exit 1
            while IFS= read -r command; do
                case "$command" in
                    blocked|working) printf '\033]7501;state=%s\007' "$command" ;;
                    notice-repeat-*) printf '\033]7501;state=blocked\007\rfixture=<%s>\n' "$command" ;;
                    notice-rearm)
                        printf '\033]7501;state=working\007\033]7501;state=blocked\007\rnotice-rearm-parsed\n' ;;
                    codex-working) printf '\033]7501;state=working:app=codex\033\\' ;;
                    codex-question) printf '\033]0;[ ! ] Action Required | Fixture question\007' ;;
                    codex-queued-question)
                        printf '\033[?1003h\033]0;[ ! ] Action Required | Fixture question\007'
                        printf '\rqueued-question-parsed\n' ;;
                    codex-close-question)
                        printf '\033]0;[ ! ] Action Required\007\rclosing-question-parsed\n' ;;
                    codex-question-blink) printf '\033]0;[ . ] Action Required | Fixture question\007' ;;
                    codex-title-burst)
                        printf '\033]0;Working\007\033]0;[ ! ] Action Required\007'
                        printf '\033]0;Working again\007\rtitle-burst-parsed\n' ;;
                    codex-answer) printf '\033]0;Fixture answered\007' ;;
                    codex-clear) printf '\033]7501;state=clear\007' ;;
                    done) printf '\033]7501;app=fixture-backup:state=done\007' ;;
                    exit) exit 0 ;;
                    done-then-exit)
                        printf '\033]7501;app=fixture-backup:state=done\007\rsecond result\n'
                        exit 0 ;;
                    done-with-blocked-child) printf '\033]7501;app=fixture-backup:state=done\007\033]7501;id=prompt:state=blocked\007' ;;
                    mouse-done)
                        mode=$(/bin/stty -g)
                        /bin/stty -icanon min 1 time 0 || exit 1
                        printf '\033[?1003h\033]7501;app=fixture-mouse:state=done\007'
                        bytes=$(/bin/dd bs=1 count=12 2>/dev/null | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
                        /bin/stty "$mode" || exit 1
                        printf '\rmouse=<%s>\n' "$bytes" ;;
                    block-child) printf '\033]7501;app=fixture-build:state=working\007\033]7501;id=prompt:state=blocked\007' ;;
                    clear-child) printf '\033]7501;id=prompt:state=clear\007' ;;
                    redraw) printf '\033[?2026h\033[39m\033[49m\033[0m\033[11;3H\033[?25h\033[?2026l\033]0;Fixture redraw complete\007' ;;
                    done-and-prompt) printf '\033]7501;state=done\007\033]133;A\007\033]0;Fixture shell prompt\007' ;;
                    *) printf '\rfixture=<%s>\n' "$command" ;;
                esac
            done
            """#)
    }

    static func expectReplies(_ lines: [String], in terminal: LocalProcessTerminalView) async throws
    {
        // Let the shell consume all preceding input, including any stray submissions.
        try await writeLine("barrier", in: terminal)
        let rows = terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
        let expected = (lines + ["barrier"]).map { "fixture=<\($0)>" }
        #expect(rows.filter { $0.hasPrefix("fixture=") } == expected)
    }

    static func writeLine(_ value: String, in terminal: LocalProcessTerminalView) async throws {
        terminal.send(txt: value + "\n")
        try await awaitLine(value, in: terminal)
    }

    static func awaitLine(_ value: String, in terminal: LocalProcessTerminalView) async throws {
        try await waitFor("the child to receive \(value)") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(
                "fixture=<\(value)>")
        }
    }
}
