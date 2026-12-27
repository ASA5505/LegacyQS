// SPDX-License-Identifier: GPL-3.0-only
#import "LSAppearanceController.h"
#import "../shared/LSMonet.h"
#import "../shared/LSOptions.h"
#import <QuartzCore/QuartzCore.h>

@interface LSHueControl : UIControl
@property(nonatomic) NSInteger hue;
@end
@implementation LSHueControl {
    CAGradientLayer *_gradient;
    UIView *_marker;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _gradient = [CAGradientLayer layer];
        NSMutableArray *stops = [NSMutableArray array];
        for (NSInteger h=0;h<=360;h+=15) {
            UIColor *color = LSMonetPalette(@{@"monetHue":@(h),@"monetStyle":@"vibrant"})[@"primary"] ?: UIColor.grayColor;
            [stops addObject:(id)color.CGColor];
        }
        _gradient.colors = stops; _gradient.startPoint = CGPointMake(0,0.5); _gradient.endPoint = CGPointMake(1,0.5);
        _gradient.cornerRadius = 14; [self.layer addSublayer:_gradient];
        _marker = [UIView new]; _marker.layer.cornerRadius = 5; _marker.backgroundColor = UIColor.blackColor;
        _marker.layer.borderWidth = 2; _marker.layer.borderColor = UIColor.whiteColor.CGColor;
        _marker.userInteractionEnabled = NO; [self addSubview:_marker];
        self.isAccessibilityElement = YES; self.accessibilityLabel = @"Hue"; self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _gradient.frame = CGRectInset(self.bounds,0,9);
    _marker.frame = CGRectMake(3+(self.bounds.size.width-16)*_hue/359.0,2,10,42);
}
- (void)setHue:(NSInteger)hue {
    _hue = MAX(0,MIN(359,hue)); self.accessibilityValue = [NSString stringWithFormat:@"%ld°",(long)_hue];
    [self setNeedsLayout];
}
- (void)change:(NSInteger)hue {
    self.hue = hue; [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    return [self continueTrackingWithTouch:touch withEvent:event];
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self change:lround(359*([touch locationInView:self].x-8)/(self.bounds.size.width-16))]; return YES;
}
- (void)accessibilityIncrement { [self change:_hue+5]; }
- (void)accessibilityDecrement { [self change:_hue-5]; }
@end

@implementation LSAppearanceController {
    NSMutableDictionary *_draft;
    UIScrollView *_scroll;
    UIButton *_cancel, *_apply;
    UILabel *_title, *_previewOn, *_previewOff;
    LSHueControl *_hue;
    NSArray *_choices, *_keys, *_toggles;
    NSMutableArray *_labels, *_groups, *_switches;
}
- (UIButton *)button:(NSString *)name action:(SEL)action parent:(UIView *)parent {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:name forState:UIControlStateNormal]; button.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    button.titleLabel.adjustsFontSizeToFitWidth = YES; button.layer.cornerRadius = 19;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; [parent addSubview:button]; return button;
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size {
    UILabel *label = [UILabel new]; label.text = text; label.font = [UIFont systemFontOfSize:size]; [_scroll addSubview:label]; return label;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _keys = @[@"monetStyle",@"theme",@"shape",@"compactRows"];
    _choices = @[LSMonetStyles(),@[@"light",@"dark",@"black"],@[@"expressive",@"rounded",@"square"],@[@1,@2]];
    _toggles = @[@"animations",@"showNotifications",@"showMedia"];
    NSDictionary *options = LSReadOptions();
    _draft = [NSMutableDictionary dictionaryWithObject:options[@"monetHue"] forKey:@"monetHue"];
    for (NSString *key in [_keys arrayByAddingObjectsFromArray:_toggles]) _draft[key] = options[key];
    _cancel = [self button:@"Cancel" action:@selector(cancel) parent:self.view];
    _apply = [self button:@"Apply" action:@selector(apply) parent:self.view];
    _scroll = [UIScrollView new]; _scroll.delaysContentTouches = NO; [self.view addSubview:_scroll];
    self.automaticallyAdjustsScrollViewInsets = NO;
    _title = [self label:@"Colors & layout" size:28];
    _previewOn = [self label:@"Internet" size:16]; _previewOff = [self label:@"Bluetooth" size:16];
    for (UILabel *label in @[_previewOn,_previewOff]) { label.textAlignment = NSTextAlignmentCenter; label.clipsToBounds = YES; }
    _hue = [LSHueControl new]; _hue.hue = [_draft[@"monetHue"] integerValue];
    [_hue addTarget:self action:@selector(hueChanged) forControlEvents:UIControlEventValueChanged]; [_scroll addSubview:_hue];
    _labels = [NSMutableArray array]; _groups = [NSMutableArray array]; _switches = [NSMutableArray array];
    NSArray *titles = @[@"Palette",@"Theme",@"Tile shape",@"Compact rows",@"Animations",@"Notifications",@"Media"];
    NSArray *names = @[@[@"Neutral",@"Soft",@"Bright",@"Bold"],@[@"Light",@"Dark",@"AMOLED"],@[@"Expressive",@"Round",@"Square"],@[@"One",@"Two"]];
    for (NSUInteger i=0;i<titles.count;i++) {
        [_labels addObject:[self label:titles[i] size:15]];
        if (i < _keys.count) {
            NSMutableArray *group = [NSMutableArray array];
            for (NSString *name in names[i]) {
                UIButton *button = [self button:name action:@selector(pick:) parent:_scroll];
                button.tag = 10*i + group.count; [group addObject:button];
            }
            [_groups addObject:group];
        } else {
            LSMaterialSwitch *control = [LSMaterialSwitch new]; control.tag = i-_keys.count;
            control.accessibilityLabel = titles[i]; control.on = [_draft[_toggles[control.tag]] boolValue];
            [control addTarget:self action:@selector(changeSwitch:) forControlEvents:UIControlEventValueChanged];
            [_scroll addSubview:control]; [_switches addObject:control];
        }
    }
    [self paint];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width, cw = MIN(480,w-32), x = (w-cw)/2;
    _cancel.frame = CGRectMake(x,24,80,38); _apply.frame = CGRectMake(w-x-80,24,80,38);
    _scroll.frame = CGRectMake(0,70,w,self.view.bounds.size.height-70);
    _title.frame = CGRectMake(x,4,cw,38);
    _previewOn.frame = CGRectMake(x,56,cw/2-4,60); _previewOff.frame = CGRectMake(w/2+4,56,cw/2-4,60);
    _hue.frame = CGRectMake(x,128,cw,46);
    CGFloat y = 181;
    for (NSUInteger i=0;i<_groups.count;i++) {
        [_labels[i] setFrame:CGRectMake(x+4,y,cw-8,20)];
        NSArray *group = _groups[i]; CGFloat step = (cw+4)/group.count;
        for (NSUInteger j=0;j<group.count;j++) [group[j] setFrame:CGRectMake(x+step*j,y+26,step-4,40)];
        y += 80;
    }
    for (NSUInteger i=0;i<_switches.count;i++) {
        [_labels[i+_groups.count] setFrame:CGRectMake(x+4,y,cw-76,48)];
        [_switches[i] setFrame:CGRectMake(x+cw-64,y,64,48)]; y += 52;
    }
    _scroll.contentSize = CGSizeMake(w,y+24);
}
- (void)paint {
    NSDictionary *p = LSMonetPalette(_draft);
    self.view.backgroundColor = [_draft[@"theme"] isEqual:@"black"] ? UIColor.blackColor : p[@"surface"];
    _title.textColor = p[@"on_surface"];
    for (UILabel *label in _labels) label.textColor = p[@"on_surface_variant"];
    _previewOn.backgroundColor = _apply.backgroundColor = p[@"primary"];
    _previewOff.backgroundColor = _cancel.backgroundColor = p[@"surface_container_high"];
    _previewOn.textColor = p[@"on_primary"]; _previewOff.textColor = p[@"on_surface"];
    BOOL square = [_draft[@"shape"] isEqual:@"square"];
    _previewOn.layer.cornerRadius = square ? 10 : [_draft[@"shape"] isEqual:@"rounded"] ? 30 : 20;
    _previewOff.layer.cornerRadius = square ? 10 : 30;
    [_apply setTitleColor:p[@"on_primary"] forState:UIControlStateNormal];
    [_cancel setTitleColor:p[@"on_surface"] forState:UIControlStateNormal];
    for (NSArray *group in _groups) for (UIButton *button in group) {
        NSInteger i = button.tag/10, j = button.tag%10;
        BOOL active = [_draft[_keys[i]] isEqual:_choices[i][j]];
        button.backgroundColor = p[active ? @"secondary_container" : @"surface_container_high"];
        [button setTitleColor:p[active ? @"on_secondary_container" : @"on_surface"] forState:UIControlStateNormal];
        button.layer.cornerRadius = active ? 20 : 12;
        button.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
    }
    for (LSMaterialSwitch *control in _switches) control.palette = p;
}
- (void)hueChanged { _draft[@"monetHue"] = @(_hue.hue); [self paint]; }
- (void)pick:(UIButton *)button {
    NSInteger i = button.tag/10; _draft[_keys[i]] = _choices[i][button.tag%10]; [self paint];
}
- (void)changeSwitch:(LSMaterialSwitch *)control { _draft[_toggles[control.tag]] = @(control.on); }
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)apply {
    if (LSWriteOptions(_draft)) [self cancel];
    else _title.text = @"Could not save changes";
}
@end
