#import <Foundation/Foundation.h>

// Stored choices are Off (0), Always (-1), a duration in minutes, or Until.
enum { AwakeUntilTime = 1441 };

NSString *countdownText(NSTimeInterval remaining);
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
@property(class,nonatomic,readonly) NSArray<NSNumber *> *idleChoices;

- (void)load;
- (void)select:(NSInteger)choice;
- (void)startUntilMinute:(NSInteger)minute;
- (void)editUntilMinute:(NSInteger)minute;
- (NSString *)extendByMinutes:(NSInteger)extra;
- (void)stop;
- (void)resumeLastChoice;
- (void)pause;
- (void)resume;

- (BOOL)canSelectDelay:(NSInteger)delay;
- (BOOL)selectDelay:(NSInteger)delay;
- (NSInteger)lastDelay;
- (void)suspendAutomaticHide;
@end
