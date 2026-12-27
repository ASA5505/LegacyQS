// SPDX-License-Identifier: GPL-3.0-only
#import "LSOptions.h"

static NSString *const OptionsPath = @"/var/mobile/Library/LegacyQS/OPTIONS.plist";
NSArray *LSDefaultTileOrder(void) {
    return @[@"Wi-Fi", @"Bluetooth", @"Do Not Disturb", @"Rotation lock", @"Flashlight", @"Airplane", @"Silent", @"Hotspot", @"Invert colors", @"Alarm", @"Camera"];
}
NSArray *LSAllTileIdentifiers(void) {
    return [LSDefaultTileOrder() arrayByAddingObjectsFromArray:@[@"Calculator", @"Notes", @"Settings", @"Location", @"VPN", @"Auto brightness", @"Battery"]];
}
NSDictionary *LSDefaultOptions(void) {
    NSArray *all = LSAllTileIdentifiers(), *active = LSDefaultTileOrder();
    NSArray *hidden = [all subarrayWithRange:NSMakeRange(active.count, all.count - active.count)];
    NSArray *small = [all subarrayWithRange:NSMakeRange(4, all.count - 4)];
    return @{@"theme":@"dark", @"accent":@"blue", @"monetHue":@270, @"monetStyle":@"tonal_spot", @"shape":@"expressive", @"compactRows":@2,
             @"showNotifications":@YES, @"showMedia":@YES, @"animations":@YES,
             @"tileOrder":all, @"hiddenTiles":hidden, @"smallTiles":small, @"flashlightLevel":@1.0};
}
NSDictionary *LSReadOptions(void) {
    NSMutableDictionary *options = [LSDefaultOptions() mutableCopy];
    NSDictionary *stored = [NSDictionary dictionaryWithContentsOfFile:OptionsPath];
    // Plist concrete collection and number subclasses may vary between processes.
    for (NSString *key in @[@"tileOrder", @"hiddenTiles", @"smallTiles"]) if ([stored[key] isKindOfClass:[NSArray class]]) options[key] = stored[key];
    for (NSString *key in @[@"compactRows", @"showNotifications", @"showMedia", @"animations", @"flashlightLevel", @"monetHue"]) if ([stored[key] isKindOfClass:[NSNumber class]]) options[key] = stored[key];
    for (NSString *key in @[@"theme", @"accent", @"shape", @"monetStyle"]) if ([stored[key] isKindOfClass:[NSString class]]) options[key] = stored[key];
    if (![stored[@"monetHue"] isKindOfClass:[NSNumber class]]) {
        NSDictionary *hues = @{@"mint":@165, @"lavender":@300, @"rose":@350, @"amber":@65};
        options[@"monetHue"] = hues[options[@"accent"]] ?: @270;
        if ([options[@"accent"] isEqual:@"mono"]) options[@"monetStyle"] = @"neutral";
    }
    options[@"monetHue"] = @(MAX(0, MIN(359, [options[@"monetHue"] integerValue])));
    // Retain the old Wi-Fi identifier for Internet, including cellular-only layouts.
    if ([options[@"tileOrder"] containsObject:@"Mobile data"] && ![options[@"hiddenTiles"] containsObject:@"Mobile data"] && [options[@"hiddenTiles"] containsObject:@"Wi-Fi"]) {
        for (NSString *key in @[@"tileOrder", @"hiddenTiles", @"smallTiles"]) {
            NSMutableArray *items = [options[key] mutableCopy];
            [items removeObject:@"Wi-Fi"];
            NSUInteger idx = [items indexOfObject:@"Mobile data"];
            if (idx != NSNotFound) items[idx] = @"Wi-Fi";
            options[key] = items;
        }
    }
    NSArray *known = LSAllTileIdentifiers(); NSMutableArray *order = [NSMutableArray array];
    for (NSString *identifier in options[@"tileOrder"]) if ([known containsObject:identifier] && ![order containsObject:identifier]) [order addObject:identifier];
    NSMutableArray *newIDs = [NSMutableArray array];
    for (NSString *identifier in known) if (![order containsObject:identifier]) { [order addObject:identifier]; [newIDs addObject:identifier]; }
    options[@"tileOrder"] = order;
    for (NSString *key in @[@"hiddenTiles", @"smallTiles"]) {
        NSMutableArray *valid = [NSMutableArray array];
        for (NSString *identifier in options[key]) if ([known containsObject:identifier] && ![valid containsObject:identifier]) [valid addObject:identifier];
        NSArray *defaults = LSDefaultOptions()[key];
        for (NSString *identifier in newIDs) if ([defaults containsObject:identifier] && ![valid containsObject:identifier]) [valid addObject:identifier];
        if ([key isEqualToString:@"hiddenTiles"]) while (valid.count > known.count - 2) [valid removeLastObject];
        options[key] = valid;
    }
    options[@"compactRows"] = @(MAX(1, MIN(2, [options[@"compactRows"] integerValue])));
    options[@"flashlightLevel"] = @(MAX(0.1, MIN(1, [options[@"flashlightLevel"] doubleValue])));
    return options;
}
BOOL LSWriteOptions(NSDictionary *changes) {
    NSMutableDictionary *options = [LSReadOptions() mutableCopy];
    [options addEntriesFromDictionary:changes];
    [[NSFileManager defaultManager] createDirectoryAtPath:[OptionsPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
    return [options writeToFile:OptionsPath atomically:YES];
}
