#import "Display/DisplayEvents.h"
#import <time.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import "Diagnostics.h"

// Both processes use the same monotonic clock. Record the callback time even
// if the display worker is still inside a slow WindowServer operation.
static double displayTime(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-9; }
__attribute__((format(printf,1,2)))
void displayLog(const char *format,...) {
    char message[512];
    va_list args;
    va_start(args,format);
    vsnprintf(message,sizeof(message),format,args);
    va_end(args);
    double timestamp=displayTime();
    os_log_info(occulterLog(),"Display %{public}.6f %{public}s",timestamp,message);
    if (isatty(STDERR_FILENO) || getenv("OCCULTER_STDERR"))
        fprintf(stderr,"Display %.6f %s\n",timestamp,message);
}

typedef struct {
    double stamp;
    CGDirectDisplayID display;
    CGDisplayChangeSummaryFlags flags;
} DisplayEvent;

// The menu app owns one nonblocking channel. Keep the descriptors for
// its lifetime so an in-flight callback can never write to a reused fd.
static int displayEvents[2]={-1,-1};
static void displayChanged(CGDirectDisplayID display,CGDisplayChangeSummaryFlags flags,void *context) {
    int saved=errno;
    DisplayEvent event={displayTime(),display,flags};
    // A full pipe already guarantees a complete rescan. No AppKit or
    // Core Graphics calls, locks or logging on the callback thread.
    (void)write(displayEvents[1],&event,sizeof(event));
    errno=saved;
}
static BOOL makeDisplayChannel(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        int fds[2];
        if (pipe(fds)) return;
        for (int i=0;i<2;i++) {
            if (fcntl(fds[i],F_SETFL,O_NONBLOCK)<0 || fcntl(fds[i],F_SETFD,FD_CLOEXEC)<0) {
                close(fds[0]); close(fds[1]); return;
            }
        }
        displayEvents[0]=fds[0]; displayEvents[1]=fds[1];
    });
    return displayEvents[0]>=0;
}
static int startDisplayEvents(void) {
    if (!makeDisplayChannel()) { displayLog("channel unavailable"); return -1; }
#ifdef OCCULTER_TEST_RECORD_URL
    return displayEvents[0];
#else
    CGError error=CGDisplayRegisterReconfigurationCallback(displayChanged,NULL);
    displayLog("CG registration result=%d",error);
    return error?-1:displayEvents[0];
#endif
}
static void stopDisplayEvents(int fd) {
#ifndef OCCULTER_TEST_RECORD_URL
    if (fd>=0) CGDisplayRemoveReconfigurationCallback(displayChanged,NULL);
#endif
}
static NSSet<NSNumber *> *drainDisplayEvents(int fd) {
    NSMutableSet *added=[NSMutableSet set];
    DisplayEvent events[64];
    ssize_t bytes=read(fd,events,sizeof(events));
    for (int i=0;i<bytes/(ssize_t)sizeof(DisplayEvent);i++) {
        DisplayEvent e=events[i];
        if (e.flags & kCGDisplayAddFlag) [added addObject:@(e.display)];
        const char *phase=(e.flags&kCGDisplayBeginConfigurationFlag)?"begin":
            (e.flags&kCGDisplayAddFlag)?"add":(e.flags&kCGDisplayRemoveFlag)?"remove":"change";
        displayLog("CG %s id=%u flags=0x%x callback=%.6f queue_ms=%.2f",
            phase,e.display,e.flags,e.stamp,(displayTime()-e.stamp)*1000);
    }
    return added;
}

// Core Graphics delivers these through the menu app's event loop. Forward
// one command per batch and leave display writes to the blackout helper.
dispatch_source_t observeDisplayEvents(dispatch_queue_t queue,void (^notify)(NSSet<NSNumber *> *)) {
    int fd=startDisplayEvents();
    if (fd<0) return nil;
    dispatch_source_t source=dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,fd,0,queue);
    dispatch_source_set_event_handler(source,^{
        notify(drainDisplayEvents(fd));
    });
    dispatch_resume(source);
    return source;
}

void cancelDisplayObservation(dispatch_source_t source) {
    if (!source) return;
    stopDisplayEvents(displayEvents[0]);
    dispatch_source_cancel(source);
}
