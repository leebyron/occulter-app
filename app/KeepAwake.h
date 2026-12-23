#import <Cocoa/Cocoa.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

// Owned only by the menu app. The display helper must never extend this lease.
@interface KeepAwake : NSObject {
    IOPMAssertionID display, activityID;
    NSTimer *renewal;
    BOOL inactiveSession, sleeping, saver;
}
@property(nonatomic) BOOL enabled;
@end

@implementation KeepAwake
- (instancetype)init {
    if ((self=[super init])) {
        NSNotificationCenter *workspace=NSWorkspace.sharedWorkspace.notificationCenter;
        for (NSString *name in @[NSWorkspaceSessionDidResignActiveNotification,
                                NSWorkspaceSessionDidBecomeActiveNotification,
                                NSWorkspaceWillSleepNotification, NSWorkspaceDidWakeNotification])
            [workspace addObserver:self selector:@selector(powerChanged:) name:name object:nil];
        for (NSString *name in @[@"com.apple.screensaver.didstart",@"com.apple.screensaver.didstop"])
            [NSDistributedNotificationCenter.defaultCenter addObserver:self
                selector:@selector(powerChanged:) name:name object:nil];
    }
    return self;
}
- (void)releaseAssertions {
    if (display) IOPMAssertionRelease(display);
    if (activityID) IOPMAssertionRelease(activityID);
    display=activityID=kIOPMNullAssertionID;
}
- (void)update {
    NSString *front=NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier;
    if (!_enabled || inactiveSession || sleeping || saver ||
        [front isEqual:@"com.apple.ScreenSaver.Engine"] || [front isEqual:@"com.apple.loginwindow"]) {
        [self releaseAssertions];
        return;
    }
    CFStringRef label=CFSTR("Occulter: Stay Awake");
    // Preventing idle display sleep also prevents idle system sleep. Keep
    // this assertion until explicitly disabled. Refresh only user activity.
    if (!display) {
        IOPMAssertionID next=kIOPMNullAssertionID;
        if (IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep,
                kIOPMAssertionLevelOn,label,&next)==kIOReturnSuccess) display=next;
    }
    IOPMAssertionID current=activityID;
    if (IOPMAssertionDeclareUserActivity(label,kIOPMUserActiveLocal,&current)==kIOReturnSuccess)
        activityID=current;
    else if (activityID) {
        IOPMAssertionRelease(activityID);
        activityID=kIOPMNullAssertionID;
    }
}
- (void)powerChanged:(NSNotification *)note {
    NSString *n=note.name;
    if ([n isEqual:NSWorkspaceSessionDidResignActiveNotification]) inactiveSession=YES;
    if ([n isEqual:NSWorkspaceSessionDidBecomeActiveNotification]) inactiveSession=NO;
    if ([n isEqual:NSWorkspaceWillSleepNotification]) sleeping=YES;
    if ([n isEqual:NSWorkspaceDidWakeNotification]) sleeping=NO;
    if ([n isEqual:@"com.apple.screensaver.didstart"]) saver=YES;
    if ([n isEqual:@"com.apple.screensaver.didstop"]) saver=NO;
    [self update];
}
- (void)setEnabled:(BOOL)enabled {
    _enabled=enabled;
    [renewal invalidate];
    renewal=nil;
    if (enabled) {
        __weak KeepAwake *owner=self;
        renewal=[NSTimer timerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer){[owner update];}];
        renewal.tolerance=1;
        [NSRunLoop.mainRunLoop addTimer:renewal forMode:NSRunLoopCommonModes];
    }
    [self update];
}
- (void)dealloc {
    [renewal invalidate];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [NSDistributedNotificationCenter.defaultCenter removeObserver:self];
    [self releaseAssertions];
}
@end
