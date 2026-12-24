#pragma once
#import <Foundation/Foundation.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import "Diagnostics.h"

// Read one command from the private, inherited pipe. EOF is never approval.
enum {
    VerifyAttachment='A', SecondReset='S', VerifyBlack='V', BlackConfirmed='B',
    OwnerAlive='H', HelperAlive='P', DisplayChanged='C', ShowCurtain='W',
    EndProtection='D', WatchingCurtain='R'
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
