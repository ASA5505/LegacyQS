// SPDX-License-Identifier: GPL-3.0-only
#import "LSAppearanceController.h"
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <spawn.h>
#import "../shared/LSOptions.h"
#ifndef API_AVAILABLE
#define API_AVAILABLE(...)
#endif
#import <Preferences/PSSpecifier.h>

static NSString *const StateDirectory = @"/var/mobile/Library/LegacyQS";
@interface LSRootListController : PSListController
@end

@implementation LSRootListController
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"Root" target:self] mutableCopy];
    }
    return _specifiers;
}
- (id)readEnabled:(PSSpecifier *)specifier {
    NSFileManager *fm = [NSFileManager defaultManager];
    return @([fm fileExistsAtPath:[StateDirectory stringByAppendingPathComponent:@"ENABLE"]] &&
             ![fm fileExistsAtPath:[StateDirectory stringByAppendingPathComponent:@"DISABLE"]]);
}
- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *enable = [StateDirectory stringByAppendingPathComponent:@"ENABLE"];
    NSString *disable = [StateDirectory stringByAppendingPathComponent:@"DISABLE"];
    NSError *error = nil;
    BOOL ok = [fm createDirectoryAtPath:StateDirectory withIntermediateDirectories:YES attributes:nil error:&error];
    if (ok && [value boolValue]) {
        ok = [@"Enabled in Settings\n" writeToFile:enable atomically:YES encoding:NSUTF8StringEncoding error:&error];
        if (ok && [fm fileExistsAtPath:disable]) ok = [fm removeItemAtPath:disable error:&error];
        if (ok) [fm removeItemAtPath:[StateDirectory stringByAppendingPathComponent:@"STARTING"] error:NULL];
    } else if (ok) {
        ok = [@"Disabled in Settings\n" writeToFile:disable atomically:YES encoding:NSUTF8StringEncoding error:&error];
        if (ok && [fm fileExistsAtPath:enable]) ok = [fm removeItemAtPath:enable error:&error];
    }
    if (!ok) {
        [[[UIAlertView alloc] initWithTitle:@"LegacyQS" message:error.localizedDescription ?: @"Unable to save settings" delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
        [self reloadSpecifier:specifier];
    }
}
- (id)readStatus:(PSSpecifier *)specifier {
    NSString *status = [NSString stringWithContentsOfFile:[StateDirectory stringByAppendingPathComponent:@"STATUS"] encoding:NSUTF8StringEncoding error:NULL];
    return status.length ? [status stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"Waiting for SpringBoard";
}
- (void)showLegacyAppearance {
    LSAppearanceController *controller = [LSAppearanceController new];
    controller.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:controller animated:YES completion:nil];
}
- (void)resetOptions {
    if (LSWriteOptions(LSDefaultOptions())) [self reloadSpecifiers];
}
- (void)respring {
    char *args[] = {"killall", "SpringBoard", NULL};
    pid_t pid;
    if (posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, args, NULL) != 0) {
        [[[UIAlertView alloc] initWithTitle:@"LegacyQS" message:@"Restart SpringBoard to apply changes." delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
    }
}
@end
