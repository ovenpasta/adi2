# Adi2 on Android

Android build of the Adi2 examples, as an app: one APK with a list of them,
or one for a single example. No Gradle.

## Toolchain

- **GNAT-LLVM** 16.1.7 or later, prebuilt as the `gnat_llvm` Alire toolchain,
  with the Android runtimes. `alire.toml` here depends on it; add its index
  once:

  ```sh
  alr index --add git+https://github.com/ovenpasta/alire-index-gnat-llvm --name gnat_llvm
  ```

  Under `alr exec` it sets `GNAT_LLVM_PREFIX` and puts its compiler on `PATH`.
  The desktop build keeps its own compiler. `gprbuild` must be on `PATH` too.
- **Android NDK** r28 or later (r30 is what this is built with), in
  `ANDROID_NDK`.
- **Android SDK** with `build-tools` and a `platform` of API level 35 or
  later, in `ANDROID_SDK`, and a **JDK** 17, in `JAVA_HOME`.
- **SDL3 3.4.2 and SDL3_ttf 3.2.2**, which `build_sdl3.sh DIR` downloads,
  checks and builds, for `ANDROID_ABIS`; it needs `cmake` and `ninja`. It
  applies the change of `deps/issues/sdl_ttf_text_decoration_color.patch`.

## Build

```sh
cd android
export ANDROID_NDK=... ANDROID_SDK=... JAVA_HOME=... SDL3_ROOT=/path/to/sdl3
./build_sdl3.sh $SDL3_ROOT                 # once

alr exec -- make EXAMPLE=button_example    # build/button_example.apk
alr exec -- make showcase                  # build/showcase.apk
adb install build/showcase.apk
```

| Variable       | Default                | |
|----------------|------------------------|-|
| `ANDROID_ABIS` | `arm64-v8a`            | also `armeabi-v7a`, `x86_64`; several in one APK |
| `PROFILE`      | `development`          | assertions, `Adi.Log` in logcat, a debuggable APK; or `release` |
| `APP_ID`       | `org.example.adi`      | the application id: choose your own |
| `APP_LABEL`, `APP_VERSION`, `APP_VERSION_CODE` | | |
| `KEYSTORE`     | `~/.android/adi2-test.keystore` | made on first use, for tests only; one of your own must exist, with its password in `KEYSTORE_PASS` |
| `EXTRA_DIRS`   |                        | directories with the sources of programs of your own, for `EXAMPLE` |
| `OUT`          | `build`                | |

After a change of toolchain, `make clean`: objects of another version are not
detected.

## Test

- GitHub builds the app and runs these two on each pull request
  (`.github/workflows/android.yml`); the app is there to download.
- `alr exec -- make check` builds Adi's headless tests as static executables and
  runs them on an x86_64 Linux PC. `SDL3_ROOT` needs static libraries for it:
  `SDL_STATIC=ON ANDROID_ABIS=x86_64 ./build_sdl3.sh ...`. `TEST_ABI=arm64-v8a`
  runs them on a device, with `ADB` set, or with `RUNNER=qemu-aarch64` here.
- `alr exec -- make check-examples` runs `self_check` and the examples in the same way
  on the PC, with an SDL that refuses what Android's does
  (`src/tests/android_driver.c`).
- `ADB="adb -s SERIAL" ./run.sh build/showcase.apk` installs the showcase, runs
  `self_check` and every example, and uninstalls it. The device must be unlocked,
  with its screen on. `KEEP=1` leaves the app installed, and `SCREENSHOTS=DIR` takes
  a picture of each example.

Output goes to the log under the tag `adi`: `adb logcat -s adi`.

## How it works

`java/` extends SDL's `SDLActivity`. `AdiActivity` unpacks the APK's assets to
the app's files directory, which becomes the current one, so the examples find
`assets/`, `css/` and `vendor/` as on a desktop. It then calls `SDL_main`
(`src/app/adi_android_main.adb`), which elaborates the Ada code and runs the
example, unchanged, with the native `Adi.App` loop.

- **Threads.** The program has a Java thread of its own with a stack of 8 MB,
  as SDL's gets 1 MB and waits for it. SDL's events and video belong to it.
- **Signals and exceptions.** GNAT-LLVM's `Android_App` shares the signals with
  Java's runtime; an unhandled exception goes to the log and makes Android's crash
  report.
- **Process.** An Ada library is elaborated once in a process, so each run has a
  new one (`:adi`), which ends with the activity.
- **Pause.** SDL blocks the loop in the background, and Adi draws again after it.
- **Size.** Rotation, split screen and the keyboard resize the window, which stays
  clear of the system bars and the cutout. The scale is the display's density.
  `@media` rules on the height or orientation see the keyboard as a resize.
- **Back** asks the window to close, as a desktop's close button does, so
  `Connect_Close_Request` can refuse. It does not close a menu or dialog first.
- **Keyboard.** It comes up for a focused widget that takes the letter keys
  (`Takes_Key`), as text widgets do, and again when that is tapped. A password field
  (`Takes_Password`) asks it for no suggestions. SDL does not change the type of a
  keyboard that is up: `src/lib/text_input_type.c` has `AdiActivity` do it. Some devices
  have a keyboard of their own for passwords, and put it in the place of the other.
- **C++.** Only rlottie, with the NDK's C++ runtime linked statically.

## Limits

- **Tested** on two arm64 phones: on Android 12, the headless tests, `self_check`
  and all the examples, with touch, the keyboard, pause, rotation and Back
  tried by hand; on Android 17, only that a few examples run. Not tested: Android 10, and the APK for `armeabi-v7a` and `x86_64`.
- **Images without a size** are drawn at their size in pixels, which is small on
  a phone's screen.
- **Live CSS** works in the app's files directory, for a debuggable APK:
  `adb shell run-as APP_ID cp /data/local/tmp/new.css files/css/hello_example.css`.
- **File dialogs** give `content://` addresses, which are not paths, so
  `text_editor_example` is left out. `Adi.OS` has no user folders here.
- **MCP introspection** is left out, as in `../wasm`.
- **One window**, as large as the screen leaves it: SDL cannot size, maximize or
  restore it, and a second one raises `SDL_Error`.
- On Android 10, the keyboard's own button may not put it away: SDL shows it
  again. The Back button does.
- Settings are kept in the files directory, until the app is uninstalled.
- wuffada is built without debug information, on which LLVM 21 crashes.
