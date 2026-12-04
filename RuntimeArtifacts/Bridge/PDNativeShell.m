#import <Foundation/Foundation.h>
#import <ios_system/ios_system.h>
#include <stdio.h>

// Experimental bridge, not yet linked. Call only on a dedicated serialized worker.
NSString *PDRunNativeCommand(NSString *command, NSURL *root, int *status) {
    static char session;
    static NSURL *activeRoot;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ initializeEnvironment(); });
    FILE *input = tmpfile();
    FILE *output = tmpfile();
    if (!input || !output) {
        if (input) fclose(input);
        if (output) fclose(output);
        *status = -1;
        return @"Unable to allocate command streams.";
    }
    ios_switchSession(&session);
    FILE *oldIn = ios_stdin(), *oldOut = ios_stdout(), *oldErr = ios_stderr();
    if (!ios_setMiniRootURL(root)) {
        fclose(input); fclose(output);
        *status = -1;
        return @"Unable to configure workspace root.";
    }
    if (![activeRoot isEqual:root]) {
        ios_setDirectoryURL(root);
        activeRoot = [root copy];
    }
    ios_setStreams(input, output, output);
    bool previousJoin = joinMainThread;
    joinMainThread = true;
    *status = ios_system(command.UTF8String);
    joinMainThread = previousJoin;
    fflush(output);
    rewind(output);
    NSMutableData *data = [NSMutableData data];
    unsigned char buffer[4096];
    while (data.length < 65536) {
        size_t n = fread(buffer, 1, MIN(sizeof(buffer), 65536 - data.length), output);
        if (!n) break;
        [data appendBytes:buffer length:n];
    }
    ios_setStreams(oldIn, oldOut, oldErr);
    fclose(input); fclose(output);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"Non-UTF8 output.";
}
