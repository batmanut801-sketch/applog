//
//  AppLogCrash.m
//  Uncaught exception handler and fatal signal handlers.
//

#import "AppLog.h"
#import <signal.h>
#import <execinfo.h>
#import <string.h>
#import <stdio.h>
#import <stdint.h>

static NSUncaughtExceptionHandler *gPrevExceptionHandler = NULL;
static volatile sig_atomic_t gCrashEntered = 0;

static void ALWriteCrashLine(int fd, const char *text) {
    if (fd < 0 || text == NULL) return;
    ALRawWrite(fd, text, strlen(text));
    ALRawWrite(fd, "\n", 1);
}

static const char *ALSignalName(int sig) {
    switch (sig) {
        case SIGSEGV: return "SIGSEGV";
        case SIGABRT: return "SIGABRT";
        case SIGBUS:  return "SIGBUS";
        case SIGILL:  return "SIGILL";
        case SIGFPE:  return "SIGFPE";
        case SIGTRAP: return "SIGTRAP";
        default:      return "SIGNAL";
    }
}

static void ALHandleException(NSException *exception) {
    @try {
        NSString *name = exception.name ?: @"Unknown";
        NSString *reason = exception.reason ?: @"(no reason)";
        NSMutableString *m = [NSMutableString stringWithFormat:@"===== UNCAUGHT EXCEPTION: %@ =====\nReason: %@\nStack:\n", name, reason];
        NSArray<NSString *> *syms = exception.callStackSymbols;
        if (syms.count > 0) {
            for (NSString *s in syms) {
                [m appendFormat:@"  %@\n", s];
            }
        } else {
            NSArray<NSNumber *> *addrs = exception.callStackReturnAddresses;
            for (NSNumber *n in addrs) {
                [m appendFormat:@"  %p\n", (void *)(uintptr_t)n.unsignedLongLongValue];
            }
        }
        [m appendString:@"===== END EXCEPTION ====="];
        ALLogString(m);
    } @catch (__unused NSException *e) {
    }
    if (gPrevExceptionHandler != NULL && gPrevExceptionHandler != ALHandleException) {
        gPrevExceptionHandler(exception);
    }
}

static void ALHandleSignal(int sig, siginfo_t *info, void *ucontext) {
    (void)ucontext;
    if (gCrashEntered) {
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    gCrashEntered = 1;

    char line[256];
    snprintf(line, sizeof(line), "===== CRASH: signal %s (%d) =====", ALSignalName(sig), sig);
    ALWriteCrashLine(gLogFd, line);
    ALWriteCrashLine(gOrigStdErr, line);

    if (info != NULL) {
        snprintf(line, sizeof(line), "Fault address: %p", info->si_addr);
        ALWriteCrashLine(gLogFd, line);
        ALWriteCrashLine(gOrigStdErr, line);
    }
    snprintf(line, sizeof(line), "Backtrace (raw addresses until symbols are resolved):");
    ALWriteCrashLine(gLogFd, line);
    ALWriteCrashLine(gOrigStdErr, line);

    void *frames[64];
    int count = backtrace(frames, 64);
    if (count > 0) {
        if (gLogFd >= 0) backtrace_symbols_fd(frames, count, gLogFd);
        if (gOrigStdErr >= 0) backtrace_symbols_fd(frames, count, gOrigStdErr);
    }
    ALWriteCrashLine(gLogFd, "===== END CRASH =====");
    ALWriteCrashLine(gOrigStdErr, "===== END CRASH =====");

    // Re-raise with the default handler so the system still records the crash.
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = SIG_DFL;
    sigemptyset(&sa.sa_mask);
    sigaction(sig, &sa, NULL);
    raise(sig);
}

void ALInstallCrashHandlers(void) {
    gPrevExceptionHandler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(&ALHandleException);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = ALHandleSignal;
    sa.sa_flags = SA_SIGINFO | SA_NODEFER;
    sigemptyset(&sa.sa_mask);
    int sigs[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGTRAP };
    for (size_t i = 0; i < sizeof(sigs) / sizeof(sigs[0]); i++) {
        sigaction(sigs[i], &sa, NULL);
    }
}
