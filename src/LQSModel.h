// Adapted for LegacyQS and iOS 8 from MakrSas/LineageQS (Apache-2.0). See NOTICE.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LQSTileSize) { LQSTileSizeSmall, LQSTileSizeLarge };
@interface LQSTileSpec : NSObject
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy) NSString *iconOn;
@property(nonatomic,copy) NSString *iconOff;
@property(nonatomic,copy) NSString *settingsURL;
@property(nonatomic,copy) NSString *applicationID;
@property(nonatomic) BOOL dualTarget;
@property(nonatomic) BOOL toggleable;
@end
LQSTileSpec *LSTileSpecForIdentifier(NSString *identifier);
