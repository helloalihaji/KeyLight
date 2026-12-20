#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <dlfcn.h>

@protocol KeyboardBrightnessClientProtocol
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs;
- (BOOL)isAutoBrightnessEnabledForKeyboard:(uint64_t)keyboardID;
- (BOOL)enableAutoBrightness:(BOOL)enable forKeyboard:(uint64_t)keyboardID;
- (float)brightnessForKeyboard:(uint64_t)keyboardID;
- (BOOL)setBrightness:(float)brightness forKeyboard:(uint64_t)keyboardID;
- (BOOL)setBrightness:(float)brightness fadeSpeed:(int)speed commit:(BOOL)commit forKeyboard:(uint64_t)keyboardID;
@end

static id gClient = nil;
static NSArray<NSNumber *> *gKeyboardIDs = nil;
static float gSavedBrightness = 0.05f;

static void initBrightnessClient(void) {
    if (gClient) return;
    dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
    Class cls = NSClassFromString(@"KeyboardBrightnessClient");
    if (cls) {
        gClient = [[cls alloc] init];
        gKeyboardIDs = [gClient copyKeyboardBacklightIDs];
    }
}

static float getCurrentBrightness(void) {
    initBrightnessClient();
    if (!gKeyboardIDs || [gKeyboardIDs count] == 0) return 0.0f;
    uint64_t kid = [[gKeyboardIDs firstObject] unsignedLongLongValue];
    return [gClient brightnessForKeyboard:kid];
}

static void applyBrightness(float level) {
    initBrightnessClient();
    if (level < 0.0f) level = 0.0f;
    if (level > 1.0f) level = 1.0f;
    for (NSNumber *kbID in gKeyboardIDs) {
        uint64_t kid = [kbID unsignedLongLongValue];
        [gClient enableAutoBrightness:NO forKeyboard:kid];
        [gClient setBrightness:level fadeSpeed:0 commit:YES forKeyboard:kid];
        [gClient setBrightness:level forKeyboard:kid];
    }
    if (level > 0.001f) {
        gSavedBrightness = level;
    }
}

static void printStatus(void) {
    initBrightnessClient();
    for (NSNumber *kbID in gKeyboardIDs) {
        uint64_t kid = [kbID unsignedLongLongValue];
        float b = [gClient brightnessForKeyboard:kid];
        BOOL autoB = [gClient isAutoBrightnessEnabledForKeyboard:kid];
        printf("Keyboard %llu -> Brightness: %.0f%% | Auto-sensor: %s\n",
               kid, roundf(b * 100.0f), autoB ? "ON" : "OFF");
    }
}

static void applySchedule(void) {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSInteger hour = [cal component:NSCalendarUnitHour fromDate:[NSDate date]];
    // 19:00 (7 PM) to 06:59 (before 7 AM) -> ON (5%)
    // 07:00 (7 AM) to 18:59 (before 7 PM) -> OFF (0%)
    float target = (hour >= 19 || hour < 7) ? 0.05f : 0.0f;
    applyBrightness(target);
}

static OSStatus hotKeyHandler(EventHandlerCallRef nextHandler, EventRef theEvent, void *userData) {
    @autoreleasepool {
        EventHotKeyID hkCom;
        GetEventParameter(theEvent, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hkCom), NULL, &hkCom);
        float cur = roundf(getCurrentBrightness() * 100.0f) / 100.0f;

        if (hkCom.id == 1) {
            // fn + F1: Decrease by 5% (down to 0%)
            float next = cur - 0.05f;
            if (next < 0.005f) next = 0.0f;
            applyBrightness(next);
        } else if (hkCom.id == 2) {
            // fn + F2: Increase by 5% (up to 100%)
            float next = cur + 0.05f;
            if (next > 1.0f) next = 1.0f;
            applyBrightness(next);
        } else if (hkCom.id == 3) {
            // fn + Shift + F1 or fn + Shift + F2: Toggle ON / OFF
            if (cur > 0.005f) {
                gSavedBrightness = cur;
                applyBrightness(0.0f);
            } else {
                applyBrightness(gSavedBrightness > 0.005f ? gSavedBrightness : 0.05f);
            }
        }
    }
    return noErr;
}

static void runDaemon(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];

    initBrightnessClient();
    applySchedule();

    EventTypeSpec eventType;
    eventType.eventClass = kEventClassKeyboard;
    eventType.eventKind = kEventHotKeyPressed;
    InstallApplicationEventHandler(&hotKeyHandler, 1, &eventType, NULL, NULL);

    EventHotKeyRef hkF1 = NULL, hkF2 = NULL, hkShiftF1 = NULL, hkShiftF2 = NULL;
    EventHotKeyID idDec = { 'kblt', 1 };
    EventHotKeyID idInc = { 'kblt', 2 };
    EventHotKeyID idTog1 = { 'kblt', 3 };
    EventHotKeyID idTog2 = { 'kblt', 3 };

    RegisterEventHotKey(kVK_F1, 0, idDec, GetApplicationEventTarget(), 0, &hkF1);
    RegisterEventHotKey(kVK_F2, 0, idInc, GetApplicationEventTarget(), 0, &hkF2);
    RegisterEventHotKey(kVK_F1, shiftKey, idTog1, GetApplicationEventTarget(), 0, &hkShiftF1);
    RegisterEventHotKey(kVK_F2, shiftKey, idTog2, GetApplicationEventTarget(), 0, &hkShiftF2);

    // Also wake listener + minute timer for exact 07:00 and 19:00 schedule transitions
    __block NSInteger lastTriggeredHour = -1;
    [NSTimer scheduledTimerWithTimeInterval:30.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        NSCalendar *cal = [NSCalendar currentCalendar];
        NSDateComponents *comp = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
        if ((comp.hour == 19 || comp.hour == 7) && comp.minute == 0 && lastTriggeredHour != comp.hour) {
            lastTriggeredHour = comp.hour;
            applySchedule();
        } else if (comp.minute != 0) {
            lastTriggeredHour = -1;
        }
    }];

    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserverForName:NSWorkspaceDidWakeNotification
                                                                    object:nil
                                                                     queue:[NSOperationQueue mainQueue]
                                                                usingBlock:^(NSNotification * _Nonnull note) {
        applySchedule();
    }];

    [NSApp run];
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        initBrightnessClient();
        if (!gKeyboardIDs || [gKeyboardIDs count] == 0) {
            fprintf(stderr, "Error: No keyboard backlight found.\n");
            return 1;
        }

        NSString *cmd = (argc > 1) ? [[NSString stringWithUTF8String:argv[1]] lowercaseString] : @"status";

        if ([cmd isEqualToString:@"daemon"]) {
            runDaemon();
            return 0;
        } else if ([cmd isEqualToString:@"status"]) {
            printStatus();
        } else if ([cmd isEqualToString:@"on"]) {
            applyBrightness(0.05f);
            printStatus();
        } else if ([cmd isEqualToString:@"off"]) {
            applyBrightness(0.0f);
            printStatus();
        } else if ([cmd isEqualToString:@"toggle"]) {
            float cur = getCurrentBrightness();
            applyBrightness(cur > 0.005f ? 0.0f : 0.05f);
            printStatus();
        } else if ([cmd isEqualToString:@"up"]) {
            float cur = roundf(getCurrentBrightness() * 100.0f) / 100.0f;
            applyBrightness(cur + 0.05f);
            printStatus();
        } else if ([cmd isEqualToString:@"down"]) {
            float cur = roundf(getCurrentBrightness() * 100.0f) / 100.0f;
            applyBrightness(cur - 0.05f);
            printStatus();
        } else if ([cmd isEqualToString:@"auto"]) {
            applySchedule();
            printStatus();
        } else if ([cmd isEqualToString:@"sensor-on"]) {
            for (NSNumber *kbID in gKeyboardIDs) {
                [gClient enableAutoBrightness:YES forKeyboard:[kbID unsignedLongLongValue]];
            }
            printStatus();
        } else if ([cmd isEqualToString:@"sensor-off"]) {
            for (NSNumber *kbID in gKeyboardIDs) {
                [gClient enableAutoBrightness:NO forKeyboard:[kbID unsignedLongLongValue]];
            }
            printStatus();
        } else {
            NSScanner *scanner = [NSScanner scannerWithString:cmd];
            float val = 0.0f;
            if ([scanner scanFloat:&val] && [scanner isAtEnd]) {
                float level = (val > 1.0f) ? (val / 100.0f) : val;
                if ([cmd isEqualToString:@"1"]) level = 0.01f;
                applyBrightness(level);
                printStatus();
            } else {
                printf("Usage: kb-light [status | on | off | toggle | up | down | <0-100> | auto | sensor-on | sensor-off | daemon]\n");
                return 1;
            }
        }
    }
    return 0;
}

