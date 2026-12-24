#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import "Diagnostics.h"

// Read one command from the private, inherited pipe. EOF is never approval.
enum { VerifyAttachment='A', SecondReset='S', VerifyBlack='V', BlackConfirmed='B', OwnerAlive='H', HelperAlive='P', DisplayChanged='C', ShowCurtain='W', EndProtection='D', WatchingCurtain='R' };
static int guardCommand(int fd) {
    unsigned char byte;
    ssize_t count;
    do count=read(fd,&byte,1); while(count<0 && errno==EINTR);
    return count==1?byte:-1;
}
static BOOL sendGuardCommand(int fd,unsigned char byte) {
    if (fcntl(fd,F_SETNOSIGPIPE,1)<0) return NO;
    int flags=fcntl(fd,F_GETFL);
    if (flags<0 || (!(flags&O_NONBLOCK) && fcntl(fd,F_SETFL,flags|O_NONBLOCK)<0)) return NO;
    ssize_t count;
    do count=write(fd,&byte,1); while(count<0 && errno==EINTR);
    return count==1;
}
static BOOL guardSessionLocked(void) {
    NSDictionary *s=CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return [s[@"CGSSessionScreenIsLocked"] boolValue];
}
static void guardLog(const char *event) {
    os_log(occulterLog(),"Guard %{public}.6f %{public}s",NSProcessInfo.processInfo.systemUptime,event);
    if (isatty(STDERR_FILENO) || getenv("OCCULTER_STDERR"))
        fprintf(stderr,"Guard %.6f %s\n",NSProcessInfo.processInfo.systemUptime,event);
}

// Cover the transition independently of the saved display transfer tables.
// WindowServer automatically expires a reservation if the helper dies.
static CGDisplayFadeReservationToken emergencyBlack(void) {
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
// Installed only by the display helper. A deadline may switch to a visible
// authentication curtain, never to an uncovered desktop.
static void (*prepareRecoveryCurtain)(void);
static void (*runRecoveryCurtain)(void);
static void lockAfterCrash(void) {
    BOOL locked=trySystemLock(^BOOL{ return guardSessionLocked(); },^{
        guardLog("requesting system lock");
        requestSystemAction(CurtainLock);
    },NSDistributedNotificationCenter.defaultCenter,2.,4);
    if (locked) guardLog("system lock confirmed");
    else {
        guardLog("lock unconfirmed; presenting recovery curtain");
        if (!prepareRecoveryCurtain) abort();
        prepareRecoveryCurtain();
    }
}
