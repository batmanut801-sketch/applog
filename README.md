# AppLog

A small logging dylib for sideloaded iOS apps. Inject it when you sign an IPA with LCSign or FlareStore. It writes a log file for apps that have no logging of their own, so you can see errors and issues when an app misbehaves. No jailbreak is needed.

Works on iOS 15+ (arm64) iPhone and iPad. It is a plain dynamic library with no jailbreak-only APIs.

## Features

| Feature | What it logs | Default |
| --- | --- | --- |
| Lifecycle | App start, app in background, app active, memory warning, app exit, start info (bundle id, version, iOS version) | On |
| stdout / stderr / NSLog | Everything the app prints with `printf`, `fprintf`, `NSLog` and similar | On |
| View controllers | Each screen opening, e.g. `[UI] HomeViewController appeared` | On (`ui=1`) |
| Network | Each `NSURLSession` data task and download task URL and method, HTTP status, byte count, and failed requests or HTTP errors (400+) | On (`network=1`) |
| Crashes | Uncaught `NSException` name, reason and call stack; fatal signals `SIGSEGV`, `SIGABRT`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGTRAP` with fault address and backtrace | On |
| Log file | Timestamped lines in `Documents/AppLog.txt`, with fallback to the temp folder. Clears itself at about 1.5 MB | On |
| Console mirror | Every AppLog line is also written to the original stderr, so it shows in Console | On |
| Overlay | A small floating `LOG` button that opens a scrollable log viewer with a Copy button | Off (`overlay=1` to turn on) |

## Download

Get `AppLog.dylib` from the latest release:

https://github.com/batmanut801-sketch/applog/releases/latest

The file is unsigned. Your signing certificate signs it together with the app.

## Install with LCSign

1. Download `AppLog.dylib` from the release to your iPhone (or to the device that runs LCSign).
2. Open LCSign and pick the IPA you want to sign.
3. Go to the dylib / injected library option in the signing settings.
4. Add `AppLog.dylib` as a dylib.
5. Sign the IPA and install it.
6. Open the app. AppLog starts by itself.

## Install with FlareStore

1. Download `AppLog.dylib` from the release to your device.
2. In FlareStore, select the IPA you want to sign.
3. Open the dylib / injected library option before you sign.
4. Add `AppLog.dylib` to the list of injected libraries.
5. Sign and install the app.
6. Open the app. AppLog starts by itself.

The option name can differ a little between signer versions. Look for "dylib", "inject", "tweak" or "injected library".

## Where to find the log

AppLog writes `AppLog.txt` in the app's Documents folder:

- Files app: **On My iPhone > (the app) > AppLog.txt**. This works only if the app shows its Documents folder in the Files app. Many apps do not.
- Finder or iTunes file sharing: open the app's file sharing window and look for `AppLog.txt`. This has the same limit as the Files app.
- If the app does not share its Documents folder, turn on the overlay (`overlay=1` in `AppLog.cfg`) and read or copy the log inside the app. You can also watch the Console output on a Mac.
- If Documents is not writable, AppLog uses the app's temp folder instead and writes the full path in the log header and in the Console.

Each line has a timestamp: `2026-12-27 04:30:00.123 [NET] <- HTTP 500 https://example.com/api (12 bytes)`.

## Optional config: AppLog.cfg

Put a plain text file named `AppLog.cfg` in the app's Documents folder, next to `AppLog.txt`. It is optional. Without it, the defaults are used. The file is read when the app launches, so restart the app after you change it.

The easiest way to add it: sign once and install, open the app, then use the Files app, Finder or iTunes file sharing to put `AppLog.cfg` in the app's Documents folder. If the app does not share its Documents folder, you can use the same folder in the IPA (for example `Payload/App.app/Documents/AppLog.cfg`) or skip the config and keep the defaults.

| Key | Values | Default | Meaning |
| --- | --- | --- | --- |
| `overlay` | `1` / `0` | `0` | `1` adds a small floating `LOG` button to the app. Tap it to open the scrollable log viewer with **Copy** and **Close**. |
| `network` | `1` / `0` | `1` | `0` turns off network request and response logging. |
| `ui` | `1` / `0` | `1` | `0` turns off the `[UI] ... appeared` screen logging. |

Example:

```
overlay=1
network=1
ui=1
```

See [`examples/AppLog.cfg`](examples/AppLog.cfg).

## Limits

- The log shows what the app prints and what AppLog can hook. An app that prints nothing and uses none of the hooked APIs will have a short log.
- Network logging covers `NSURLSession` data tasks and download tasks made with a completion handler, and `NSURLConnection` synchronous requests. It does not cover delegate-based sessions, upload tasks, background sessions, or low-level sockets (CFNetwork, C sockets).
- Crash backtraces use raw addresses from `backtrace_symbols_fd`. They usually have no function names unless the addresses are symbolicated with the app's dSYM and the dylib's load address.
- The signal handler writes the crash to the file, then raises the signal again so iOS still records the crash. If the app is killed hard (for example out of memory), there may be no crash line.
- Captured stdout/stderr lines come from a pipe reader thread. A crash in the middle of a partial line can lose that line.
- The overlay needs a normal `UIWindow`. Apps with unusual window setups may not show the button. Keep `overlay=0` if you want the dylib to stay invisible.
- AppLog writes only inside the app's own sandbox. It does not change app data or files.
- Tested target is iOS 15 or later on arm64. It is not built for the simulator or for 32-bit devices.

## Build it yourself

GitHub Actions builds the dylib on a macOS runner with the iPhoneOS SDK and publishes it as a release asset.

Local build on a Mac with Xcode:

```sh
make        # build/AppLog.dylib
make verify # file, lipo, otool, nm checks
```

The build uses a plain `clang` cross-compile:

```sh
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 \
  -fobjc-arc -O2 Sources/*.m -dynamiclib \
  -install_name @executable_path/AppLog.dylib \
  -framework Foundation -framework UIKit -framework CoreFoundation \
  -o build/AppLog.dylib
```

The workflow checks the binary with `file`, `lipo`, `otool -L`, `otool -hv`, `otool -l` (load commands) and `nm -gU` (symbols) before it publishes the release.

## Source layout

| File | Purpose |
| --- | --- |
| `Sources/AppLog.m` | Constructor, log file, config, stdout/stderr capture |
| `Sources/AppLogCrash.m` | Uncaught exception handler and signal handlers |
| `Sources/AppLogHooks.m` | Swizzle helpers, network logging, screen and lifecycle logging |
| `Sources/AppLogOverlay.m` | Optional floating button and log viewer |
| `Sources/AppLog.h` | Shared declarations |
| `Makefile` | Build and verify targets |
| `.github/workflows/build.yml` | Build, verify and release |

## License

MIT. See [LICENSE](LICENSE).

## Support

I'm here helping the community and would appreciate your help. Venmo me at https://venmo.com/u/Frank-Contreras-80
