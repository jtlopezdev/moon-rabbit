// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int launch_app(char *app, const char *probe) {
    // Apple launch tools can clear DYLD variables. Set the fixture's probe after
    // the sandbox is active, then execute the app directly.
    if (*probe != '\0' && setenv("DYLD_INSERT_LIBRARIES", probe, 1) == -1) {
        perror("setting Release startup probe");
        return 1;
    }
    char *arguments[] = {
        app, "-terminalTheme", "moonRabbit", "-terminalWorkspace", "",
        "-terminalWorkspace.recovery.v2", "", NULL
    };
    execv(app, arguments);
    perror("starting Release app");
    return 1;
}

static int run_shell(void) {
    const char *term = getenv("TERM");
    const char *home = getenv("HOME");
    char directory[PATH_MAX];
    if (term == NULL || strcmp(term, "xterm-256color") != 0 ||
        home == NULL || getcwd(directory, sizeof(directory)) == NULL ||
        strcmp(directory, home) != 0) {
        return 1;
    }

    // The PTY child has its own session. Bound its lifetime even if its parent
    // is killed or stdin remains open without input.
    struct sigaction deadline = {.sa_handler = SIG_DFL};
    sigset_t alarm_signal;
    if (sigemptyset(&deadline.sa_mask) == -1 || sigaction(SIGALRM, &deadline, NULL) == -1 ||
        sigemptyset(&alarm_signal) == -1 || sigaddset(&alarm_signal, SIGALRM) == -1 ||
        sigprocmask(SIG_UNBLOCK, &alarm_signal, NULL) == -1) {
        return 1;
    }
    alarm(12);

    static const char title[] = "\033]0;Moon Rabbit startup fixture\007";
    if (write(STDOUT_FILENO, title, sizeof(title) - 1) != sizeof(title) - 1) {
        return 1;
    }
    char input;
    return read(STDIN_FILENO, &input, 1) < 0 ? 1 : 0;
}

int main(int count, char **arguments) {
    if (count == 4 && strcmp(arguments[1], "--launch") == 0) {
        return launch_app(arguments[2], arguments[3]);
    }
    return count == 1 ? run_shell() : 1;
}
