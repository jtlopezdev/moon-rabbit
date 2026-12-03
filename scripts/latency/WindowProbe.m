// Loaded only into the two ad hoc Release builds started by compare.py.
// Use the running app's normal event loop and capture only its own window.
#import <AppKit/AppKit.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <time.h>

static double seconds(clockid_t clock) {
    struct timespec value;
    clock_gettime(clock, &value);
    return value.tv_sec + value.tv_nsec / 1e9;
}

static void fail(NSString *reason) {
    fprintf(stderr, "Latency probe: %s\n", reason.UTF8String);
    exit(1);
}

static BOOL showsBand(CVPixelBufferRef image, NSString *key) {
    if (!image || CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess)
        return NO;
    const uint8_t *pixels = CVPixelBufferGetBaseAddress(image);
    size_t width = CVPixelBufferGetWidth(image);
    size_t stride = CVPixelBufferGetBytesPerRow(image);
    size_t channel = [key isEqual:@"b"] ? 0 : [key isEqual:@"g"] ? 1 : 2;
    BOOL found = NO;
    // Require a wide patch so a colored titlebar icon or shell prompt cannot count as an echo.
    for (size_t y = 0; y < CVPixelBufferGetHeight(image) / 2 && !found; y++) {
        found = YES;
        for (size_t x = width / 3; x <= 2 * width / 3; x += 8) {
            const uint8_t *p = pixels + y * stride + 4 * x;
            if (p[channel] <= MAX(p[(channel + 1) % 3], p[(channel + 2) % 3]) + 96) {
                found = NO;
                break;
            }
        }
    }
    CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
    return found;
}

@interface WindowProbe : NSObject <SCStreamOutput, SCStreamDelegate>
- (void)start;
@end

@implementation WindowProbe {
    NSWindow *_window;
    SCStream *_stream;
    NSString *_expected;
    NSMutableArray<NSNumber *> *_samples;
    NSUInteger _warmups;
    double _sent, _start, _cpu;
}

- (void)send:(NSString *)key code:(unsigned short)code {
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:_window.windowNumber context:nil characters:key charactersIgnoringModifiers:key
        isARepeat:NO keyCode:code];
    [_window sendEvent:event];
}

- (void)start {
    for (NSWindow *window in NSApp.windows) {
        if (window.isVisible && [window.firstResponder respondsToSelector:@selector(insertText:replacementRange:)]) {
            _window = window;
            break;
        }
    }
    if (!_window) fail(@"Moon Rabbit has no visible terminal window");

    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activate];
    [_window makeKeyAndOrderFront:nil];
    _samples = [NSMutableArray new];
    _warmups = 8;
    _expected = @"b";
    fprintf(stderr, "Locating Moon Rabbit window %ld\n", (long)_window.windowNumber);
    [SCShareableContent getCurrentProcessShareableContentWithCompletionHandler:
        ^(SCShareableContent *content, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SCWindow *target = nil;
                SCDisplay *screen = nil;
                NSNumber *screenID = self->_window.screen.deviceDescription[@"NSScreenNumber"];
                for (SCWindow *window in content.windows) {
                    if (window.windowID == self->_window.windowNumber) target = window;
                }
                for (SCDisplay *display in content.displays) {
                    if (display.displayID == screenID.unsignedIntValue) screen = display;
                }
                if (!target || !screen) fail(error.localizedDescription ?: @"Could not locate window and display");
                [self observe:target on:screen];
            });
        }];
}

- (void)observe:(SCWindow *)window on:(SCDisplay *)display {
    fprintf(stderr, "Starting own-window capture\n");
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display includingWindows:@[window]];
    SCStreamConfiguration *config = [SCStreamConfiguration new];
    config.sourceRect = CGRectOffset(window.frame, -display.frame.origin.x, -display.frame.origin.y);
    config.width = 360;
    config.height = 225;
    config.minimumFrameInterval = CMTimeMake(1, 60);
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    config.showsCursor = NO;
    config.ignoreShadowsDisplay = YES;
    _stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:self];
    NSError *error = nil;
    if (![_stream addStreamOutput:self type:SCStreamOutputTypeScreen
               sampleHandlerQueue:dispatch_get_main_queue() error:&error]) fail(error.localizedDescription);
    [_stream startCaptureWithCompletionHandler:^(NSError *problem) {
        if (problem) fail(problem.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{
            id<NSTextInputClient> terminal = (id)self->_window.firstResponder;
            NSString *command = NSProcessInfo.processInfo.environment[@"MOON_RABBIT_BENCH_COMMAND"];
            fprintf(stderr, "Starting PTY workload\n");
            [terminal insertText:command replacementRange:NSMakeRange(NSNotFound, 0)];
            [self send:@"\r" code:36];
        });
    }];
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    fail(error.localizedDescription);
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sample
        ofType:(SCStreamOutputType)type {
    double observed = seconds(CLOCK_MONOTONIC);
    if (!_expected || !showsBand(CMSampleBufferGetImageBuffer(sample), _expected)) return;
    if (!_sent) {
        fprintf(stderr, "Observed ready band; starting load\n");
        [self send:@"p" code:35];
    }
    NSString *next = [_expected isEqual:@"r"] ? @"g" : @"r";
    if (_sent && !_warmups) [_samples addObject:@((observed - _sent) * 1000)];
    if (_sent && _warmups) _warmups--;
    _expected = nil;
    if (_samples.count == 60) {
        double cpu = seconds(CLOCK_PROCESS_CPUTIME_ID) - _cpu;
        [self send:@"q" code:12];
        NSDictionary *report = @{@"samples_ms": _samples, @"cpu_percent": @(100 * cpu / (observed - _start))};
        NSString *path = NSProcessInfo.processInfo.environment[@"MOON_RABBIT_BENCH_RESULT"];
        NSData *data = [NSJSONSerialization dataWithJSONObject:report options:0 error:nil];
        if (![data writeToFile:path atomically:YES]) fail(@"Could not save samples");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 75 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!self->_warmups && !self->_samples.count) {
            fprintf(stderr, "Warmup complete; recording samples\n");
            [self send:@"s" code:1];
            self->_start = seconds(CLOCK_MONOTONIC);
            self->_cpu = seconds(CLOCK_PROCESS_CPUTIME_ID);
        }
        self->_expected = next;
        self->_sent = seconds(CLOCK_MONOTONIC);
        [self send:next code:[next isEqual:@"r"] ? 15 : 5];
    });
}
@end

__attribute__((constructor)) static void startProbe(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        static WindowProbe *probe;
        probe = [WindowProbe new];
        [probe start];
    });
}
