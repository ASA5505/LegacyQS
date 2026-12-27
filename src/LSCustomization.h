// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>

@interface LSTileEditor : UIView
@property(nonatomic,copy) void (^done)(NSDictionary *layout);
@property(nonatomic,copy) void (^cancel)(void);
- (instancetype)initWithOptions:(NSDictionary *)options;
@end

@interface LSTileDetail : UIView
@property(nonatomic,copy,readonly) NSString *identifier;
@property(nonatomic,copy) void (^dismiss)(void);
@property(nonatomic,copy) void (^toggle)(NSString *identifier);
@property(nonatomic,copy) void (^changeLevel)(CGFloat level);
@property(nonatomic,copy) void (^openSettings)(void);
- (instancetype)initWithIdentifier:(NSString *)identifier;
- (void)updateCellular:(NSInteger)state carrier:(NSString *)carrier missing:(BOOL)missing;
- (void)updateState:(NSInteger)state detail:(NSString *)detail;
- (void)updateFlashlightLevel:(CGFloat)level available:(BOOL)available;
@end
