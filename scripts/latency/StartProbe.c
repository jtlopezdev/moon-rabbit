// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#include <dispatch/dispatch.h>
#include <stddef.h>

extern void moonRabbitStartWindowProbe(void *context);

// Wait for the benchmark app to enter its normal event loop before calling Swift.
__attribute__((constructor)) static void scheduleWindowProbe(void) {
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                     dispatch_get_main_queue(), NULL, moonRabbitStartWindowProbe);
}
