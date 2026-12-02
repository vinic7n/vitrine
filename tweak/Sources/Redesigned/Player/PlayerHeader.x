// Player redesign: remove the header's down arrow and put its more action beside Save.
//
// The ellipsis mirrors Spotify's own control, preserving its menu action while its source stays hidden in the
// header. The playlist name remains centered and the playback controls stay bare glyphs (PlayerControls.x).
//
// The add button keeps no circle: its glyph is a circle of its own, green and filled once the track is saved.
//
// Tree (trees/clean/player/01.txt): HeaderElementsUnit's view is a 402x48 row holding the minimize control,
// Context menu, and playlist name. Spotify 9.1.78 may call the minimize control mobile-nowplaying-close-button.
// The AI DJ keeps its own header treatment; only the ordinary song player changes here.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "Player.h"

static char kGlassKey, kDimKey, kCloseKey, kMoreKey, kPressKey;
static char kInfoMoreKey;
static const CGFloat kPressScale = 0.92;
static const CGFloat kMoreSide = 38;
static __weak UIView *sg_infoHost;
static __weak UIView *sg_playerMoreSource;

// SGRMirrorButton normally gives itself a glass circle. For the player-row copy, keep Spotify's
// action and mirrored glyph, but remove that material after its own layout has created it.
@interface SGRPlayerMoreButton : SGRMirrorButton
@end
@implementation SGRPlayerMoreButton
- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *glass = self.subviews.firstObject;
    if (glass && glass != self.subviews.lastObject) [glass removeFromSuperview];
}
@end

// Keep Spotify's menu action, but draw its mirror beside the saved button in the information row.
static void placeMoreBesideSave(void) {
    UIView *host = sg_infoHost, *source = sg_playerMoreSource;
    if (!host || !source || host.bounds.size.width < SGRGlassCircleSize * 2) return;
    SGRMirrorButton *button = objc_getAssociatedObject(host, &kInfoMoreKey);
    if (!button) {
        button = [[SGRPlayerMoreButton alloc] initWithFrame:CGRectZero];
        button.fallbackGlyph = [UIImage systemImageNamed:@"ellipsis"];
        button.ownGlyph = YES;
        button.glyphColor = SGRPrimary();
        button.accessibilityLabel = @"More options";
        objc_setAssociatedObject(host, &kInfoMoreKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [button feedFrom:source];
    CGFloat side = kMoreSide;
    CGFloat x = MAX(0, host.bounds.size.width - side * 2 - 16);
    CGRect frame = CGRectMake(x, round((host.bounds.size.height - side) / 2), side, side);
    if (button.superview != host) [host addSubview:button];
    if (!CGRectEqualToRect(button.frame, frame)) button.frame = frame;
    if (host.subviews.lastObject != button) [host bringSubviewToFront:button];
    // Spotify can restore alpha on its own render pass. Keep the source action hidden at the setter too;
    // its mirror remains the only visible menu button, beside Save.
    SGRSuppress(source);
    SGRPlayerMenuWatch(button);
    SGRPlayerMoreButtonInInfoRow(button);
}

void SGRPlayerInfoUnitLaidOut(UIView *host) {
    sg_infoHost = host;
    placeMoreBesideSave();
}

@interface SGRHeaderPress : NSObject
@end
@implementation SGRHeaderPress
// The circle of the control pressed, or of the button under it (the ⋯'s front).
static UIView *circleOf(UIControl *control) {
    return objc_getAssociatedObject(control, &kGlassKey) ?: objc_getAssociatedObject(control.superview, &kGlassKey);
}
- (void)down:(UIControl *)control {
    if (SGUseLegacyGlass()) return;    // the glass answers the press itself (SGGlassInteractiveVia)
    UIView *circle = circleOf(control);
    SGRAnimate(SGRMotionPress, ^{ circle.transform = CGAffineTransformMakeScale(kPressScale, kPressScale); }, nil);
}
- (void)up:(UIControl *)control {
    UIView *circle = circleOf(control);
    SGRAnimate(SGRMotionPress, ^{ circle.transform = CGAffineTransformIdentity; }, nil);
}
@end

// `throughMenu`: the mod's ⋯, whose touch UIKit cancels as the menu comes up on it; the press holds until the
// menu ends, which the button reports as a touch up outside (ContextMenu.x), so its cancel is not listened to.
static void pressFrom(UIControl *control, BOOL throughMenu) {
    if (![control isKindOfClass:UIControl.class] || objc_getAssociatedObject(control, &kPressKey)) return;
    objc_setAssociatedObject(control, &kPressKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    static SGRHeaderPress *press;
    if (!press) press = [SGRHeaderPress new];
    [control addTarget:press action:@selector(down:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    UIControlEvents up = UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchDragExit;
    [control addTarget:press action:@selector(up:) forControlEvents:throughMenu ? up : up | UIControlEventTouchCancel];
}

// `identifiers` holds, for each button, the identifiers it may carry, the first found winning. `watchMenu` hands the ⋯
// to PlayerMenu.m, which opens the system menu from it: the ordinary player's, or the AI DJ's under a kind of its own.
static void glassInside(UIViewController *unit, NSArray<NSArray<NSString *> *> *identifiers, const void **findKeys, void (*watchMenu)(UIView *)) {
    UIView *host = unit.viewIfLoaded;
    if (!host) return;
    NSUInteger found = 0;
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        UIView *button = nil;
        for (NSString *identifier in identifiers[i]) {
            if ((button = SGRFindByIdentifier(host, identifier, findKeys[i]))) break;
        }
        NSString *name = identifiers[i].firstObject;
        static NSMutableSet<NSString *> *said;
        if (!said) said = [NSMutableSet set];
        if (!button) {
            if (![said containsObject:name]) {
                [said addObject:name];
                SGLog(@"redesign player: %@ not found in %@, left as Spotify's", [identifiers[i] componentsJoinedByString:@" or "], NSStringFromClass(host.class));
            }
            continue;
        }
        UIView *circle = SGRGlassInside(button, &kGlassKey, SGRGlassCircleSize);
        // The down arrow and the ⋯ dimmed as the tab bar's glass is, below iOS 26.
        SGRDarkenGlass(circle, &kDimKey, SGRGlassCircleSize / 2, SGRBarDim);
        if (![said containsObject:name] && button.bounds.size.width > 0) {
            [said addObject:name];
            SGLog(@"redesign player: a %.0fpt glass circle in %@ (id %@, %.0fx%.0f, %@)", circle.bounds.size.width, NSStringFromClass(button.class),
                  button.accessibilityIdentifier, button.bounds.size.width, button.bounds.size.height,
                  button.hidden || button.alpha < 0.01 ? @"hidden" : @"shown");
        }
        if ([name isEqualToString:@"Context menu"]) {
            watchMenu(button);
        }
        UIControl *front = SGRSystemMenuFront(button);
        pressFrom(front ?: (UIControl *)button, front != nil);
        // The mod's button over the ⋯ takes its touches, so the press is watched there and moves the ⋯.
        if (front) SGGlassInteractiveVia(front, button, circle);
        found++;
    }

    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *unitName = NSStringFromClass(unit.class);
    if (![logged containsObject:unitName]) {
        [logged addObject:unitName];
        SGLog(@"redesign player: glass inside %lu of %lu buttons in %@", (unsigned long)found, (unsigned long)identifiers.count, unitName);
    }
}

static void glassHeader(UIViewController *unit, void (*watchMenu)(UIView *)) {
    if (watchMenu == SGRPlayerMenuWatch) {
        UIView *host = unit.viewIfLoaded;
        if (!host) return;
        UIView *close = SGRFindByIdentifier(host, @"now-playing-minimize-button", &kCloseKey);
        if (!close) close = SGRFindByIdentifier(host, @"mobile-nowplaying-close-button", &kCloseKey);
        SGRPlayerVanish(close);
        sg_playerMoreSource = SGRFindByIdentifier(host, @"Context menu", &kMoreKey);
        // Hide as soon as the header creates the source, even when the information row is not laid out yet.
        SGRSuppress(sg_playerMoreSource);
        placeMoreBesideSave();
        return;
    }
    static const void *keys[] = {&kCloseKey, &kMoreKey};
    glassInside(unit, @[@[@"now-playing-minimize-button", @"mobile-nowplaying-close-button"], @[@"Context menu"]], keys, watchMenu);
}

%hook _TtC20NowPlaying_ModesImpl18HeaderElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    glassHeader((UIViewController *)self, SGRPlayerMenuWatch);
}
%end

// The AI DJ's player has a header unit of its own with the same two buttons, which the circles never reached.
// Its ⋯ gets the glass but is not watched: the menu it opens (feedback, language, voice) is not the player's.
%group SGRDJHeaderHooks
%hook SGRDJHeaderUnit
- (void)viewDidLayoutSubviews {
    %orig;
    glassHeader((UIViewController *)self, SGRDJPlayerMenuWatch);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    Class djHeader = SGRDJClass(@"DJMHeaderElementsUnitViewController");
    if (djHeader) { %init(SGRDJHeaderHooks, SGRDJHeaderUnit = djHeader); }
    SGRequireClasses(@[@"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit"]);
}
