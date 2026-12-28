// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#include "TerminalSpawn.h"
#include <errno.h>
#include <signal.h>
#include <unistd.h>
#include <util.h>

// The parent creates the strings and the close-on-exec report pipe. Between
// forkpty and execve the child must never enter the Swift or Objective-C runtime.
static void reportLaunch(int descriptor, unsigned char value) {
    ssize_t count;
    do {
        count = write(descriptor, &value, 1);
    } while (count == -1 && errno == EINTR);
    if (count != 1) _exit(127);
}

static _Noreturn void failLaunch(int report) {
    reportLaunch(report, MRLaunchFailed);
    _exit(127);
}

static _Noreturn void enterChild(int report, const char *directory, const char *fallback,
                                 const char *executable, char *const arguments[],
                                 char *const environment[]) {
    struct sigaction action = { .sa_handler = SIG_DFL };
    sigemptyset(&action.sa_mask);

    // Neither an ignored signal nor the launching thread's mask belongs to the shell.
    for (int number = 1; number < NSIG; ++number) {
        if (number != SIGSTOP && number != SIGKILL) sigaction(number, &action, NULL);
    }
    if (sigprocmask(SIG_SETMASK, &action.sa_mask, NULL) != 0) failLaunch(report);

    if (chdir(directory) == 0) {
        reportLaunch(report, MRRequestedDirectory);
    } else if (fallback && chdir(fallback) == 0) {
        reportLaunch(report, MRFallbackDirectory);
    } else {
        failLaunch(report);
    }
    execve(executable, arguments, environment);
    failLaunch(report);
}

pid_t MRSpawnTerminal(int *primary, struct winsize size, int report,
                      const char *directory, const char *fallback, const char *executable,
                      char *const arguments[], char *const environment[]) {
    pid_t pid = forkpty(primary, NULL, NULL, &size);
    if (pid == 0) enterChild(report, directory, fallback, executable, arguments, environment);
    return pid;
}
