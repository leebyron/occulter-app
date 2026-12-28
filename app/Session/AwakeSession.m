#import "Session/AwakeSession.h"
#import "PreferenceKeys.h"

static NSString *formatCountdown(NSTimeInterval remaining, BOOL localized) {
    long seconds=MAX(0L,(long)ceil(remaining));
    if (seconds<=15*60)
        return [NSString stringWithFormat:@"%ld:%02ld",seconds/60,seconds%60];
    long mins=(seconds+59)/60;
    if (mins<60) return [NSString stringWithFormat:localized?NSLocalizedString(@"%ldm",nil):@"%ldm",mins];
    if (mins%60==0) return [NSString stringWithFormat:localized?NSLocalizedString(@"%ldh",nil):@"%ldh",mins/60];
    return [NSString stringWithFormat:localized?NSLocalizedString(@"%ldh %ldm",nil):@"%ldh %ldm",mins/60,mins%60];
}

NSString *countdownText(NSTimeInterval remaining) { return formatCountdown(remaining,NO); }
NSString *menuCountdownText(NSTimeInterval remaining) { return formatCountdown(remaining,YES); }

NSInteger minuteOfDay(NSCalendar *calendar,NSDate *date) {
    NSDateComponents *parts=[calendar components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:date];
    return parts.hour*60+parts.minute;
}

NSDate *nextAwakeDeadline(NSCalendar *calendar,NSDate *now,NSInteger minute) {
    if (minute<0 || minute>=24*60) return nil;
    NSDateComponents *match=[NSDateComponents new];
    match.hour=minute/60;
    match.minute=minute%60;
    match.second=0;
    return [calendar nextDateAfterDate:now matchingComponents:match
        options:NSCalendarMatchNextTimePreservingSmallerUnits|NSCalendarMatchFirst];
}

@interface AwakeSession ()
@property(nonatomic,strong) NSTimer *timer;
@end

@implementation AwakeSession {
    NSTimeInterval originalSeconds, pausedRemaining;
    BOOL paused;
}
@synthesize choice=_choice, deadline=_deadline, hideChoice=_hideChoice;

- (NSInteger)idleMinutes { return MAX(0,_hideChoice); }
+ (NSArray<NSNumber *> *)idleChoices { return @[@(HideWalkingAway),@1,@5,@10,@30,@0]; }
- (BOOL)canSelectDelay:(NSInteger)delay {
    if (delay==HideWalkingAway) return _choice!=0;
    // Eligibility is fixed for the session, independent of countdown or pauses.
    return [AwakeSession.idleChoices containsObject:@(delay)] &&
        (delay==0 || _choice<0 || delay*60<originalSeconds);
}
- (BOOL)selectDelay:(NSInteger)delay {
    if (paused || ![self canSelectDelay:delay]) return NO;
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (delay || _hideChoice) [prefs setInteger:(delay?:_hideChoice) forKey:lastIdleMinutesKey];
    [prefs setInteger:delay forKey:idleMinutesKey];
    _hideChoice=delay;
    return YES;
}
- (NSInteger)lastDelay {
    NSInteger last=[NSUserDefaults.standardUserDefaults integerForKey:lastIdleMinutesKey];
    return last && [self canSelectDelay:last]?last:1;
}
- (void)clearWalkingAway {
    // Permission loss can happen while paused or with Stay Awake off.
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[idleMinutesKey,lastIdleMinutesKey])
        if ([prefs integerForKey:key]==HideWalkingAway) [prefs removeObjectForKey:key];
    if (_hideChoice==HideWalkingAway) _hideChoice=0;
}
- (void)suspendAutomaticHide {
    // Display failure disables retries without erasing the preferred delay.
    _hideChoice=0;
}
- (NSTimeInterval)remaining {
    if (!_deadline) return INFINITY;
    return paused && _choice!=AwakeUntilTime?pausedRemaining:_deadline.timeIntervalSinceNow;
}
- (void)dealloc { [_timer invalidate]; }
- (void)armTimer {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (!_deadline) {
        [prefs removeObjectForKey:awakeSessionKey];
        return;
    }
    [prefs setObject:@{@"minutes":@(_choice), @"until":_deadline, @"originalSeconds":@(originalSeconds)}
              forKey:awakeSessionKey];
    __weak AwakeSession *owner=self;
    _timer=[[NSTimer alloc] initWithFireDate:_deadline interval:0 repeats:NO block:^(NSTimer *timer){
        [owner expire:timer];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
- (void)expire:(NSTimer *)timer {
    if (paused || !timer || timer!=_timer) return;
    [_delegate awakeSessionWillExpire];
    [self stop];
}
- (void)apply:(NSInteger)choice until:(NSDate *)end originalSeconds:(NSTimeInterval)seconds {
    [_timer invalidate];
    _timer=nil;
    if (choice>0 && end.timeIntervalSinceNow<=0) choice=0;
    _choice=choice;
    _deadline=choice>0?end:nil;
    // Older Until sessions only have a deadline. Snapshot their remaining time once.
    originalSeconds=choice==AwakeUntilTime ?
        (seconds>0?seconds:end.timeIntervalSinceNow) : MAX(0,choice)*60;
    [self armTimer];
    NSInteger previous=self.idleMinutes;
    NSInteger preferred=[NSUserDefaults.standardUserDefaults integerForKey:idleMinutesKey];
    _hideChoice=[self canSelectDelay:preferred]?preferred:0;
    [_delegate awakeSessionDidChangeFromIdleMinutes:previous];
}
- (void)load {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSDictionary *session=[prefs dictionaryForKey:awakeSessionKey];
    // A previous session being active is not an opt-in to automatic activation.
    [prefs removeObjectForKey:@"KeepMacAwake"];
    BOOL enabled=[prefs boolForKey:stayAwakeOnLaunchKey] ||
        [[prefs volatileDomainForName:NSArgumentDomain][@"ResumeAwake"] boolValue];
    BOOL active=[session[@"until"] timeIntervalSinceNow]>0;
    NSInteger saved=[session[@"minutes"] integerValue];
    NSInteger choice=enabled?(active?saved:saved==AwakeUntilTime?0:-1):0;
    [self apply:choice until:session[@"until"] originalSeconds:[session[@"originalSeconds"] doubleValue]];
}
- (NSDate *)preferredUntilDeadline {
    NSNumber *stored=[NSUserDefaults.standardUserDefaults objectForKey:awakeUntilMinuteKey];
    NSCalendar *calendar=NSCalendar.currentCalendar;
    NSDate *now=NSDate.date;
    NSInteger minute=[stored isKindOfClass:NSNumber.class]?stored.integerValue:-1;
    if (minute<0 || minute>=1440) minute=((minuteOfDay(calendar,now)/60+1)*60)%1440;
    return nextAwakeDeadline(calendar,now,minute);
}
- (void)editUntilMinute:(NSInteger)minute {
    [NSUserDefaults.standardUserDefaults setInteger:minute forKey:awakeUntilMinuteKey];
    if (_choice==AwakeUntilTime) [self apply:AwakeUntilTime until:self.preferredUntilDeadline originalSeconds:0];
}
- (void)startUntilMinute:(NSInteger)minute {
    [NSUserDefaults.standardUserDefaults setInteger:minute forKey:awakeUntilMinuteKey];
    [self select:AwakeUntilTime];
}
- (void)select:(NSInteger)choice {
    // Choosing Off resets the next toggle to Always. Stopping keeps the prior choice.
    [NSUserDefaults.standardUserDefaults setInteger:(choice?:-1) forKey:lastAwakeMinutesKey];
    NSDate *end=nil;
    if (choice==AwakeUntilTime) end=self.preferredUntilDeadline;
    else if (choice>0) end=[NSDate dateWithTimeIntervalSinceNow:choice*60];
    [self apply:choice until:end originalSeconds:0];
}
- (void)stop { [self apply:0 until:nil originalSeconds:0]; }
- (void)resumeLastChoice {
    NSInteger last=[NSUserDefaults.standardUserDefaults integerForKey:lastAwakeMinutesKey];
    [self select:(!last || last < -1 || last>AwakeUntilTime)?-1:last];
}
- (NSString *)extendByMinutes:(NSInteger)extra {
    if (!_deadline || self.remaining<=0) return @"Start a timed session first.";
    NSDate *end=[_deadline dateByAddingTimeInterval:extra*60];
    if (end.timeIntervalSinceNow>86400) return @"The remaining time would exceed 24 hours.";
    NSInteger choice=_choice==AwakeUntilTime?AwakeUntilTime:MIN(1440,_choice+extra);
    [self apply:choice until:end originalSeconds:originalSeconds+extra*60];
    return nil;
}
- (void)pause {
    if (paused) return;
    pausedRemaining=MAX(0,_deadline.timeIntervalSinceNow);
    paused=YES;
    [_timer invalidate];
    _timer=nil;
}
- (void)resume {
    if (!paused) return;
    paused=NO;
    if (!_deadline) return;
    // Until follows the wall clock. Fixed durations freeze during a pause.
    if (_choice!=AwakeUntilTime) _deadline=[NSDate dateWithTimeIntervalSinceNow:pausedRemaining];
    if (_deadline.timeIntervalSinceNow>0) [self armTimer];
    else [self stop];
}
@end
