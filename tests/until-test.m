#define main appmain
#import "Occulter.m"
#undef main
#include <assert.h>

static NSDate *date(NSString *iso) {
    return [[NSISO8601DateFormatter new] dateFromString:iso];
}

@interface UntilTest:AppDelegate
@end
@implementation UntilTest
- (void)run {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSArray *keys=@[@"AwakeUntilMinute",@"AwakeSession",@"LastAwakeMinutes",@"IdleMinutes",@"StayAwakeOnLaunch"];
    NSMutableDictionary *original=[NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        if ([prefs objectForKey:key]) original[key]=[prefs objectForKey:key];
    }
    NSMenu *menu=[self makeStatusMenu];
    assert(menu && keepAwake.submenu.itemArray[keepAwake.submenu.numberOfItems-2]==untilItem);
    assert([keepAwake.submenu.itemArray.lastObject.title isEqualToString:@"Off"]);
    assert(keepAwake.submenu.itemArray.lastObject.tag==0);
    assert(toggle.enabled);
    // A custom duration has no matching checkmark. Only the title should move.
    [self applyAwake:45 until:[NSDate dateWithTimeIntervalSinceNow:45*60]];
    [self menuWillOpen:keepAwake.submenu];
    assert(NSMinX(untilRow.titleLabel.frame)==14 && untilRow.checkLabel.hidden);
    NSRect timeFrame=untilRow.displayField.frame;
    [self menuDidClose:keepAwake.submenu];
    [self selectAwake:[keepAwake.submenu itemWithTag:30]];
    assert(NSMinX(untilRow.titleLabel.frame)==28 && untilRow.checkLabel.hidden);
    assert(NSEqualRects(timeFrame,untilRow.displayField.frame));
    NSInteger selected=(minuteOfDay(NSCalendar.currentCalendar,NSDate.date)+60)%1440;
    [prefs setInteger:selected forKey:@"AwakeUntilMinute"];
    [prefs setInteger:0 forKey:@"IdleMinutes"];
    [self selectAwake:untilItem];
    assert(awakeMinutes==AwakeUntilTime && untilItem.state==NSControlStateValueOn && toggle.enabled);
    assert(NSMinX(untilRow.titleLabel.frame)==28 && !untilRow.checkLabel.hidden);
    assert(awakeUntil.timeIntervalSinceNow>3500 && awakeUntil.timeIntervalSinceNow<=3600);
    assert([self canSelectDelay:30] && ![self canSelectDelay:120]);
    NSDate *deadline=awakeUntil;
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseDisplays active:NO];
    assert([awakeUntil isEqual:deadline] && awakeTimer.valid);
    [self toggleParent:keepAwake];
    assert(!awakeUntil && !awakeMinutes && toggle.enabled);
    [self toggleParent:keepAwake];
    assert(awakeMinutes==AwakeUntilTime && [awakeUntil isEqual:deadline]);
    [self expireAwake:awakeTimer];
    assert(!awakeUntil && !awakeMinutes && toggle.enabled);
    [self applyAwake:AwakeUntilTime until:[NSDate dateWithTimeIntervalSinceNow:25*60]];
    awakeUntil=[NSDate dateWithTimeIntervalSinceNow:8*60];
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseDisplays active:NO];
    [prefs setBool:YES forKey:@"StayAwakeOnLaunch"];
    [self loadAwake];
    assert([self canSelectDelay:10] && ![self canSelectDelay:30]);
    [self applyAwake:AwakeUntilTime until:[NSDate dateWithTimeIntervalSinceNow:8*60]];
    assert([self canSelectDelay:5] && ![self canSelectDelay:10]);
    [self applyAwake:0 until:nil];
    for (NSString *key in keys) {
        if (original[key]) [prefs setObject:original[key] forKey:key];
        else [prefs removeObjectForKey:key];
    }
}
@end

int main(void) {@autoreleasepool {
    NSCalendar *cal=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone=[NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    NSDate *before=date(@"2026-10-01T16:00:00Z");
    assert([nextAwakeDeadline(cal,before,600) isEqual:date(@"2026-10-01T17:00:00Z")]);
    assert([nextAwakeDeadline(cal,before,480) isEqual:date(@"2026-10-02T15:00:00Z")]);
    assert([nextAwakeDeadline(cal,before,540) isEqual:date(@"2026-10-02T16:00:00Z")]);
    NSDate *spring=nextAwakeDeadline(cal,date(@"2026-03-08T09:30:00Z"),150);
    assert([spring isEqual:date(@"2026-03-08T10:30:00Z")]);
    NSDate *fall=nextAwakeDeadline(cal,date(@"2026-11-01T07:30:00Z"),90);
    assert([fall isEqual:date(@"2026-11-01T08:30:00Z")]);
    [NSApplication sharedApplication];
    [[UntilTest new] run];
    puts("Until selection, countdown, pause and resume, midnight and daylight saving passed");
    return 0;
}}
