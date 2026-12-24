#import "Display/Recovery.h"
// Called by the helper and, if it dies, by the menu app. Keep an atomic
// snapshot until the correct display acknowledges the original brightness.
#import <dlfcn.h>
#import <fcntl.h>
#import <sys/file.h>
#import "Diagnostics.h"

static int (*readLevel)(CGDirectDisplayID,float *);
static int (*writeLevel)(CGDirectDisplayID,float);
static bool (*adjustable)(CGDirectDisplayID);

BOOL loadBrightnessControls(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        void *h=dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_LOCAL|RTLD_LAZY);
        if (!h) return;
        readLevel=dlsym(h,"DisplayServicesGetBrightness");
        writeLevel=dlsym(h,"DisplayServicesSetBrightness");
        adjustable=dlsym(h,"DisplayServicesCanChangeBrightness");
    });
    return readLevel && writeLevel && adjustable;
}

int writeBrightness(CGDirectDisplayID d,float level) {
    return loadBrightnessControls()?writeLevel(d,level):-1;
}

BOOL readBrightness(CGDirectDisplayID d,float *level) {
    *level=NAN;
    double start=NSProcessInfo.processInfo.systemUptime;
    BOOL ok=loadBrightnessControls() && adjustable(d) && !readLevel(d,level)
        && isfinite(*level) && *level>=0 && *level<=1;
    slowDisplayCall("read backlight",start);
    return ok;
}

NSString *displayIdentity(CGDirectDisplayID d) {
    CFUUIDRef uuid=CGDisplayCreateUUIDFromDisplayID(d);
    if (!uuid) return nil;
    NSString *s=CFBridgingRelease(CFUUIDCreateString(NULL,uuid));
    CFRelease(uuid);
    return s;
}

NSURL *recoveryRecordURL(void) {
#ifdef OCCULTER_TEST_RECORD_URL
    return OCCULTER_TEST_RECORD_URL;
#else
    NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask].firstObject;
    return [base URLByAppendingPathComponent:@"com.leebyron.occulter/restore.plist"];
#endif
}

int acquireFileLock(NSURL *url) {
    if (!url || ![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return -1;
    NSURL *lock=[url URLByAppendingPathExtension:@"lock"];
    return open(lock.fileSystemRepresentation,O_CREAT|O_CLOEXEC|O_RDWR|O_EXLOCK|O_NONBLOCK,0600);
}

/// With the display lock held, atomically save the panel UUID, original RGB ramps,
/// stride, sample count and optional brightness before the first display write.
BOOL saveDisplayState(NSURL *url, CGDirectDisplayID d, float *rgb,uint32_t n,uint32_t count, float level) {
    NSString *uid=displayIdentity(d);
    if (!uid) return NO;
    NSMutableDictionary *state=[@{@"uuid":uid,@"stride":@(n),@"count":@(count),
        @"table":[NSData dataWithBytes:rgb length:3*n*sizeof(float)]} mutableCopy];
    if (isfinite(level)) state[@"level"]=@(level);
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:state
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return [data writeToURL:url options:NSDataWritingAtomic error:nil];
}

static BOOL restoreLevel(CGDirectDisplayID d,float level) {
    if (!loadBrightnessControls() || !isfinite(level) || level<0 || level>1) return NO;
    float current;
    if (readBrightness(d,&current) && fabsf(current-level)<.001f) return YES;
    for (int attempt=0;attempt<3;attempt++) {
        if (CGDisplayIsOnline(d)!=1) return NO;
        if (adjustable(d) && !writeLevel(d,level)) {
            for (int i=0;i<5;i++) {
                float check;
                if (readBrightness(d,&check) && fabsf(check-level)<0.001f) return YES;
                if (i<4) usleep(80000);
            }
        } else usleep(100000);
    }
    return NO;
}

// Caller holds the file lock. Never apply a saved value to another display.
BOOL validDisplayRecord(NSDictionary *s) {
    if (![s[@"uuid"] isKindOfClass:NSString.class] ||
        ![s[@"stride"] isKindOfClass:NSNumber.class] ||
        ![s[@"count"] isKindOfClass:NSNumber.class] ||
        ![s[@"table"] isKindOfClass:NSData.class]) return NO;
    unsigned stride=[s[@"stride"] unsignedIntValue], count=[s[@"count"] unsignedIntValue];
    if (!stride || stride>65536 || count<2 || count>stride ||
        [s[@"table"] length]!=3*stride*sizeof(float)) return NO;
    if (s[@"level"] && ![s[@"level"] isKindOfClass:NSNumber.class]) return NO;
    float level=[s[@"level"] floatValue];
    if (!isfinite(level) || level<0 || level>1) return NO;
    const float *rgb=[s[@"table"] bytes];
    for (unsigned ch=0;ch<3;ch++)
        for (unsigned i=0;i<count;i++)
            if (!isfinite(rgb[ch*stride+i])) return NO;
    return YES;
}
static CGError applySavedTable(CGDirectDisplayID d,NSDictionary *s) {
    const float *rgb=[s[@"table"] bytes];
    unsigned stride=[s[@"stride"] unsignedIntValue], count=[s[@"count"] unsignedIntValue];
    unsigned capacity=CGDisplayGammaTableCapacity(d);
    if (capacity<2 || capacity>65536) return kCGErrorRangeCheck;
    if (capacity==stride) return CGSetDisplayTransferByTable(d,count,rgb,rgb+stride,rgb+2*stride);
    float *converted=malloc(3*capacity*sizeof(float));
    if (!converted) return kCGErrorCannotComplete;
    for (unsigned ch=0;ch<3;ch++) for (unsigned i=0;i<capacity;i++) {
        double source=(double)i*(count-1)/(capacity-1);
        unsigned index=(unsigned)source, next=MIN(index+1,count-1);
        float fraction=source-index;
        converted[ch*capacity+i]=rgb[ch*stride+index]*(1-fraction)+rgb[ch*stride+next]*fraction;
    }
    CGError error=CGSetDisplayTransferByTable(d,capacity,converted,converted+capacity,converted+2*capacity);
    free(converted);
    return error;
}
/// Missing records succeed. Keep malformed, disconnected or partially restored
/// records for later recovery. Only the matching display can retire its record.
static BOOL restoreState(NSURL *url) {
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path]) return YES;
    NSDictionary *s=[NSDictionary dictionaryWithContentsOfURL:url error:nil];
    if (!validDisplayRecord(s)) {
        os_log_error(occulterLog(),"Invalid display recovery record preserved");
        return NO;
    }
    CGDirectDisplayID ids[64]; uint32_t num=0;
    if (CGGetOnlineDisplayList(64,ids,&num)) return NO;
    for (unsigned i=0;i<num;i++) {
        CGDirectDisplayID d=ids[i];
        if (![displayIdentity(d) isEqual:s[@"uuid"]]) continue;
        double start=NSProcessInfo.processInfo.systemUptime;
        CGError e=applySavedTable(d,s);
        slowDisplayCall("restore gamma",start);
        if (e) CGDisplayRestoreColorSyncSettings();
        if (s[@"level"] && !restoreLevel(d,[s[@"level"] floatValue])) return NO;
        if (e) return NO;
        return [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    }
    return NO;
}

NSURL *screenRecord(NSString *uid) {
    return [recoveryRecordURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:
        [NSString stringWithFormat:@"restore-%@.plist",uid]];
}

// Do not let a disconnected panel block recovery on the remaining screens.
BOOL restoreConnectedDisplays(void) {
    CGDirectDisplayID ids[64]; uint32_t num=0;
    if (CGGetOnlineDisplayList(64,ids,&num) || num>=64) return NO;
    NSURL *legacy=recoveryRecordURL();
    NSString *oldID=[NSDictionary dictionaryWithContentsOfURL:legacy error:nil][@"uuid"];
    BOOL ok=YES;
    for (unsigned i=0;i<num;i++) {
        NSString *uid=displayIdentity(ids[i]);
        if (!uid) { ok=NO; continue; }
        if ([oldID isEqual:uid] && !restoreState(legacy)) ok=NO;
        if (!restoreState(screenRecord(uid))) ok=NO;
    }
    return ok;
}
/// Acquire the helper lock and recover connected panels, including legacy records.
/// A busy lock or incomplete restore is retryable. Run off the main thread.
BOOL recoverDisplays(void) {
    int lock=acquireFileLock(recoveryRecordURL());
    if (lock<0) return NO;
    BOOL ok=restoreConnectedDisplays();
    close(lock);
    return ok;
}
