//
//  AppLogHooks.m
//  Method swizzling helpers, network logging and UI / lifecycle logging.
//  Every hook is wrapped in @try/@catch so it never crashes the host app.
//

#import "AppLog.h"

#pragma mark - Swizzling helpers

void ALSwizzleInstance(Class cls, SEL origSel, SEL newSel) {
    if (cls == Nil || origSel == NULL || newSel == NULL) return;
    Method orig = class_getInstanceMethod(cls, origSel);
    Method repl = class_getInstanceMethod(cls, newSel);
    if (orig != NULL && repl != NULL) {
        method_exchangeImplementations(orig, repl);
    }
}

void ALSwizzleClassMethod(Class cls, SEL origSel, SEL newSel) {
    if (cls == Nil || origSel == NULL || newSel == NULL) return;
    Method orig = class_getClassMethod(cls, origSel);
    Method repl = class_getClassMethod(cls, newSel);
    if (orig != NULL && repl != NULL) {
        method_exchangeImplementations(orig, repl);
    }
}

#pragma mark - Network logging

static void ALLogNetworkResult(NSURL *url, NSURLResponse *response, NSError *error, long long bytes) {
    if (!gNetworkEnabled) return;
    NSString *u = @"(unknown URL)";
    @try {
        if (url.absoluteString.length > 0) u = url.absoluteString;
    } @catch (__unused NSException *e) { }

    if (response != nil) {
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            NSInteger code = [(NSHTTPURLResponse *)response statusCode];
            if (code >= 400) {
                ALLog(@"[NET] !! HTTP %ld %@ (%lld bytes)", (long)code, u, bytes);
            } else {
                ALLog(@"[NET] <- HTTP %ld %@ (%lld bytes)", (long)code, u, bytes);
            }
        } else {
            ALLog(@"[NET] <- %@ (%lld bytes)", u, bytes);
        }
    }
    if (error != nil) {
        ALLog(@"[NET] !! %@ failed: %@ (domain %@, code %ld)", u,
              error.localizedDescription ?: @"(no message)", error.domain ?: @"?", (long)error.code);
    }
    if (response == nil && error == nil) {
        ALLog(@"[NET] <- %@ finished (no response, no error, %lld bytes)", u, bytes);
    }
}

@interface NSURLSession (AppLog)
- (NSURLSessionDataTask *)al_dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *data, NSURLResponse *response, NSError *error))completionHandler;
- (NSURLSessionDataTask *)al_dataTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSData *data, NSURLResponse *response, NSError *error))completionHandler;
- (NSURLSessionDownloadTask *)al_downloadTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURL *location, NSURLResponse *response, NSError *error))completionHandler;
- (NSURLSessionDownloadTask *)al_downloadTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSURL *location, NSURLResponse *response, NSError *error))completionHandler;
@end

@implementation NSURLSession (AppLog)

- (NSURLSessionDataTask *)al_dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    @try {
        if (gNetworkEnabled && request != nil) {
            ALLog(@"[NET] -> %@ %@", request.HTTPMethod ?: @"GET", request.URL.absoluteString ?: @"(no URL)");
        }
    } @catch (__unused NSException *e) { }
    if (completionHandler == nil) {
        return [self al_dataTaskWithRequest:request completionHandler:completionHandler];
    }
    NSURL *url = request.URL;
    void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try { ALLogNetworkResult(url, response, error, (long long)data.length); } @catch (__unused NSException *e) { }
        completionHandler(data, response, error);
    };
    return [self al_dataTaskWithRequest:request completionHandler:wrapped];
}

- (NSURLSessionDataTask *)al_dataTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    @try {
        if (gNetworkEnabled) ALLog(@"[NET] -> GET %@", url.absoluteString ?: @"(no URL)");
    } @catch (__unused NSException *e) { }
    if (completionHandler == nil) {
        return [self al_dataTaskWithURL:url completionHandler:completionHandler];
    }
    void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try { ALLogNetworkResult(url, response, error, (long long)data.length); } @catch (__unused NSException *e) { }
        completionHandler(data, response, error);
    };
    return [self al_dataTaskWithURL:url completionHandler:wrapped];
}

- (NSURLSessionDownloadTask *)al_downloadTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))completionHandler {
    @try {
        if (gNetworkEnabled && request != nil) {
            ALLog(@"[NET] -> %@ %@ (download)", request.HTTPMethod ?: @"GET", request.URL.absoluteString ?: @"(no URL)");
        }
    } @catch (__unused NSException *e) { }
    if (completionHandler == nil) {
        return [self al_downloadTaskWithRequest:request completionHandler:completionHandler];
    }
    NSURL *url = request.URL;
    void (^wrapped)(NSURL *, NSURLResponse *, NSError *) = ^(NSURL *location, NSURLResponse *response, NSError *error) {
        @try { ALLogNetworkResult(url, response, error, 0); } @catch (__unused NSException *e) { }
        completionHandler(location, response, error);
    };
    return [self al_downloadTaskWithRequest:request completionHandler:wrapped];
}

- (NSURLSessionDownloadTask *)al_downloadTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))completionHandler {
    @try {
        if (gNetworkEnabled) ALLog(@"[NET] -> GET %@ (download)", url.absoluteString ?: @"(no URL)");
    } @catch (__unused NSException *e) { }
    if (completionHandler == nil) {
        return [self al_downloadTaskWithURL:url completionHandler:completionHandler];
    }
    void (^wrapped)(NSURL *, NSURLResponse *, NSError *) = ^(NSURL *location, NSURLResponse *response, NSError *error) {
        @try { ALLogNetworkResult(url, response, error, 0); } @catch (__unused NSException *e) { }
        completionHandler(location, response, error);
    };
    return [self al_downloadTaskWithURL:url completionHandler:wrapped];
}

@end

@interface NSURLConnection (AppLog)
+ (NSData *)al_sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error;
@end

@implementation NSURLConnection (AppLog)

+ (NSData *)al_sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error {
    @try {
        if (gNetworkEnabled && request != nil) {
            ALLog(@"[NET] -> %@ %@ (sync)", request.HTTPMethod ?: @"GET", request.URL.absoluteString ?: @"(no URL)");
        }
    } @catch (__unused NSException *e) { }
    NSData *data = [self al_sendSynchronousRequest:request returningResponse:response error:error];
    @try {
        if (gNetworkEnabled) {
            NSURLResponse *resp = (response != NULL) ? *response : nil;
            NSError *err = (error != NULL) ? *error : nil;
            ALLogNetworkResult(request.URL, resp, err, (long long)data.length);
        }
    } @catch (__unused NSException *e) { }
    return data;
}

@end

void ALInstallNetworkHooks(void) {
    Class session = [NSURLSession class];
    ALSwizzleInstance(session, @selector(dataTaskWithRequest:completionHandler:), @selector(al_dataTaskWithRequest:completionHandler:));
    ALSwizzleInstance(session, @selector(dataTaskWithURL:completionHandler:), @selector(al_dataTaskWithURL:completionHandler:));
    ALSwizzleInstance(session, @selector(downloadTaskWithRequest:completionHandler:), @selector(al_downloadTaskWithRequest:completionHandler:));
    ALSwizzleInstance(session, @selector(downloadTaskWithURL:completionHandler:), @selector(al_downloadTaskWithURL:completionHandler:));
    ALSwizzleClassMethod([NSURLConnection class], @selector(sendSynchronousRequest:returningResponse:error:), @selector(al_sendSynchronousRequest:returningResponse:error:));
    ALLog(@"[INIT] network hooks installed");
}

#pragma mark - View controller logging

@interface UIViewController (AppLog)
- (void)al_viewDidAppear:(BOOL)animated;
@end

@implementation UIViewController (AppLog)

- (void)al_viewDidAppear:(BOOL)animated {
    @try {
        if (gUIEnabled) ALLog(@"[UI] %@ appeared", NSStringFromClass([self class]));
    } @catch (__unused NSException *e) { }
    [self al_viewDidAppear:animated];
}

@end

void ALInstallUIHooks(void) {
    ALSwizzleInstance([UIViewController class], @selector(viewDidAppear:), @selector(al_viewDidAppear:));
    ALLog(@"[INIT] UI hooks installed");
}

#pragma mark - Lifecycle

void ALInstallLifecycleObservers(void) {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSArray<NSString *> *names = @[
        UIApplicationDidFinishLaunchingNotification,
        UIApplicationDidBecomeActiveNotification,
        UIApplicationWillResignActiveNotification,
        UIApplicationWillTerminateNotification,
        UIApplicationDidReceiveMemoryWarningNotification
    ];
    for (NSString *name in names) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            @try {
                ALLog(@"[LIFE] %@", note.name ?: name);
                if ([name isEqualToString:UIApplicationDidFinishLaunchingNotification]) {
                    ALScheduleOverlayIfEnabled();
                }
            } @catch (__unused NSException *e) { }
        }];
    }
    ALLog(@"[INIT] lifecycle observers installed");
}
