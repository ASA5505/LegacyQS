// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>

// Native Control Center backlight transaction, with coalesced samples on a
// dedicated serial queue so backboard IPC never runs on the touch thread.
BOOL LSBrightnessNativeAvailable(void);
BOOL LSBrightnessBusy(void);
CGFloat LSBrightnessRead(void);
void LSBrightnessBegin(CGFloat value);
void LSBrightnessUpdate(CGFloat value);
void LSBrightnessFinish(CGFloat value);
void LSBrightnessCancel(void);
