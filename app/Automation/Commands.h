#pragma once
#import <Foundation/Foundation.h>
#include <unistd.h>

static NSString *commandPortName(void) {
    return [NSString stringWithFormat:@"com.leebyron.occulter.commands.%u",getuid()];
}

static NSArray *matchCommand(NSString *pattern,NSString *input) {
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    NSTextCheckingResult *m=[re firstMatchInString:input options:0 range:NSMakeRange(0,input.length)];
    if (!m || m.range.length!=input.length) return nil;
    NSMutableArray *parts=[NSMutableArray array];
    for (NSUInteger i=1;i<m.numberOfRanges;i++){
        NSRange r=[m rangeAtIndex:i];
        [parts addObject:r.location==NSNotFound?@"":[input substringWithRange:r]];
    }
    return parts;
}

/// Parse minutes or hours with optional minutes. Return 0 outside 1–1440 minutes.
static NSInteger commandMinutes(NSString *value) {
    NSArray *parts=matchCommand(@"^([0-9]{1,4})m?$",value);
    NSInteger n;
    if (parts) n=[parts[0] integerValue];
    else {
        parts=matchCommand(@"^([0-9]{1,2})h(?: *([0-9]{1,2})m)?$",value);
        if (!parts || [parts[1] integerValue]>=60) return 0;
        n=60*[parts[0] integerValue]+[parts[1] integerValue];
    }
    return n>0 && n<=1440?n:0;
}

/// Parse local 12- or 24-hour time. Return minutes from midnight or -1 for invalid input.
static NSInteger commandTime(NSString *value) {
    NSArray *parts=matchCommand(@"^([0-9]{1,2})(?::([0-9]{2}))? *(am|pm)?$",value);
    if (!parts) return -1;
    NSInteger h=[parts[0] integerValue],m=[parts[1] integerValue];
    if (m>59 || h>23) return -1;
    if ([parts[2] length]) {
        if (!h || h>12) return -1;
        h=h%12+([parts[2] isEqual:@"pm"]?12:0);
    }
    return 60*h+m;
}

static NSString *commandError(NSArray *args) {
    if (![args isKindOfClass:NSArray.class] || !args.count || args.count>2) return @"Invalid command.";
    for(id part in args) if (![part isKindOfClass:NSString.class] || [part length]>64) return @"Invalid argument.";
    NSString *op=args[0];
    if (args.count==1 && [@[@"status",@"hide",@"show",@"stop",@"toggle",@"awake"] containsObject:op]) return nil;
    if (args.count==2) {
        NSString *value=args[1];
        if ([op isEqual:@"awake"] && [value isEqual:@"forever"]) return nil;
        if ([op isEqual:@"awake"] || [op isEqual:@"extend"])
            return commandMinutes(value)?nil:@"Use a duration from 1m to 24h, such as 30m or 1h30m.";
        if ([op isEqual:@"until"]) return commandTime(value)>=0?nil:@"Use a time such as 5pm or 17:30.";
    }
    return @"Unknown command or wrong arguments. Run occulter --help.";
}
