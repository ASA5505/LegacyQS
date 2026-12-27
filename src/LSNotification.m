// SPDX-License-Identifier: GPL-3.0-only
#import "LSNotification.h"
#import "LSRuntime.h"
#import "LQSTheme.h"
#import "../shared/LSOptions.h"
#import "../shared/LSMonet.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *TextValue(id object, SEL selector) {
    id value = LSObject(object,selector);
    if ([value isKindOfClass:[NSAttributedString class]]) value = [value string];
    return [value isKindOfClass:[NSString class]] ? value : @"";
}
static id Lookup(id target, SEL selector, NSString *identifier) {
    if (!identifier.length || ![target respondsToSelector:selector]) return nil;
    NSMethodSignature *sig = [target methodSignatureForSelector:selector];
    if (sig.numberOfArguments != 3 || sig.methodReturnType[0] != '@' || [sig getArgumentTypeAtIndex:2][0] != '@') return nil;
    return ((id(*)(id,SEL,id))objc_msgSend)(target,selector,identifier);
}
static UIImage *Image(id value) {
    return [value isKindOfClass:[UIImage class]] && [value size].width > 0 ? value : nil;
}
static UIImage *ApplicationImage(NSString *bundle) {
    SEL selector = @selector(_applicationIconImageForBundleIdentifier:format:scale:);
    Class cls = [UIImage class];
    if ([cls respondsToSelector:selector]) {
        NSMethodSignature *sig = [cls methodSignatureForSelector:selector];
        if (sig.numberOfArguments == 5 && sig.methodReturnType[0] == '@' &&
            [sig getArgumentTypeAtIndex:2][0] == '@' && [sig getArgumentTypeAtIndex:3][0] == 'i' &&
            [sig getArgumentTypeAtIndex:4][0] == @encode(CGFloat)[0]) {
            UIImage *image = Image(((id(*)(id,SEL,id,int,CGFloat))objc_msgSend)(cls,selector,bundle,0,[UIScreen mainScreen].scale));
            if (image) return image;
        }
    }
    id model = LSObject(LSShared(@"SBIconController"),@selector(model));
    id icon = Lookup(model,@selector(applicationIconForBundleIdentifier:),bundle);
    SEL getter = @selector(getIconImage:);
    if (![icon respondsToSelector:getter]) return nil;
    NSMethodSignature *sig = [icon methodSignatureForSelector:getter];
    if (sig.numberOfArguments != 3 || sig.methodReturnType[0] != '@' || [sig getArgumentTypeAtIndex:2][0] != 'i') return nil;
    return Image(((id(*)(id,SEL,int))objc_msgSend)(icon,getter,0));
}
static BOOL IsLabel(NSString *name, NSArray *identifiers) {
    if (!name.length || [identifiers containsObject:name]) return NO;
    return [name rangeOfString:@"."].location == NSNotFound || [name rangeOfString:@" "].location != NSNotFound;
}
NSDictionary *LSNotificationIdentity(id bulletin, id info, id section) {
    NSString *name = nil;
    UIImage *icon = nil;
    @try {
        id list = LSObject(section,@selector(representedListSection));
        NSArray *ids = @[TextValue(info,@selector(originalSectionIdentifier)), TextValue(bulletin,@selector(sectionID)),
                         TextValue(section,@selector(sectionID)), TextValue(section,@selector(listSectionIdentifier)),
                         TextValue(list,@selector(sectionID)), TextValue(section,@selector(identifier))];
        for (NSString *identifier in [NSOrderedSet orderedSetWithArray:ids]) {
            if (!identifier.length) continue;
            id app = Lookup(LSShared(@"SBApplicationController"),@selector(applicationWithBundleIdentifier:),identifier);
            NSString *label = TextValue(app,@selector(displayName));
            if (!label.length || [ids containsObject:label]) {
                id proxy = Lookup(NSClassFromString(@"LSApplicationProxy"),@selector(applicationProxyForIdentifier:),identifier);
                label = TextValue(proxy,@selector(localizedName));
            }
            if (!label.length || [ids containsObject:label]) continue;
            name = label;
            icon = ApplicationImage(identifier);
            break;
        }
        if (!name) {
            for (NSString *label in @[TextValue(list,@selector(displayName)), TextValue(section,@selector(displayName)),
                                      TextValue(bulletin,@selector(sectionDisplayName)), TextValue(bulletin,@selector(header))]) {
                if (IsLabel(label,ids)) { name = label; break; }
            }
        }
        if (!icon) icon = Image(LSObject(info,@selector(icon))) ?: Image(LSObject(info,@selector(iconImage))) ?:
                          Image(LSObject(list,@selector(iconImage))) ?: Image(LSObject(section,@selector(iconImage)));
    } @catch (NSException *exception) { NSLog(@"[LegacyQS] app identity: %@",exception.name); }
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithObject:name ?: @"Notifications" forKey:@"name"];
    if (icon) result[@"icon"] = icon;
    return result;
}

@interface LSNotificationRow ()
@property(nonatomic) BOOL compact;
@end
@implementation LSNotificationRow {
    UILabel *_app, *_title, *_message, *_letter;
    UIImageView *_icon;
    UIView *_grip;
}
- (UILabel *)label:(CGFloat)size weight:(CGFloat)weight color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.font = [LQSTheme sansWithSize:size weight:weight]; label.textColor = color;
    label.userInteractionEnabled = NO; [self addSubview:label]; return label;
}
- (instancetype)initWithFrame:(CGRect)frame {
    return [self initWithFrame:frame compact:NO colors:nil];
}
- (instancetype)initWithFrame:(CGRect)frame compact:(BOOL)compact colors:(NSDictionary *)colors {
    if (!(self = [super initWithFrame:frame])) return nil;
    _compact = compact;
    UIColor *primary = colors[@"primary"] ?: [LQSTheme primary];
    UIColor *ink = colors[@"on_surface"] ?: [LQSTheme onSurface];
    UIColor *secondary = colors[@"on_surface_variant"] ?: [LQSTheme onSurfaceVariant];
    self.backgroundColor = colors[@"surface_container_high"] ?: [LQSTheme surfaceEffect1];
    self.layer.cornerRadius = compact ? 21 : 24;
    _icon = [UIImageView new]; _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.clipsToBounds = YES; [self addSubview:_icon];
    _letter = [self label:17 weight:600 color:colors[@"on_primary"] ?: [LQSTheme onPrimary]];
    _letter.textAlignment = NSTextAlignmentCenter; _letter.backgroundColor = primary; _letter.clipsToBounds = YES;
    _app = [self label:compact ? 11 : 12 weight:600 color:primary];
    _title = [self label:compact ? 14 : 16 weight:600 color:ink];
    _message = [self label:compact ? 13 : 14 weight:400 color:secondary];
    _message.numberOfLines = compact ? 1 : 2;
    if (compact) {
        self.userInteractionEnabled = NO; self.accessibilityElementsHidden = YES;
        _grip = [UIView new]; _grip.backgroundColor = secondary; _grip.layer.cornerRadius = 1.5;
        [self addSubview:_grip];
    } else { self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; }
    return self;
}
- (void)displayName:(NSString *)name icon:(UIImage *)image title:(NSString *)title message:(NSString *)message {
    _icon.image = image; _letter.hidden = image != nil;
    _letter.text = !image && name.length ? [[name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]] uppercaseString] : nil;
    _app.text = name;
    BOOL repeated = [title isEqual:name] || !title.length;
    _title.text = repeated && message.length ? message : title;
    _message.text = repeated ? @"" : message;
    if (!self.compact) self.accessibilityLabel = [@[name ?: @"",_title.text ?: @"",_message.text ?: @""] componentsJoinedByString:@", "];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    CGFloat side = self.compact ? MIN(36,h-12) : 40, pad = self.compact ? 12 : 16;
    _icon.frame = _letter.frame = CGRectMake(pad, self.compact ? (h-side)/2 : 14, side, side);
    _icon.layer.cornerRadius = side*0.24; _letter.layer.cornerRadius = side/2;
    CGFloat x = pad+side+12, width = MAX(0,w-x-pad);
    _grip.frame = CGRectMake((w-32)/2,h-6,32,3);
    BOOL two = _message.text.length > 0;
    BOOL inlineApp = self.compact && h < 66 && two;
    CGFloat top = self.compact ? MAX(2,(h-(two && !inlineApp ? 48 : 34)-5)/2) : 10;
    CGFloat first = self.compact ? 15 : 18, second = self.compact ? 17 : 21;
    CGFloat appWidth = inlineApp ? MIN(width*0.39,ceil([_app sizeThatFits:CGSizeMake(width,first)].width)) : width;
    _app.frame = CGRectMake(x,top,appWidth,first);
    CGFloat indent = inlineApp ? appWidth+7 : 0;
    _title.frame = CGRectMake(x+indent,inlineApp ? top-1 : top+first,width-indent,second);
    CGFloat y = CGRectGetMaxY(_title.frame)+(self.compact ? 0 : 2);
    _message.frame = CGRectMake(x,y,width,MAX(0,h-y-(self.compact ? 7 : 8)));
}
@end

// A passive face over the collapsed iOS banner. Keep the system's hit targets,
// lifetime, accessibility tree and pull-down controller intact.
@interface LSBannerFace : LSNotificationRow
@property(nonatomic,weak) id source;
@property(nonatomic,strong) NSDictionary *identity;
@property(nonatomic,strong) CAShapeLayer *outlineMask;
@end
@implementation LSBannerFace
@end

static char bannerKey;
static __weak UIView *activeContext;
void LSRemoveBanner(UIView *context) {
    if (!context) return;
    LSBannerFace *face = objc_getAssociatedObject(context,&bannerKey);
    if (!face) return;
    if (context.layer.mask == face.outlineMask) context.layer.mask = nil;
    [face removeFromSuperview];
    objc_setAssociatedObject(context,&bannerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (activeContext == context) activeContext = nil;
}
void LSRemoveActiveBanner(void) { LSRemoveBanner(activeContext); }

static BOOL RenderCollapsedBanner(UIView *context) {
    CGRect bounds = context.bounds;
    if (bounds.size.width < 220 || bounds.size.height < 50 || bounds.size.height > 150) return NO;
    id content = LSIvarObject(context,"_contentView");
    if (![content isKindOfClass:NSClassFromString(@"SBDefaultBannerView")]) return NO;
    id source = LSIvarObject(content,"_viewSource");
    if (![source isKindOfClass:NSClassFromString(@"SBBulletinBannerItem")]) return NO;
    BOOL pulled = NO, preview = NO;
    if (!LSReadFlag(context,@selector(isPulledDown),&pulled) || pulled || !LSUnlocked() || !LSEnabled()) return NO;
    SEL percent = @selector(percentPulledDown);
    NSMethodSignature *sig = [context methodSignatureForSelector:percent];
    if (sig.numberOfArguments != 2 || sig.methodReturnType[0] != @encode(CGFloat)[0] ||
        ((CGFloat(*)(id,SEL))objc_msgSend)(context,percent) > 0) return NO;
    if (LSIvarObject(content,"_secondaryContentView") || LSIvarObject(context,"_accessoryView")) return NO;
    // Never use seedBulletin.message or the alternate text. The system may
    // have suppressed a preview even while the device is unlocked.
    if (!LSReadFlag(source,@selector(showMessagePreview),&preview)) return NO;
    id text = LSIvarObject(content,"_textView");
    NSString *title = TextValue(text,@selector(primaryText));
    NSString *message = preview ? TextValue(text,@selector(secondaryText)) : @"";
    if (preview && !message.length) message = TextValue(text,@selector(subtitleText));
    if (!title.length && !message.length) return NO;
    LSBannerFace *face = objc_getAssociatedObject(context,&bannerKey);
    if (context.layer.mask && context.layer.mask != face.outlineMask) return NO;
    if (face && face.source != source) { LSRemoveBanner(context); face = nil; }
    CGRect frame = CGRectInset(bounds,8,3);
    if (!face) {
        NSDictionary *colors = LSMonetPalette(LSReadOptions());
        face = [[LSBannerFace alloc] initWithFrame:frame compact:YES colors:colors];
        face.source = source;
        face.identity = LSNotificationIdentity(LSObject(source,@selector(seedBulletin)),source,nil);
        face.outlineMask = [CAShapeLayer layer];
        objc_setAssociatedObject(context,&bannerKey,face,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        activeContext = context;
        [context addSubview:face];
    }
    UIImageView *nativeIcon = LSIvarObject(content,"_iconImageView");
    UIImage *icon = face.identity[@"icon"];
    if (!icon && [nativeIcon isKindOfClass:[UIImageView class]]) icon = nativeIcon.image;
    [face displayName:face.identity[@"name"] icon:icon title:title message:message];
    if (context.subviews.lastObject != face) [context bringSubviewToFront:face];
    if (!CGRectEqualToRect(face.frame,frame) || context.layer.mask != face.outlineMask) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        face.frame = frame;
        face.outlineMask.frame = bounds;
        face.outlineMask.path = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(frame,-bounds.origin.x,-bounds.origin.y) cornerRadius:face.layer.cornerRadius].CGPath;
        context.layer.mask = face.outlineMask;
        [CATransaction commit];
    }
    return YES;
}
void LSLayoutBanner(UIView *context) {
    @try { if (!RenderCollapsedBanner(context)) LSRemoveBanner(context); }
    @catch (NSException *exception) {
        LSRemoveBanner(context);
        NSLog(@"[LegacyQS] banner fallback: %@",exception.name);
    }
}
