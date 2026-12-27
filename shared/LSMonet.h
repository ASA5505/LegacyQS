// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
NSArray *LSMonetStyles(void);
NSDictionary *LSMonetPalette(NSDictionary *options);

@interface LSMaterialSwitch : UIControl
@property(nonatomic) BOOL on;
@property(nonatomic,strong) NSDictionary *palette;
@end
