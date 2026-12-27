// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>

NSDictionary *LSDefaultOptions(void);
NSDictionary *LSReadOptions(void);
BOOL LSWriteOptions(NSDictionary *changes);
NSArray *LSDefaultTileOrder(void);

NSArray *LSAllTileIdentifiers(void);
