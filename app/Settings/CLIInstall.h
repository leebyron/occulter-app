#pragma once
#import <Foundation/Foundation.h>

// Direct-download builds only. Never modify shell profiles or replace
// another executable, including an unrelated or dangling symlink.
static NSString *cliLinkPath(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".local/bin/occulter"];
}
static NSString *cliTargetPath(void) {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Contents/Helpers/occulter"];
}
static BOOL cliLinked(NSString *link,NSString *target) {
    return [[NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:link error:nil] isEqual:target];
}
static BOOL setCLILink(NSString *link,NSString *target,BOOL install,NSError **error) {
    NSFileManager *fm=NSFileManager.defaultManager;
    if (!install) return cliLinked(link,target) && unlink(link.fileSystemRepresentation)==0;
    if (![fm isExecutableFileAtPath:target]) return NO;
    if (![fm createDirectoryAtPath:link.stringByDeletingLastPathComponent withIntermediateDirectories:YES
                       attributes:nil error:error]) return NO;
    return [fm createSymbolicLinkAtPath:link withDestinationPath:target error:error];
}
