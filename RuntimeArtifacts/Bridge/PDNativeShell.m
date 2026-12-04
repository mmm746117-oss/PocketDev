#import <Foundation/Foundation.h>
#import <ios_system/ios_system.h>
#include <stdio.h>
#include <unistd.h>
#include <errno.h>

// Experimental: one serialized session, noninteractive input, bounded capture.
NSString *PDRunNativeCommand(NSString *command, NSURL *root, int *status) {
    static char session;
    static NSURL *activeRoot;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ initializeEnvironment(); });
    FILE *input = tmpfile();
    int descriptors[2];
    if (!input || pipe(descriptors) != 0) {
        if (input) fclose(input);
        *status = -1;
        return @"Unable to allocate command streams.";
    }
    FILE *output = fdopen(descriptors[1], "w");
    if (!output) {
        close(descriptors[0]); close(descriptors[1]); fclose(input);
        *status = -1;
        return @"Unable to open output stream.";
    }
    ios_switchSession(&session);
    FILE *oldIn = ios_stdin(), *oldOut = ios_stdout(), *oldErr = ios_stderr();
    if (![activeRoot isEqual:root]) {
        BOOL isDirectory = NO;
        if (![NSFileManager.defaultManager fileExistsAtPath:root.path isDirectory:&isDirectory] ||
            !isDirectory || ios_setMiniRootURL(root) != 1) {
            close(descriptors[0]); fclose(input); fclose(output);
            *status = -1;
            return @"Unable to configure workspace root.";
        }
        ios_setDirectoryURL(root);
        activeRoot = [root copy];
    }
    NSMutableData *data = [NSMutableData data];
    __block BOOL truncated = NO;
    int readFD = descriptors[0];
    dispatch_group_t drain = dispatch_group_create();
    dispatch_group_async(drain, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        unsigned char buffer[4096];
        for (;;) {
            ssize_t n = read(readFD, buffer, sizeof(buffer));
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            NSUInteger keep = MIN((NSUInteger)n, 65536 - data.length);
            if (keep) [data appendBytes:buffer length:keep];
            if (keep < (NSUInteger)n) truncated = YES;
        }
        close(readFD);
    });
    ios_setStreams(input, output, output);
    bool previousJoin = joinMainThread;
    joinMainThread = true;
    *status = ios_system(command.UTF8String);
    joinMainThread = previousJoin;
    fflush(output);
    ios_setStreams(oldIn, oldOut, oldErr);
    fclose(input); fclose(output);
    dispatch_group_wait(drain, DISPATCH_TIME_FOREVER);
    NSString *result = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!result) result = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    return truncated ? [result stringByAppendingString:@"\n[output truncated at 64 KiB]"] : result;
}
