// SPDX-License-Identifier: GPL-3.0-only
#import "LSWiFi.h"
#import "LSRuntime.h"
#import "LQSVectorIcon.h"
#import "../shared/LSMonet.h"
#import "LSCustomization.h"
#import "LQSTheme.h"
#import "LQSViews.h"
#import "LQSModel.h"
#import "../shared/LSOptions.h"
#import <QuartzCore/QuartzCore.h>

static UILabel *LSLabel(CGFloat size, CGFloat weight) {
    UILabel *label = [UILabel new]; label.font = [LQSTheme sansWithSize:size weight:weight]; label.textColor = [LQSTheme onSurface]; return label;
}
static UIButton *LSButton(NSString *label, id target, SEL action, BOOL primary) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:label forState:UIControlStateNormal]; button.titleLabel.font = [LQSTheme sansWithSize:14 weight:600];
    [button setTitleColor:primary ? [LQSTheme onPrimary] : [LQSTheme onSurface] forState:UIControlStateNormal];
    button.backgroundColor = primary ? [LQSTheme primary] : [LQSTheme surfaceEffect1]; button.layer.cornerRadius = 20;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return button;
}

@interface LSEditTileCell : UIView
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic,strong) LQSTileView *preview;
@property(nonatomic,strong) UILabel *label;
@property(nonatomic,strong) UIButton *actionButton;
@property(nonatomic,strong) UIButton *resizeHandle;
@property(nonatomic) BOOL activeTile;
@property(nonatomic) BOOL selected;
- (instancetype)initWithSpec:(LQSTileSpec *)spec;
- (void)configureActive:(BOOL)active small:(BOOL)small selected:(BOOL)selected;
@end
@implementation LSEditTileCell
- (instancetype)initWithSpec:(LQSTileSpec *)spec {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.identifier = spec.identifier;
    _preview = [[LQSTileView alloc] initWithSpec:spec size:LQSTileSizeSmall]; _preview.userInteractionEnabled = NO; [self addSubview:_preview];
    _label = LSLabel(11, 500); _label.text = spec.title; _label.textAlignment = NSTextAlignmentCenter; _label.adjustsFontSizeToFitWidth = YES; _label.minimumScaleFactor = 0.75; [self addSubview:_label];
    _actionButton = [UIButton buttonWithType:UIButtonTypeCustom]; _actionButton.titleLabel.font = [LQSTheme sansWithSize:19 weight:600];
    _actionButton.backgroundColor = [LQSTheme surfaceEffect2]; [_actionButton setTitleColor:[LQSTheme onSurface] forState:UIControlStateNormal]; _actionButton.layer.cornerRadius = 11; [self addSubview:_actionButton];
    _resizeHandle = [UIButton buttonWithType:UIButtonTypeCustom];
    _resizeHandle.accessibilityLabel = @"Resize tile";
    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(24,15,8,18)];
    grip.userInteractionEnabled = NO; grip.backgroundColor = [LQSTheme primary]; grip.layer.cornerRadius = 4;
    [_resizeHandle addSubview:grip]; [self addSubview:_resizeHandle];
    return self;
}
- (void)configureActive:(BOOL)active small:(BOOL)small selected:(BOOL)selected {
    self.activeTile = active; self.selected = selected; self.preview.size = active && !small ? LQSTileSizeLarge : LQSTileSizeSmall;
    self.preview.stateText = @""; self.preview.layer.borderWidth = selected ? 2 : 0; self.preview.layer.borderColor = [LQSTheme primary].CGColor; self.preview.layer.cornerRadius = [LQSTheme radiusInactive];
    self.label.hidden = active; self.label.textColor = [LQSTheme onSurface];
    self.actionButton.hidden = active;
    [self.actionButton setTitle:@"+" forState:UIControlStateNormal]; self.actionButton.accessibilityLabel = @"Add tile";
    self.actionButton.backgroundColor = [LQSTheme primary]; [self.actionButton setTitleColor:[LQSTheme onPrimary] forState:UIControlStateNormal];
    self.resizeHandle.hidden = !active || !selected;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    BOOL labelShown = !self.label.hidden;
    CGFloat previewH = labelShown ? MIN(62, h - 16) : h;
    self.preview.frame = CGRectMake(0, 0, w, previewH);
    self.label.frame = CGRectMake(1, previewH, MAX(0, w - 2), 16);
    self.actionButton.frame = CGRectMake(w-22, 0, 22, 22);
    self.resizeHandle.frame = CGRectMake(w - 32, previewH/2 - 24, 32, 48);
}
@end

@interface LSTileEditor () <UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,strong) UILabel *hint;
@property(nonatomic,strong) UIView *outline;
@property(nonatomic,strong) UIButton *removeButton;
@property(nonatomic,strong) UILabel *availableTitle;
@property(nonatomic,strong) UIButton *doneButton;
@property(nonatomic,strong) UIButton *cancelButton;
@property(nonatomic,strong) UIButton *resetButton;
@property(nonatomic,strong) UIButton *undoButton;
@property(nonatomic,strong) NSMutableArray *active;
@property(nonatomic,strong) NSMutableArray *available;
@property(nonatomic,strong) NSMutableSet *smallTiles;
@property(nonatomic,strong) NSMutableDictionary *views;
@property(nonatomic,strong) NSMutableDictionary *positions;
@property(nonatomic,strong) NSMutableArray *history;
@property(nonatomic,copy) NSString *selectedID;
@property(nonatomic,copy) NSString *draggedID;
@property(nonatomic,strong) NSDictionary *dragSnapshot;
@property(nonatomic,strong) NSDictionary *resizeSnapshot;
@property(nonatomic) BOOL resizeStartedSmall;
@property(nonatomic) CGPoint dragOffset;
@property(nonatomic) CGPoint lastFinger;
@property(nonatomic,strong) CADisplayLink *autoScroll;
@property(nonatomic) CGFloat availableY;
@end
@implementation LSTileEditor
- (instancetype)initWithOptions:(NSDictionary *)options {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.backgroundColor = [LQSTheme panelBackground];
    _active = [NSMutableArray array]; _available = [NSMutableArray array]; _smallTiles = [NSMutableSet set]; _history = [NSMutableArray array];
    _views = [NSMutableDictionary dictionary]; _positions = [NSMutableDictionary dictionary];
    _card = [UIView new]; _card.backgroundColor = [LQSTheme panelBackground];  _card.clipsToBounds = YES; [self addSubview:_card];
    _titleLabel = LSLabel(24, 600); _titleLabel.text = @"Edit tiles"; [_card addSubview:_titleLabel];
    _hint = LSLabel(12, 400); _hint.text = @"Select tiles to rearrange and resize"; _hint.textColor = [LQSTheme onSurfaceVariant]; [_card addSubview:_hint];
    _scroll = [UIScrollView new]; _scroll.alwaysBounceVertical = YES; _scroll.showsVerticalScrollIndicator = YES; [_card addSubview:_scroll];
    _outline = [UIView new]; _outline.userInteractionEnabled = NO; _outline.layer.cornerRadius = 28;
    _outline.layer.borderWidth = 2; _outline.layer.borderColor = [LQSTheme primary].CGColor;
    [_scroll addSubview:_outline];
    _removeButton = LSButton(@"Remove", self, @selector(removeSelected), YES); [_card addSubview:_removeButton];
    _availableTitle = LSLabel(15, 600); _availableTitle.text = @"Available tiles"; [_scroll addSubview:_availableTitle];
    for (NSString *identifier in LSAllTileIdentifiers()) {
        LSEditTileCell *cell = [[LSEditTileCell alloc] initWithSpec:LSTileSpecForIdentifier(identifier)];
        [_scroll addSubview:cell]; _views[identifier] = cell;
        cell.actionButton.accessibilityIdentifier = identifier; [cell.actionButton addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        cell.resizeHandle.accessibilityIdentifier = identifier; [cell.resizeHandle addTarget:self action:@selector(resizeTapped:) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *resize = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(resizeDragged:)]; [cell.resizeHandle addGestureRecognizer:resize];
        UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tileDragged:)]; drag.minimumPressDuration = 0.22; drag.allowableMovement = 12; drag.delegate = self; [cell addGestureRecognizer:drag];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tileSelected:)]; tap.delegate = self; [tap requireGestureRecognizerToFail:drag]; [cell addGestureRecognizer:tap];
    }
    _cancelButton = LSButton(@"Cancel", self, @selector(canceled), NO); [_card addSubview:_cancelButton];
    _resetButton = LSButton(@"Reset", self, @selector(reset), NO); [_card addSubview:_resetButton];
    _undoButton = LSButton(@"Undo", self, @selector(undo), NO); [_card addSubview:_undoButton];
    _doneButton = LSButton(@"", self, @selector(finished), NO);
    [_doneButton setImage:[LQSVectorIcon imageNamed:@"ic_arrow_back" side:24] forState:UIControlStateNormal];
    _doneButton.accessibilityLabel = @"Save and return"; _doneButton.tintColor = [LQSTheme onSurface];
    _doneButton.backgroundColor = UIColor.clearColor; [_card addSubview:_doneButton];
    [self applyOptions:options]; return self;
}
- (NSDictionary *)snapshot {
    return @{@"tileOrder":[self.active arrayByAddingObjectsFromArray:self.available], @"hiddenTiles":[self.available copy], @"smallTiles":[[self.smallTiles allObjects] sortedArrayUsingSelector:@selector(compare:)]};
}
- (void)applyOptions:(NSDictionary *)options {
    [self.active removeAllObjects]; [self.available removeAllObjects]; [self.smallTiles removeAllObjects];
    for (NSString *identifier in options[@"tileOrder"]) {
        if (!self.views[identifier]) continue;
        if ([options[@"hiddenTiles"] containsObject:identifier]) [self.available addObject:identifier]; else [self.active addObject:identifier];
    }
    for (NSString *identifier in options[@"smallTiles"]) [self.smallTiles addObject:identifier];
    self.selectedID = nil; [self placeTilesAnimated:NO];
}
- (void)remember:(NSDictionary *)snapshot {
    if (!snapshot || [snapshot isEqual:[self snapshot]]) return;
    [self.history addObject:snapshot]; if (self.history.count > 24) [self.history removeObjectAtIndex:0];
    self.undoButton.enabled = YES; self.undoButton.alpha = 1;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    self.card.frame = self.bounds;
    self.doneButton.frame = CGRectMake(8, 6, 44, 44);
    self.removeButton.frame = CGRectMake(w-108, 8, 92, 40);
    self.undoButton.frame = CGRectMake(60, 8, 66, 40);
    self.resetButton.frame = CGRectMake(132, 8, 66, 40);
    self.cancelButton.frame = self.removeButton.frame;
    self.titleLabel.frame = CGRectMake(24, 55, w-48, 32);
    self.hint.frame = CGRectMake(24, 87, w-48, 20);
    self.scroll.frame = CGRectMake(0, 114, w, h-114);
    [self placeTilesAnimated:NO];
}
- (void)placeTilesAnimated:(BOOL)animated {
    CGFloat w = self.scroll.bounds.size.width, inset = 24, gap = 6, cw = (w - 2 * inset - 3 * gap) / 4;
    if (cw < 20) return;
    self.removeButton.hidden = !self.selectedID || self.active.count <= 2;
    self.cancelButton.hidden = !self.removeButton.hidden;
    NSInteger row = 0, col = 0;
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    for (NSString *identifier in self.active) {
        NSInteger span = [self.smallTiles containsObject:identifier] ? 1 : 2;
        if (col + span > 4) { row++; col = 0; }
        frames[identifier] = [NSValue valueWithCGRect:CGRectMake(inset + col * (cw + gap), 14 + row * 78, span * cw + (span - 1) * gap, 72)];
        col += span;
    }
    self.availableY = 28 + (row + 1) * 78;
    self.outline.frame = CGRectMake(14,4,w-28,self.availableY-16);
    self.availableTitle.hidden = !self.available.count;
    self.availableTitle.frame = CGRectMake(inset, self.availableY, w - 24, 24);
    for (NSUInteger i = 0; i < self.available.count; i++) {
        frames[self.available[i]] = [NSValue valueWithCGRect:CGRectMake(inset + (i % 4) * (cw + gap), self.availableY + 32 + (i / 4) * 90, cw, 80)];
    }
    self.positions = frames;
    self.scroll.contentSize = CGSizeMake(w, MAX(self.scroll.bounds.size.height, self.availableY + 36 + ((self.available.count + 3) / 4) * 90));
    void (^layout)(void) = ^{
        for (NSString *identifier in self.views) {
            LSEditTileCell *cell = self.views[identifier];
            BOOL active = [self.active containsObject:identifier];
            [cell configureActive:active small:[self.smallTiles containsObject:identifier] selected:[self.selectedID isEqualToString:identifier]];
            if (![self.draggedID isEqualToString:identifier]) { cell.frame = [self.positions[identifier] CGRectValue]; cell.hidden = self.positions[identifier] == nil; }
        }
        self.undoButton.enabled = self.history.count > 0; self.undoButton.alpha = self.undoButton.enabled ? 1 : 0.5;
    };
    if (animated && [LQSTheme animationsEnabled]) [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:layout completion:nil]; else layout();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isKindOfClass:[UIControl class]];
}
- (void)tileSelected:(UITapGestureRecognizer *)gesture {
    NSString *identifier = ((LSEditTileCell *)gesture.view).identifier;
    if ([self.available containsObject:identifier]) { [self changeVisibility:identifier]; return; }
    self.selectedID = [self.selectedID isEqual:identifier] ? nil : identifier; [self placeTilesAnimated:NO];
}
- (void)changeVisibility:(NSString *)identifier {
    NSDictionary *before = [self snapshot];
    if ([self.active containsObject:identifier]) {
        if (self.active.count <= 2) return;
        [self.active removeObject:identifier]; [self.available addObject:identifier]; self.selectedID = nil;
    } else if ([self.available containsObject:identifier]) {
        [self.available removeObject:identifier]; [self.active addObject:identifier]; self.selectedID = identifier;
    }
    [self remember:before]; [self placeTilesAnimated:YES];
}
- (void)removeSelected { if (self.selectedID) [self changeVisibility:self.selectedID]; }
- (void)actionTapped:(UIButton *)button { [self changeVisibility:button.accessibilityIdentifier]; }
- (void)setSmall:(BOOL)small identifier:(NSString *)identifier {
    if (small) [self.smallTiles addObject:identifier]; else [self.smallTiles removeObject:identifier];
    self.selectedID = identifier; [self placeTilesAnimated:YES];
}
- (void)resizeTapped:(UIButton *)button {
    NSString *identifier = button.accessibilityIdentifier;
    NSDictionary *before = [self snapshot]; [self setSmall:![self.smallTiles containsObject:identifier] identifier:identifier]; [self remember:before];
}
- (void)resizeDragged:(UIPanGestureRecognizer *)gesture {
    NSString *identifier = gesture.view.accessibilityIdentifier;
    if (gesture.state == UIGestureRecognizerStateBegan) { self.resizeSnapshot = [self snapshot]; self.resizeStartedSmall = [self.smallTiles containsObject:identifier]; }
    CGFloat dx = [gesture translationInView:self.scroll].x;
    if (gesture.state == UIGestureRecognizerStateChanged) {
        BOOL small = dx < -18 ? YES : dx > 18 ? NO : self.resizeStartedSmall;
        if (small != [self.smallTiles containsObject:identifier]) [self setSmall:small identifier:identifier];
    }
    if (gesture.state == UIGestureRecognizerStateEnded) { [self remember:self.resizeSnapshot]; self.resizeSnapshot = nil; }
    if (gesture.state == UIGestureRecognizerStateCancelled) { [self applyOptions:self.resizeSnapshot]; self.resizeSnapshot = nil; }
}
- (NSString *)nearestActiveTile:(CGPoint)point {
    NSString *nearest = nil; CGFloat distance = CGFLOAT_MAX;
    for (NSString *identifier in self.active) {
        CGRect f = [self.positions[identifier] CGRectValue];
        CGFloat dx = point.x - CGRectGetMidX(f), dy = point.y - CGRectGetMidY(f), d = dx * dx + dy * dy;
        if (d < distance) { distance = d; nearest = identifier; }
    }
    return nearest;
}
- (void)updateDragPosition {
    if (!self.draggedID) return;
    LSEditTileCell *cell = self.views[self.draggedID];
    CGPoint point = [self convertPoint:self.lastFinger toView:self.scroll];
    cell.center = CGPointMake(point.x + self.dragOffset.x, point.y + self.dragOffset.y);
    BOOL active = [self.active containsObject:self.draggedID];
    if (active && point.y > self.availableY + 16 && self.active.count > 2) {
        [self.active removeObject:self.draggedID]; [self.available addObject:self.draggedID]; [self placeTilesAnimated:YES];
    } else if (!active && point.y < self.availableY - 16) {
        NSString *nearest = [self nearestActiveTile:point]; NSUInteger index = [self.active indexOfObject:nearest];
        [self.available removeObject:self.draggedID]; [self.active insertObject:self.draggedID atIndex:index == NSNotFound ? self.active.count : index]; [self placeTilesAnimated:YES];
    } else if (active && point.y < self.availableY - 8) {
        NSString *nearest = [self nearestActiveTile:point];
        if (nearest && ![nearest isEqualToString:self.draggedID]) {
            NSUInteger target = [self.active indexOfObject:nearest];
            [self.active removeObject:self.draggedID]; [self.active insertObject:self.draggedID atIndex:MIN(target, self.active.count)]; [self placeTilesAnimated:YES];
        }
    }
}
- (void)scrollTick:(CADisplayLink *)link {
    if (!self.draggedID) return;
    CGRect visible = [self.scroll convertRect:self.scroll.bounds toView:self];
    CGFloat dy = self.lastFinger.y < CGRectGetMinY(visible) + 35 ? -5 : self.lastFinger.y > CGRectGetMaxY(visible) - 35 ? 5 : 0;
    if (dy) {
        CGFloat offset = MAX(0, MIN(self.scroll.contentSize.height - self.scroll.bounds.size.height, self.scroll.contentOffset.y + dy));
        if (offset != self.scroll.contentOffset.y) { self.scroll.contentOffset = CGPointMake(0, offset); [self updateDragPosition]; }
    }
}
- (void)tileDragged:(UILongPressGestureRecognizer *)gesture {
    LSEditTileCell *cell = (LSEditTileCell *)gesture.view;
    self.lastFinger = [gesture locationInView:self];
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.dragSnapshot = [self snapshot]; self.draggedID = cell.identifier; self.selectedID = cell.identifier;
        CGPoint point = [gesture locationInView:self.scroll]; self.dragOffset = CGPointMake(cell.center.x - point.x, cell.center.y - point.y);
        [self.scroll bringSubviewToFront:cell]; cell.layer.zPosition = 10; cell.transform = CGAffineTransformMakeScale(1.05, 1.05); cell.alpha = 0.86;
        self.autoScroll = [CADisplayLink displayLinkWithTarget:self selector:@selector(scrollTick:)]; self.autoScroll.frameInterval = 2;
        [self.autoScroll addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    if (gesture.state == UIGestureRecognizerStateChanged) [self updateDragPosition];
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        [self.autoScroll invalidate]; self.autoScroll = nil;
        cell.transform = CGAffineTransformIdentity; cell.alpha = 1; cell.layer.zPosition = 0; self.draggedID = nil;
        if (gesture.state == UIGestureRecognizerStateCancelled) [self applyOptions:self.dragSnapshot]; else [self remember:self.dragSnapshot];
        self.dragSnapshot = nil; [self placeTilesAnimated:YES];
    }
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window) { [self.autoScroll invalidate]; self.autoScroll = nil; } }
- (void)undo {
    NSDictionary *snapshot = self.history.lastObject; if (!snapshot) return;
    [self.history removeLastObject]; [self applyOptions:snapshot];
}
- (void)reset { NSDictionary *before = [self snapshot]; [self applyOptions:LSDefaultOptions()]; [self remember:before]; }
- (void)canceled { if (self.cancel) self.cancel(); }
- (void)finished { if (self.done) self.done([self snapshot]); }
@end

// The torch control tracks locally and commits one hardware change on release.
@interface LSTorchControl : UIControl
@property(nonatomic) CGFloat level;
@end
@implementation LSTorchControl {
    CAGradientLayer *_beam;
    UIView *_handle;
    CGFloat _initial;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        UIColor *color = [LQSTheme primary];
        _beam = [CAGradientLayer layer];
        _beam.colors = @[(id)[color colorWithAlphaComponent:0].CGColor, (id)color.CGColor];
        [self.layer addSublayer:_beam];
        _handle = [UIView new]; _handle.backgroundColor = color; _handle.layer.cornerRadius = 2;
        _handle.userInteractionEnabled = NO; [self addSubview:_handle];
        self.isAccessibilityElement = YES; self.accessibilityLabel = @"Flashlight strength";
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    }
    return self;
}
- (void)setLevel:(CGFloat)level {
    _level = MAX(0.1, MIN(1,level));
    self.accessibilityValue = [NSString stringWithFormat:@"%.0f%%",_level*100];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = self.bounds.size.height-12, y = 6+height*(1-_level), x = CGRectGetMidX(self.bounds);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _beam.frame = CGRectMake(x-60,6,120,height);
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(0,0)]; [path addLineToPoint:CGPointMake(120,0)];
    [path addLineToPoint:CGPointMake(72,height)]; [path addLineToPoint:CGPointMake(48,height)]; [path closePath];
    CAShapeLayer *mask = (CAShapeLayer *)_beam.mask;
    if (!mask) { mask = [CAShapeLayer layer]; _beam.mask = mask; }
    mask.frame = _beam.bounds; mask.path = path.CGPath;
    _beam.locations = @[@(MAX(0,1-_level-0.18)),@1];
    _handle.frame = CGRectMake(x-24-48*_level,y-2,48+96*_level,4);
    [CATransaction commit];
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _initial = self.level; return [self continueTrackingWithTouch:touch withEvent:event];
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.level = 1-([touch locationInView:self].y-6)/(self.bounds.size.height-12); return YES;
}
- (void)cancelTrackingWithEvent:(UIEvent *)event { self.level = _initial; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self sendActionsForControlEvents:UIControlEventValueChanged]; }
- (void)accessibilityIncrement { self.level += 0.1; [self sendActionsForControlEvents:UIControlEventValueChanged]; }
- (void)accessibilityDecrement { self.level -= 0.1; [self sendActionsForControlEvents:UIControlEventValueChanged]; }
@end

@implementation LSTileDetail {
    UIView *_card;
    UILabel *_title, *_status, *_radioLabel, *_carrier, *_cellStatus;
    LSMaterialSwitch *_radio, *_cell;
    UIButton *_done, *_action, *_network;
    UIImageView *_icon, *_gear;
    LSTorchControl *_torch;
    UIScrollView *_list;
    NSArray *_networks;
    NSString *_current, *_joining;
    BOOL _scanning, _failed;
    CFTimeInterval _nextScan;
    NSUInteger _generation;
}
- (LSMaterialSwitch *)makeSwitch:(NSString *)name colors:(NSDictionary *)colors {
    LSMaterialSwitch *control = [LSMaterialSwitch new]; control.palette = colors;
    control.accessibilityLabel = name;
    [control addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
    [_card addSubview:control]; return control;
}
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _identifier = [identifier copy];
    NSDictionary *colors = LSMonetPalette(LSReadOptions());
    LQSTileSpec *spec = LSTileSpecForIdentifier(identifier);
    BOOL internet = [identifier isEqual:@"Wi-Fi"], flash = [identifier isEqual:@"Flashlight"];
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.56];
    UIControl *scrim = [UIControl new]; scrim.frame = self.bounds;
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [scrim addTarget:self action:@selector(doneTapped) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:scrim];
    _card = [UIView new]; _card.layer.cornerRadius = 28;
    _card.backgroundColor = [LQSTheme surfaceEffect1]; [self addSubview:_card];
    _title = LSLabel(23,500); _title.textAlignment = NSTextAlignmentCenter;
    _title.text = flash ? @"Flashlight strength" : spec.title; [_card addSubview:_title];
    _status = LSLabel(14,400); _status.textColor = [LQSTheme onSurfaceVariant];
    _status.textAlignment = NSTextAlignmentCenter; [_card addSubview:_status];
    _icon = [[UIImageView alloc] initWithImage:[LQSVectorIcon imageNamed:flash ? spec.iconOn : internet ? @"ic_cell_on" : spec.iconOn side:flash ? 44 : 24]];
    _icon.tintColor = [LQSTheme primary]; [_card addSubview:_icon];
    if (flash) {
        _torch = [LSTorchControl new]; [_card addSubview:_torch];
        [_torch addTarget:self action:@selector(levelChanged) forControlEvents:UIControlEventValueChanged];
    } else {
        _radioLabel = LSLabel(16,500); _radioLabel.text = internet ? @"Wi-Fi" : spec.title; [_card addSubview:_radioLabel];
        _radio = [self makeSwitch:_radioLabel.text colors:colors];
    }
    if (internet) {
        _cell = [self makeSwitch:@"Mobile data" colors:colors];
        _carrier = LSLabel(16,500); [_card addSubview:_carrier];
        _cellStatus = LSLabel(13,400); _cellStatus.textColor = [LQSTheme onSurfaceVariant]; [_card addSubview:_cellStatus];
        _list = [UIScrollView new]; _list.layer.cornerRadius = 24;
        [_card addSubview:_list];
        _network = LSButton(@"",self,@selector(actionTapped),NO);
        _network.layer.cornerRadius = 26; _network.backgroundColor = colors[@"secondary_container"] ?: [LQSTheme surfaceEffect2];
        UIColor *ink = colors[@"on_secondary_container"] ?: [LQSTheme onSurface];
        [_network setTitleColor:ink forState:UIControlStateNormal]; _network.tintColor = ink;
        _network.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _network.contentEdgeInsets = UIEdgeInsetsMake(0,16,0,48);
        _network.titleEdgeInsets = UIEdgeInsetsMake(0,12,0,0);
        _network.titleLabel.numberOfLines = 2; _network.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_network setImage:[LQSVectorIcon imageNamed:@"ic_wifi_3" side:24] forState:UIControlStateNormal];
        _gear = [[UIImageView alloc] initWithImage:[LQSVectorIcon imageNamed:@"ic_settings_24dp" side:20]];
        _gear.tintColor = ink; [_network addSubview:_gear]; [_list addSubview:_network];
    }
    _action = LSButton(internet ? @"Wi-Fi settings" : @"Settings",self,@selector(actionTapped),NO);
    _action.layer.borderWidth = 1; _action.layer.borderColor = [LQSTheme primary].CGColor; [_card addSubview:_action];
    _done = LSButton(@"Done",self,@selector(doneTapped),YES); [_card addSubview:_done];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = MIN(390,self.bounds.size.width-32), h = _cell ? MIN(512,self.bounds.size.height-32) : _torch ? 328 : 215;
    _card.frame = CGRectMake((self.bounds.size.width-w)/2,(self.bounds.size.height-h)/2,w,h);
    _title.frame = CGRectMake(16,21,w-32,32); _status.frame = CGRectMake(16,55,w-32,22);
    _icon.frame = _torch ? CGRectMake(w/2-22,204,44,44) : CGRectMake(28,101,24,24);
    _torch.frame = CGRectMake(w/2-90,80,180,126);
    _carrier.frame = CGRectMake(66,91,w-164,23); _cellStatus.frame = CGRectMake(66,114,w-164,18);
    _cell.frame = CGRectMake(w-88,90,64,44);
    _radioLabel.frame = CGRectMake(_cell ? 28 : 66,_cell ? 151 : 91,w-164,44);
    _radio.frame = CGRectMake(w-88,_cell ? 151 : 91,64,44);
    if (_list) {
        _list.frame = CGRectMake(16,201,w-32,h-274);
        _network.frame = CGRectMake(0,0,w-32,64);
        _gear.frame = CGRectMake(w-80,22,20,20);
        [self layoutNetworks];
    }
    _action.frame = CGRectMake(22,h-61,_cell ? 152 : 108,40); _done.frame = CGRectMake(w-96,h-61,74,40);
}
- (void)updateCellular:(NSInteger)state carrier:(NSString *)carrier missing:(BOOL)missing {
    _carrier.text = carrier.length ? carrier : @"Mobile data";
    _icon.image = [LQSVectorIcon imageNamed:state < 0 ? @"ic_cell_off" : @"ic_cell_on" side:24];
    _icon.tintColor = state < 0 ? [LQSTheme onSurfaceVariant] : [LQSTheme primary];
    _cellStatus.text = state < 0 ? (missing ? @"No SIM" : @"No service") : state ? @"On" : @"Off";
    if (_cell.tracking && state >= 0) return;
    _cell.enabled = state >= 0; _cell.alpha = _cell.enabled ? 1 : 0.45; _cell.on = state == 1;
}
- (void)updateState:(NSInteger)state detail:(NSString *)detail {
    if (_radio.tracking) return;
    _radio.enabled = state >= 0; _radio.alpha = _radio.enabled ? 1 : 0.45; _radio.on = state == 1;
    _status.text = detail.length ? detail : state < 0 ? @"Unavailable" : state ? @"On" : @"Off";
    if (_cell) {
        NSString *current = state == 1 && detail.length ? detail : @"";
        BOOL changed = ![_current isEqual:current];
        _current = [current copy];
        _network.hidden = !_current.length;
        if (_current.length) [_network setTitle:[NSString stringWithFormat:@"%@\nConnected",_current] forState:UIControlStateNormal];
        if (state != 1) {
            _generation++; _scanning = NO; _joining = nil; _networks = nil; _nextScan = 0;
            [self renderNetworks];
            _status.text = state < 0 ? @"Wi-Fi unavailable" : @"Wi-Fi is off";
        } else {
            if (changed) [self renderNetworks];
            [self scanIfNeeded];
        }
    }
    if (_torch) {
        _action.enabled = state >= 0; [_action setTitle:state == 1 ? @"Turn off" : @"Turn on" forState:UIControlStateNormal];
        _icon.image = [LQSVectorIcon imageNamed:state == 1 ? @"qs_flashlight_icon_on" : @"qs_flashlight_icon_off" side:44];
    }
}
- (void)layoutNetworks {
    CGFloat y = _network.hidden ? 0 : 68;
    for (UIView *row in _list.subviews) {
        if (row.tag < 100 || ![row isKindOfClass:[UIButton class]]) continue;
        row.frame = CGRectMake(0,y,_list.bounds.size.width,54);
        [row viewWithTag:42].frame = CGRectMake(_list.bounds.size.width-44,18,18,18);
        y += 56;
    }
    _list.contentSize = CGSizeMake(_list.bounds.size.width,y);
}
- (void)renderNetworks {
    for (UIView *row in [_list.subviews copy]) {
        if (row.tag >= 100 && [row isKindOfClass:[UIButton class]]) [row removeFromSuperview];
    }
    NSUInteger count = 0;
    for (NSUInteger i=0;i<_networks.count;i++) {
        NSDictionary *net = _networks[i];
        NSString *ssid = net[@"ssid"];
        if ([ssid isEqual:_current]) continue;
        count++;
        UIButton *row = LSButton(ssid,self,@selector(selectNetwork:),NO);
        row.tag = 100+i; row.backgroundColor = UIColor.clearColor;
        row.tintColor = [LQSTheme onSurfaceVariant];
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        row.contentEdgeInsets = UIEdgeInsetsMake(0,16,0,50);
        row.titleEdgeInsets = UIEdgeInsetsMake(0,12,0,0);
        row.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        if ([net[@"known"] boolValue]) {
            row.titleLabel.numberOfLines = 2;
            [row setTitle:[ssid stringByAppendingString:@"\nSaved"] forState:UIControlStateNormal];
        }
        NSString *icon = [NSString stringWithFormat:@"ic_wifi_%@",net[@"bars"]];
        [row setImage:[LQSVectorIcon imageNamed:icon side:24] forState:UIControlStateNormal];
        if ([net[@"secure"] boolValue]) {
            UIImageView *lock = [[UIImageView alloc] initWithImage:[LQSVectorIcon imageNamed:@"ic_friction_lock_closed" side:18]];
            lock.tag = 42; lock.tintColor = row.tintColor; [row addSubview:lock];
        }
        [_list addSubview:row];
    }
    [self layoutNetworks];
    _status.text = _joining ? @"Connecting…" : _failed ? @"Scan unavailable" :
        count ? @"Tap a network to connect" : _current.length ? @"No other networks found" : @"No networks found";
}
- (void)scanIfNeeded {
    if (_scanning || _joining || CACurrentMediaTime() < _nextScan || !self.window || !LSUnlocked()) return;
    _scanning = YES;
    if (!_networks.count) _status.text = @"Searching for networks…";
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    LSScanWiFi(^(NSArray *networks) {
        LSTileDetail *dialog = weakSelf;
        if (!dialog || generation != dialog->_generation) return;
        dialog->_scanning = NO;
        if (!dialog.window || !LSUnlocked() || LSTileState(@"Wi-Fi") != 1) return;
        dialog->_nextScan = CACurrentMediaTime()+9;
        dialog->_failed = networks == nil;
        dialog->_networks = networks;
        [dialog renderNetworks];
    });
}
- (void)selectNetwork:(UIButton *)row {
    NSUInteger i = row.tag-100;
    if (i >= _networks.count || _joining || !LSEnabled() || !LSUnlocked() || LSTileState(@"Wi-Fi") != 1) return;
    NSDictionary *net = _networks[i];
    if (![net[@"known"] boolValue]) { [self actionTapped]; return; }
    _joining = net[@"ssid"]; _status.text = @"Connecting…";
    __weak typeof(self) weakSelf = self;
    BOOL started = LSJoinSavedWiFi(_joining, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,600*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            LSTileDetail *dialog = weakSelf;
            if (!dialog || !dialog.window || !dialog->_joining || !LSUnlocked()) return;
            NSString *target = dialog->_joining;
            dialog->_joining = nil;
            NSString *name = LSReadStatusInfo()[@"wifiName"];
            [dialog updateState:LSTileState(@"Wi-Fi") detail:name];
            dialog->_status.text = [name isEqual:target] ? @"Connected" : @"Could not connect";
        });
    });
    if (!started) { _joining = nil; [self actionTapped]; }
}
- (void)updateFlashlightLevel:(CGFloat)level available:(BOOL)available {
    if (_torch.tracking) return;
    _torch.enabled = available; _torch.alpha = available ? 1 : 0.4; _torch.level = level;
    _status.text = available ? _torch.accessibilityValue : @"Intensity unavailable";
}
- (void)toggled:(id)sender { if (self.toggle) self.toggle(sender == _cell ? @"Mobile data" : _identifier); }
- (void)levelChanged { if (self.changeLevel) self.changeLevel(_torch.level); }
- (void)actionTapped { if (_torch) [self toggled:_action]; else if (self.openSettings) self.openSettings(); }
- (void)doneTapped { if (self.dismiss) self.dismiss(); }
@end
