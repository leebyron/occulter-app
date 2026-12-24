#import "Session/AwakeSession.h"
#import "awake-fixture.h"
#include <assert.h>

int main(void) { @autoreleasepool {
    AwakeSession *session=[AwakeSession new];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [session select:-1];
    assert([session selectDelay:10]);
    [session select:5];
    assert(!session.idleMinutes && [prefs integerForKey:@"IdleMinutes"]==10);
    assert(![session extendByMinutes:10] && session.idleMinutes==10);
    [session stop];
    [session resumeLastChoice];
    assert(session.choice==5 && !session.idleMinutes);

    // Both deadlines pass while paused. Only a fixed duration should resume.
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:.25];
    AwakeSession *until=[AwakeSession new];
    [session apply:5 until:end originalSeconds:0];
    [until apply:AwakeUntilTime until:end originalSeconds:15*60];
    [session pause];
    [until pause];
    NSTimeInterval frozen=session.remaining;
    [NSThread sleepUntilDate:[end dateByAddingTimeInterval:.05]];
    assert(session.remaining==frozen && until.remaining<=0);
    [until resume];
    assert(!until.choice && !until.deadline);
    [session resume];
    assert(session.choice==5 && session.remaining>0 && session.remaining<=frozen);
    [session stop];

    // Restore an older Until record without an original duration, then extend it.
    [prefs setBool:YES forKey:@"StayAwakeOnLaunch"];
    [prefs setObject:@{@"minutes":@(AwakeUntilTime),@"until":[NSDate dateWithTimeIntervalSinceNow:8*60]}
              forKey:@"AwakeSession"];
    [session load];
    assert(session.choice==AwakeUntilTime && !session.idleMinutes);
    assert(![session extendByMinutes:5] && session.choice==AwakeUntilTime && session.idleMinutes==10);
    NSDate *extended=session.deadline;
    [session load];
    assert([session.deadline isEqual:extended] && session.idleMinutes==10);
    [session stop];
    assert(![session canSelectDelay:HideWalkingAway]);
    [session select:5];
    assert([session selectDelay:HideWalkingAway] && !session.idleMinutes);
    [session stop];
    assert(!session.hideChoice);
    [session resumeLastChoice];
    assert(session.hideChoice==HideWalkingAway);
    assert([session selectDelay:0] && session.lastDelay==HideWalkingAway);
    assert([session selectDelay:HideWalkingAway]);
    [session pause];
    [session clearWalkingAway];
    assert(!session.hideChoice && session.lastDelay==1);
    [session resume];
    assert([session selectDelay:1] && session.hideChoice==1);
    [session clearWalkingAway];
    assert(session.hideChoice==1);
    [session stop];
    puts("Stay Awake choices, delay eligibility, paused deadlines and saved Until extension passed");
}}
