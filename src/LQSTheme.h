// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
#import <UIKit/UIKit.h>
UIColor *LSColor(unsigned rgb);
@interface LQSTheme : NSObject
+ (NSString *)resourceRoot;
+ (UIFont *)sansWithSize:(CGFloat)pt weight:(CGFloat)weight;
+ (UIFont *)tileLabelFont;
+ (UIFont *)tileSecondaryFont;
+ (UIColor *)primary;
+ (UIColor *)onPrimary;
+ (UIColor *)onSurface;
+ (UIColor *)onSurfaceVariant;
+ (UIColor *)surface;
+ (UIColor *)surfaceEffect1;
+ (UIColor *)surfaceEffect2;
+ (UIColor *)headerText;
+ (CGFloat)tileHeight;
+ (CGFloat)sideInset;
+ (CGFloat)radiusActive;
+ (CGFloat)radiusInactive;
+ (CGFloat)iconRadiusActive;
+ (CGFloat)iconSide;
+ (CGFloat)largeIconSide;
+ (CGFloat)toggleTarget;
@end

@interface LQSTheme (LegacyQSOptions)
+ (void)loadOptions:(NSDictionary *)options;
+ (BOOL)dark;
+ (BOOL)animationsEnabled;
+ (UIColor *)panelBackground;
+ (UIColor *)notificationBackground;
+ (UIColor *)mediaBackground;
@end
