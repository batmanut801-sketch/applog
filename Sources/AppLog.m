//
//  AppLog.m
//  Core of AppLog v1.0: log file, stdout/stderr capture (also captures NSLog),
//  config, startup.
//

#import "AppLog.h"
#import <pthread.h>
#import <unistd.h>
#import <fcntl.h>
#import <sys/time.h>
#import <sys/stat.h>
#import <errno.h>
#import <string.h>
#import <stdlib.h>
#import <stdio.h>
#import <stdarg.h>
#import <stdint.h>

int gLogFd = -1;
int gOrigStdErr = -1;
BOOL gNetworkEnabled = YES;
BOOL gUIEnabled = YES;
BOOL gOverlayEnabled = NO;
NSString *gLogPath = nil;

static int gOrigStdOut = -1;
static BOOL gLoggingReady = NO;
static pthread_mutex_t gLogLock = PTHREAD_MUTEX_INITIALIZER;
static const off_t kMaxLogSize = 1536 * 1024; // 1.5 MB

BOOL ALIsNetworkEnabled(void) { return gNetworkEnabled; }
BOOL ALIsUIEnabled(void) { return gUIEnabled; }
BOOL ALIsOverlayEnabled(void) { return gOverlayEnabled; }
NSString *ALLogFilePath(void) { return gLogPath; }

#pragma mark - Low level helpers

static void ALRawWrite(int fd, const char *buf, size_t len) {
    if (fd < 0 || buf == NULL) return;
    while (len > 0) {
        ssize_t n = write(fd, buf, len);
        if (n > 0) { buf += n; len -= (size_t)n; }
        else if (n < 0 && errno == EINTR) continue;
        else break;
    }
}

static void ALTimestamp(char *out, size_t size) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct tm tmv;
    localtime_r(&tv.tv_sec, &tmv);
    size_t n = strftime(out, size, "%Y-%m-%d %H:%M:%S", &tmv);
    if (n > 0 && n + 5 < size) {
        snprintf(out + n, size - n, ".%03d", (int)(tv.tv_usec / 1000));
    } else if (out != NULL && size > 0) {
        out[0] = '\0';
    }
}

void ALWriteLine(const char *msg, size_t len, BOOL mirror) {
    if (gLogFd < 0 || msg == NULL) return;
    while (len > 0 && (msg[len - 1] == '\n' || msg[len - 1] == '\r')) len--;
    if (len == 0) return;

    char ts[32];
    ALTimestamp(ts, sizeof(ts));

    pthread_mutex_lock(&gLogLock);
    struct stat st;
    if (fstat(gLogFd, &st) == 0 && st.st_size > kMaxLogSize) {
        if (ftruncate(gLogFd, 0) == 0) {
            const char *note = "----- AppLog: file size limit reached, log cleared -----\n";
            ALRawWrite(gLogFd, note, strlen(note));
        }
    }
    ALRawWrite(gLogFd, ts, strlen(ts));
    ALRawWrite(gLogFd, " ", 1);
    ALRawWrite(gLogFd, msg, len);
    ALRawWrite(gLogFd, "\n", 1);
    pthread_mutex_unlock(&gLogLock);

    if (mirror && gOrigStdErr >= 0) {
        ALRawWrite(gOrigStdErr, "[AppLog] ", 9);
        ALRawWrite(gOrigStdErr, ts, strlen(ts));
        ALRawWrite(gOrigStdErr, " ", 1);
        ALRawWrite(gOrigStdErr, msg, len);
        ALRawWrite(gOrigStdErr, "\n", 1);
    }
}

void ALLogString(NSString *s) {
    if (!gLoggingReady || s == nil || s.length == 0) return;
    const char *cs = s.UTF8String;
    if (cs == NULL) return;
    ALWriteLine(cs, strlen(cs), YES);
}

void ALLog(NSString *fmt, ...) {
    @autoreleasepool {
        if (!gLoggingReady) return;
        va_list ap;
        va_start(ap, fmt);
        NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        ALLogString(s);
    }
}

#pragma mark - Config

static BOOL ALBoolValue(NSString *v) {
    NSString *s = [[v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    return [s isEqualToString:@"1"] || [s isEqualToString:@"true"] || [s isEqualToString:@"yes"] ||
           [s isEqualToString:@"on"] || [s isEqualToString:@"enable"] || [s isEqualToString:@"enabled"];
}

static void ALLoadConfig(NSString *docs) {
    if (docs.length == 0) return;
    NSString *cfgPath = [docs stringByAppendingPathComponent:@"AppLog.cfg"];
    NSString *text = [NSString stringWithContentsOfFile:cfgPath encoding:NSUTF8StringEncoding error:NULL];
    if (text == nil) {
        NSData *d = [NSData dataWithContentsOfFile:cfgPath];
        if (d != nil) text = [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
    }
    if (text == nil) return;

    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:ws];
        if (line.length == 0 || [line hasPrefix:@"#"]) continue;
        NSRange eq = [line rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *key = [[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:ws].lowercaseString;
        NSString *val = [line substringFromIndex:eq.location + 1];
        BOOL on = ALBoolValue(val);
        if ([key isEqualToString:@"overlay"]) gOverlayEnabled = on;
        else if ([key isEqualToString:@"network"]) gNetworkEnabled = on;
        else if ([key isEqualToString:@"ui"]) gUIEnabled = on;
    }
}

#pragma mark - stdout / stderr (NSLog) capture

static void *ALPipeReaderThread(void *arg) {
    int fd = (int)(intptr_t)arg;
    char buf[2048];
    char line[4096];
    size_t lineLen = 0;
    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n > 0) {
            for (ssize_t i = 0; i < n; i++) {
                char c = buf[i];
                if (c == '\n' || c == '\r') {
                    if (lineLen > 0) {
                        ALWriteLine(line, lineLen, YES);
                        lineLen = 0;
                    }
                } else {
                    if (lineLen >= sizeof(line)) {
                        ALWriteLine(line, lineLen, YES);
                        lineLen = 0;
                    }
                    line[lineLen++] = c;
                }
            }
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            break;
        }
    }
    if (lineLen > 0) ALWriteLine(line, lineLen, YES);
    return NULL;
}

void ALSetupStdioRedirect(void) {
    int pfd[2];
    if (pipe(pfd) != 0) return;
    gOrigStdOut = dup(STDOUT_FILENO);
    gOrigStdErr = dup(STDERR_FILENO);
    fflush(stdout);
    fflush(stderr);
    if (dup2(pfd[1], STDOUT_FILENO) < 0 || dup2(pfd[1], STDERR_FILENO) < 0) {
        if (gOrigStdOut >= 0) dup2(gOrigStdOut, STDOUT_FILENO);
        if (gOrigStdErr >= 0) dup2(gOrigStdErr, STDERR_FILENO);
        close(pfd[0]);
        close(pfd[1]);
        return;
    }
    close(pfd[1]);
    pthread_t th;
    pthread_attr_t attr;
    if (pthread_attr_init(&attr) == 0) {
        pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
        if (pthread_create(&th, &attr, ALPipeReaderThread, (void *)(intptr_t)pfd[0]) != 0) {
            if (gOrigStdOut >= 0) dup2(gOrigStdOut, STDOUT_FILENO);
            if (gOrigStdErr >= 0) dup2(gOrigStdErr, STDERR_FILENO);
            close(pfd[0]);
        }
        pthread_attr_destroy(&attr);
    } else {
        close(pfd[0]);
    }
}

#pragma mark - Startup

static NSString *ALWritableDir(NSString *docs) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (docs.length > 0) {
        if ([fm isWritableFileAtPath:docs]) return docs;
        NSString *probe = [docs stringByAppendingPathComponent:@".applog_probe"];
        if ([fm createFileAtPath:probe contents:[NSData data] attributes:nil]) {
            [fm removeItemAtPath:probe error:nil];
            return docs;
        }
    }
    return nil;
}

__attribute__((constructor))
static void AppLogInit(void) {
    @autoreleasepool {
        @try {
            NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
            ALLoadConfig(docs);

            NSString *dir = ALWritableDir(docs);
            NSString *logPath = nil;
            if (dir != nil) {
                logPath = [dir stringByAppendingPathComponent:@"AppLog.txt"];
                gLogFd = open(logPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
            }
            if (gLogFd < 0) {
                dir = NSTemporaryDirectory();
                logPath = [dir stringByAppendingPathComponent:@"AppLog.txt"];
                gLogFd = open(logPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
            }
            if (gLogFd < 0) return;
            gLogPath = logPath;
            gLoggingReady = YES;

            ALSetupStdioRedirect();
            ALInstallCrashHandlers();

            ALLog(@"===== AppLog started =====");
            NSBundle *bundle = [NSBundle mainBundle];
            ALLog(@"App: %@ (%@ %@)", bundle.bundleIdentifier ?: @"?",
                  [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?",
                  [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"?");
            UIDevice *dev = [UIDevice currentDevice];
            ALLog(@"System: %@ %@ (%@)", dev.systemName ?: @"iOS", dev.systemVersion ?: @"?", dev.model ?: @"?");
            ALLog(@"Log file: %@", logPath);
            ALLog(@"Config: network=%d ui=%d overlay=%d version=1.0", gNetworkEnabled, gUIEnabled, gOverlayEnabled);

            if (gNetworkEnabled) ALInstallNetworkHooks();
            if (gUIEnabled) ALInstallUIHooks();
            [ALInstallLifecycleObservers] ;
        } @catch (NSException *e) {
            // Never let the logger crash the host app.
        }
    }
}
