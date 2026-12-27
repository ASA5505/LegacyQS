// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

id LSShared(NSString *className);
id LSObject(id target, SEL selector);
id LSIvarObject(id target, const char *name);
BOOL LSReadFlag(id target, SEL selector, BOOL *value);
BOOL LSWriteFlag(id target, SEL selector, BOOL value);
BOOL LSUnlocked(void);
BOOL LSEnabled(void);
void LSHardDisable(void);
BOOL LSBeginSession(void);
void LSSetStatus(NSString *status);
NSInteger LSTileState(NSString *tile); // -1 unavailable; 0 off; 1 on
void LSToggleTile(NSString *tile);
NSArray *LSReadGroups(UIViewController *nativeController); // nil = unavailable

BOOL LSOpenNotification(UIViewController *nativeController, NSDictionary *item);
BOOL LSCanClearNotifications(UIViewController *nativeController);
void LSClearNotifications(UIViewController *nativeController, NSArray *groups);

NSDictionary *LSReadMedia(void);
void LSControlMedia(NSInteger direction);

NSDictionary *LSReadStatusInfo(void);

BOOL LSFlashlightAvailable(void);
CGFloat LSFlashlightLevel(void);
BOOL LSSetFlashlightLevel(CGFloat level);

BOOL LSApplicationAvailable(NSString *bundleID);
BOOL LSLaunchApplication(NSString *bundleID);
