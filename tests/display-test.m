#define MOCK_DISPLAY 1
#import <Cocoa/Cocoa.h>
#import <poll.h>
#include <assert.h>
static int step,writes[4],broken;
static float endpoint[4];
static NSString *displayIdentity(CGDirectDisplayID d) {return [@(d) stringValue];}
static CGError fakeList(uint32_t max,CGDirectDisplayID *ids,uint32_t *n) {
    ids[0]=step?2:1; ids[1]=step?1:2; ids[2]=3;
    *n=step==0?2:3;
    if (step==2) {ids[1]=3; *n=2;}
    return 0;
}
static int fakePoll(struct pollfd *fds,int n,int ms) {
    if (broken && ms==1500) return 1;
    assert(ms>0 && ms<=250);
    assert(!endpoint[1] && !endpoint[2] && (!step || !endpoint[3]));
    if (++step==2) endpoint[2]=.8f;
    return step==5;
}
static int fakeGet(int d,int n,float *r,float *g,float *b,uint32_t *count) {
    if (broken && d==3) return 1;
    *count=n;
    r[n-1]=g[n-1]=b[n-1]=endpoint[d];
    return 0;
}
static int fakeSet(int d,int n,float *r,float *g,float *b) {
    writes[d]++;
    endpoint[d]=r[n-1];
    assert(endpoint[d]==g[n-1] && endpoint[d]==b[n-1]);
    return 0;
}
#define CGGetOnlineDisplayList fakeList
#define CGDisplayGammaTableCapacity(d) (256*d)
#define CGGetDisplayTransferByTable fakeGet
#define CGSetDisplayTransferByTable fakeSet
#define poll fakePoll
#define main appmain
#include "Occulter.m"
#undef main
int main(void) { @autoreleasepool {
    endpoint[1]=1; endpoint[2]=.9; endpoint[3]=.7;
    char *args[]={"Occulter","--blackout","0",NULL};
    assert(appmain(3,args)==0 && step==5);
    assert(endpoint[2]==.8f && endpoint[3]==.7f && writes[2]==3);
    step=0; broken=1; endpoint[1]=1;
    assert(appmain(3,args)==2 && endpoint[1]==1 && endpoint[2]==.8f && endpoint[3]==.7f);
    puts("Multiple displays, reorder, connection, calibration and partial failure passed");
}}
