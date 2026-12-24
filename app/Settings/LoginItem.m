#import "Settings/LoginItem.h"
#import "PreferenceKeys.h"
#import <ServiceManagement/ServiceManagement.h>

@implementation LoginItem
- (SMAppService *)service { return SMAppService.mainAppService; }
- (LoginState)state {
    switch (self.service.status) {
        case SMAppServiceStatusEnabled: return LoginOn;
        case SMAppServiceStatusRequiresApproval: return LoginNeedsApproval;
        default: return LoginOff;
    }
}
- (void)clearError { _errorMessage=nil; }
- (void)openLoginItems { [SMAppService openSystemSettingsLoginItems]; }
- (void)setEnabled:(BOOL)enabled {
    if (self.state==LoginNeedsApproval) { [self openLoginItems]; return; }
    NSError *error=nil;
    BOOL ok=enabled?[self.service registerAndReturnError:&error]:[self.service unregisterAndReturnError:&error];
    _errorMessage=ok?nil:error.localizedDescription;
    if (!ok) NSLog(@"Login item: %@",error);
}
- (void)restoreDefault {
    [self clearError];
    if (self.state==LoginOff) [self setEnabled:YES];
}
- (void)applyFirstLaunchDefault {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (![prefs boolForKey:loginDefaultAppliedKey]) {
        [self restoreDefault];
        [prefs setBool:YES forKey:loginDefaultAppliedKey];
    }
    fprintf(stderr,"Login item status %ld\n",(long)self.service.status);
}
@end
