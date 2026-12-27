// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>

NSDictionary *LSNotificationIdentity(id bulletin, id info, id section);
@interface LSNotificationRow : UIControl
@property(nonatomic,strong) NSDictionary *item;
- (void)displayName:(NSString *)name icon:(UIImage *)image title:(NSString *)title message:(NSString *)message;
@end

void LSLayoutBanner(UIView *context);
void LSRemoveBanner(UIView *context);
void LSRemoveActiveBanner(void);
