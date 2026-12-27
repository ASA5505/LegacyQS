// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
@interface LSPanel : UIView
@property(nonatomic,weak) UIViewController *nativeController;
@property(nonatomic,copy) void (^showNative)(void);
@property(nonatomic,copy) void (^dismiss)(void);
- (void)refresh;
- (void)prepareForReuse;
- (void)warmup;
- (BOOL)matchesCurrentOptions;
@property(nonatomic,copy) BOOL (^beginNativeDismiss)(CGPoint location);
@property(nonatomic,copy) void (^updateNativeDismiss)(CGPoint location, CGPoint velocity);
@property(nonatomic,copy) void (^endNativeDismiss)(CGPoint velocity, BOOL cancelled);
@end
