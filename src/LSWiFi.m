// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
// Adapted from MakrSas/LineageQS LQSBackends.m (Apache 2.0).
#import "LSWiFi.h"
#import <dlfcn.h>
#import <dispatch/dispatch.h>

typedef CFTypeRef Ref;
typedef void (*ScanReply)(Ref, CFTypeRef, void *, void *);
typedef void (*JoinReply)(Ref, Ref, void *, void *, void *);
static Ref manager, device;
static CFArrayRef (*devices)(Ref), (*saved)(Ref);
static CFStringRef (*nameOf)(Ref);
static CFTypeRef (*property)(Ref, CFStringRef);
static Boolean (*wpa)(Ref), (*wep)(Ref), (*eap)(Ref);
static void (*scan)(Ref, CFDictionaryRef, ScanReply, void *);
static void (*join)(Ref, Ref, JoinReply, void *);

static BOOL prepare(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/MobileWiFi.framework/MobileWiFi", RTLD_LAZY);
        if (!lib) return;
        Ref (*create)(CFAllocatorRef,int) = dlsym(lib,"WiFiManagerClientCreate");
        void (*schedule)(Ref,CFRunLoopRef,CFStringRef) = dlsym(lib,"WiFiManagerClientScheduleWithRunLoop");
        devices = dlsym(lib,"WiFiManagerClientCopyDevices");
        saved = dlsym(lib,"WiFiManagerClientCopyNetworks");
        nameOf = dlsym(lib,"WiFiNetworkGetSSID");
        property = dlsym(lib,"WiFiNetworkGetProperty");
        wpa = dlsym(lib,"WiFiNetworkIsWPA");
        wep = dlsym(lib,"WiFiNetworkIsWEP");
        eap = dlsym(lib,"WiFiNetworkIsEAP");
        scan = dlsym(lib,"WiFiDeviceClientScanAsync");
        join = dlsym(lib,"WiFiDeviceClientAssociateAsync");
        if (!create || !schedule || !devices || !nameOf || !scan) return;
        manager = create(kCFAllocatorDefault,0);
        if (manager) schedule(manager,CFRunLoopGetMain(),kCFRunLoopDefaultMode);
    });
    if (!manager) return NO;
    if (!device) {
        CFArrayRef list = devices(manager);
        if (list && CFGetTypeID(list)==CFArrayGetTypeID() && CFArrayGetCount(list))
            device = CFRetain(CFArrayGetValueAtIndex(list,0));
        if (list) CFRelease(list);
    }
    return device != NULL;
}
static NSString *ssidOf(Ref net) {
    CFStringRef s = nameOf(net);
    return s && CFGetTypeID(s)==CFStringGetTypeID() ? [(__bridge NSString *)s copy] : nil;
}
static void eachSaved(void (^visit)(NSString *,Ref)) {
    CFArrayRef list = saved ? saved(manager) : NULL;
    if (list && CFGetTypeID(list)==CFArrayGetTypeID()) {
        for (CFIndex i=0;i<CFArrayGetCount(list);i++) {
            Ref net = CFArrayGetValueAtIndex(list,i);
            NSString *ssid = ssidOf(net);
            if (ssid.length) visit(ssid,net);
        }
    }
    if (list) CFRelease(list);
}
static NSArray *rows(CFArrayRef results) {
    NSMutableSet *known = [NSMutableSet set];
    eachSaved(^(NSString *name, Ref net){ [known addObject:name]; });
    NSMutableDictionary *best = [NSMutableDictionary dictionary];
    for (CFIndex i=0;i<CFArrayGetCount(results);i++) {
        Ref net = CFArrayGetValueAtIndex(results,i);
        NSString *ssid = ssidOf(net);
        if (!ssid.length) continue;
        CFTypeRef value = property ? property(net,CFSTR("RSSI")) : NULL;
        NSInteger strength = value && CFGetTypeID(value)==CFNumberGetTypeID() ? [(__bridge NSNumber *)value integerValue] : -85;
        if (best[ssid] && [best[ssid][@"strength"] integerValue] >= strength) continue;
        BOOL secure = (wpa && wpa(net)) || (wep && wep(net)) || (eap && eap(net));
        best[ssid] = @{@"ssid":ssid, @"known":@([known containsObject:ssid]), @"secure":@(secure),
                       @"strength":@(strength), @"bars":@(strength>=-55 ? 3 : strength>=-66 ? 2 : strength>=-77 ? 1 : 0)};
    }
    return [best.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
        NSComparisonResult order = [b[@"known"] compare:a[@"known"]];
        return order ?: [b[@"strength"] compare:a[@"strength"]];
    }];
}
// Generation IDs keep a late reply from completing a later request.
static uintptr_t scanID, joinID;
static void (^scanDone)(NSArray *);
static void (^joinDone)(void);
static void finishScan(uintptr_t token, NSArray *list) {
    if (token != scanID || !scanDone) return;
    void (^done)(NSArray *) = scanDone; scanDone = nil; done(list);
}
static void scanned(Ref dev, CFTypeRef results, void *error, void *context) {
    if ((uintptr_t)context != scanID || !scanDone) return;
    NSArray *networks = results && CFGetTypeID(results)==CFArrayGetTypeID() ? rows(results) : nil;
    finishScan((uintptr_t)context, networks);
}
void LSScanWiFi(void (^completion)(NSArray *)) {
    if (!prepare()) { completion(nil); return; }
    if (scanDone) { scanDone = [completion copy]; return; }
    uintptr_t token = ++scanID;
    scanDone = [completion copy];
    scan(device,(__bridge CFDictionaryRef)@{},scanned,(void *)token);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{ finishScan(token,nil); });
}
static void joined(Ref dev, Ref network, void *a, void *b, void *context) {
    if ((uintptr_t)context != joinID || !joinDone) return;
    void (^done)(void) = joinDone; joinDone = nil; done();
}
BOOL LSJoinSavedWiFi(NSString *ssid, void (^completion)(void)) {
    if (!prepare() || !join || joinDone || !ssid.length) return NO;
    __block Ref target = NULL;
    eachSaved(^(NSString *name, Ref net){ if (!target && [name isEqual:ssid]) target = CFRetain(net); });
    if (!target) return NO;
    uintptr_t token = ++joinID;
    joinDone = [completion copy];
    join(device,target,joined,(void *)token);
    CFRelease(target);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{ joined(NULL,NULL,NULL,NULL,(void *)token); });
    return YES;
}
