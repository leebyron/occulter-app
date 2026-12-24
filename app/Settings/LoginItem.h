#import <Foundation/Foundation.h>

typedef NS_ENUM(unsigned, LoginState) { LoginOff, LoginOn, LoginNeedsApproval };

/// Owns Launch at Login registration and its one-time default. Pending approval
/// is a user decision in System Settings. Never register again to bypass it.
@interface LoginItem : NSObject
@property(nonatomic,readonly) LoginState state;
@property(nonatomic,readonly) NSString *errorMessage;
- (void)applyFirstLaunchDefault;
- (void)restoreDefault;
- (void)setEnabled:(BOOL)enabled;
- (void)openLoginItems;
- (void)clearError;
@end
