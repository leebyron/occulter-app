#import <Cocoa/Cocoa.h>

@protocol InputBlockingHost
@property(readonly) BOOL ignoresOutsideClicks;
- (void)stopRecording;
- (void)updateLayout;
- (void)message:(NSString *)text;
- (void)close;
@end

@interface InputBlockingSettings : NSObject
/// Pending setup blocks hiding. A saved selection can outlive the actual grant.
@property(readonly) BOOL awaitingAccess,hasSelection;
@property(readonly) NSArray<NSView *> *views;
- (void)configureWithHost:(id<InputBlockingHost>)owner popover:(NSPopover *)panel
              labelFrame:(NSRect)labelFrame switchFrame:(NSRect)switchFrame;
- (void)refresh;
- (void)reset;
- (void)willClose;
/// Return NO when dismissal must wait for guide interaction to finish.
- (BOOL)prepareToClose;
@end
