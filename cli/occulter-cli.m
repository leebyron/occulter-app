#import <Cocoa/Cocoa.h>
#import "Automation/Commands.h"
#include <mach-o/dyld.h>

static int fail(NSString *message) {
    fprintf(stderr,"occulter: %s\n",message.UTF8String);
    return 1;
}
/// Launch the enclosing bundle only for awake, until, toggle or hide. Status must
/// report a stopped app without starting it. The caller owns the returned port.
static CFMessagePortRef connectApp(BOOL launch) {
    CFStringRef name=(__bridge CFStringRef)commandPortName();
    CFMessagePortRef port=CFMessagePortCreateRemote(NULL,name);
    if (port || !launch) return port;
    char path[PATH_MAX]; uint32_t size=sizeof(path);
    if (_NSGetExecutablePath(path,&size)) return NULL;
    NSURL *app=[NSURL fileURLWithPath:@(path)].URLByResolvingSymlinksInPath;
    for(int i=0;i<3;i++) app=app.URLByDeletingLastPathComponent;
    if (![[NSBundle bundleWithURL:app].bundleIdentifier isEqual:@"com.leebyron.occulter"]) return NULL;
    NSWorkspaceOpenConfiguration *config=[NSWorkspaceOpenConfiguration configuration];
    config.activates=NO;
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:app configuration:config completionHandler:nil];
    for(int i=0;i<60 && !port;i++){
        usleep(50000);
        port=CFMessagePortCreateRemote(NULL,name);
    }
    return port;
}
int main(void) { @autoreleasepool {
    NSMutableArray *args=[NSProcessInfo.processInfo.arguments mutableCopy];
    [args removeObjectAtIndex:0];
    if ([@[@"help",@"--help",@"-h"] containsObject:args.firstObject]) {
        puts("Usage: occulter [command] [--json]\n"
             "  status            Show current state (default)\n"
             "  awake [duration]  Stay awake for 30m, 2h, 1h30m, or forever (default)\n"
             "  until <time>      Stay awake until 5pm or 17:30 local time\n"
             "  extend <duration> Add time to a running timer\n"
             "  toggle            Toggle Stay Awake using the last setting\n"
             "  stop              Stop staying awake without revealing the screen\n"
             "  hide              Hide the screen and keep the Mac awake if needed\n"
             "  show              Show the screen, requesting authentication if enabled");
        return 0;
    }
    BOOL json=[args.lastObject isEqual:@"--json"];
    if(json) [args removeLastObject];
    if(!args.count) [args addObject:@"status"];
    if(args.count==2) args[1]=[args[1] lowercaseString];
    NSString *error=commandError(args);
    if(error) return fail(error);
    BOOL status=[args[0] isEqual:@"status"];
    CFMessagePortRef port=connectApp([@[@"awake",@"until",@"toggle",@"hide"] containsObject:args[0]]);
    NSDictionary *response=nil;
    if(!port) {
        if(!status || [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.leebyron.occulter"].count)
            return fail(@"Cannot reach Occulter. Open the latest app and try again.");
        response=@{@"running":@NO,@"awake":@NO,@"temporaryAwake":@NO,@"message":@"Occulter is not running"};
    } else {
        NSData *request=[NSJSONSerialization dataWithJSONObject:args options:0 error:nil];
        CFDataRef reply=NULL;
        SInt32 code=CFMessagePortSendRequest(port,1,(__bridge CFDataRef)request,1,3,kCFRunLoopDefaultMode,&reply);
        CFRelease(port);
        NSData *data=CFBridgingRelease(reply);
        if(code!=kCFMessagePortSuccess || !data) return fail(@"No reply. Check occulter status before retrying.");
        response=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    }
    if(![response isKindOfClass:NSDictionary.class]) return fail(@"Invalid response.");
    if(response[@"error"]) return fail(response[@"error"]);
    if(json) {
        NSData *data=[NSJSONSerialization dataWithJSONObject:response options:NSJSONWritingSortedKeys error:nil];
        fwrite(data.bytes,1,data.length,stdout); putchar('\n');
    } else puts([response[@"message"] UTF8String]);
    return 0;
}}
