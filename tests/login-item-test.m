#import "Settings/LoginItem.h"
#import "PreferenceKeys.h"
#import <ServiceManagement/ServiceManagement.h>
#include <assert.h>

@interface FakeLoginItem : LoginItem
@property SMAppServiceStatus status;
@property int registrations, approvals;
@property BOOL fail;
@end
@implementation FakeLoginItem
- (SMAppService *)service { return (id)self; }
- (void)openLoginItems { self.approvals++; }
- (BOOL)registerAndReturnError:(NSError **)error {
    self.registrations++;
    if (self.fail) {
        *error=[NSError errorWithDomain:@"Test" code:1 userInfo:nil];
        return NO;
    }
    self.status=SMAppServiceStatusEnabled;
    return YES;
}
- (BOOL)unregisterAndReturnError:(NSError **)error {
    self.status=SMAppServiceStatusNotRegistered;
    return YES;
}
@end

int main(void) { @autoreleasepool {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:loginDefaultAppliedKey];
    FakeLoginItem *item=[FakeLoginItem new];
    item.status=SMAppServiceStatusNotFound;
    [item applyFirstLaunchDefault];
    assert(item.state==LoginOn && item.registrations==1);
    [item setEnabled:NO];
    [item applyFirstLaunchDefault];
    assert(item.state==LoginOff && item.registrations==1);
    item.status=SMAppServiceStatusRequiresApproval;
    [prefs removeObjectForKey:loginDefaultAppliedKey];
    [item applyFirstLaunchDefault];
    assert(item.state==LoginNeedsApproval && item.registrations==1 && !item.approvals);
    [item setEnabled:YES];
    assert(item.approvals==1 && item.registrations==1);
    item.status=SMAppServiceStatusNotRegistered;
    item.fail=YES;
    [item setEnabled:YES];
    assert(item.errorMessage && item.state==LoginOff);
    item.fail=NO;
    [item setEnabled:YES];
    assert(!item.errorMessage && item.state==LoginOn);
    [prefs removeObjectForKey:loginDefaultAppliedKey];
    puts("Login defaults, opt-out, approval and error recovery passed");
} }
