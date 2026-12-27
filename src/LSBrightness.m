// SPDX-License-Identifier: GPL-3.0-only
#import "LSBrightness.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <stdint.h>
#import <math.h>

// SpringBoard 8.4.1 (12H321), SBCCBrightnessSectionController:
// _sliderValueDidChange: creates a transaction, _setBacklightLevel: calls
// BKSDisplayBrightnessSet(value, 1), and _sliderDidEndTracking: releases it.
typedef CFTypeRef (*LSCreateTransaction)(CFAllocatorRef);
typedef void (*LSSetBacklight)(float, NSInteger);
typedef float (*LSGetBacklight)(void);
static LSCreateTransaction createTransaction;
static LSSetBacklight setBacklight;
static LSGetBacklight getBacklight;
static dispatch_queue_t backlightQueue;
static dispatch_source_t backlightTimer;
static CFTypeRef transaction;
static uint32_t request;
static float lastApplied = -1;
static NSUInteger sampleCount;
static CFTimeInterval slowestWrite;

// Pack the latest sample and its lifecycle into one atomic word, allowing a
// slow IPC call to skip intermediate samples instead of accumulating a queue.
static const uint32_t LSRequestPresent = 1u << 16;
static const uint32_t LSRequestTracking = 1u << 17;
static const uint32_t LSValueMask = 0xFFFF;

static void ResolveBrightness(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        createTransaction = (LSCreateTransaction)dlsym(RTLD_DEFAULT, "BKSDisplayBrightnessTransactionCreate");
        setBacklight = (LSSetBacklight)dlsym(RTLD_DEFAULT, "BKSDisplayBrightnessSet");
        getBacklight = (LSGetBacklight)dlsym(RTLD_DEFAULT, "BKSDisplayBrightnessGetCurrent");
        if (createTransaction && setBacklight && getBacklight) {
            backlightQueue = dispatch_queue_create("org.sasa.legacyqs.backlight", DISPATCH_QUEUE_SERIAL);
        }
    });
}
BOOL LSBrightnessNativeAvailable(void) { ResolveBrightness(); return backlightQueue != NULL; }
BOOL LSBrightnessBusy(void) { return (__atomic_load_n(&request, __ATOMIC_ACQUIRE) & LSRequestPresent) != 0; }
CGFloat LSBrightnessRead(void) {
    if (LSBrightnessNativeAvailable()) return MAX(0, MIN(1, getBacklight()));
    return [UIScreen mainScreen].brightness;
}
static uint32_t Pack(CGFloat value, BOOL tracking) {
    return LSRequestPresent | (tracking ? LSRequestTracking : 0) | (uint32_t)round(MAX(0, MIN(1, value)) * 1000);
}
static void StopTransaction(void) {
    if (backlightTimer) { dispatch_source_cancel(backlightTimer); backlightTimer = nil; }
    if (transaction) { CFRelease(transaction); transaction = NULL; }
    lastApplied = -1;
}
static void ApplyLatest(void) {
    uint32_t observed = __atomic_load_n(&request, __ATOMIC_ACQUIRE);
    if (!(observed & LSRequestPresent)) { StopTransaction(); return; }
    if (!transaction) {
        transaction = createTransaction(NULL);
        sampleCount = 0; slowestWrite = 0;
    }
    float value = (observed & LSValueMask) / 1000.0f;
    if (fabsf(value - lastApplied) >= 0.001f) {
        CFTimeInterval start = CFAbsoluteTimeGetCurrent();
        setBacklight(value, 1);
        slowestWrite = MAX(slowestWrite, CFAbsoluteTimeGetCurrent() - start);
        sampleCount++;
        lastApplied = value;
    }
    if (!(observed & LSRequestTracking)) {
        // If a new drag arrived while IPC was in progress, keep its transaction.
        uint32_t expected = observed;
        if (__atomic_compare_exchange_n(&request, &expected, 0, NO, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
            BOOL hadTransaction = transaction != NULL;
            StopTransaction();
            // One aggregate diagnostic after the interaction, never during it.
            NSString *diagnostic = [NSString stringWithFormat:@"BKS transaction: %@\nSamples: %lu\nLongest request: %.2f ms\nFinal: %.3f\n", hadTransaction ? @"yes" : @"no", (unsigned long)sampleCount, slowestWrite * 1000, value];
            [diagnostic writeToFile:@"/var/mobile/Library/LegacyQS/BRIGHTNESS" atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
}
static void EnsureTimer(void) {
    if (backlightTimer) return;
    backlightTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, backlightQueue);
    dispatch_source_set_timer(backlightTimer, dispatch_time(DISPATCH_TIME_NOW, 0), NSEC_PER_SEC / 30, NSEC_PER_MSEC * 3);
    dispatch_source_set_event_handler(backlightTimer, ^{ ApplyLatest(); });
    dispatch_resume(backlightTimer);
}
void LSBrightnessBegin(CGFloat value) {
    if (!LSBrightnessNativeAvailable()) return;
    __atomic_store_n(&request, Pack(value, YES), __ATOMIC_RELEASE);
    dispatch_async(backlightQueue, ^{ EnsureTimer(); });
}
void LSBrightnessUpdate(CGFloat value) {
    if (backlightQueue) __atomic_store_n(&request, Pack(value, YES), __ATOMIC_RELEASE);
}
void LSBrightnessFinish(CGFloat value) {
    if (!LSBrightnessNativeAvailable()) return;
    __atomic_store_n(&request, Pack(value, NO), __ATOMIC_RELEASE);
    dispatch_async(backlightQueue, ^{ ApplyLatest(); if (LSBrightnessBusy()) EnsureTimer(); });
}
void LSBrightnessCancel(void) {
    if (!backlightQueue) return;
    __atomic_store_n(&request, 0, __ATOMIC_RELEASE);
    dispatch_async(backlightQueue, ^{ if (!LSBrightnessBusy()) StopTransaction(); });
}
