// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
#import <Foundation/Foundation.h>
static inline NSString *LQSL(NSString *key) {
    if ([key isEqualToString:@"tile_unavailable"]) return @"Unavailable";
    if ([key isEqualToString:@"brightness_slider_description"]) return @"Brightness";
    if ([key isEqualToString:@"keyguard_missing_sim_message_short"]) return @"";
    return key;
}
