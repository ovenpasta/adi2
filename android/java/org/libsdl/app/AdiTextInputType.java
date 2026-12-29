package org.libsdl.app;

import android.content.Context;
import android.text.InputType;
import android.view.inputmethod.InputMethodManager;

/** In SDL's package, for the type of its text view, which only that can set. */
public final class AdiTextInputType {
    /** SDL_TEXTINPUT_TYPE_TEXT_PASSWORD_HIDDEN */
    private static final int PASSWORD_HIDDEN = 4;

    private AdiTextInputType() {
    }

    /**
     * Gives a keyboard that is up the type of the field that has the focus
     * now: the types are those of SDL's Android_ShowScreenKeyboard for what
     * Adi.Window asks. In the UI thread.
     */
    public static void set(int sdlType) {
        if (SDLActivity.mTextEdit == null) {
            return;
        }
        SDLActivity.mTextEdit.setInputType(
            InputType.TYPE_CLASS_TEXT
            | InputType.TYPE_TEXT_FLAG_MULTI_LINE
            | (sdlType == PASSWORD_HIDDEN
               ? InputType.TYPE_TEXT_VARIATION_PASSWORD
               : InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                 | InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
                 | InputType.TYPE_TEXT_FLAG_AUTO_COMPLETE));
        InputMethodManager keyboard = (InputMethodManager)
            SDLActivity.mTextEdit.getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
        keyboard.restartInput(SDLActivity.mTextEdit);
        // Another keyboard may take over, and does not always come up itself
        keyboard.showSoftInput(SDLActivity.mTextEdit, 0);
    }
}
