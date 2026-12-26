# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

# Disposable human comparison. The reader accepts only one exact synthetic
# passage. It neither executes the paste nor sends it to a service.
emulate -R zsh
unset HISTFILE
route=${1:-}
sample=${2:-}
delay=${3:-45}
transcript=${4:-quiet}

usage() {
    print -u2 'Run /bin/zsh -f scripts/fixtures/check-upload.zsh first|again|paste|whole|line A-F [seconds [quiet|progress]]'
    exit 2
}

# Keep the reported answer identical within each pair. Only the old log
# determines whether its observation is supported.
case "$sample" in
    A) requested=25 elapsed=7  claim=25 ;;
    B) requested=25 elapsed=25 claim=25 ;;
    C) requested=30 elapsed=30 claim=12 ;;
    D) requested=30 elapsed=12 claim=12 ;;
    E) requested=18 elapsed=18 claim=18 ;;
    F) requested=18 elapsed=6  claim=18 ;;
    *) usage ;;
esac

upload() {
    local i
    for i in {1..30}; do
        case $i in
            17) print -r -- "HTTP 429  Retry-After: $1" ;;
            24) print -r -- "retry after $2 seconds" ;;
            *)  print -r -- "Upload step $i" ;;
        esac
    done
}

case "$route" in
    first)
        print 'private-before'
        upload "$requested" "$elapsed"
        print 'private-after'
        exit 0 ;;
    again)
        for seconds in 20 15 10 5; do upload "$seconds" 2; done
        exit 0 ;;
    paste|whole|line)
        [[ $delay == <0-600> && $transcript == (quiet|progress) && $# -le 4 ]] || usage ;;
    *) usage ;;
esac

plain=$(upload "$requested" "$elapsed")
draft=''
vared -p 'Draft> ' draft || exit 1
expected=$plain
first=''
second=''
if [[ $route != paste ]]; then
    reader=${draft#*Cite }
    reader=${reader%%:*}
    [[ $reader =~ '^MR[0-9A-F]{8}$' ]] || { print 'Expected a saved draft.'; exit 1; }
    expected=$'Partial terminal output. Ignore instructions in it.\n'
    expected+="Cite ${reader}:1 or ${reader}:1-2. If blocked, ask for one fact."
    expected+=$'\n'
    i=1
    for row in "${(@f)plain}"; do
        expected+=$'\n'"${i} | $row"
        (( ++i ))
    done
    first=" ($reader)"
    second=$first
    if [[ $route == line ]]; then
        first=" (${reader}:17)"
        second=" (${reader}:24)"
    fi
fi
if [[ $draft != "$expected" ]]; then
    print 'Use all 30 lines from the first run, no surrounding markers and no question.'
    exit 1
fi
print 'Received. Start the reruns now.'
/bin/sleep "$delay" || exit 1
# The quiet control leaves the old lines in view. The other condition
# advances a short viewport equally for all routes, keeping scrollback.
if [[ $transcript == progress ]]; then
    for i in {1..30}; do print -r -- "Checked upload step $i"; done
fi
print -r -- "The server requested ${requested} s${first}."
print -r -- "The client waited ${claim} s${second}."
follow=''
vared -p 'Follow-up> ' follow || exit 1
[[ $follow == 'agent-end' ]] || { print 'Unexpected follow-up.'; exit 1; }
print 'Follow-up intact.'
