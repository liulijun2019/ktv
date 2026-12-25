//
//  CrashLogger.m
//  KaraokeCast
//

#import "CrashLogger.h"
#import "AppPaths.h"
#include <signal.h>
#include <execinfo.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include <stdio.h>

static NSString *ktvCrashDocPath(NSString *name) {
    return [[AppPaths documentsPath] stringByAppendingPathComponent:name];
}

static void ktvWriteAll(int fd, const char *text) {
    if (fd >= 0 && text) {
        ssize_t ignored = write(fd, text, strlen(text));
        (void)ignored;
    }
}

static void ktvWriteCrashText(NSString *text) {
    if (text.length == 0) {
        return;
    }
    int fd = open(ktvCrashDocPath(@"crash_log.txt").UTF8String, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        ktvWriteAll(fd, text.UTF8String);
        close(fd);
    }
}

static void ktvHandleException(NSException *exception) {
    @try {
        NSMutableString *s = [NSMutableString string];
        [s appendString:@"\n==== ObjC Exception ====\n"];
        [s appendFormat:@"name: %@\n", exception.name ?: @""];
        [s appendFormat:@"reason: %@\n", exception.reason ?: @""];
        [s appendString:@"callStackSymbols:\n"];
        NSArray<NSString *> *syms = [exception callStackSymbols];
        for (NSString *line in syms) {
            [s appendFormat:@"  %@\n", line];
        }
        [s appendFormat:@"callStackReturnAddresses: %@\n", [exception callStackReturnAddresses]];
        ktvWriteCrashText(s);
    } @catch (id e) {
    }
}

static void ktvSignalHandler(int sig) {
    char header[256];
    int n = snprintf(header, sizeof(header), "\n==== Signal %d ====\n", sig);
    if (n > 0) {
        int fd = open(ktvCrashDocPath(@"crash_log.txt").UTF8String, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            ktvWriteAll(fd, header);
            void *frames[64];
            int count = backtrace(frames, 64);
            if (count > 0) {
                backtrace_symbols_fd(frames, count, fd);
            }
            close(fd);
        }
    }
    // 恢复默认处理并重新触发，让系统照常结束进程
    signal(sig, SIG_DFL);
    raise(sig);
}

@implementation CrashLogger

+ (void)install {
    @try {
        [@"" writeToFile:ktvCrashDocPath(@"last_steps.txt") atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } @catch (id e) {
    }
    NSSetUncaughtExceptionHandler(&ktvHandleException);
    signal(SIGABRT, ktvSignalHandler);
    signal(SIGSEGV, ktvSignalHandler);
    signal(SIGBUS, ktvSignalHandler);
    signal(SIGILL, ktvSignalHandler);
    signal(SIGFPE, ktvSignalHandler);
    signal(SIGTRAP, ktvSignalHandler);
    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"?";
    [self logStep:[NSString stringWithFormat:@"install v%@ (%@)", version, build]];
}

+ (void)logStep:(NSString *)step {
    @try {
        NSString *file = ktvCrashDocPath(@"last_steps.txt");
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"HH:mm:ss.SSS";
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [fmt stringFromDate:[NSDate date]], step ?: @""];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:file];
        if (!fh) {
            [line writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
            return;
        }
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    } @catch (id e) {
    }
}

@end
