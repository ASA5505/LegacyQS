// SPDX-License-Identifier: GPL-3.0-only
#import "LSNotification.h"
#import "LSRuntime.h"
#import "../shared/LSOptions.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <string.h>
#import <dispatch/dispatch.h>

static NSString *const LSDirectory = @"/var/mobile/Library/LegacyQS";
static BOOL hardDisabled;
void LSSetStatus(NSString *status) {
    [status writeToFile:[LSDirectory stringByAppendingPathComponent:@"STATUS"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"[LegacyQS] %@", status);
}
static BOOL LSCheck(id obj, SEL sel, unsigned int argc, const char *returns) {
    if (!obj || ![obj respondsToSelector:sel]) return NO;
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
    return sig && sig.numberOfArguments == argc + 2 && strchr(returns, sig.methodReturnType[0]) != NULL;
}
static BOOL LSFlagArg(id obj, SEL sel) {
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
    return sig && sig.numberOfArguments == 3 && strchr("Bc", [sig getArgumentTypeAtIndex:2][0]) != NULL;
}
id LSObject(id obj, SEL sel) {
    if (!LSCheck(obj,sel,0,"@")) return nil;
    return ((id(*)(id,SEL))objc_msgSend)(obj,sel);
}
id LSShared(NSString *className) { return LSObject(NSClassFromString(className), @selector(sharedInstance)); }
id LSIvarObject(id obj, const char *name) {
    if (!obj) return nil;
    Ivar iv = class_getInstanceVariable([obj class],name);
    if (!iv || ivar_getTypeEncoding(iv)[0] != '@') return nil;
    return object_getIvar(obj,iv);
}
BOOL LSReadFlag(id obj, SEL sel, BOOL *value) {
    if (!LSCheck(obj,sel,0,"Bc") || !value) return NO;
    *value = ((BOOL(*)(id,SEL))objc_msgSend)(obj,sel); return YES;
}
BOOL LSWriteFlag(id obj, SEL sel, BOOL value) {
    if (!LSCheck(obj,sel,1,"vBc") || !LSFlagArg(obj,sel)) return NO;
    if ([obj methodSignatureForSelector:sel].methodReturnType[0] == 'v') {
        ((void(*)(id,SEL,BOOL))objc_msgSend)(obj,sel,value); return YES;
    }
    return ((BOOL(*)(id,SEL,BOOL))objc_msgSend)(obj,sel,value);
}
static BOOL LSVoid(id obj, SEL sel) {
    if (!LSCheck(obj,sel,0,"v")) return NO;
    ((void(*)(id,SEL))objc_msgSend)(obj,sel); return YES;
}
BOOL LSUnlocked(void) {
    @try { BOOL locked = YES; return LSReadFlag(LSShared(@"SBLockScreenManager"),@selector(isUILocked),&locked) && !locked; }
    @catch (NSException *exception) { return NO; }
}
BOOL LSEnabled(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    return !hardDisabled && [fm fileExistsAtPath:[LSDirectory stringByAppendingPathComponent:@"ENABLE"]] && ![fm fileExistsAtPath:[LSDirectory stringByAppendingPathComponent:@"DISABLE"]];
}
void LSHardDisable(void) { hardDisabled = YES; [@"Runtime exception\n" writeToFile:[LSDirectory stringByAppendingPathComponent:@"DISABLE"] atomically:YES encoding:NSUTF8StringEncoding error:NULL]; }
// Three consecutive SpringBoard starts inside the startup window trip the
// persistent switch. A stable launch clears the counter after 30 seconds.
BOOL LSBeginSession(void) {
    if (!LSEnabled()) return YES;
    NSString *marker = [LSDirectory stringByAppendingPathComponent:@"STARTING"];
    NSDictionary *previous = [NSDictionary dictionaryWithContentsOfFile:marker];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval last = [previous[@"time"] doubleValue];
    NSInteger count = now >= last && now - last < 30 ? [previous[@"count"] integerValue] + 1 : 1;
    if (count >= 3) { LSHardDisable(); return NO; }
    if (![@{@"time":@(now), @"count":@(count)} writeToFile:marker atomically:YES]) {
        hardDisabled = YES;
        return NO;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [[NSFileManager defaultManager] removeItemAtPath:marker error:NULL];
    });
    return YES;
}
static id LSRadio(NSString *tile, SEL *getter, SEL *setter) {
    if ([tile isEqualToString:@"Wi-Fi"]) { *getter=@selector(wiFiEnabled); *setter=@selector(setWiFiEnabled:); return LSShared(@"SBWiFiManager"); }
    if ([tile isEqualToString:@"Bluetooth"]) {
        static dispatch_once_t once; dispatch_once(&once,^{ dlopen("/System/Library/PrivateFrameworks/BluetoothManager.framework/BluetoothManager",RTLD_LAZY); });
        *getter=@selector(powered); *setter=@selector(setPowered:); return LSShared(@"BluetoothManager");
    }
    if ([tile isEqualToString:@"Silent"]) { *getter=@selector(isRingerMuted); *setter=@selector(setRingerMuted:); return LSShared(@"SBMediaController"); }
    return nil;
}
// iOS 8 ships these modules inside SpringBoard. Keep the module alive so its
// native observers and flashlight driver survive between shade presentations.
static id LSSettingModule(NSString *tile) {
    NSDictionary *names = @{@"Airplane": @"SBCCAirplaneModeSetting",
                            @"Do Not Disturb": @"SBCCDoNotDisturbSetting",
                            @"Flashlight": @"SBCCFlashlightSetting", @"Hotspot": @"SBCCPersonalHotspotSetting"};
    NSString *name = names[tile];
    if (!name) return nil;
    static NSMutableDictionary *modules;
    if (!modules) modules = [NSMutableDictionary new];
    id module = modules[name];
    if (module) return module == [NSNull null] ? nil : module;
    Class cls = NSClassFromString(name);
    module = [[cls alloc] init];
    BOOL enabled = NO, inoperative = YES;
    if (!LSReadFlag(module, @selector(isEnabled), &enabled) ||
        !LSReadFlag(module, @selector(isInoperative), &inoperative) ||
        !LSCheck(module, @selector(toggleState), 0, "v") ||
        !LSVoid(module, @selector(activate))) {
        modules[name] = [NSNull null];
        return nil;
    }
    modules[name] = module;
    return module;
}
static NSInteger LSModuleState(id module) {
    BOOL enabled = NO, inoperative = YES;
    BOOL restricted = NO;
    if (!module || !LSReadFlag(module, @selector(isInoperative), &inoperative) || inoperative ||
        !LSReadFlag(module, @selector(isEnabled), &enabled)) return -1;
    if (LSReadFlag(module, @selector(isRestricted), &restricted) && restricted) return -1;
    return enabled ? 1 : 0;
}
// SBCCFlashlightSetting owns the same AVFlashlight used by the stock CC.
// On 8.4.1 _enableTorch: invokes setFlashlightLevel:withError: and then
// setFlashlightOn:. Reuse that object and update the native on/off state.
static id LSFlashlightObject(id module) {
    return LSIvarObject(module, "_flashlight");
}
static BOOL LSFlashlightCanSet(id module, id flashlight) {
    BOOL inoperative = YES, available = NO, overheated = NO;
    if (!LSReadFlag(module, @selector(isInoperative), &inoperative) || inoperative || !flashlight) return NO;
    if (LSReadFlag(flashlight, @selector(isAvailable), &available) && !available) return NO;
    if (LSReadFlag(flashlight, @selector(isOverheated), &overheated) && overheated) return NO;
    SEL selector = @selector(setFlashlightLevel:withError:);
    if (!LSCheck(flashlight, selector, 2, "Bc")) return NO;
    NSMethodSignature *signature = [flashlight methodSignatureForSelector:selector];
    const char *errorType = [signature getArgumentTypeAtIndex:3];
    while (*errorType && strchr("rnNoORV", *errorType)) errorType++;
    return [signature getArgumentTypeAtIndex:2][0] == 'f' && errorType[0] == '^' && errorType[1] == '@' && LSCheck(module, @selector(setFlashlightOn:), 1, "v") && LSFlagArg(module, @selector(setFlashlightOn:));
}
BOOL LSFlashlightAvailable(void) {
    if (!LSUnlocked()) return NO;
    @try { id module = LSSettingModule(@"Flashlight"); return LSFlashlightCanSet(module, LSFlashlightObject(module)); }
    @catch (NSException *exception) { return NO; }
}
CGFloat LSFlashlightLevel(void) {
    if (!LSUnlocked()) return 0;
    @try {
        id module = LSSettingModule(@"Flashlight"), flashlight = LSFlashlightObject(module);
        if (LSCheck(flashlight, @selector(flashlightLevel), 0, "f")) return MAX(0, MIN(1, ((float(*)(id,SEL))objc_msgSend)(flashlight, @selector(flashlightLevel))));
        BOOL on = NO; if (LSReadFlag(module, @selector(isFlashlightOn), &on) && on) return [LSReadOptions()[@"flashlightLevel"] doubleValue];
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] flashlight read: %@", exception.name); }
    return 0;
}
BOOL LSSetFlashlightLevel(CGFloat level) {
    if (!LSEnabled() || !LSUnlocked()) return NO;
    @try {
        id module = LSSettingModule(@"Flashlight"), flashlight = LSFlashlightObject(module);
        if (!LSFlashlightCanSet(module, flashlight)) return NO;
        level = MAX(0, MIN(1, level));
        NSError *__autoreleasing error = nil;
        // The native controller uses AVCaptureMaxAvailableTorchLevel at 100%.
        const float *maximum = (const float *)dlsym(RTLD_DEFAULT, "AVCaptureMaxAvailableTorchLevel");
        float nativeLevel = level >= 0.999 && maximum ? *maximum : (float)level;
        BOOL applied = ((BOOL(*)(id,SEL,float,NSError *__autoreleasing *))objc_msgSend)(flashlight, @selector(setFlashlightLevel:withError:), nativeLevel, &error);
        if (!applied) { NSLog(@"[LegacyQS] flashlight level rejected: %@ %ld", error.domain, (long)error.code); return NO; }
        LSWriteFlag(module, @selector(setFlashlightOn:), level > 0);
        if (level > 0) LSWriteOptions(@{@"flashlightLevel":@(level)});
        return YES;
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] flashlight: %@", exception.name); return NO; }
}
typedef BOOL (*LSReadSwitch)(void);
typedef void (*LSWriteSwitch)(BOOL);
static LSReadSwitch readCellular, readInvert;
static CFStringRef (*registrationStatus)(void);
static CFStringRef *simReady, *simMissing, *registeredHome, *registeredRoaming;
static LSWriteSwitch writeCellular, writeInvert;
static void LSLoadAdditionalSwitches(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *ct = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY);
        void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY);
        if (ct) {
            registrationStatus = dlsym(ct,"CTRegistrationGetStatus");
            simReady = dlsym(ct,"kCTSIMSupportSIMStatusReady");
            simMissing = dlsym(ct,"kCTSIMSupportSIMStatusNotInserted");
            registeredHome = dlsym(ct,"kCTRegistrationStatusRegisteredHome");
            registeredRoaming = dlsym(ct,"kCTRegistrationStatusRegisteredRoaming");
            readCellular = (LSReadSwitch)dlsym(ct, "CTRegistrationGetCellularDataIsEnabled");
            writeCellular = (LSWriteSwitch)dlsym(ct, "CTRegistrationSetCellularDataIsEnabled");
        }
        if (ax) {
            readInvert = (LSReadSwitch)dlsym(ax, "_AXSInvertColorsEnabled");
            writeInvert = (LSWriteSwitch)dlsym(ax, "_AXSInvertColorsSetEnabled");
        }
    });
}
// A carrier label can be overridden and the data preference survives SIM removal.
static BOOL LSMatchesStatus(CFStringRef status, CFStringRef *expected) {
    return status && expected && *expected && CFEqual(status,*expected);
}
static BOOL LSCellularRegistered(id telephony, BOOL *missing) {
    LSLoadAdditionalSwitches();
    id status = LSObject(telephony,@selector(SIMStatus));
    CFStringRef sim = [status isKindOfClass:[NSString class]] ? (__bridge CFStringRef)status : NULL;
    if (missing) *missing = LSMatchesStatus(sim,simMissing);
    if (!LSMatchesStatus(sim,simReady) || !registrationStatus) return NO;
    CFStringRef registration = registrationStatus();
    return LSMatchesStatus(registration,registeredHome) || LSMatchesStatus(registration,registeredRoaming);
}
NSInteger LSTileState(NSString *tile) {
    @try {
        if (!LSUnlocked()) return -1;
        if ([tile isEqualToString:@"Mobile data"] || [tile isEqualToString:@"Invert colors"]) {
            LSLoadAdditionalSwitches();
            if ([tile isEqualToString:@"Mobile data"]) {
                id telephony = LSObject(NSClassFromString(@"SBTelephonyManager"), @selector(sharedTelephonyManager));
                if (!LSCellularRegistered(telephony,NULL) || !readCellular || !writeCellular) return -1;
                return readCellular() ? 1 : 0;
            }
            return readInvert && writeInvert ? (readInvert() ? 1 : 0) : -1;
        }
        if ([tile isEqualToString:@"Rotation lock"]) {
            BOOL on; id o=LSShared(@"SBOrientationLockManager");
            return LSReadFlag(o,@selector(isLocked),&on) && LSCheck(o,@selector(lock),0,"v") && LSCheck(o,@selector(unlock),0,"v") ? (on?1:0) : -1;
        }
        id module = LSSettingModule(tile);
        if (module) {
            NSInteger state = LSModuleState(module);
            BOOL on = NO;
            if ([tile isEqualToString:@"Flashlight"] && state >= 0 && LSReadFlag(module, @selector(isFlashlightOn), &on)) return on ? 1 : 0;
            return state;
        }
        SEL g=NULL,s=NULL; id obj=LSRadio(tile,&g,&s); BOOL on;
        return obj && LSReadFlag(obj,g,&on) && LSCheck(obj,s,1,"vBc") && LSFlagArg(obj,s) ? (on?1:0) : -1;
    } @catch (NSException *e) { NSLog(@"[LegacyQS] state: %@",e); return -1; }
}
void LSToggleTile(NSString *tile) {
    @try {
        NSInteger state=LSTileState(tile); if(state<0 || !LSUnlocked()) return;
        if ([tile isEqualToString:@"Mobile data"]) { if (writeCellular) writeCellular(!state); return; }
        if ([tile isEqualToString:@"Invert colors"]) { if (writeInvert) writeInvert(!state); return; }
        if([tile isEqualToString:@"Rotation lock"]) { LSVoid(LSShared(@"SBOrientationLockManager"),state?@selector(unlock):@selector(lock)); return; }
        id module = LSSettingModule(tile);
        if (module) {
            if ([tile isEqualToString:@"Flashlight"] && LSSetFlashlightLevel(state ? 0 : [LSReadOptions()[@"flashlightLevel"] doubleValue])) return;
            LSVoid(module, @selector(toggleState)); return;
        }
        SEL g=NULL,s=NULL; id radio=LSRadio(tile,&g,&s); LSWriteFlag(radio,s,!state);
    } @catch (NSException *e) { NSLog(@"[LegacyQS] toggle: %@",e); }
}
static NSString *LSString(id obj, SEL sel) { id v=LSObject(obj,sel); return [v isKindOfClass:[NSString class]]?v:@""; }
// NSInvocation selects the exact integer width from the installed runtime, not a 64-bit header dump.
static NSUInteger LSCount(id obj, SEL selector, id section, BOOL *ok) {
    *ok=NO; if (!LSCheck(obj,selector,1,"IQLiql")) return 0;
    NSMethodSignature *sig=[obj methodSignatureForSelector:selector]; if ([sig getArgumentTypeAtIndex:2][0]!='@') return 0;
    NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig]; inv.target=obj; inv.selector=selector; [inv setArgument:&section atIndex:2]; [inv invoke];
    unsigned long long result=0; if(sig.methodReturnLength==4){ unsigned int v=0; [inv getReturnValue:&v]; result=v; } else if(sig.methodReturnLength==8) [inv getReturnValue:&result]; else return 0;
    *ok=YES; return (NSUInteger)MIN(result,30);
}
static id LSIndexedBulletin(id obj,NSUInteger index,id section){
    SEL selector=@selector(bulletinAtIndex:inSection:); if(!LSCheck(obj,selector,2,"@")) return nil;
    NSMethodSignature *sig=[obj methodSignatureForSelector:selector]; const char *type=[sig getArgumentTypeAtIndex:2]; if(!strchr("IQLiql",type[0]) || [sig getArgumentTypeAtIndex:3][0]!='@') return nil;
    NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig]; inv.target=obj; inv.selector=selector;
    if(type[0]=='q'||type[0]=='Q'){unsigned long long v=index;[inv setArgument:&v atIndex:2];}else{NSUInteger v=index;[inv setArgument:&v atIndex:2];}
    [inv setArgument:&section atIndex:3];[inv invoke]; __unsafe_unretained id result=nil; [inv getReturnValue:&result]; return result;
}
static BOOL LSObjectArguments(id target, SEL selector, unsigned count, const char *returns) {
    if (!LSCheck(target, selector, count, returns)) return NO;
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    for (unsigned index = 0; index < count; index++) {
        if ([signature getArgumentTypeAtIndex:index + 2][0] != '@') return NO;
    }
    return YES;
}
static id LSObserver(UIViewController *controller) {
    id observer = LSIvarObject(controller, "_allModeViewController");
    if (observer) return observer;
    SEL selector = @selector(_allModeViewControllerCreateIfNecessary:);
    if (!LSCheck(controller, selector, 1, "@") || !LSFlagArg(controller, selector)) return nil;
    return ((id(*)(id,SEL,BOOL))objc_msgSend)(controller, selector, YES);
}
// The iOS 8 notification list returns SBNotificationsAllModeBulletinInfo,
// an SBBBBulletinInfo subclass wrapping the actual BBBulletin. Use the same
// privacy-filtered display strings as the system's native notification rows.
static NSString *LSDisplayString(id target, SEL selector) {
    id value = LSObject(target, selector);
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSAttributedString class]]) return [value string];
    return @"";
}
static void LSNotificationDiagnostics(NSString *status) {
    static NSString *previous;
    if ([previous isEqualToString:status]) return;
    previous = [status copy];
    [status writeToFile:[LSDirectory stringByAppendingPathComponent:@"NOTIFICATIONS"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
NSArray *LSReadGroups(UIViewController *controller) {
    if (!LSUnlocked()) return nil;
    @try {
        id observer = LSObserver(controller);
        if (!observer || !LSCheck(observer, @selector(firstSection), 0, "@") || !LSObjectArguments(observer, @selector(sectionAfterSection:), 1, "@")) {
            LSNotificationDiagnostics([NSString stringWithFormat:@"Observer unavailable: %@", observer ? NSStringFromClass([observer class]) : @"nil"]);
            return nil;
        }
        NSMutableArray *groups = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set], *classes = [NSMutableSet set];
        NSUInteger sectionCount = 0, itemCount = 0, skipped = 0, named = 0, icons = 0;
        id section = LSObject(observer, @selector(firstSection));
        for (NSUInteger i = 0; section && i < 24; i++) {
            if ([seen containsObject:section]) break;
            [seen addObject:section]; sectionCount++;
            BOOL widget = NO;
            LSReadFlag(section, @selector(isWidgetSection), &widget);
            if (!widget) {
                BOOL valid = NO;
                NSUInteger count = LSCount(observer, @selector(_numberOfBulletinsInSection:), section, &valid);
                if (!valid) { LSNotificationDiagnostics(@"Bulletin count signature unavailable"); return nil; }
                NSMutableArray *items = [NSMutableArray array];
                NSMutableDictionary *identities = [NSMutableDictionary dictionary];
                for (NSUInteger j = 0; j < count; j++) {
                    id info = LSIndexedBulletin(observer, j, section);
                    if (!info) { skipped++; continue; }
                    [classes addObject:NSStringFromClass([info class])];
                    id represented = LSObject(info, @selector(representedBulletin));
                    NSString *title = @"", *message = @"";
                    if (represented || [info respondsToSelector:@selector(_secondaryTextToDisplay)]) {
                        title = LSDisplayString(info, @selector(_primaryText));
                        message = LSDisplayString(info, @selector(_secondaryTextToDisplay));
                        NSString *subtitle = LSDisplayString(info, @selector(_subtitleTextToDisplay));
                        if (subtitle.length && ![subtitle isEqualToString:message]) message = message.length ? [NSString stringWithFormat:@"%@\n%@", subtitle, message] : subtitle;
                        // A wrapper explicitly controls preview privacy; never read its raw message.
                        if (!title.length && !message.length) title = @"Notification";
                    } else if ([info respondsToSelector:@selector(message)]) {
                        // Some feeds expose BBBulletin directly. Require the system section to
                        // permit previews before reading its content.
                        SEL preview = @selector(showsMessagePreviewForBulletinID:);
                        NSString *bulletinID = LSString(info, @selector(bulletinID));
                        BOOL show = bulletinID.length && LSObjectArguments(section, preview, 1, "Bc") && ((BOOL(*)(id,SEL,id))objc_msgSend)(section, preview, bulletinID);
                        title = show ? LSDisplayString(info, @selector(title)) : @"Notification";
                        message = show ? LSDisplayString(info, @selector(message)) : @"";
                    } else { skipped++; continue; }

                    NSString *identifier = LSString(info, @selector(identifier));
                    if (!identifier.length) identifier = LSString(represented ?: info, @selector(bulletinID));
                    if (!identifier.length) identifier = [NSString stringWithFormat:@"%lu:%lu", (unsigned long)i, (unsigned long)j];
                    NSArray *source = @[LSString(info,@selector(originalSectionIdentifier)), LSString(represented ?: info,@selector(sectionID))];
                    NSDictionary *identity = identities[source];
                    if (!identity) {
                        identity = LSNotificationIdentity(represented ?: info,info,section);
                        identities[source] = identity;
                    }
                    UIImage *icon = identity[@"icon"];
                    NSMutableDictionary *item = [@{@"name":identity[@"name"], @"title":title, @"message":message, @"identifier":identifier, @"bulletin":info, @"section":section} mutableCopy];
                    if ([icon isKindOfClass:[UIImage class]]) { item[@"icon"] = icon; icons++; }
                    if (![identity[@"name"] isEqual:@"Notifications"]) named++;
                    [items addObject:item]; itemCount++;
                }
                if (items.count) [groups addObject:@{@"items":items, @"section":section}];
            }
            section = ((id(*)(id,SEL,id))objc_msgSend)(observer, @selector(sectionAfterSection:), section);
        }
        LSNotificationDiagnostics([NSString stringWithFormat:@"Observer: %@\nSections: %lu\nNotifications: %lu\nSkipped: %lu\nApp labels: %lu\nIcons: %lu\nClasses: %@\n", NSStringFromClass([observer class]), (unsigned long)sectionCount, (unsigned long)itemCount, (unsigned long)skipped, (unsigned long)named, (unsigned long)icons, [[classes allObjects] componentsJoinedByString:@", "]]);
        return groups;
    } @catch (NSException *exception) {
        LSNotificationDiagnostics([NSString stringWithFormat:@"Notification exception: %@", exception.name]);
        NSLog(@"[LegacyQS] notification exception: %@", exception.name);
        return nil;
    }
}

BOOL LSOpenNotification(UIViewController *controller, NSDictionary *item) {
    if (!LSEnabled() || !LSUnlocked()) return NO;
    @try {
        id observer = LSObserver(controller);
        id bulletinController = LSObject(observer, @selector(bulletinViewController));
        SEL selector = @selector(bulletinViewController:didSelectBulletin:inSection:);
        if (!bulletinController || !item[@"bulletin"] || !item[@"section"] || !LSObjectArguments(observer, selector, 3, "Bc")) return NO;
        return ((BOOL(*)(id,SEL,id,id,id))objc_msgSend)(observer, selector, bulletinController, item[@"bulletin"], item[@"section"]);
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] open notification: %@", exception); return NO; }
}
BOOL LSCanClearNotifications(UIViewController *controller) {
    if (!LSEnabled() || !LSUnlocked()) return NO;
    @try { return LSObjectArguments(LSObserver(controller), @selector(clearSection:), 1, "v"); }
    @catch (NSException *exception) { return NO; }
}
void LSClearNotifications(UIViewController *controller, NSArray *groups) {
    if (!LSEnabled() || !LSUnlocked()) return;
    @try {
        id observer = LSObserver(controller);
        SEL selector = @selector(clearSection:);
        if (!LSObjectArguments(observer, selector, 1, "v")) return;
        for (NSDictionary *group in groups) {
            id section = group[@"section"];
            if (section) ((void(*)(id,SEL,id))objc_msgSend)(observer, selector, section);
        }
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] clear notifications: %@", exception); }
}

NSDictionary *LSReadMedia(void) {
    if (!LSUnlocked()) return nil;
    @try {
        id media = LSShared(@"SBMediaController");
        BOOL hasTrack = NO, playing = NO;
        if (!LSReadFlag(media, @selector(hasTrack), &hasTrack) || !hasTrack ||
            !LSReadFlag(media, @selector(isPlaying), &playing)) return nil;
        NSDictionary *info = LSObject(media, @selector(_nowPlayingInfo));
        if (![info isKindOfClass:[NSDictionary class]]) info = @{};
        id title = info[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: info[@"title"];
        id artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: info[@"artist"];
        if (![title isKindOfClass:[NSString class]] || ![title length]) title = @"Media";
        if (![artist isKindOfClass:[NSString class]]) artist = @"";
        return @{@"title":title, @"artist":artist, @"playing":@(playing)};
    } @catch (NSException *exception) { return nil; }
}
void LSControlMedia(NSInteger direction) {
    if (!LSEnabled() || !LSUnlocked()) return;
    @try {
        id media = LSShared(@"SBMediaController");
        if (!direction) {
            BOOL ignored;
            LSReadFlag(media, @selector(togglePlayPause), &ignored);
        } else {
            SEL selector = @selector(changeTrack:);
            if (LSCheck(media, selector, 1, "Bc") && [media methodSignatureForSelector:selector] &&
                [[media methodSignatureForSelector:selector] getArgumentTypeAtIndex:2][0] == 'i') {
                ((BOOL(*)(id,SEL,int))objc_msgSend)(media, selector, direction > 0 ? 1 : -1);
            }
        }
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] media: %@", exception); }
}

NSDictionary *LSReadStatusInfo(void) {
    if (!LSUnlocked()) return nil;
    @try {
        id wifi = LSShared(@"SBWiFiManager");
        id telephony = LSObject(NSClassFromString(@"SBTelephonyManager"), @selector(sharedTelephonyManager));
        int wifiBars = LSCheck(wifi, @selector(signalStrengthBars), 0, "i") ? ((int(*)(id,SEL))objc_msgSend)(wifi, @selector(signalStrengthBars)) : 0;
        int cellBars = LSCheck(telephony, @selector(signalStrengthBars), 0, "i") ? ((int(*)(id,SEL))objc_msgSend)(telephony, @selector(signalStrengthBars)) : 0;
        NSString *network = LSString(wifi, @selector(currentNetworkName));
        BOOL missing = NO;
        BOOL registered = LSCellularRegistered(telephony,&missing);
        NSString *carrier = registered ? LSString(telephony, @selector(operatorName)) : @"";
        return @{@"wifiName":network, @"wifiAssociated":@(network.length > 0), @"wifiBars":@(wifiBars), @"cellBars":@(cellBars), @"carrier":carrier, @"noSIM":@(!registered), @"simMissing":@(missing)};
    } @catch (NSException *exception) { return nil; }
}

static id LSApplication(NSString *bundleID) {
    id controller = LSShared(@"SBApplicationController");
    SEL selector = @selector(applicationWithBundleIdentifier:);
    if (!LSObjectArguments(controller, selector, 1, "@")) return nil;
    return ((id(*)(id,SEL,id))objc_msgSend)(controller, selector, bundleID);
}
BOOL LSApplicationAvailable(NSString *bundleID) {
    @try { return LSApplication(bundleID) != nil; } @catch (NSException *exception) { return NO; }
}
BOOL LSLaunchApplication(NSString *bundleID) {
    if (!LSEnabled() || !LSUnlocked()) return NO;
    @try {
        id app = LSApplication(bundleID), ui = LSShared(@"SBUIController");
        SEL selector = @selector(activateApplicationAnimated:);
        if (!app || !LSObjectArguments(ui, selector, 1, "vBc")) return NO;
        if ([ui methodSignatureForSelector:selector].methodReturnType[0] == 'v') { ((void(*)(id,SEL,id))objc_msgSend)(ui, selector, app); return YES; }
        return ((BOOL(*)(id,SEL,id))objc_msgSend)(ui, selector, app);
    } @catch (NSException *exception) { return NO; }
}
