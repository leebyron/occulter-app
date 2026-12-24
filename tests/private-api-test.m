// Run each lookup scenario in a clean process because the production
// framework resolvers use dispatch_once. No physical display or lock calls.
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <dlfcn.h>
#import <assert.h>
#import <poll.h>
static const char *missing;
static int writes,prepared,lookups;
static BOOL readError,writeError;
static NSDateFormatter *makeFormatter(void) __attribute__((ns_returns_retained));
static NSDateFormatter *makeFormatter(void) {
    NSDateFormatter *f=[NSDateFormatter new]; f.dateFormat=@"'full' HH:mm"; return f;
}
static NSDateFormatter *makeTime(void) __attribute__((swiftcall,ns_returns_retained));
static NSDateFormatter *makeTime(void) {
    NSDateFormatter *f=[NSDateFormatter new]; f.dateFormat=@"'short' HH:mm"; return f;
}
static void *lookup(const char *);
static void prepare(void){ prepared++; }
#define dlopen(path,flags) ((void *)1)
#define dlsym(handle,name) lookup(name)
#define CGSessionCopyCurrentDictionary() CFBridgingRetain(@{})
#import "panel-fixture.h"
#import "Authentication/CurtainActions.m"
#define prepareEmergency prepare
#import "Display/CrashGuard.m"
#import "Authentication/MenuClock.m"
#import "Menu/AwakeUntil.h"
NSDatePicker *makeUntilField(Class type);
@interface UntilTimePicker (Fixture)
@property(nonatomic,readonly) BOOL finished,committed;
@property NSDatePicker *control;
- (BOOL)handleKey:(NSEvent *)event;
@end
#undef dlopen
#undef dlsym

static int readPanel(CGDirectDisplayID d,float *x) {
    if (readError) return 1;
    return getBrightness(d,x);
}
static int writePanel(CGDirectDisplayID d,float x) {
    writes++;
    return writeError?1:setBrightness(d,x);
}
static void *lookup(const char *name) {
    lookups++;
    if (!strcmp(name,missing)) return NULL;
    if (!strcmp(name,"DisplayServicesGetBrightness")) return readPanel;
    if (!strcmp(name,"DisplayServicesSetBrightness")) return writePanel;
    if (!strcmp(name,"DisplayServicesCanChangeBrightness")) return adjustablePanel;
    if (!strcmp(name,"ControlCenterCopyClockDateFormatter")) return makeFormatter;
    if (strstr(name,"CopyClockTimeFormatter")) return !strcmp(missing,"time")?NULL:makeTime;
    abort();
}
static void checkDisplay(void) {
    temp=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathComponent:@"restore.plist"]]];
    connected[2]=0;
    BOOL unavailable=!strncmp(missing,"DisplayServices",15);
    readError=!strcmp(missing,"read-error");
    writeError=!strcmp(missing,"write-error");
    assert(loadBrightnessControls()==!unavailable && lookups==3);
    int lock=acquireFileLock(temp); assert(lock>=0);
    DarkDisplays *screens=[DarkDisplays new];
    assert(![screens scan:"test" deferBlack:YES checkingAttachment:NO]);
    assert(![screens fadeToBlack]);
    assert(!gammaMax[1] && levels[1]==.65f);
    assert(writes==(writeError?1:0));
    close(lock);
    assert(recoverDisplays() && gammaMax[1]==1 && levels[1]==.65f);
    // A reconnected display can have a snapshot from an earlier process.
    lock=acquireFileLock(temp); assert(lock>=0);
    NSURL *url=screenRecord(displayIdentity(1));
    float table[]={0,1,0,1,0,1};
    assert(saveDisplayState(url,1,table,2,2,.65f));
    levels[1]=0; writes=0;
    screens=[DarkDisplays new];
    assert(![screens scan:"test" deferBlack:NO checkingAttachment:NO] && !gammaMax[1]);
    [screens clampForLock];
    [screens fadeToVisibleWatching:nil];
    close(lock);
    assert(!recoverDisplays() && gammaMax[1]==1 && levels[1]==(readError?.65f:0));
    if (unavailable) assert(!writes);
    assert([[NSDictionary dictionaryWithContentsOfURL:url error:nil][@"level"] floatValue]==.65f);
    readError=writeError=NO;
    readLevel=readPanel; writeLevel=writePanel; adjustable=adjustablePanel;
    assert(recoverDisplays() && levels[1]==.65f && ![NSFileManager.defaultManager fileExistsAtPath:url.path]);
    [NSFileManager.defaultManager removeItemAtURL:temp.URLByDeletingLastPathComponent error:nil];
}
@interface NoFirstSegmentCell : NSDatePickerCell
@end
@implementation NoFirstSegmentCell
- (BOOL)respondsToSelector:(SEL)sel {
    return sel!=@selector(_isFirstSubfieldSelected) && [super respondsToSelector:sel];
}
- (BOOL)_isFirstSubfieldSelected { abort(); }
@end
int main(int argc,char **argv){ @autoreleasepool {
    assert(argc==2); missing=argv[1];
    if (!strcmp(missing,"SACLockScreenImmediate")) {
        assert(requestSystemAction(CurtainLock)==unimpErr);
        lockAfterCrash();
        assert(lookups==1 && prepared==1);
    } else if (!strcmp(missing,"picker")) {
        [NSApplication sharedApplication];
        UntilTimePicker *p=[UntilTimePicker new];
        p.control=makeUntilField(NSDatePicker.class);
        p.control.cell=[NoFirstSegmentCell new];
        for (NSNumber *code in @[@(kVK_LeftArrow),@(kVK_Return)]) {
            NSString *s=code.intValue==kVK_Return?@"\r":@"\uF702";
            assert([p handleKey:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:s
                charactersIgnoringModifiers:s isARepeat:NO keyCode:code.intValue]]);
            assert(p.finished==(code.intValue==kVK_Return));
        }
        assert(p.committed);
    } else if (!strcmp(missing,"time") || !strcmp(missing,"ControlCenterCopyClockDateFormatter")) {
        MenuClock *clock=[[MenuClock alloc] initWithPreferences:@{@"ShowSeconds":@YES}
            locale:[NSLocale localeWithLocaleIdentifier:@"en_GB"] useSystem:YES];
        BOOL missingTime=!strcmp(missing,"time");
        assert(lookups==2 && clock.systemFormat==missingTime);
        assert([clock.full stringFromDate:NSDate.date].length && [clock.time stringFromDate:NSDate.date].length);
        assert([clock.time.dateFormat containsString:@"short"]==!missingTime);
        if (missingTime) assert([clock.time.dateFormat containsString:@"ss"]);
    } else checkDisplay();
    printf("Private API failure passed: %s\n",missing);
}}
