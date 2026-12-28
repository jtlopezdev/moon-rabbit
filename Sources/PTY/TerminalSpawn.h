// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#ifndef MOON_RABBIT_TERMINAL_SPAWN_H
#define MOON_RABBIT_TERMINAL_SPAWN_H

#include <sys/ioctl.h>
#include <sys/types.h>

enum { MRRequestedDirectory = 1, MRFallbackDirectory = 2, MRLaunchFailed = 3 };

pid_t MRSpawnTerminal(int *primary, struct winsize size, int report,
                      const char *directory, const char *fallback, const char *executable,
                      char *const arguments[], char *const environment[]);

#endif
