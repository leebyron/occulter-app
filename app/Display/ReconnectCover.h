// Keep the temporary windows independent of the authentication curtain. They
// take neither focus nor mouse input, and only cover newly online displays.
@interface ReconnectCover : NSObject
@property NSMutableDictionary<NSNumber *,NSWindow *> *windows;
@property NSSet<NSNumber *> *known;
@property NSMutableSet<NSNumber *> *wakeCandidates;
@property NSSet<NSNumber *> *originalDisplays;

@end
@implementation ReconnectCover
- (BOOL)hasWindows { return self.windows.count!=0; }
- (BOOL)hasWakeCandidates { return self.wakeCandidates.count!=0; }
- (BOOL)coversWakeCandidate:(NSNumber *)display {
    return self.windows[display] && [self.wakeCandidates containsObject:display];
}
- (instancetype)init {
    if ((self=[super init])) {
        _windows=[NSMutableDictionary dictionary];
        _known=[NSSet setWithArray:[NSScreen.screens valueForKeyPath:@"deviceDescription.NSScreenNumber"]];
        _originalDisplays=_known;
        _wakeCandidates=[NSMutableSet set];
    }
    return self;
}
- (NSWindow *)blackWindow:(NSRect)frame {
    NSWindow *w=[[NSWindow alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless
        backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed=NO;
    w.opaque=YES;
    w.backgroundColor=NSColor.blackColor;
    w.ignoresMouseEvents=YES;
    w.hasShadow=NO;
    w.hidesOnDeactivate=NO;
    w.animationBehavior=NSWindowAnimationBehaviorNone;
    w.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary |
        NSWindowCollectionBehaviorIgnoresCycle;
    w.level=NSScreenSaverWindowLevel;
    [w orderFrontRegardless];
    [w display];
    return w;
}
// macOS adds a temporary headless display when the last monitor is
// unplugged. For a one-for-one replacement, look for hardware evidence or
// the original display returning. An additional screen is unambiguous.
- (BOOL)isAttachment:(NSNumber *)key count:(NSUInteger)count {
    if (count>1 || [_originalDisplays containsObject:key]) return YES;
    CGDirectDisplayID d=key.unsignedIntValue;
    uint32_t serial=CGDisplaySerialNumber(d);
    BOOL hardware=CGDisplayIsBuiltin(d)==1 || (serial && serial!=UINT32_MAX);
    displayLog("single replacement id=%u vendor=%x model=%x hardware=%d",d,
        CGDisplayVendorNumber(d),CGDisplayModelNumber(d),hardware);
    return hardware;
}
- (BOOL)update:(NSArray<NSScreen *> *)screens added:(NSSet<NSNumber *> *)added {
    BOOL created=NO;
    NSMutableSet *online=[NSMutableSet set];
    for (NSScreen *screen in screens) {
        NSNumber *key=screen.deviceDescription[@"NSScreenNumber"];
        if (!key) continue;
        [online addObject:key];
        NSWindow *window=_windows[key];
        if (window) {
            if (!NSEqualRects(window.frame,screen.frame)) [window setFrame:screen.frame display:YES];
        } else if (![_known containsObject:key] || [added containsObject:key]) {
            _windows[key]=[self blackWindow:screen.frame];
            if ([self isAttachment:key count:screens.count]) [_wakeCandidates addObject:key];
            displayLog("reconnect cover up id=%u activity=%d",key.unsignedIntValue,[_wakeCandidates containsObject:key]);
            created=YES;
        }
    }
    for (NSNumber *key in _windows.allKeys) if (![online containsObject:key]) {
        [_windows[key] orderOut:nil];
        [_windows removeObjectForKey:key];
        [_wakeCandidates removeObject:key];
    }
    _known=online;
    return created;
}
- (void)clear {
    for (NSWindow *w in _windows.allValues) [w orderOut:nil];
    if (_windows.count) displayLog("reconnect cover down");
    [_windows removeAllObjects];
    [_wakeCandidates removeAllObjects];

}
@end
