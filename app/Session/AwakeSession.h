#import <Foundation/Foundation.h>

// Stored choices are Off (0), Always (-1), a duration in minutes, or Until.
enum { AwakeUntilTime = 1441, HideWalkingAway = -1 };

NSString *countdownText(NSTimeInterval remaining);
NSString *menuCountdownText(NSTimeInterval remaining);
NSInteger minuteOfDay(NSCalendar *calendar,NSDate *date);
NSDate *nextAwakeDeadline(NSCalendar *calendar,NSDate *now,NSInteger minute);

@protocol AwakeSessionDelegate <NSObject>
- (void)awakeSessionWillExpire;
- (void)awakeSessionDidChangeFromIdleMinutes:(NSInteger)previous;
@end

// Main-thread owner of the explicit Stay Awake choice. Temporary power
// during Hide Screen belongs to the display session and is never saved here.
@interface AwakeSession : NSObject
@property(nonatomic,weak) id<AwakeSessionDelegate> delegate;
@property(nonatomic,readonly) NSInteger choice;
@property(nonatomic,readonly) NSDate *deadline;
@property(nonatomic,readonly) NSTimeInterval remaining; // INFINITY without a deadline.
@property(nonatomic,readonly) NSDate *preferredUntilDeadline;
@property(nonatomic,readonly) NSInteger idleMinutes;
@property(nonatomic,readonly) NSInteger hideChoice; // Minutes, HideWalkingAway, or Off.
@property(class,nonatomic,readonly) NSArray<NSNumber *> *idleChoices;

- (void)load;
- (void)select:(NSInteger)choice;
/// Save the local minute of day and start an Until session.
- (void)startUntilMinute:(NSInteger)minute;
/// Update the local minute of day (0–1439). Only reschedule an existing Until session.
- (void)editUntilMinute:(NSInteger)minute;
/// Return nil on success or a user-facing error without changing the deadline.
- (NSString *)extendByMinutes:(NSInteger)extra;
/// End the session and remember the last choice. Explicitly selecting Off instead
/// resets the next toggle to Always.
- (void)stop;
- (void)resumeLastChoice;
/// Freeze fixed durations. Until retains its wall-clock deadline.
- (void)pause;
- (void)resume;

- (BOOL)canSelectDelay:(NSInteger)delay;
- (BOOL)selectDelay:(NSInteger)delay;
- (NSInteger)lastDelay;
- (void)suspendAutomaticHide;
- (void)clearWalkingAway;
@end
