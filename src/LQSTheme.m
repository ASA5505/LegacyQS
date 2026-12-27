// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
#import "../shared/LSMonet.h"
#import "LQSTheme.h"
#import <CoreText/CoreText.h>
#import <dispatch/dispatch.h>

UIColor *LSColor(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
static NSDictionary *themeOptions;
static NSDictionary *palette;
@implementation LQSTheme
+ (void)loadOptions:(NSDictionary *)options {
    themeOptions = [options copy];
    palette = LSMonetPalette(options);
}
+ (BOOL)dark { return ![themeOptions[@"theme"] isEqualToString:@"light"]; }
+ (BOOL)animationsEnabled { return !themeOptions || [themeOptions[@"animations"] boolValue]; }
+ (UIColor *)panelBackground { return [themeOptions[@"theme"] isEqual:@"black"] ? UIColor.blackColor : palette[@"surface"] ?: LSColor([themeOptions[@"theme"] isEqualToString:@"black"] ? 0x000000 : [self dark] ? 0x1d1f26 : 0xe9ebf4); }
+ (UIColor *)notificationBackground { return palette[@"surface_container"] ?: LSColor([themeOptions[@"theme"] isEqualToString:@"black"] ? 0x101010 : [self dark] ? 0x252a38 : 0xdbdfed); }
+ (UIColor *)mediaBackground { return palette[@"secondary_container"] ?: LSColor([self dark] ? 0x353b4d : 0xf0f1f8); }
+ (NSString *)resourceRoot { return @"/Library/Application Support/LegacyQS"; }
+ (UIFont *)sansWithSize:(CGFloat)pt weight:(CGFloat)weight {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *style in @[@"Regular", @"Semibold"]) {
            NSString *path = [[self resourceRoot] stringByAppendingPathComponent:[NSString stringWithFormat:@"fonts/LegacyQSSans-%@.ttf", style]];
            CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], kCTFontManagerScopeProcess, NULL);
        }
    });
    BOOL bold = weight >= 550;
    return [UIFont fontWithName:bold ? @"LegacyQSSans-Semibold" : @"LegacyQSSans-Regular" size:pt] ?: (bold ? [UIFont boldSystemFontOfSize:pt] : [UIFont systemFontOfSize:pt]);
}
+ (UIFont *)tileLabelFont { return [self sansWithSize:14 weight:600]; }
+ (UIFont *)tileSecondaryFont { return [self sansWithSize:12 weight:500]; }
+ (UIColor *)primary { return palette[@"primary"] ?: LSColor(0xb8c6ee); }
+ (UIColor *)onPrimary { return palette[@"on_primary"] ?: LSColor(0x323f60); }
+ (UIColor *)onSurface { return palette[@"on_surface"] ?: LSColor([self dark] ? 0xe4e5f0 : 0x191b22); }
+ (UIColor *)onSurfaceVariant { return palette[@"on_surface_variant"] ?: LSColor([self dark] ? 0xa9aab5 : 0x555966); }
+ (UIColor *)surface { return palette[@"surface"] ?: LSColor([self dark] ? 0x0d0e12 : 0xf8f8fc); }
+ (UIColor *)surfaceEffect1 { return palette[@"surface_container_high"] ?: LSColor([self dark] ? 0x23262e : 0xf6f7fc); }
+ (UIColor *)surfaceEffect2 { return palette[@"surface_container_highest"] ?: LSColor([self dark] ? 0x3e4659 : 0xdce1f0); }
+ (UIColor *)headerText { return [self dark] ? UIColor.whiteColor : UIColor.blackColor; }
+ (CGFloat)tileHeight { return 72; }
+ (CGFloat)sideInset { return 16; }
+ (CGFloat)radiusActive { return [themeOptions[@"shape"] isEqualToString:@"square"] ? 12 : [themeOptions[@"shape"] isEqualToString:@"rounded"] ? 36 : 24; }
+ (CGFloat)radiusInactive { return [themeOptions[@"shape"] isEqualToString:@"square"] ? 12 : 36; }
+ (CGFloat)iconRadiusActive { return [themeOptions[@"shape"] isEqualToString:@"square"] ? 10 : 16; }
+ (CGFloat)iconSide { return 32; }
+ (CGFloat)largeIconSide { return 28; }
+ (CGFloat)toggleTarget { return 56; }
@end
