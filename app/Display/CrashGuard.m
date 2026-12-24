#import "Display/CrashGuard.h"
#import "Authentication/CurtainActions.h"
#import "Authentication/EmergencyCurtain.h"
#import "Display/DisplayHelperProtocol.h"

#import "Session/SessionLock.h"

// Cover the transition independently of the saved display transfer tables.
// WindowServer automatically expires a reservation if the helper dies.
CGDisplayFadeReservationToken emergencyBlack(void) {
    CGDisplayFadeReservationToken token=kCGDisplayFadeReservationInvalidToken;
    if (CGAcquireDisplayFadeReservation(15,&token)==kCGErrorSuccess) {
        if (CGDisplayFade(token,0,kCGDisplayBlendNormal,kCGDisplayBlendSolidColor,0,0,0,true)==kCGErrorSuccess) {
            guardLog("solid black applied");
            return token;
        }
        CGReleaseDisplayFadeReservation(token);
    }
    guardLog("fade reservation unavailable");
    return kCGDisplayFadeReservationInvalidToken;
}

static BOOL trySystemLock(BOOL (^locked)(void), void (^request)(void),
                              NSNotificationCenter *center, NSTimeInterval watchdog, unsigned attempts) {
    // Register first so a fast lock cannot land between the request and wait.
    __block BOOL confirmed=NO;
    CFRunLoopRef loop=CFRunLoopGetCurrent();
    id observer=[center addObserverForName:@"com.apple.screenIsLocked" object:nil
        queue:nil usingBlock:^(NSNotification *note) {
            if (locked()) {
                confirmed=YES;
                CFRunLoopStop(loop);
            }
        }];
    while (attempts-- && !confirmed && !locked()) @autoreleasepool {
        request();
        if (confirmed || locked()) break;
        // A missed notification only delays recovery. A timeout never grants it.
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,watchdog,false);
    }
    [center removeObserver:observer];
    return confirmed || locked();
}
void lockAfterCrash(void) {
    BOOL locked=trySystemLock(^BOOL{ return guardSessionLocked(); },^{
        guardLog("requesting system lock");
        requestSystemAction(CurtainLock);
    },NSDistributedNotificationCenter.defaultCenter,2.,4);
    if (locked) guardLog("system lock confirmed");
    else {
        guardLog("lock unconfirmed; presenting recovery curtain");
        prepareEmergency();
    }
}
