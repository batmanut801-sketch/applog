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

    char head[192];
    int hn = snprintf(head, sizeof(head), "===== CRASH: signal %s (%d) =====", ALSignalName(sig), sig);
    if (hn > 0) {
        size_t n = (size_t)hn < sizeof(head) ? (size_t)hn : sizeof(head) - 1;
        if (gLogFd >= 0) { ALRawWriteForCrash(gLogFd, head, n); }
        if (gOrigStdErr >= 0) { ALRawWriteForCrash(gOrigStdErr, head, n); }
    }
    if (info != NULL) {
        char addr[128];
        int an = snprintf(addr, sizeof(addr), "Fault address: %p", info->si_addr);
        if (an > 0) {
            size_t n = (size_t)an < sizeof(addr) ? (size_t)an : sizeof(addr) - 1;
            if (gLogFd >= 0) { ALRawWriteForCrash(gLogFd, addr, n); }
            if (gOrigStdErr >= 0) { ALRawWriteForCrash(gOrigStdErr, addr, n); }
        }
    }
    void *frames[64];
    int count = backtrace(frames, 64);
    if (count > 0) {
        if (gLogFd >= 0) backtrace_symbols_fd(frames, count, gLogFd);
        if (gOrigStdErr >= 0) backtrace_symbols_fd(frames, count, gOrigStdErr);
    }
    const char *tail = "===== END CRASH =====\n";
    if (gLogFd >= 0) { ALRawWriteForCrash(gLogFd, tail, strlen(tail)); }
    if (gOrigStdErr >= 0) { ALRawWriteForCrash(gOrigStdErr, tail, strlen(tail)); }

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
