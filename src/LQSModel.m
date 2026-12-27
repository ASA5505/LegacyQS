// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
#import "LQSModel.h"
#import <dispatch/dispatch.h>

@implementation LQSTileSpec
@end

LQSTileSpec *LSTileSpecForIdentifier(NSString *identifier) {
    static NSDictionary *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Identifier, label, active and inactive icons, dual target, toggle,
        // Settings destination and optional application bundle identifier.
        NSArray *rows = @[
            @[@"Wi-Fi", @"Internet", @"ic_wifi_3", @"ic_qs_wifi_disconnected", @NO, @YES, @"prefs:root=WIFI", @""],
            @[@"Bluetooth", @"Bluetooth", @"qs_bluetooth_icon_on", @"qs_bluetooth_icon_off", @YES, @YES, @"prefs:root=Bluetooth", @""],
            @[@"Do Not Disturb", @"Do Not Disturb", @"qs_dnd_icon_on", @"qs_dnd_icon_off", @YES, @YES, @"prefs:root=DO_NOT_DISTURB", @""],
            @[@"Rotation lock", @"Auto-rotate", @"qs_auto_rotate_icon_on", @"qs_auto_rotate_icon_off", @NO, @YES, @"", @""],
            @[@"Flashlight", @"Flashlight", @"qs_flashlight_icon_on", @"qs_flashlight_icon_off", @NO, @YES, @"", @""],
            @[@"Airplane", @"Airplane mode", @"qs_airplane_icon_on", @"qs_airplane_icon_off", @NO, @YES, @"prefs:root=AIRPLANE_MODE", @""],
            @[@"Silent", @"Silent mode", @"ic_mobile_vibrate", @"ic_mobile_vibrate", @NO, @YES, @"prefs:root=Sounds", @""],
            @[@"Hotspot", @"Hotspot", @"qs_hotspot_icon_on", @"qs_hotspot_icon_off", @YES, @YES, @"prefs:root=INTERNET_TETHERING", @""],
            @[@"Invert colors", @"Invert colors", @"qs_invert_colors_icon_on", @"qs_invert_colors_icon_off", @NO, @YES, @"prefs:root=General&path=ACCESSIBILITY", @""],
            @[@"Alarm", @"Alarm", @"ic_alarm", @"ic_alarm", @NO, @NO, @"", @"com.apple.mobiletimer"],
            @[@"Camera", @"Camera", @"qs_camera_access_icon_on", @"qs_camera_access_icon_on", @NO, @NO, @"", @"com.apple.camera"],
            @[@"Calculator", @"Calculator", @"ic_calculator", @"ic_calculator", @NO, @NO, @"", @"com.apple.calculator"],
            @[@"Notes", @"Notes", @"ic_qs_notes", @"ic_qs_notes", @NO, @NO, @"", @"com.apple.mobilenotes"],
            @[@"Settings", @"Settings", @"ic_settings_24dp", @"ic_settings_24dp", @NO, @NO, @"prefs:", @""],
            @[@"Location", @"Location", @"qs_location_icon_on", @"qs_location_icon_off", @NO, @NO, @"prefs:root=Privacy&path=LOCATION", @""],
            @[@"VPN", @"VPN", @"ic_qs_vpn", @"ic_qs_vpn", @NO, @NO, @"prefs:root=General&path=VPN", @""],
            @[@"Auto brightness", @"Auto brightness", @"ic_qs_brightness_auto_on", @"ic_qs_brightness_auto_off", @NO, @NO, @"prefs:root=Wallpaper", @""],
            @[@"Battery", @"Battery usage", @"qs_battery_saver_icon_on", @"qs_battery_saver_icon_off", @NO, @NO, @"prefs:root=General&path=USAGE", @""]
        ];
        NSMutableDictionary *specs = [NSMutableDictionary dictionary];
        for (NSArray *row in rows) {
            LQSTileSpec *spec = [LQSTileSpec new];
            spec.identifier = row[0]; spec.title = row[1]; spec.iconOn = row[2]; spec.iconOff = row[3]; spec.dualTarget = [row[4] boolValue]; spec.toggleable = [row[5] boolValue]; spec.settingsURL = row[6]; spec.applicationID = row[7];
            specs[spec.identifier] = spec;
        }
        catalog = [specs copy];
    });
    return catalog[identifier];
}
