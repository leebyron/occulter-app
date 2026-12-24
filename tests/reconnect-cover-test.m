#import <Cocoa/Cocoa.h>
#define CGDisplaySerialNumber(d) ((d)==7?0:123)
#define CGDisplayIsBuiltin(d) 0
#import "Display/ReconnectCover.m"
#define main appmain
#import "Occulter.m"
#undef main
#import <assert.h>
@interface SimulatedPanel:NSObject
@property NSRect frame;
@property NSDictionary *deviceDescription;
@property BOOL dismissed;
@end
@implementation SimulatedPanel
- (void)orderOut:(id)sender { self.dismissed=YES; }
@end
@interface SimulatedReconnect:ReconnectCover
@end
@implementation SimulatedReconnect
- (NSWindow *)blackWindow:(NSRect)frame {
    SimulatedPanel *panel=[SimulatedPanel new]; panel.frame=frame;
    return (id)panel;
}
@end
@interface ReconnectTest:AppDelegate
@end
@implementation ReconnectTest
- (void)showCover { cover=[PrivacyCover new]; }
- (void)check {
    reconnect=[SimulatedReconnect new];
    assert(reconnect.known.count==NSScreen.screens.count);
    reconnect.known=[NSSet setWithObject:@3];
    SimulatedPanel *a=[SimulatedPanel new],*b=[SimulatedPanel new];
    a.deviceDescription=@{@"NSScreenNumber":@3};
    b.deviceDescription=@{@"NSScreenNumber":@6};
    assert(([reconnect update:(id)@[a,b] added:nil]));
    assert(reconnect.windows.count==1 && reconnect.windows[@6]);
    SimulatedPanel *old=(id)reconnect.windows[@6];
    [reconnect update:(id)@[a] added:nil];
    assert(old.dismissed && !reconnect.windows.count);
    [reconnect update:(id)@[a] added:[NSSet setWithObject:@3]];
    SimulatedPanel *mask=(id)reconnect.windows[@3];
    assert(mask && !mask.dismissed);
    helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
    [self restore];
    assert(mask.dismissed && !reconnect && !helper.controlling);
    for (int mode=0;mode<2;mode++) {
        flow=(SessionState){.phase=ScreenHidden,.requiresAuth=mode};
        helper=[[DisplayHelperConnection alloc] initWithDelegate:self];
        reconnect=[SimulatedReconnect new];
        reconnect.originalDisplays=reconnect.known=[NSSet setWithObject:@3];
        b.deviceDescription=@{@"NSScreenNumber":@7};
        assert([reconnect update:(id)@[b] added:nil]);
        [self connectedDisplaysSettled];
        assert(helper.controlling && !cover && !reconnect.windows.count);
        assert([reconnect update:(id)@[a] added:nil]);
        [self connectedDisplaysSettled];
        if (mode) {
            assert(cover && helper.controlling && reconnect.windows.count==1);
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
        }
        assert(!helper.controlling && (!!cover)==mode);
        if (mode) assert(reconnect.windows.count==1);
        else assert(!reconnect);
        [reconnect clear]; reconnect=nil;
        cover=nil;helper=nil;
    }
}
@end
int main(){@autoreleasepool{
    [NSApplication sharedApplication];
    [[ReconnectTest new] check];
    puts("Screen inventory, attach, detach, same-ID reconnect and immediate wake passed");
    return 0;
}}
