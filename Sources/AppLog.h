//
//  AppLog.h
//  Shared declarations for the AppLog dylib.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Write one line to the log file (adds timestamp).
// If mirror is YES, the line is also written to the original stderr (shows in Console).
void ALWriteLine(const char *msg, size_t len, BOOL mirror);

// Write a line with a printf-style format. Never throws.
void ALLog(NSString *fmt, ...);
void ALLogString(NSString *s);

// Config accessors.
BOOL ALIsNetworkEnabled(void);
BOOL ALIsUIEnabled(void);
BOOL ALIsOverlayEnabled(void);
NSString *ALLogFilePath(void);

// Method swizzling helpers. No-op if a method is missing.
void ALSwizzleInstance(Class cls, SEL origSel, SEL newSel);
void ALSwizzleClassMethod(Class cls, SEL origSel, SEL newSel);

// Installed by AppLogHooks.m / AppLogOverlay.m.
void ALInstallNetworkHooks(void);
void ALInstallUIHooks(void);
void ALScheduleOverlayIfEnabled(void);
