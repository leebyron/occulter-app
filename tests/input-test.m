#define main appmain
#include "Shade.m"
#undef main
#include <assert.h>
int main(void){
    uint64_t baseline=50;
    assert(!activityChanged(&baseline,53,10.2,10.65));
    for(int i=1;i<10000;i++) assert(!activityChanged(&baseline,53,10+i,10.65));
    assert(activityChanged(&baseline,54,10011,10.65));
    assert(!activityChanged(&baseline,54,10012,10.65));
    assert(activityChanged(&baseline,0,10013,10.65));
    NSDate *t=NSDate.date;
    NSMutableDictionary *event=[@{@"AssertType":@"UserIsActive", @"Process Name":@"WindowServer",
        @"AssertName":@"com.apple.iohideventsystem.queue.tickle.nxevent service:IOHIDSystem pid:46432 process:System Events",
        @"AssertStartWhen":t} mutableCopy];
    assert(syntheticActivity(event,t));
    assert(!syntheticActivity(event,[t dateByAddingTimeInterval:1]));
    event[@"AssertTimeoutUpdateTime"]=[t dateByAddingTimeInterval:1];
    assert(syntheticActivity(event,[t dateByAddingTimeInterval:1]));
    event[@"AssertName"]=@"com.apple.iohideventsystem.queue.tickle serviceID:10000252e service:AppleHIDKeyboardEventDriver product:Karabiner DriverKit VirtualHIDKeyboard 1.8.0 eventType:3";
    assert(!syntheticActivity(event,[t dateByAddingTimeInterval:1]));
    puts("wake tests passed");
}
