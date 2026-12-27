// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>
// Call on main. nil means a scan failed, an empty array means no visible networks.
void LSScanWiFi(void (^completion)(NSArray *networks));
BOOL LSJoinSavedWiFi(NSString *ssid, void (^completion)(void));
