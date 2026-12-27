// SPDX-License-Identifier: GPL-3.0-only
#import "LSNotification.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#import "LSPanel.h"
#import "LSRuntime.h"

@interface SBNotificationCenterViewController : UIViewController
@end
@interface SBNotificationCenterController : NSObject
+ (id)sharedInstance;
- (void)dismissAnimated:(BOOL)animated;
- (BOOL)isTransitioning;
- (void)beginDismissalWithTouchLocation:(CGPoint)location;
- (void)updateTransitionWithTouchLocation:(CGPoint)location velocity:(CGPoint)velocity;
- (void)endTransitionWithVelocity:(CGPoint)velocity wasCancelled:(BOOL)cancelled completion:(void (^)(void))completion;
@end
static __weak UIViewController *host;
static __weak UIView *panelContainer;
static BOOL previousClips;
static BOOL nativePresenting;
static NSUInteger transitionFrames;
static CGFloat minContainerY, maxContainerY, minContainerHeight, maxContainerHeight;
static LSPanel *panel, *cachedPanel;
static BOOL ready, nativeRequested, panelVerified, customDismissInProgress, nativeTransitionsAvailable, springboardLaunched;
static BOOL BlockControlCenter(void) { return ready && panelVerified && LSEnabled(); }
static BOOL IsTransitioning(id controller) {
    BOOL result = NO;
    return LSReadFlag(controller, @selector(isTransitioning), &result) && result;
}
static UIView *MovingContainer(UIViewController *controller) {
    id container = LSIvarObject(controller, "_containerView");
    return [container isKindOfClass:[UIView class]] && container != controller.view && [container isDescendantOfView:controller.view] ? container : nil;
}
static void LayoutPanel(UIViewController *controller) {
    UIView *container = panelContainer;
    if (!panel || !container) return;
    // SpringBoard moves/clips _containerView as the gesture progresses. Keep
    // our layout full-sized inside it; calculating layout from a partially
    // revealed height would resize the entire interface on every touch.
    CGRect frame = (CGRect){container.bounds.origin, controller.view.bounds.size};
    if (!CGRectEqualToRect(panel.frame, frame)) panel.frame = frame;
    if (container.subviews.lastObject != panel) [container bringSubviewToFront:panel];
}
static void ResetTransitionRecord(void) { transitionFrames = 0; }
static void RecordTransition(UIView *container) {
    if (!container) return;
    CGRect frame = container.frame;
    if (!transitionFrames) { minContainerY = maxContainerY = frame.origin.y; minContainerHeight = maxContainerHeight = frame.size.height; }
    else { minContainerY = MIN(minContainerY, frame.origin.y); maxContainerY = MAX(maxContainerY, frame.origin.y); minContainerHeight = MIN(minContainerHeight, frame.size.height); maxContainerHeight = MAX(maxContainerHeight, frame.size.height); }
    transitionFrames++;
}
static void FinishTransitionRecord(NSString *phase) {
    if (!transitionFrames) return;
    NSString *status = [NSString stringWithFormat:@"%@\nFrames: %lu\nContainer Y: %.1f … %.1f\nContainer height: %.1f … %.1f\n", phase, (unsigned long)transitionFrames, minContainerY, maxContainerY, minContainerHeight, maxContainerHeight];
    [status writeToFile:@"/var/mobile/Library/LegacyQS/TRANSITION" atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    ResetTransitionRecord();
}
static void RemovePanel(void) {
    LSPanel *old = panel; UIView *container = panelContainer; panel = nil; host = nil; panelContainer = nil; customDismissInProgress = NO;
    [old removeFromSuperview];
    if (container) container.clipsToBounds = previousClips;
    [old prepareForReuse]; old.nativeController = nil;
}
static LSPanel *PreparedPanel(void) {
    if (!cachedPanel || ![cachedPanel matchesCurrentOptions]) cachedPanel = [[LSPanel alloc] initWithFrame:[UIScreen mainScreen].bounds];
    return cachedPanel;
}
static void InstallPanel(UIViewController *controller) {
    if (!ready || !LSEnabled() || !LSUnlocked() || nativeRequested || !controller.isViewLoaded) return;
    @try {
        UIView *container = MovingContainer(controller);
        if (!container) return;
        if (host != controller || (panelContainer && panelContainer != container)) RemovePanel();
        if (!panel) {
            host = controller; panelContainer = container; previousClips = container.clipsToBounds;
            container.clipsToBounds = YES;
            panel = PreparedPanel(); panel.nativeController = controller;
            panel.autoresizingMask = UIViewAutoresizingNone;
            panel.showNative = ^{ nativeRequested = YES; RemovePanel(); };
            panel.dismiss = ^{ id nc = LSShared(@"SBNotificationCenterController"); if ([nc respondsToSelector:@selector(dismissAnimated:)]) [nc dismissAnimated:YES]; };
            panel.beginNativeDismiss = ^BOOL(CGPoint location) {
                id nc = LSShared(@"SBNotificationCenterController");
                if (!nativeTransitionsAvailable || !nc || IsTransitioning(nc)) return NO;
                customDismissInProgress = YES;
                [nc beginDismissalWithTouchLocation:location];
                if (!IsTransitioning(nc)) { customDismissInProgress = NO; return NO; }
                return YES;
            };
            panel.updateNativeDismiss = ^(CGPoint location, CGPoint velocity) {
                if (customDismissInProgress) [LSShared(@"SBNotificationCenterController") updateTransitionWithTouchLocation:location velocity:velocity];
            };
            panel.endNativeDismiss = ^(CGPoint velocity, BOOL cancelled) {
                if (!customDismissInProgress) return;
                customDismissInProgress = NO;
                [LSShared(@"SBNotificationCenterController") endTransitionWithVelocity:velocity wasCancelled:cancelled completion:nil];
            };
            [container addSubview:panel];
            LayoutPanel(controller);
            RecordTransition(container);

        }
        LayoutPanel(controller);
    } @catch (NSException *exception) {
        NSLog(@"[LegacyQS] install failed: %@", exception); ready = NO; panelVerified = NO; LSSetStatus(@"Panel error; disabled"); LSHardDisable(); RemovePanel(); cachedPanel = nil;
    }
}
%group NC
%hook SBNotificationCenterViewController
- (void)hostWillPresent { nativePresenting = YES; nativeRequested = NO; %orig; InstallPanel(self); }
- (void)hostDidPresent { %orig; InstallPanel(self); nativePresenting = NO; if (panel && LSUnlocked()) { FinishTransitionRecord(@"Open"); [panel refresh]; panelVerified = YES; LSSetStatus(@"Shade displayed"); } }
- (void)viewWillLayoutSubviews {
    %orig;
    if (host == self && panel) LayoutPanel(self);
}
- (void)_setContainerFrame:(CGRect)frame {
    %orig;
    if (nativePresenting && !panel) InstallPanel(self);
    if (host == self && panel) { LayoutPanel(self); RecordTransition(panelContainer); }
}
- (void)hostWillDismiss { %orig; nativePresenting = NO; ResetTransitionRecord(); if (host == self) RecordTransition(panelContainer); }
- (void)hostDidDismiss { %orig; if (host == self) { FinishTransitionRecord(@"Close"); RemovePanel(); } nativeRequested = NO; nativePresenting = NO; }
%end
%end
%group NCTransitions
%hook SBNotificationCenterController
- (void)_setupForViewPresentation {
    %orig;
    InstallPanel(LSObject(self, @selector(viewController)));
}
- (void)beginPresentationWithTouchLocation:(CGPoint)location {
    nativePresenting = YES; nativeRequested = NO; ResetTransitionRecord(); %orig;
    InstallPanel(LSObject(self, @selector(viewController)));
}
- (void)_setViewUserInteractionEnabled:(BOOL)enabled {
    // Our custom upward pan must survive the native dismissal setup.
    if (!enabled && customDismissInProgress) return;
    %orig;
}
%end
%end
%group CC
%hook SBControlCenterController
- (BOOL)allowShowTransition { if (BlockControlCenter()) return NO; return %orig; }
- (BOOL)allowShowTransitionSystemGesture { if (BlockControlCenter()) return NO; return %orig; }
- (BOOL)_allowShowTransitionSystemGesture { if (BlockControlCenter()) return NO; return %orig; }
- (void)presentAnimated:(BOOL)animated { if (!BlockControlCenter()) %orig; }
- (void)showGrabberAnimated:(BOOL)animated { if (!BlockControlCenter()) %orig; }
- (void)beginPresentationWithTouchLocation:(CGPoint)location { if (!BlockControlCenter()) %orig; }
- (void)presentAnimated:(BOOL)animated completion:(void (^)(void))completion { if (!BlockControlCenter()) %orig; else if (completion) completion(); }
%end
%end
%group MaterialBanner
%hook SBBannerContextView
- (void)layoutSubviews {
    %orig;
    if (ready && springboardLaunched) LSLayoutBanner((UIView *)self);
}
- (void)noteDidAppear {
    %orig;
    if (ready && springboardLaunched) LSLayoutBanner((UIView *)self);
}
- (void)noteDidDismissWithReason:(int)reason {
    LSRemoveBanner((UIView *)self);
    %orig;
}
%end
%end
%group Lock
%hook SBLockScreenManager
- (void)_setUILocked:(BOOL)locked {
    if (locked) { LSRemoveActiveBanner(); RemovePanel(); }
    %orig;
    if (!locked && springboardLaunched) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!panel && LSEnabled() && LSUnlocked() && (!cachedPanel || ![cachedPanel matchesCurrentOptions])) {
            @try { [PreparedPanel() warmup]; } @catch (NSException *exception) { cachedPanel = nil; }
        }
    });
}
%end
%end
%ctor {
    @autoreleasepool {
        if (![[[UIDevice currentDevice] systemVersion] isEqualToString:@"8.4.1"]) return;
        Class nc = NSClassFromString(@"SBNotificationCenterViewController"), cc = NSClassFromString(@"SBControlCenterController"), lock = NSClassFromString(@"SBLockScreenManager"), presenter = NSClassFromString(@"SBNotificationCenterController");
        if (!nc || !cc || !lock) { LSSetStatus(@"Missing SpringBoard class"); return; }
        SEL methods[] = {@selector(hostWillPresent), @selector(hostDidPresent), @selector(hostDidDismiss), @selector(hostWillDismiss), @selector(_setContainerFrame:), @selector(viewWillLayoutSubviews)};
        for (unsigned i = 0; i < sizeof(methods) / sizeof(methods[0]); i++) if (!class_getInstanceMethod(nc, methods[i])) { LSSetStatus([@"Missing NC: " stringByAppendingString:NSStringFromSelector(methods[i])]); return; }
        if (!class_getInstanceMethod(cc, @selector(allowShowTransition)) || !class_getInstanceMethod(cc, @selector(allowShowTransitionSystemGesture)) || !class_getInstanceMethod(lock, @selector(_setUILocked:)) || !class_getInstanceMethod(lock, @selector(isUILocked))) { LSSetStatus(@"Missing CC or lock selector"); return; }
        SEL ccMethods[] = {@selector(_allowShowTransitionSystemGesture), @selector(presentAnimated:), @selector(showGrabberAnimated:), @selector(beginPresentationWithTouchLocation:), @selector(presentAnimated:completion:)};
        for (unsigned i = 0; i < sizeof(ccMethods) / sizeof(ccMethods[0]); i++) if (!class_getInstanceMethod(cc, ccMethods[i])) { LSSetStatus([@"Missing CC: " stringByAppendingString:NSStringFromSelector(ccMethods[i])]); return; }
        if (!LSBeginSession()) { LSSetStatus(@"Startup guard disabled tweak"); return; }
        %init(NC); %init(CC); %init(Lock);
        Class banner = NSClassFromString(@"SBBannerContextView");
        if (banner && class_getInstanceMethod(banner,@selector(layoutSubviews)) &&
            class_getInstanceMethod(banner,@selector(noteDidAppear)) &&
            class_getInstanceMethod(banner,@selector(noteDidDismissWithReason:)) &&
            class_getInstanceVariable(banner,"_contentView")) { %init(MaterialBanner); }
        SEL transitionMethods[] = {@selector(_setupForViewPresentation), @selector(beginPresentationWithTouchLocation:), @selector(beginDismissalWithTouchLocation:), @selector(updateTransitionWithTouchLocation:velocity:), @selector(endTransitionWithVelocity:wasCancelled:completion:), @selector(_setViewUserInteractionEnabled:), @selector(isTransitioning)};
        nativeTransitionsAvailable = presenter != nil;
        for (unsigned i = 0; i < sizeof(transitionMethods) / sizeof(transitionMethods[0]); i++) if (!class_getInstanceMethod(presenter, transitionMethods[i])) nativeTransitionsAvailable = NO;
        if (nativeTransitionsAvailable) { %init(NCTransitions); }
        ready = YES; LSSetStatus(LSEnabled() ? @"Enabled, waiting for shade" : @"Ready, disabled");
        // Never initialize SpringBoard application/telephony controllers before
        // its icon caches and Home screen have completed startup.
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *notification) {
            springboardLaunched = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                if (!panel && LSEnabled() && LSUnlocked()) @try { [PreparedPanel() warmup]; } @catch (NSException *exception) { cachedPanel = nil; }
            });
        }];
    }
}
