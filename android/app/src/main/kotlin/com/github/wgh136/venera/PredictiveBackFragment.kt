package com.github.wgh136.venera

import android.os.Bundle
import androidx.activity.BackEventCompat
import androidx.activity.OnBackPressedCallback
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.systemchannels.BackGestureChannel

/** FlutterFragment currently forwards only the final back press to Dart. */
@RequiresApi(34)
class PredictiveBackFragment : FlutterFragment() {
    private var gesture: BackGestureChannel? = null

    private val back = object : OnBackPressedCallback(false) {
        override fun handleOnBackStarted(backEvent: BackEventCompat) {
            gesture = flutterEngine?.backGestureChannel
            gesture?.startBackGesture(backEvent.toBackEvent())
        }

        override fun handleOnBackProgressed(backEvent: BackEventCompat) {
            gesture?.updateBackGestureProgress(backEvent.toBackEvent())
        }

        override fun handleOnBackCancelled() {
            gesture?.cancelBackGesture()
            gesture = null
        }

        override fun handleOnBackPressed() {
            val channel = gesture
            gesture = null
            // Flutter handles the ordinary pop itself if no route accepted a
            // started gesture. Sending a second press here would pop twice.
            if (channel != null) channel.commitBackGesture() else onBackPressed()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        back.isEnabled = backCallbackState
        requireActivity().onBackPressedDispatcher.addCallback(this, back)
    }

    override fun setFrameworkHandlesBack(frameworkHandlesBack: Boolean) {
        super.setFrameworkHandlesBack(frameworkHandlesBack)
        back.isEnabled = backCallbackState
    }

    override fun popSystemNavigator(): Boolean {
        // Flutter temporarily disables its callback when yielding to Android.
        // Mirror that here so the dispatcher cannot re-enter Flutter.
        back.isEnabled = false
        return try {
            super.popSystemNavigator()
        } finally {
            back.isEnabled = backCallbackState
        }
    }

    override fun onStop() {
        back.handleOnBackCancelled()
        super.onStop()
    }
}
