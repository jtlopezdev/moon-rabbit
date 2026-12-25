// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <pwd.h>

static NSString *const workspaceKey = @"terminalWorkspace";
static NSString *const isolationKey = @"MoonRabbit.ReleaseStartup.Isolated";
static NSString *const releaseID = @"io.github.jtlopezdev.moonrabbit";
static NSString *const experimentalID = @"local.moonrabbit.experimental";
static NSString *const legacyTheme = @"mercuryMist";

@interface StartupDefaults : NSUserDefaults
@property(readonly) BOOL readWorkspace;
@property(atomic) BOOL readLegacyDomain;
@end

@implementation StartupDefaults {
    NSMutableDictionary<NSString *, id> *_values;
    BOOL _readWorkspace;
}

- (instancetype)init {
    self = [super initWithSuiteName:@"MoonRabbit.ReleaseStartup"];
    if (self != nil) {
        _values = [@{isolationKey: @YES} mutableCopy];
    }
    return self;
}

- (id)objectForKey:(NSString *)key {
    @synchronized (self) {
        if ([key isEqualToString:workspaceKey]) {
            _readWorkspace = YES;
        }
        return _values[key];
    }
}

- (NSString *)stringForKey:(NSString *)key {
    id value = [self objectForKey:key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

- (NSData *)dataForKey:(NSString *)key {
    id value = [self objectForKey:key];
    return [value isKindOfClass:NSData.class] ? value : nil;
}

- (BOOL)readWorkspace {
    @synchronized (self) {
        return _readWorkspace;
    }
}

- (void)setObject:(id)value forKey:(NSString *)key {
    @synchronized (self) {
        _values[key] = value;
        if ([key isEqualToString:workspaceKey] && _readWorkspace && [_values[isolationKey] boolValue]
            && [value isKindOfClass:NSData.class]) {
            fprintf(stderr, "Release startup kept workspace preferences in memory.\n");
        }
    }
}

- (void)removeObjectForKey:(NSString *)key {
    [self setObject:nil forKey:key];
}

- (NSDictionary<NSString *, id> *)persistentDomainForName:(NSString *)domainName {
    if ([domainName isEqualToString:@"local.moonrabbit.app"]) {
        self.readLegacyDomain = YES;
        return @{@"terminalTheme": legacyTheme};
    }
    if ([domainName isEqualToString:releaseID] &&
        [NSBundle.mainBundle.bundleIdentifier isEqualToString:experimentalID]) {
        fprintf(stderr, "Experimental startup read the regular app's preferences.\n");
        exit(1);
    }
    return nil;
}

@end

static StartupDefaults *fixtureDefaults(__unused id receiver, __unused SEL selector) {
    static StartupDefaults *defaults;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defaults = [[StartupDefaults alloc] init];
    });
    return defaults;
}

static int fixtureAccount(
    uid_t uid, struct passwd *entry, char *buffer, size_t size, struct passwd **result
) {
    int status = getpwuid_r(uid, entry, buffer, size, result);
    if (status == 0 && *result != NULL) {
        // Keep the system account, but make its login shell a fixture bounded by a timeout.
        (*result)->pw_shell = getenv("MOON_RABBIT_STARTUP_SHELL");
    }
    return status;
}

// The probe is loaded only by the check process. The Release app has no startup test branch.
__attribute__((used, section("__DATA,__interpose")))
static const struct {
    typeof(&fixtureAccount) replacement;
    typeof(&getpwuid_r) original;
} accountProbe = {fixtureAccount, getpwuid_r};

static BOOL hasTerminalWindow(NSApplication *application) {
    for (NSWindow *window in application.windows) {
        if (window.isVisible && [window.title isEqualToString:@"Moon Rabbit startup fixture"] &&
            [window.firstResponder conformsToProtocol:@protocol(NSTextInputClient)]) {
            // A linked engine alone cannot identify the session handling the fixture.
            NSString *responder = NSStringFromClass(window.firstResponder.class);
            if (![responder isEqualToString:@"MoonRabbit.PrismTerminalView"]) {
                fprintf(stderr, "Expected Moon Prism at startup, found %s.\n", responder.UTF8String);
                exit(1);
            }
            return YES;
        }
    }
    return NO;
}

static void checkVariant(NSMenu *menu, StartupDefaults *defaults) {
    NSString *identity = NSBundle.mainBundle.bundleIdentifier;
    NSString *feed = [NSBundle.mainBundle objectForInfoDictionaryKey:@"SUFeedURL"];
    BOOL updates = [menu itemWithTitle:@"Check for Updates…"] != nil;
    BOOL activity = [menu itemWithTitle:@"Copy Activity…"] != nil;
    BOOL engine = [menu itemWithTitle:@"Engine Activity…"] != nil;
    NSMenu *edit = [NSApp.mainMenu itemWithTitle:@"Edit"].submenu;
    BOOL reader = [edit itemWithTitle:@"Keep Visible Text"] != nil;
    BOOL experimental = [identity isEqualToString:experimentalID];
    for (NSString *title in @[@"Share Selection…", @"Ask About Selection…",
                              @"Insert Shared Selection", @"Reveal Evidence",
                              @"Switch Between Terminal and Agent"]) {
        if (([edit itemWithTitle:title] != nil) != experimental) {
            fprintf(stderr, "Unexpected availability of %s.\n", title.UTF8String);
            exit(1);
        }
    }
    if (edit == nil || engine != experimental || reader != experimental) {
        fprintf(stderr, "Experimental commands do not match the app identity.\n");
        exit(1);
    }
    NSString *theme = [defaults stringForKey:@"terminalTheme"];
    if (experimental) {
        if (feed != nil || updates || !activity || defaults.readLegacyDomain || theme != nil) {
            fprintf(stderr, "Expected Copy Activity, no update feed or command and no theme migration.\n");
            exit(1);
        }
        fprintf(stderr, "Experimental startup confirmed Moon Prism, Copy Activity and isolated preferences.\n");
    } else {
        if (![identity isEqualToString:releaseID] || updates != (feed.length > 0) || activity ||
            !defaults.readLegacyDomain || ![theme isEqualToString:legacyTheme]) {
            fprintf(stderr, "Expected regular identity, update menu matching feed and legacy theme.\n");
            exit(1);
        }
        fprintf(stderr, "Release startup confirmed the app menu and Moon Prism terminal window.\n");
    }
}

static void observeStartup(unsigned attempt) {
    NSApplication *application = NSApplication.sharedApplication;
    StartupDefaults *defaults = fixtureDefaults(nil, NULL);
    BOOL isolated = [NSUserDefaults.standardUserDefaults objectForKey:isolationKey] != nil;
    if (isolated && defaults.readWorkspace && application.isRunning && application.delegate != nil &&
        [application.mainMenu itemWithTitle:@"File"] != nil && hasTerminalWindow(application)) {
        checkVariant(application.mainMenu.itemArray.firstObject.submenu, defaults);
        [application terminate:nil];
    } else if (attempt == 100) {
        fprintf(stderr, "Release startup did not publish the menu and fixture shell's window.\n");
        exit(1);
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                       dispatch_get_main_queue(), ^{
            observeStartup(attempt + 1);
        });
    }
}

__attribute__((constructor))
static void scheduleStartupProbe(void) {
    // HOME controls the shell. CFPreferences can still use the login account through cfprefsd,
    // so substitute the standard preferences object before entering the production app.
    @autoreleasepool {
        // Create the isolated instance before replacing the accessor it may call during init.
        if (fixtureDefaults(nil, NULL) == nil) {
            fprintf(stderr, "Release startup could not initialize isolated preferences.\n");
            exit(1);
        }
        Class metaclass = object_getClass(NSUserDefaults.class);
        SEL selector = @selector(standardUserDefaults);
        Method method = class_getClassMethod(NSUserDefaults.class, selector);
        class_replaceMethod(metaclass, selector, (IMP)fixtureDefaults, method_getTypeEncoding(method));
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        observeStartup(0);
    });
}
