// Exercise real snapshot and restore logic with synthetic panels and temporary files.
#import <Cocoa/Cocoa.h>
#import <poll.h>
#import <assert.h>
static double now(void){return NSProcessInfo.processInfo.systemUptime;}
static float gammaMax[]={0,1,.85,.68}, levels[]={0,.65,.75,.42};
static int connected[]={0,1,1,0};
static int panels(int limit,CGDirectDisplayID *ids,uint32_t *num) {
    *num=0;
    for(int d=3;d;d--) if(connected[d]) ids[(*num)++]=d;
    return 0;
}
static int getTable(int d,int n,float *r,float *g,float *b,uint32_t *count) {
    *count=n; r[n-1]=g[n-1]=b[n-1]=gammaMax[d];return 0;
}
static int setTable(int d,int n,const float *r,const float *g,const float *b) {
    gammaMax[d]=r[n-1];return 0;
}
static int getBrightness(CGDirectDisplayID d,float *x){*x=levels[d];return 0;}
static int setBrightness(CGDirectDisplayID d,float x){levels[d]=x;return 0;}
static bool adjustablePanel(CGDirectDisplayID d){return true;}
static NSURL *temp;
#define CGGetOnlineDisplayList panels
#define CGDisplayIsOnline(d) connected[d]
#define CGDisplayGammaTableCapacity(d) (256*d)
#define CGSetDisplayTransferByTable setTable
#define CGGetDisplayTransferByTable getTable
#define CGDisplayRestoreColorSyncSettings() abort()
#define CGDisplayCreateUUIDFromDisplayID(d) CFUUIDCreateFromUUIDBytes(NULL,((CFUUIDBytes){.byte15=(uint8_t)d}))
#define OCCULTER_TEST_RECORD_URL temp
#import "Display/Recovery.m"
#import "Authentication/CurtainActions.h"
#import "Display/CrashGuard.h"
#import "Display/DarkDisplay.m"
#import "Display/DisplayHelper.m"
