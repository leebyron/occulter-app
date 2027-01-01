#import <Foundation/Foundation.h>

@protocol AuthenticationDelegate <NSObject>
- (void)authenticationWillBegin;
- (void)authenticationFinished:(BOOL)success;
- (void)authenticationTimedOut;
- (void)authenticationInterruptedByMenu;
@end

// Main-thread owner of the menu app's native prompt and its shared deadline.
// The delegate owns cover presentation and display session transitions.
@interface AuthenticationCoordinator : NSObject
+ (BOOL)available;
- (instancetype)initWithDelegate:(id<AuthenticationDelegate>)delegate;
// Repeated requests reuse the active prompt. During a display handoff,
// hold a reply until the caller can safely act on it.
- (void)beginPromptDeferringResult:(BOOL)defer;
- (void)deliverDeferredResult;
/// Complete a live, non-deferred prompt on verified proximity.
- (void)acceptNearbyReturn;
- (BOOL)shouldCancelForActivationOfBundle:(NSString *)identifier;
- (void)menuWillOpen;
/// Invalidate the request and keep the remaining prompt budget for resumption.
- (void)pause;
/// Discard the request, deferred reply and deadline. Late replies are ignored.
- (void)cancel;
@end
