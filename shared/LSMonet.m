// Palette lookup adapted for LegacyQS from MakrSas/MaterialYou (Apache-2.0). See NOTICE.
#import "LSMonet.h"
#import <dispatch/dispatch.h>

// MakrSas/MaterialYou, Shared/LQSMonet.m. Input is already an HCT hue.
// Resources contain little-endian ARGB rows [style][hue][dark][role].
NSArray *LSMonetStyles(void) {
    return @[@"neutral", @"tonal_spot", @"vibrant", @"expressive"];
}
NSDictionary *LSMonetPalette(NSDictionary *options) {
    static NSData *table;
    static NSArray *tokens;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = @"/Library/Application Support/LegacyQS";
        table = [NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@"monet_table.bin"] options:NSDataReadingMappedIfSafe error:NULL];
        NSString *names = [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"monet_tokens.txt"] encoding:NSUTF8StringEncoding error:NULL];
        tokens = [[names stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsSeparatedByString:@"\n"];
    });
    NSUInteger n = tokens.count;
    if (!n || table.length != 4 * 360 * 2 * n * sizeof(uint32_t)) return @{};
    NSUInteger style = [LSMonetStyles() indexOfObject:options[@"monetStyle"] ?: @"tonal_spot"];
    if (style == NSNotFound) style = 1;
    NSUInteger hue = [options[@"monetHue"] unsignedIntegerValue] % 360;
    NSUInteger row = (style * 360 + hue) * 2 + ![options[@"theme"] isEqual:@"light"];
    const uint32_t *values = (const uint32_t *)table.bytes + row * n;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *role in @[@"primary", @"on_primary", @"surface", @"surface_container", @"surface_container_high", @"surface_container_highest", @"on_surface", @"on_surface_variant", @"secondary_container", @"on_secondary_container", @"outline", @"tertiary"]) {
        NSUInteger index = [tokens indexOfObject:role];
        if (index == NSNotFound) continue;
        uint32_t rgb = values[index];
        result[role] = [UIColor colorWithRed:((rgb >> 16)&255)/255.0 green:((rgb >> 8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }
    return result;
}

#import <QuartzCore/QuartzCore.h>
@implementation LSMaterialSwitch {
    UIView *_track, *_thumb;
    CGPoint _start;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _track = [UIView new]; _track.userInteractionEnabled = NO; _track.layer.cornerRadius = 16;
        _thumb = [UIView new]; [_track addSubview:_thumb]; [self addSubview:_track];
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)setPalette:(NSDictionary *)palette { _palette = palette; [self setNeedsLayout]; }
- (void)setOn:(BOOL)on {
    _on = on; self.accessibilityValue = on ? @"On" : @"Off";
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _track.frame = CGRectMake(CGRectGetMidX(self.bounds)-26, CGRectGetMidY(self.bounds)-16, 52, 32);
    UIColor *outline = _palette[@"outline"] ?: UIColor.grayColor;
    _track.backgroundColor = _on ? _palette[@"primary"] : _palette[@"surface_container_highest"];
    _track.layer.borderColor = outline.CGColor; _track.layer.borderWidth = _on ? 0 : 2;
    CGFloat d = self.highlighted ? 28 : _on ? 24 : 16;
    _thumb.frame = CGRectMake((_on ? 36 : 16)-d/2,16-d/2,d,d);
    _thumb.layer.cornerRadius = d/2; _thumb.backgroundColor = _on ? _palette[@"on_primary"] : outline;
}
- (void)setHighlighted:(BOOL)highlighted { [super setHighlighted:highlighted]; [self setNeedsLayout]; }
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _start = [touch locationInView:self]; self.highlighted = YES; return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.highlighted = NO;
    CGPoint p = [touch locationInView:self];
    if (CGRectContainsPoint(CGRectInset(self.bounds,-24,-10),p)) {
        BOOL next = fabs(p.x-_start.x) > 8 ? p.x > _start.x : !self.on;
        if (next != self.on) [self accessibilityActivate];
    }
}
- (void)cancelTrackingWithEvent:(UIEvent *)event { self.highlighted = NO; }
- (BOOL)accessibilityActivate {
    if (!self.enabled) return NO;
    self.on = !self.on;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.18 animations:^{ [self layoutIfNeeded]; }];
    [self sendActionsForControlEvents:UIControlEventValueChanged]; return YES;
}
@end
