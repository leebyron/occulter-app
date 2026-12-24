#pragma once
#import <Foundation/Foundation.h>
#import <os/log.h>

static os_log_t occulterLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once,^{ log=os_log_create("com.leebyron.occulter","lifecycle"); });
    return log;
}

static inline void slowDisplayCall(const char *operation,double started) {
    double seconds=NSProcessInfo.processInfo.systemUptime-started;
    if (seconds>=.050)
        os_log_info(occulterLog(),"Slow display operation %{public}s took %{public}.1f ms",
                    operation,seconds*1000);
}
