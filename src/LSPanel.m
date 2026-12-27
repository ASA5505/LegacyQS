// SPDX-License-Identifier: GPL-3.0-only
#import "LSNotification.h"
#import "LSPanel.h"
#import "LSRuntime.h"
#import "LSBrightness.h"
#import "LSCustomization.h"
#import "../shared/LSOptions.h"
#import "LQSViews.h"
#import "LQSTheme.h"
#import "LQSVectorIcon.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>

// Reserve equal space around the slider and keep four rows on the 4s.
static const CGFloat LSLevelHeight = 52;
static const CGFloat LSLevelGap = 20;
static const CGFloat LSPagerGap = 8;
static const CGFloat LSGridTail = LSPagerGap + 40 + 22;

// LineageQS's logical 375pt layout is scaled as a unit on 320pt iPhones.
static CGFloat Clamp(CGFloat value) { return MAX(0, MIN(1, value)); }
static CGFloat Mix(CGFloat a, CGFloat b, CGFloat q) { return a + (b - a) * q; }
static CGFloat Range(CGFloat q, CGFloat a, CGFloat b) { return Clamp((q - a) / (b - a)); }
static UILabel *Text(CGFloat size, CGFloat weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = [LQSTheme sansWithSize:size weight:weight];
    label.textColor = color;
    return label;
}
static UIButton *Pill(NSString *title, id owner, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[LQSTheme onSurface] forState:UIControlStateNormal];
    button.titleLabel.font = [LQSTheme sansWithSize:14 weight:500];
    button.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 16);
    button.backgroundColor = [LQSTheme surfaceEffect1];
    button.layer.cornerRadius = 20;
    [button addTarget:owner action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

@interface LSPanel () <UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIView *canvas;
@property(nonatomic,strong) UIView *content;
@property(nonatomic,strong) UIView *grid;
@property(nonatomic,strong) LQSHeaderView *header;
@property(nonatomic,strong) LQSBrightnessView *brightness;
@property(nonatomic,strong) NSArray *tiles;
@property(nonatomic,strong) NSArray *cells;
@property(nonatomic,strong) NSDictionary *options;
@property(nonatomic) NSInteger totalRows;
@property(nonatomic,strong) UIView *overlay;
@property(nonatomic,strong) LQSIconButton *editButton;
@property(nonatomic) BOOL nativeDismissal;
@property(nonatomic) CGPoint nativeDismissStart;
@property(nonatomic) BOOL nativeDismissAttempted;
@property(nonatomic,strong) NSMutableDictionary *tileStates;
@property(nonatomic,strong) LQSTileView *pressedTile;
@property(nonatomic,strong) UIScrollView *notifications;
@property(nonatomic,strong) UIView *notificationBackground;
@property(nonatomic,strong) UILabel *empty;
@property(nonatomic,strong) UIButton *clear;
@property(nonatomic,strong) NSArray *notificationRows;
@property(nonatomic,strong) NSArray *groups;
@property(nonatomic,strong) NSArray *notificationSignature;
@property(nonatomic,strong) UIView *mediaCard;
@property(nonatomic,strong) UILabel *mediaTitle;
@property(nonatomic,strong) UILabel *mediaArtist;
@property(nonatomic,strong) UIButton *mediaPlay;
@property(nonatomic,strong) NSArray *mediaButtons;
@property(nonatomic) BOOL hasMedia;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) CADisplayLink *motion;
@property(nonatomic,strong) UIPanGestureRecognizer *pan;
@property(nonatomic,strong) UIPanGestureRecognizer *pagePan;
@property(nonatomic,strong) CADisplayLink *pageMotion;
@property(nonatomic,strong) LQSPageDots *pageDots;
@property(nonatomic) CGFloat page;
@property(nonatomic) CGFloat pageStart;
@property(nonatomic) CGFloat pageFrom;
@property(nonatomic) CGFloat pageTo;
@property(nonatomic) CFTimeInterval pageTime;
@property(nonatomic) CGFloat scale;
@property(nonatomic) CGFloat q;
@property(nonatomic) CGFloat qFrom;
@property(nonatomic) CGFloat qTo;
@property(nonatomic) CGFloat dragStart;
@property(nonatomic) CGFloat dragY;
@property(nonatomic) NSInteger listMode;
@property(nonatomic) BOOL listDecided;
@property(nonatomic) CFTimeInterval motionStart;
@property(nonatomic) CFTimeInterval motionDuration;
@property(nonatomic) CGFloat lastBrightnessValue;
@property(nonatomic) BOOL nativeBrightnessDragging;
@end

@implementation LSPanel
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [LQSVectorIcon setResourceDirectory:[[LQSTheme resourceRoot] stringByAppendingPathComponent:@"vectors"]];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _options = LSReadOptions(); [LQSTheme loadOptions:_options];
    self.backgroundColor = [LQSTheme panelBackground];
    self.clipsToBounds = YES;
    _canvas = [UIView new]; _canvas.clipsToBounds = YES; [self addSubview:_canvas];
    _content = [UIView new]; [_canvas addSubview:_content];
    _header = [LQSHeaderView new]; [_content addSubview:_header];
    _grid = [UIView new]; _grid.clipsToBounds = YES; [_content addSubview:_grid];
    _brightness = [LQSBrightnessView new]; _brightness.showAuto = NO;
    [_brightness addTarget:self action:@selector(brightnessChanged:) forControlEvents:UIControlEventValueChanged];
    __weak typeof(self) weakSelf = self;
    _brightness.onDragChanged = ^(BOOL dragging) { [weakSelf brightnessTrackingChanged:dragging]; };
    _brightness.onDragValueChanged = ^(CGFloat value) { if (weakSelf.nativeBrightnessDragging) LSBrightnessUpdate(value); };
    [_content addSubview:_brightness];
    _tileStates = [NSMutableDictionary new];
    [self rebuildTiles];
    _notifications = [UIScrollView new]; _notifications.alwaysBounceVertical = YES; _notifications.showsVerticalScrollIndicator = NO; _notifications.clipsToBounds = YES;
    [_content addSubview:_notifications];
    _notificationBackground = [UIView new]; _notificationBackground.backgroundColor = [LQSTheme notificationBackground]; _notificationBackground.layer.cornerRadius = 28; _notificationBackground.userInteractionEnabled = NO;
    [_notifications addSubview:_notificationBackground];
    _empty = Text(16, 400, [LQSTheme onSurfaceVariant]); _empty.textAlignment = NSTextAlignmentCenter; [_notifications addSubview:_empty];
    _clear = Pill(@"Clear all", self, @selector(clearNotifications)); [_notifications addSubview:_clear];
    _mediaCard = [UIView new]; _mediaCard.backgroundColor = [LQSTheme mediaBackground]; _mediaCard.layer.cornerRadius = 24; [_content addSubview:_mediaCard];
    _mediaTitle = Text(16, 600, [LQSTheme onSurface]); [_mediaCard addSubview:_mediaTitle];
    _mediaArtist = Text(13, 400, [LQSTheme onSurfaceVariant]); [_mediaCard addSubview:_mediaArtist];
    NSMutableArray *mediaButtons = [NSMutableArray array];
    NSArray *mediaIcons = @[@"ic_media_prev", @"ic_media_play_button", @"ic_media_next"];
    for (NSUInteger i = 0; i < 3; i++) {
        UIButton *button = Pill(@"", self, @selector(mediaPressed:)); button.tag = (NSInteger)i - 1;
        button.tintColor = i == 1 ? [LQSTheme onPrimary] : [LQSTheme onSurface];
        button.backgroundColor = i == 1 ? [LQSTheme primary] : [LQSTheme surfaceEffect1];
        [button setImage:[LQSVectorIcon imageNamed:mediaIcons[i] side:28] forState:UIControlStateNormal];
        if (i == 1) _mediaPlay = button;
        [_mediaCard addSubview:button]; [mediaButtons addObject:button];
    }
    _mediaButtons = mediaButtons; _mediaCard.hidden = YES;
    _pageDots = [LQSPageDots new]; _pageDots.userInteractionEnabled = NO; [_content addSubview:_pageDots];
    _editButton = [[LQSIconButton alloc] initWithIcon:@"ic_edit" side:20]; _editButton.accessibilityLabel = @"Edit tiles";
    [_editButton addTarget:self action:@selector(editTiles) forControlEvents:UIControlEventTouchUpInside]; _editButton.fill = UIColor.clearColor; [_content addSubview:_editButton];
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(verticalPan:)]; _pan.delegate = self; [_canvas addGestureRecognizer:_pan];
    [_notifications.panGestureRecognizer addTarget:self action:@selector(listPan:)];
    _pagePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pageDragged:)]; _pagePan.delegate = self; [_grid addGestureRecognizer:_pagePan];
    UITapGestureRecognizer *headerTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(headerTapped)]; [_header addGestureRecognizer:headerTap];
    _lastBrightnessValue = -1;
    return self;
}

- (BOOL)matchesCurrentOptions {
    NSDictionary *updated = LSReadOptions();
    NSMutableDictionary *visual = [updated mutableCopy], *previous = [self.options mutableCopy];
    [visual removeObjectForKey:@"flashlightLevel"]; [previous removeObjectForKey:@"flashlightLevel"];
    BOOL same = [visual isEqual:previous]; if (same) self.options = updated;
    return same;
}
- (void)prepareForReuse {
    [self stopMotion]; [self stopPageMotion]; self.page = 0; self.nativeDismissal = NO; self.pressedTile = nil; self.listMode = 0;
    [self.overlay removeFromSuperview]; self.overlay = nil;
    self.q = 0;
    self.groups = nil; self.notificationSignature = nil;
    for (UIView *row in self.notificationRows) [row removeFromSuperview]; self.notificationRows = nil;
    self.hasMedia = NO; self.mediaTitle.text = nil; self.mediaArtist.text = nil;
    self.notifications.contentOffset = CGPointZero;
}
- (void)rebuildTiles {
    for (UIView *tile in self.tiles) [tile removeFromSuperview];
    [self.tileStates removeAllObjects]; self.pressedTile = nil;
    NSMutableArray *tiles = [NSMutableArray array], *cells = [NSMutableArray array];
    NSInteger row = 0, col = 0;
    __weak typeof(self) weakSelf = self;
    for (NSString *identifier in self.options[@"tileOrder"]) {
        LQSTileSpec *spec = LSTileSpecForIdentifier(identifier);
        if ([self.options[@"hiddenTiles"] containsObject:identifier] || !spec) continue;
        LQSTileSize size = [self.options[@"smallTiles"] containsObject:identifier] ? LQSTileSizeSmall : LQSTileSizeLarge;
        NSInteger span = size == LQSTileSizeSmall ? 1 : 2;
        if (col + span > 4) { row++; col = 0; }
        [cells addObject:[NSValue valueWithCGRect:CGRectMake(col, row, span, 1)]]; col += span;
        LQSTileView *tile = [[LQSTileView alloc] initWithSpec:spec size:size];
        tile.onPress = ^(LQSTileView *pressed, BOOL down) { [weakSelf tile:pressed pressed:down]; };
        [tile addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
        if ([@[@"Wi-Fi", @"Bluetooth", @"Flashlight", @"Do Not Disturb", @"Hotspot"] containsObject:identifier]) {
            UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tileHeld:)];
            hold.minimumPressDuration = 0.45; hold.cancelsTouchesInView = YES;
            [tile addGestureRecognizer:hold];
        }
        [self.grid addSubview:tile]; [tiles addObject:tile];
    }
    self.cells = cells; self.tiles = tiles; self.totalRows = MAX(1, row + 1); self.page = 0;
    [self setNeedsLayout];
}
- (NSInteger)compactRows { return MIN(self.totalRows, MAX(1, [self.options[@"compactRows"] integerValue])); }
- (NSInteger)rowsPerPage {
    CGFloat h = self.content.bounds.size.height;
    if (h < 100) return 4;
    return MAX(2, MIN(4, (NSInteger)((h - [self expandedTop] - LSGridTail + 8) / 80)));
}
- (NSInteger)pageCount { return MAX(1, (self.totalRows + [self rowsPerPage] - 1) / [self rowsPerPage]); }
- (NSInteger)expandedRows { return MIN(self.totalRows, [self rowsPerPage]); }
- (CGFloat)heightForRows:(NSInteger)rows { return rows * 72 + MAX(0, rows - 1) * 8; }
- (BOOL)isExtraTileAtIndex:(NSUInteger)index { return index < self.cells.count && [self.cells[index] CGRectValue].origin.y >= [self compactRows]; }

#pragma mark - Layout and animations
- (void)layoutSubviews {
    [super layoutSubviews]; CGSize bounds = self.bounds.size;
    if (bounds.width < 80 || bounds.height < 80) return;
    // Use 375 logical points in portrait, and preserve a generous landscape touch target.
    self.scale = MIN(1, bounds.width / 375.0);
    if (bounds.width > bounds.height) self.scale = MIN(1, bounds.height / 500.0);
    CGSize logical = CGSizeMake(bounds.width / self.scale, bounds.height / self.scale);
    self.canvas.bounds = (CGRect){CGPointZero, logical}; self.canvas.center = CGPointMake(bounds.width / 2, bounds.height / 2);
    self.canvas.transform = CGAffineTransformMakeScale(self.scale, self.scale);
    self.content.bounds = self.canvas.bounds; self.content.center = CGPointMake(logical.width / 2, logical.height / 2);
    [self layoutAll]; self.overlay.frame = self.canvas.bounds;
}
- (CGFloat)compactTop { return self.header.collapsedHeight + 8; }
- (CGFloat)compactBottom { return [self compactTop] + [self heightForRows:[self compactRows]] + 24 + (self.hasMedia ? 132 : 0); }
- (CGFloat)expandedTop { return self.header.expandedHeight + 2 * LSLevelGap + LSLevelHeight; }
- (CGFloat)expandedBottom { return [self expandedTop] + [self heightForRows:[self expandedRows]] + LSGridTail; }
- (CGFloat)travel { return MAX(100, [self expandedBottom] - [self compactBottom]); }
- (void)layoutTiles {
    CGFloat w = self.content.bounds.size.width, inset = 16, gap = 8, cw = (w - inset * 2 - gap * 3) / 4;
    NSUInteger pressedIndex = self.pressedTile ? [self.tiles indexOfObjectIdenticalTo:self.pressedTile] : NSNotFound;
    CGRect pressedCell = pressedIndex < self.cells.count ? [self.cells[pressedIndex] CGRectValue] : CGRectNull;
    for (NSUInteger index = 0; index < self.tiles.count; index++) {
        LQSTileView *tile = self.tiles[index]; CGRect cell = [self.cells[index] CGRectValue];
        BOOL extra = [self isExtraTileAtIndex:index];
        NSInteger row = (NSInteger)cell.origin.y, page = row / [self rowsPerPage];
        CGFloat x = inset + cell.origin.x * (cw + gap) + (page - self.page * self.q) * w, width = cell.size.width * cw + (cell.size.width - 1) * gap;
        // Preserve the original neighbour bounce when both tiles share a row.
        if (!CGRectIsNull(pressedCell) && pressedCell.size.width == 2 && cell.size.width == 2 && cell.origin.y == pressedCell.origin.y) {
            BOOL leftPress = pressedCell.origin.x == 0;
            if (tile == self.pressedTile) { width += 8; if (!leftPress) x -= 8; }
            else { width -= 8; if (leftPress) x += 8; }
        }
        tile.frame = CGRectMake(x, (row % [self rowsPerPage]) * 80, width, 72);
        tile.alpha = extra ? Range(self.q, 0.43, 0.95) : 1;
        tile.hidden = (extra && self.q <= 0.43) || x + width < 0 || x > w;
        tile.userInteractionEnabled = (!extra || self.q > 0.95) && !self.pageMotion && self.pagePan.state != UIGestureRecognizerStateChanged;
    }
}
- (void)layoutAll {
    CGFloat w = self.content.bounds.size.width, h = self.content.bounds.size.height;
    if (w < 80 || h < 80) return;
    CGFloat q = self.q;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.header.frame = CGRectMake(0, 0, w, self.header.expandedHeight); self.header.expansion = q;
    CGFloat gridTop = Mix([self compactTop], [self expandedTop], q);
    self.grid.frame = CGRectMake(0, gridTop, w, Mix([self heightForRows:[self compactRows]], [self heightForRows:[self expandedRows]], q) + 1);
    CGFloat pagerY = CGRectGetMaxY(self.grid.frame) - 1 + LSPagerGap;
    // Reveal only in the opening between the date and the first row.
    CGFloat reveal = Range(q, 0.50, 0.95);
    CGFloat visibleHeight = LSLevelHeight * reveal;
    self.brightness.bounds = CGRectMake(0, 0, w - 32, LSLevelHeight);
    self.brightness.center = CGPointMake(w / 2, (self.header.expandedHeight + gridTop) / 2);
    self.brightness.transform = CGAffineTransformMakeScale(1, MAX(0.001, visibleHeight / LSLevelHeight));
    self.brightness.alpha = reveal; self.brightness.hidden = reveal <= 0;
    self.brightness.userInteractionEnabled = q > 0.95;
    [self layoutTiles];
    self.mediaCard.frame = CGRectMake(16, Mix([self compactTop] + [self heightForRows:[self compactRows]] + 12, [self expandedTop] + [self heightForRows:[self expandedRows]] + 12, q), w - 32, 120);
    self.mediaCard.alpha = 1 - Range(q, 0, 0.5); self.mediaCard.hidden = !self.hasMedia || q >= 0.5;
    self.mediaCard.userInteractionEnabled = q < 0.05;
    if (self.hasMedia) {
        CGFloat mw = w - 32, center = mw / 2;
        self.mediaTitle.frame = CGRectMake(16, 10, mw - 32, 24);
        self.mediaArtist.frame = CGRectMake(16, 34, mw - 32, 18);
        [self.mediaButtons[0] setFrame:CGRectMake(center - 100, 60, 48, 48)];
        [self.mediaButtons[1] setFrame:CGRectMake(center - 42, 60, 84, 48)];
        [self.mediaButtons[2] setFrame:CGRectMake(center + 52, 60, 48, 48)];
    }
    CGFloat compactNotificationTop = [self compactBottom] + 12;
    CGFloat notificationTop = Mix(compactNotificationTop, [self expandedBottom] + 16, q);
    CGSize oldListSize = self.notifications.bounds.size;
    self.notifications.frame = CGRectMake(0, notificationTop, w, MAX(0, h - compactNotificationTop));
    self.notifications.alpha = 1 - Range(q, 0, 0.5);
    self.notifications.userInteractionEnabled = q < 0.05 || self.listMode != 0;
    self.notifications.hidden = ![self.options[@"showNotifications"] boolValue] || (q >= 0.5 && self.listMode == 0);
    self.editButton.alpha = self.pageDots.alpha = Range(q,0.72,1);
    self.editButton.hidden = self.pageDots.hidden = q <= 0.72;
    self.editButton.userInteractionEnabled = q > 0.95;
    self.editButton.frame = CGRectMake(w-56,pagerY,40,40);
    self.pageDots.frame = CGRectMake(60,pagerY,w-120,40);
    self.pageDots.pages = [self pageCount]; self.pageDots.position = self.page;
    if (!CGSizeEqualToSize(oldListSize, self.notifications.bounds.size)) [self layoutNotifications];
    [CATransaction commit];
}
- (void)setQ:(CGFloat)q {
    _q = Clamp(q);
    if (_q < 0.05 && self.page != 0) { [self stopPageMotion]; self.page = 0; }
    [self layoutAll];
}
- (void)stopPageMotion { [self.pageMotion invalidate]; self.pageMotion = nil; }
- (void)pageDragged:(UIPanGestureRecognizer *)gesture {
    CGFloat width = self.content.bounds.size.width;
    if (gesture.state == UIGestureRecognizerStateBegan) { [self stopPageMotion]; self.pageStart = self.page; }
    if (gesture.state == UIGestureRecognizerStateChanged) {
        CGFloat next = self.pageStart - [gesture translationInView:self.grid].x / MAX(1, width);
        self.page = MAX(0, MIN([self pageCount] - 1, next)); [self layoutTiles]; self.pageDots.position = self.page;
    }
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        CGFloat velocity = [gesture velocityInView:self.grid].x;
        CGFloat target = gesture.state == UIGestureRecognizerStateCancelled ? round(self.pageStart) : fabs(velocity) > 250 ? round(self.pageStart) + (velocity < 0 ? 1 : -1) : round(self.page);
        target = MAX(0, MIN([self pageCount] - 1, target));
        if (![LQSTheme animationsEnabled]) { self.page = target; [self layoutTiles]; self.pageDots.position = target; return; }
        self.pageFrom = self.page; self.pageTo = target; self.pageTime = CACurrentMediaTime();
        self.pageMotion = [CADisplayLink displayLinkWithTarget:self selector:@selector(pageTick:)]; self.pageMotion.frameInterval = 2;
        [self.pageMotion addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}
- (void)pageTick:(CADisplayLink *)link {
    CGFloat q = Clamp((CACurrentMediaTime() - self.pageTime) / 0.25);
    self.page = Mix(self.pageFrom, self.pageTo, LQSCubic(0.2, 0, 0.2, 1, q));
    if (q >= 1) [self stopPageMotion];
    [self layoutTiles]; self.pageDots.position = self.page;
}
- (void)stopMotion { [self.motion invalidate]; self.motion = nil; }
- (void)animateQ:(CGFloat)target velocity:(CGFloat)velocity {
    [self stopMotion]; self.qFrom = self.q; self.qTo = target;
    CGFloat distance = fabs(target - self.q) * [self travel];
    if (distance < 1 || ![LQSTheme animationsEnabled]) { self.q = target; return; }
    self.motionDuration = fabs(velocity) < 1 ? 0.368 : MAX(0.15, MIN(0.4, distance / fabs(velocity) * 2));
    self.motionStart = CACurrentMediaTime();
    self.motion = [CADisplayLink displayLinkWithTarget:self selector:@selector(motionTick:)]; self.motion.frameInterval = 2;
    [self.motion addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)motionTick:(CADisplayLink *)link {
    CGFloat fraction = Clamp((CACurrentMediaTime() - self.motionStart) / self.motionDuration);
    self.q = Mix(self.qFrom, self.qTo, LQSCubic(0.3, 0, 0.1, 1, fraction));
    if (fraction >= 1) [self stopMotion];
}
- (void)didMoveToWindow {
    [super didMoveToWindow]; [self.timer invalidate]; self.timer = nil;
    if (!self.window) { [self stopMotion]; [self stopPageMotion]; if (self.nativeBrightnessDragging) { self.nativeBrightnessDragging = NO; LSBrightnessCancel(); } return; }
    self.timer = [NSTimer scheduledTimerWithTimeInterval:4 target:self selector:@selector(refreshIfIdle) userInfo:nil repeats:YES];
    [self layoutAll];
}

#pragma mark - Gestures
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (recognizer == self.pan && self.overlay) return NO;
    if (recognizer == self.pan && self.q > 0.95 && [touch.view isDescendantOfView:self.brightness]) return NO;
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (recognizer == self.pagePan) {
        CGPoint velocity = [self.pagePan velocityInView:self.grid];
        return !self.overlay && self.q > 0.95 && [self pageCount] > 1 && fabs(velocity.x) > fabs(velocity.y);
    }
    if (recognizer != self.pan) return YES;
    if (self.overlay) return NO;
    CGPoint velocity = [self.pan velocityInView:self.canvas], point = [self.pan locationInView:self.content];
    if (fabs(velocity.y) <= fabs(velocity.x)) return NO;
    if (self.q > 0.95 && CGRectContainsPoint(self.brightness.frame, point)) return NO;
    if (self.q < 0.05 && !self.notifications.hidden && CGRectContainsPoint(self.notifications.frame, point)) return NO;
    return YES;
}
- (void)prepareDismissGesture:(UIPanGestureRecognizer *)gesture {
    self.nativeDismissal = NO; self.nativeDismissAttempted = NO;
    CGPoint point = [gesture locationInView:self.window], translation = [gesture translationInView:self.window];
    self.nativeDismissStart = CGPointMake(point.x - translation.x, MAX(41, point.y - translation.y));
}
- (void)updateDismissGesture:(UIPanGestureRecognizer *)gesture {
    if (!self.nativeDismissAttempted) {
        self.nativeDismissAttempted = YES;
        if (self.beginNativeDismiss) self.nativeDismissal = self.beginNativeDismiss(self.nativeDismissStart);
    }
    if (self.nativeDismissal && self.updateNativeDismiss) {
        CGPoint translation = [gesture translationInView:self.window];
        CGPoint location = CGPointMake(self.nativeDismissStart.x + translation.x, self.nativeDismissStart.y + translation.y);
        self.updateNativeDismiss(location, [gesture velocityInView:self.window]);
    }
}
- (void)finishDismissGesture:(UIPanGestureRecognizer *)gesture cancelled:(BOOL)cancelled distance:(CGFloat)distance {
    CGPoint velocity = [gesture velocityInView:self.window];
    BOOL native = self.nativeDismissal; self.nativeDismissal = NO; self.nativeDismissAttempted = NO;
    if (native && self.endNativeDismiss) self.endNativeDismiss(velocity, cancelled);
    else if (!cancelled && (distance > 56 || velocity.y < -125)) [self closeShade];
}
- (void)verticalPan:(UIPanGestureRecognizer *)pan {
    CGFloat physicalY = [pan translationInView:self.window].y;
    CGFloat dy = physicalY / MAX(0.1, self.scale), vy = [pan velocityInView:self.window].y / MAX(0.1, self.scale);
    if (pan.state == UIGestureRecognizerStateBegan) { [self stopMotion]; self.dragStart = self.q; self.pressedTile = nil; [self prepareDismissGesture:pan]; }
    if (pan.state == UIGestureRecognizerStateChanged) {
        if (self.nativeDismissAttempted || (self.dragStart < 0.01 && dy < 0)) [self updateDismissGesture:pan];
        else self.q = self.dragStart + dy / [self travel];
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL cancelled = pan.state == UIGestureRecognizerStateCancelled;
        if (self.nativeDismissAttempted || (self.dragStart < 0.01 && dy < 0)) [self finishDismissGesture:pan cancelled:cancelled distance:-physicalY];
        else [self animateQ:cancelled ? self.dragStart : (fabs(vy) < 125 ? self.q > 0.5 : vy > 0) velocity:vy];
    }
}
- (void)listPan:(UIPanGestureRecognizer *)pan {
    CGFloat dy = [pan translationInView:self.window].y / MAX(0.1, self.scale), vy = [pan velocityInView:self.window].y / MAX(0.1, self.scale);
    CGFloat max = MAX(0, self.notifications.contentSize.height - self.notifications.bounds.size.height);
    if (pan.state == UIGestureRecognizerStateBegan) { self.listMode = 0; self.listDecided = NO; [self stopMotion]; [self prepareDismissGesture:pan]; }
    if (pan.state == UIGestureRecognizerStateChanged) {
        if (!self.listDecided && fabs(dy) > 2) {
            self.listDecided = YES; self.dragY = dy;
            if (dy > 0 && self.notifications.contentOffset.y <= 1) self.listMode = 1;
            else if (dy < 0 && self.notifications.contentOffset.y >= max - 1) self.listMode = 2;
        }
        if (self.listMode == 1) { self.notifications.contentOffset = CGPointZero; self.q = (dy - self.dragY) / [self travel]; }
        else if (self.listMode == 2) { self.notifications.contentOffset = CGPointMake(0, max); [self updateDismissGesture:pan]; }
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL cancelled = pan.state == UIGestureRecognizerStateCancelled;
        if (self.listMode == 1) [self animateQ:cancelled ? 0 : (fabs(vy) < 125 ? self.q > 0.5 : vy > 0) velocity:vy];
        if (self.listMode == 2) [self finishDismissGesture:pan cancelled:cancelled distance:(self.dragY - dy) * self.scale];
        self.listMode = 0;
    }
}
- (void)headerTapped { [self animateQ:self.q > 0.5 ? 0 : 1 velocity:0]; }
- (void)closeShade { [self stopMotion]; if (self.dismiss) self.dismiss(); }
- (void)openNative { if (self.showNative) self.showNative(); }
- (void)openSettingsURL:(NSString *)url {
    [self dismissOverlay]; [self closeShade];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        NSURL *target = [NSURL URLWithString:url];
        SEL selector = NSSelectorFromString(@"applicationOpenURL:");
        if ([app respondsToSelector:selector]) ((void(*)(id,SEL,id))objc_msgSend)(app, selector, target); else [app openURL:target];
    });
}
- (void)presentOverlay:(UIView *)overlay {
    [self.overlay removeFromSuperview]; self.overlay = overlay;
    overlay.frame = self.canvas.bounds; [self.canvas addSubview:overlay];
    if ([LQSTheme animationsEnabled]) { overlay.alpha = 0; [UIView animateWithDuration:0.18 animations:^{ overlay.alpha = 1; }]; }
}
- (void)dismissOverlay {
    UIView *overlay = self.overlay; self.overlay = nil; [overlay removeFromSuperview];
}
- (void)editTiles {
    LSTileEditor *editor = [[LSTileEditor alloc] initWithOptions:self.options];
    __weak typeof(self) weakSelf = self;
    editor.cancel = ^{ [weakSelf dismissOverlay]; };
    editor.done = ^(NSDictionary *layout) {
        if (LSWriteOptions(layout)) { weakSelf.options = LSReadOptions(); [weakSelf rebuildTiles]; [weakSelf refreshTilesAnimated:NO]; [weakSelf layoutAll]; }
        [weakSelf dismissOverlay];
    };
    [self presentOverlay:editor];
}
- (void)updateDetail:(LSTileDetail *)detail identifier:(NSString *)identifier {
    NSInteger state = LSTileState(identifier);

    NSString *status = nil;
    if ([identifier isEqual:@"Wi-Fi"]) {
        NSDictionary *info = LSReadStatusInfo();
        if (state == 1) status = info[@"wifiName"];
        [detail updateCellular:LSTileState(@"Mobile data") carrier:info[@"carrier"] missing:[info[@"simMissing"] boolValue]];
    }
    [detail updateState:state detail:status];
    if ([identifier isEqualToString:@"Flashlight"]) {
        CGFloat level = LSFlashlightLevel();
        [detail updateFlashlightLevel:level > 0 ? level : [LSReadOptions()[@"flashlightLevel"] doubleValue] available:LSFlashlightAvailable()];
    }
}
- (void)tileHeld:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || self.overlay || !LSEnabled() || !LSUnlocked()) return;
    LQSTileView *tile = (LQSTileView *)gesture.view;
    self.pressedTile = nil; [self layoutTiles];
    [self showDetail:tile.spec.identifier];
}
- (void)showDetail:(NSString *)identifier {
    LQSTileSpec *spec = LSTileSpecForIdentifier(identifier);
    NSString *url = spec.settingsURL.length ? spec.settingsURL : nil;
    LSTileDetail *detail = [[LSTileDetail alloc] initWithIdentifier:identifier];
    __weak typeof(self) weakSelf = self; __weak LSTileDetail *weakDetail = detail;
    detail.dismiss = ^{ [weakSelf dismissOverlay]; };
    detail.toggle = ^(NSString *target) {
        LSToggleTile(target); [weakSelf refreshTilesAnimated:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (weakSelf.overlay == weakDetail) [weakSelf updateDetail:weakDetail identifier:identifier]; });
    };
    detail.changeLevel = ^(CGFloat level) {
        BOOL success = LSSetFlashlightLevel(level);
        [weakSelf refreshTilesAnimated:YES]; [weakSelf updateDetail:weakDetail identifier:identifier];
        if (!success) [weakDetail updateState:LSTileState(identifier) detail:@"This intensity is unavailable"];
    };
    if (url) detail.openSettings = ^{ [weakSelf openSettingsURL:url]; };
    [self presentOverlay:detail]; [self updateDetail:detail identifier:identifier];
}

#pragma mark - System state
- (void)tile:(LQSTileView *)tile pressed:(BOOL)pressed {
    if (self.motion || self.overlay || tile.unavailable || ![LQSTheme animationsEnabled]) return;
    self.pressedTile = pressed ? tile : nil;
    [UIView animateWithDuration:pressed ? 0.14 : 0.20 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self layoutTiles]; } completion:nil];
}
- (void)warmup {
    if (!LSUnlocked()) return;
    [self.header refresh];
    // Prewarming only builds visual resources; live SpringBoard controllers
    // are touched once the shade itself is presented.
    self.brightness.value = [UIScreen mainScreen].brightness; self.lastBrightnessValue = self.brightness.value;
}
- (void)refreshTilesAnimated:(BOOL)animated {
    NSDictionary *info = LSReadStatusInfo(); if (info) [self.header applyLiveInfo:info];
    for (LQSTileView *tile in self.tiles) {
        NSString *identifier = tile.spec.identifier;
        NSInteger state = tile.spec.toggleable ? LSTileState(identifier) : (tile.spec.applicationID.length && !LSApplicationAvailable(tile.spec.applicationID) ? -1 : 0);
        BOOL internet = [identifier isEqual:@"Wi-Fi"];
        NSInteger cellular = internet ? LSTileState(@"Mobile data") : -1;
        BOOL associated = state == 1 && [info[@"wifiAssociated"] boolValue];
        if (internet) state = MAX(state,cellular);
        NSNumber *old = self.tileStates[identifier];
        if (!old || old.integerValue != state) {
            self.tileStates[identifier] = @(state);
            tile.unavailable = state < 0;
            BOOL on = state == 1;
            if ([identifier isEqualToString:@"Rotation lock"]) on = state == 0;
            [tile setOn:on animated:animated && old != nil];
            tile.enabled = YES;
            tile.userInteractionEnabled = ![self isExtraTileAtIndex:[self.tiles indexOfObjectIdenticalTo:tile]] || self.q > 0.95;
        }
        if (internet) {
            NSString *carrier = info[@"carrier"];
            tile.stateText = associated ? info[@"wifiName"] : cellular == 1 ? (carrier.length ? carrier : @"Mobile data") : state == 1 ? @"Wi-Fi" : nil;
            tile.iconOverride = associated ? [NSString stringWithFormat:@"ic_wifi_%ld",(long)MAX(0,MIN(3,[info[@"wifiBars"] integerValue]))] : cellular == 1 ? @"ic_cell_on" : @"ic_qs_wifi_disconnected";
        }
    }
}
- (void)tileTapped:(LQSTileView *)tile {
    if (!LSEnabled() || !LSUnlocked() || tile.unavailable || self.overlay) return;
    [tile contentBounce];
    if ([tile.spec.identifier isEqual:@"Wi-Fi"] || (tile.spec.dualTarget && !tile.lastTouchInIcon)) {
        [self showDetail:tile.spec.identifier]; return;
    }
    if (!tile.spec.toggleable) {
        if (tile.spec.applicationID.length) {
            NSString *bundleID = tile.spec.applicationID; [self closeShade];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ LSLaunchApplication(bundleID); });
        } else if (tile.spec.settingsURL.length) [self openSettingsURL:tile.spec.settingsURL];
        return;
    }
    LSToggleTile(tile.spec.identifier); [self refreshTilesAnimated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self.window && !self.brightness.dragging) [self refreshTilesAnimated:YES]; });
}
- (void)mediaPressed:(UIButton *)button {
    LSControlMedia(button.tag);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self.window) [self refreshIfIdle]; });
}
- (void)brightnessTrackingChanged:(BOOL)dragging {
    if (dragging) {
        self.nativeBrightnessDragging = LSEnabled() && LSUnlocked() && LSBrightnessNativeAvailable();
        if (self.nativeBrightnessDragging) LSBrightnessBegin(self.brightness.value);
    } else if (self.nativeBrightnessDragging) {
        self.nativeBrightnessDragging = NO;
        self.lastBrightnessValue = self.brightness.value;
        if (LSEnabled() && LSUnlocked()) LSBrightnessFinish(self.brightness.value);
        else LSBrightnessCancel();
    }
}
- (void)brightnessChanged:(LQSBrightnessView *)brightness {
    CGFloat value = brightness.value;
    if (brightness.dragging || !LSEnabled() || !LSUnlocked()) return;
    if (fabs(value - self.lastBrightnessValue) < 0.002) return;
    self.lastBrightnessValue = value;
    if (LSBrightnessNativeAvailable()) LSBrightnessFinish(value);
    else [UIScreen mainScreen].brightness = value;
}
- (void)refreshIfIdle {
    if (self.window && [self.overlay isKindOfClass:[LSTileDetail class]] && LSUnlocked()) {
        LSTileDetail *detail = (LSTileDetail *)self.overlay;
        if ([detail.identifier isEqual:@"Wi-Fi"]) {
            [self refreshTilesAnimated:NO]; [self updateDetail:detail identifier:detail.identifier];
        }
        return;
    }
    if (self.window && !self.overlay && !self.motion && !self.pageMotion && !self.brightness.dragging && !LSBrightnessBusy() && self.pan.state != UIGestureRecognizerStateChanged && self.listMode == 0) [self refresh];
}
- (void)refresh {
    if (!LSUnlocked()) { self.hidden = YES; return; }
    self.hidden = NO;
    if (self.brightness.dragging || LSBrightnessBusy()) return;
    [self.header refresh]; [self refreshTilesAnimated:YES];
    NSDictionary *media = [self.options[@"showMedia"] boolValue] ? LSReadMedia() : nil; BOOL hadMedia = self.hasMedia; self.hasMedia = media != nil;
    self.mediaTitle.text = media[@"title"]; self.mediaArtist.text = media[@"artist"];
    [self.mediaPlay setImage:[LQSVectorIcon imageNamed:[media[@"playing"] boolValue] ? @"ic_media_pause_button" : @"ic_media_play_button" side:28] forState:UIControlStateNormal];
    if (hadMedia != self.hasMedia) [self layoutAll];
    CGFloat brightness = LSBrightnessRead();
    if (fabs(self.brightness.value - brightness) > 0.005) self.brightness.value = brightness;
    self.lastBrightnessValue = brightness;
    NSArray *groups = [self.options[@"showNotifications"] boolValue] ? LSReadGroups(self.nativeController) : @[];
    NSMutableArray *signature = [NSMutableArray array];
    for (NSDictionary *group in groups) {
        for (NSDictionary *item in group[@"items"]) [signature addObject:@[item[@"name"], @(item[@"icon"] != nil), item[@"identifier"], item[@"title"], item[@"message"]]];
    }
    BOOL changed = (self.groups == nil) != (groups == nil) || ![self.notificationSignature isEqual:signature] || !self.notificationRows;
    self.groups = groups; self.notificationSignature = signature;
    if (changed) [self rebuildNotifications];
    else {
        NSUInteger index = 0;
        for (NSDictionary *group in groups) for (NSDictionary *item in group[@"items"]) {
            LSNotificationRow *row = self.notificationRows[index++]; row.item = item;
        }
    }
}

#pragma mark - Notification list
- (void)rebuildNotifications {
    for (UIView *row in self.notificationRows) [row removeFromSuperview];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *group in self.groups) {
        for (NSDictionary *item in group[@"items"]) {
            LSNotificationRow *row = [LSNotificationRow new]; row.item = item;
            [row displayName:item[@"name"] icon:item[@"icon"] title:item[@"title"] message:item[@"message"]];
            [row addTarget:self action:@selector(notificationTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self.notifications addSubview:row]; [rows addObject:row];
        }
    }
    self.notificationRows = rows; self.empty.text = self.groups ? @"No notifications" : @"System notifications unavailable";
    self.clear.enabled = rows.count && LSCanClearNotifications(self.nativeController);
    [self layoutNotifications];
}
- (void)layoutNotifications {
    CGFloat w = self.notifications.bounds.size.width, h = self.notifications.bounds.size.height;
    if (w < 80) return;
    CGFloat y = 24;
    for (LSNotificationRow *row in self.notificationRows) { row.frame = CGRectMake(16, y, w - 32, 98); y += 102; }
    BOOL empty = !self.notificationRows.count;
    self.empty.hidden = !empty; self.empty.frame = CGRectMake(16, y + 8, w - 32, 24);
    self.clear.hidden = empty || !self.clear.enabled;
    if (empty) y += 44;
    CGFloat clearWidth = [self.clear sizeThatFits:CGSizeMake(200, 40)].width;
    self.clear.frame = CGRectMake(w - 16 - MAX(86, clearWidth), y + 10, MAX(86, clearWidth), 40);
    if (!self.clear.hidden) y += 62;
    self.notifications.contentSize = CGSizeMake(w, MAX(y, h));
    self.notificationBackground.frame = CGRectMake(0, 0, w, MAX(y, h) + 30);
}
- (void)notificationTapped:(LSNotificationRow *)row { if (!LSOpenNotification(self.nativeController, row.item)) [self openNative]; }
- (void)clearNotifications {
    LSClearNotifications(self.nativeController, self.groups);
    [UIView animateWithDuration:0.22 animations:^{ for (UIView *row in self.notificationRows) { row.transform = CGAffineTransformMakeTranslation(row.bounds.size.width, 0); row.alpha = 0; } } completion:^(BOOL finished) {
        [self refresh];
        for (UIView *row in self.notificationRows) { row.transform = CGAffineTransformIdentity; row.alpha = 1; }
    }];
}
@end
