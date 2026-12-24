// Simulate elapsed time and stale timer callbacks without exposing the
// session's timer or arbitrary deadlines to production callers.
@interface AwakeSession (Fixture)
@property(nonatomic,readonly) NSTimer *timer;
- (void)expire:(NSTimer *)timer;
- (void)apply:(NSInteger)choice until:(NSDate *)end originalSeconds:(NSTimeInterval)seconds;
@end
