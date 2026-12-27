//
//  AppLog.h
//  Shared declarations for the AppLog dylib.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Async-signal-safe write loop (used by the log writer and crash handlers).
void ALRawWrite(int fd, const char *buf, size_t len);

// Write one line to the log file (adds timestamp).
// If mirror is YES, the line is also written to the original stderr (shows in Console).
void ALWriteLine(const char *msg, size_t len, BOOL mirror);

// Write a line with a printf-style format. Never throws.
void ALLog(NSString *fmt, ...);
void ALLogString(NSString *s);

// Globals shared between source files.
extern int gLogFd;
extern int gOrigStdErr;
extern BOOL gNetworkEnabled;
extern BOOL gUIEnabled;
extern BOOL gOverlayEnabled;
extern NSString *gLogPath;

// Config accessors (safe to call from any file).
BOOL ALIsNetworkEnabled(void);
BOOL ALIsUIEnabled(void);
BOOL ALIsOverlayEnabled(void);
NSString *ALLogFilePath(void);

// Method swizzling helpers. No-op if a method is missing.
void ALSwizzleInstance(Class cls, SEL origSel, SEL newSel);
void ALSwizzleClassMethod(Class cls, SEL origSel, SEL newSel);

// Implemented in AppLog.m / AppLogCrash.m / AppLogHooks.m / AppLogOverlay.m.
void ALSetupStdioRedirect(void);
void ALInstallCrashHandlers(void);
void ALInstallNetworkHooks(void);
void ALInstallUIHooks(void);
void ALInstallLifecycleObservers(void);
void ALScheduleOverlayIfEnabled(void);
