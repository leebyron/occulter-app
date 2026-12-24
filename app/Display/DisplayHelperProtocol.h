#pragma once
#import <Foundation/Foundation.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import "Diagnostics.h"

/// One byte per message on inherited pipes. While hidden the owner renews
/// its lease with OwnerAlive. EOF or lease expiry never disarms protection.
/// ShowCurtain requests restoration behind an opaque cover. Wait for
/// WatchingCurtain before transferring heartbeat duty to the curtain.
enum {
    // Menu app to helper
    OwnerAlive='H', DisplayChanged='C', VerifyAttachment='A', VerifyBlack='V',
    ShowCurtain='W', EndProtection='D',
    // Helper to menu app
    HelperReady='1', HelperHideFailed='!', HelperAlive='P',
    SecondReset='S', BlackConfirmed='B', WatchingCurtain='R'
};
static inline int guardCommand(int fd) {
    unsigned char byte;
    ssize_t count;
    do count=read(fd,&byte,1); while(count<0 && errno==EINTR);
    return count==1?byte:-1;
}
static inline BOOL sendGuardCommand(int fd,unsigned char byte) {
    if (fcntl(fd,F_SETNOSIGPIPE,1)<0) return NO;
    int flags=fcntl(fd,F_GETFL);
    if (flags<0 || (!(flags&O_NONBLOCK) && fcntl(fd,F_SETFL,flags|O_NONBLOCK)<0)) return NO;
    ssize_t count;
    do count=write(fd,&byte,1); while(count<0 && errno==EINTR);
    return count==1;
}
static inline void guardLog(const char *event) {
    os_log(occulterLog(),"Guard %{public}.6f %{public}s",NSProcessInfo.processInfo.systemUptime,event);
    if (isatty(STDERR_FILENO) || getenv("OCCULTER_STDERR"))
        fprintf(stderr,"Guard %.6f %s\n",NSProcessInfo.processInfo.systemUptime,event);
}
