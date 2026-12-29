package adi.android;

import android.content.pm.PackageManager;
import android.content.res.AssetManager;
import android.graphics.Insets;
import android.os.Build;
import android.os.Bundle;
import android.os.Process;
import android.system.ErrnoException;
import android.system.Os;
import android.util.Log;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.WindowInsets;
import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import org.libsdl.app.AdiTextInputType;
import org.libsdl.app.SDLActivity;

/**
 * Runs one Adi program: the one that the intent's extra PROGRAM names, or
 * the first in libmain.so. In a process of its own (AndroidManifest.xml),
 * which ends with it, as an Ada library is elaborated once in a process.
 */
public class AdiActivity extends SDLActivity {
    public static final String PROGRAM = "program";

    private static final String TAG = "adi";

    /** As much as a desktop's main thread has: a Java thread gets 1 MB. */
    private static final long STACK_BYTES = 8 << 20;

    /** The assets, one path a line: the Makefile writes it. */
    private static final String ASSET_LIST = "files.txt";

    /** From src/lib/text_input_type.c */
    private static final int COMMAND_TEXT_INPUT_TYPE = COMMAND_USER;

    private volatile boolean programEnded;

    private boolean keyboardVisible;

    /**
     * For a password, some devices replace the keyboard with one of their
     * own: the first goes away for a moment, and not by the user's hand.
     */
    private boolean keyboardChanging;

    private static final long KEYBOARD_CHANGE_MS = 1000;

    private final Runnable keyboardChanged = () -> {
        keyboardChanging = false;
        WindowInsets insets = mLayout.getRootWindowInsets();
        if (Build.VERSION.SDK_INT >= 30 && insets != null) {
            noteKeyboard(insets.isVisible(WindowInsets.Type.ime()));
        }
    };

    private boolean backPressed;

    /** False if no program runs. */
    private static native boolean requestClose();

    @Override
    protected String[] getLibraries() {
        return new String[] {"SDL3", "SDL3_ttf", "main"};
    }

    @Override
    protected String[] getArguments() {
        String program = getIntent().getStringExtra(PROGRAM);
        return program == null ? new String[0] : new String[] {program};
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (mBrokenLibraries || mLayout == null) {
            return;
        }
        // The window's content stays clear of the system bars, the cutout
        // and the keyboard. Android 10 does that by itself.
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            mLayout.setOnApplyWindowInsetsListener((view, insets) -> {
                noteKeyboard(insets.isVisible(WindowInsets.Type.ime()));
                Insets in = insets.getInsets(WindowInsets.Type.systemBars()
                                             | WindowInsets.Type.displayCutout()
                                             | WindowInsets.Type.ime());
                view.setPadding(in.left, in.top, in.right, in.bottom);
                return WindowInsets.CONSUMED;
            });
        }
    }

    /**
     * SDL knows that the Back button puts the keyboard away, but not that the
     * keyboard's own button does: it would not bring it up again. Not while
     * the window loses the focus, after which SDL restores the keyboard.
     */
    private void noteKeyboard(boolean visible) {
        if (keyboardChanging && !visible) {
            return;
        }
        if (keyboardVisible && !visible && hasWindowFocus()) {
            onNativeKeyboardFocusLost();
            // SDL's own message comes after the resize that follows, for
            // which SDL would show the keyboard again.
            onNativeScreenKeyboardHidden();
        }
        keyboardVisible = visible;
    }

    @Override
    protected boolean onUnhandledMessage(int command, Object param) {
        if (command != COMMAND_TEXT_INPUT_TYPE) {
            return super.onUnhandledMessage(command, param);
        }
        keyboardChanging = true;
        mLayout.removeCallbacks(keyboardChanged);
        mLayout.postDelayed(keyboardChanged, KEYBOARD_CHANGE_MS);
        AdiTextInputType.set((Integer) param);
        return true;
    }

    /** Called in SDL's thread, which waits here for the program's. */
    @Override
    protected void main() {
        Thread thread = new Thread(null, this::runProgram, "AdiMain", STACK_BYTES);
        thread.start();
        while (thread.isAlive()) {
            try {
                thread.join();
            } catch (InterruptedException e) {
                Log.w(TAG, "interrupted");
            }
        }
        programEnded = true;
    }

    private void runProgram() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY);
        try {
            unpackAssets();
            Os.setenv("HOME", getFilesDir().getPath(), false);
            Os.setenv("TMPDIR", getCacheDir().getPath(), false);
        } catch (IOException | ErrnoException | PackageManager.NameNotFoundException e) {
            Log.e(TAG, "assets: " + e);
        }
        // As SDLMain does for its own thread
        nativeInitMainThread();
        super.main();
        nativeCleanupMainThread();
    }

    /** Copies the APK's assets to the files directory after an installation. */
    private void unpackAssets() throws IOException, PackageManager.NameNotFoundException {
        String version = Long.toString(
            getPackageManager().getPackageInfo(getPackageName(), 0).lastUpdateTime);
        File stamp = new File(getFilesDir(), ".assets");
        if (stamp.exists()
                && version.equals(new String(Files.readAllBytes(stamp.toPath()),
                                             StandardCharsets.UTF_8))) {
            return;
        }
        AssetManager assets = getAssets();
        try (BufferedReader list = new BufferedReader(new InputStreamReader(
                 assets.open(ASSET_LIST), StandardCharsets.UTF_8))) {
            for (String path = list.readLine(); path != null; path = list.readLine()) {
                File file = new File(getFilesDir(), path);
                file.getParentFile().mkdirs();
                try (InputStream in = assets.open(path)) {
                    Files.copy(in, file.toPath(), StandardCopyOption.REPLACE_EXISTING);
                }
            }
        }
        Files.write(stamp.toPath(), version.getBytes(StandardCharsets.UTF_8));
    }

    /**
     * SDL's views take the Back key as any other, and onBackPressed would
     * never be called. One from a mouse, its right button on some devices, is
     * left to SDL. The keyboard, if it is up, gets the key before this, or
     * only the press, and then the release isn't for the program.
     */
    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getKeyCode() != KeyEvent.KEYCODE_BACK
                || event.isFromSource(InputDevice.SOURCE_MOUSE)) {
            return super.dispatchKeyEvent(event);
        }
        boolean released = event.getAction() == KeyEvent.ACTION_UP;
        boolean back = released && backPressed && !event.isCanceled();
        backPressed = !released;
        if (back) {
            onBackPressed();
        }
        return true;
    }

    @Override
    public void onBackPressed() {
        if (mBrokenLibraries) {
            finish();
        } else if (!requestClose()) {
            super.onBackPressed();
        }
    }

    // The process ends with the activity. When the program has ended by
    // itself, at once: the next one may start before onDestroy.

    @Override
    protected void onPause() {
        super.onPause();
        if (isFinishing() && programEnded) {
            Process.killProcess(Process.myPid());
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        Process.killProcess(Process.myPid());
    }
}
