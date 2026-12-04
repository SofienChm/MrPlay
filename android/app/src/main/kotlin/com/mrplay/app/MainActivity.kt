package com.mrplay.app

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  private var mediaChannel: MethodChannel? = null
  private var appChannel: MethodChannel? = null
  private var pendingShortcutUrl: String? = null
  private var tvChannel: MethodChannel? = null
  /** Android TV pointer mode, switched on by the Dart side only on TVs. */
  private var tvCursorMode = false

  override fun onCreate(savedInstanceState: Bundle?) {
    pendingShortcutUrl = extractShortcutUrl(intent)
    super.onCreate(savedInstanceState)
    // Android 13+: the media notification (artwork, controls) is only shown once
    // the user has granted notification permission.
    if (Build.VERSION.SDK_INT >= 33 &&
        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED) {
      requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1001)
    }
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin.registerNativeAdFactory(
        flutterEngine, "mrplayNative", MrPlayNativeAdFactory(this))
    val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mrplay/media")
    mediaChannel = channel
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "setNowPlaying" -> {
          MediaSessionManager.setNowPlaying(this, call.arguments as? Map<*, *>)
          result.success(null)
        }
        "setPlaying" -> {
          MediaSessionManager.setPlaying(
              this, (call.arguments as? Map<*, *>)?.get("isPlaying") as? Boolean == true)
          result.success(null)
        }
        "clearNowPlaying" -> {
          MediaSessionManager.clearNowPlaying(this)
          result.success(null)
        }
        "setBackgroundAudioEnabled" -> {
          MediaSessionManager.setBackgroundAudioEnabled(this, call.arguments as? Boolean == true)
          result.success(null)
        }
        "enterPictureInPicture" -> {
          enterPiPMode()
          result.success(null)
        }
        "exitPictureInPicture" -> {
          // Android has no public exitPictureInPictureMode() API. Bring the
          // activity back to the foreground full-screen, which leaves PiP.
          try {
            val intent = Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP)
            startActivity(intent)
          } catch (_: Exception) {
            // Ignore — the user can still exit via the PiP window controls.
          }
          result.success(null)
        }
        "isInPictureInPicture" -> {
          result.success(isInPictureInPictureMode)
        }
        else -> result.notImplemented()
      }
    }
    MediaSessionManager.attach(channel)
    MediaSessionManager.ensureSession(this)

    // Android TV: while a web page is shown, the remote's arrows / OK drive the
    // on-screen pointer (see tv_cursor.dart). Never enabled on phones.
    val tvChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mrplay/tv")
    this.tvChannel = tvChannel
    tvChannel.setMethodCallHandler { call, result ->
      when (call.method) {
        "setCursorMode" -> {
          tvCursorMode = call.arguments == true
          // Leaving the web page: take key focus back from the (now hidden)
          // WebView so the remote drives the Flutter screens again.
          if (!tvCursorMode) findViewById<android.view.View>(FLUTTER_VIEW_ID)?.requestFocus()
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }

    // App shortcuts (long-press launcher icon) → `mrplay://open?url=...`.
    val appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mrplay/app")
    this.appChannel = appChannel
    appChannel.setMethodCallHandler { call, result ->
      when (call.method) {
        "consumePendingUrl" -> {
          result.success(pendingShortcutUrl)
          pendingShortcutUrl = null
        }
        // Android TV / Google TV: the Dart side switches on remote (D-pad)
        // support only when this is true; phones always get false.
        "isTv" -> {
          val uiMode = getSystemService(android.app.UiModeManager::class.java)
          result.success(
              uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                  packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK))
        }
        else -> result.notImplemented()
      }
    }
  }

  /**
   * TV pointer mode: hands the remote's arrow / OK / page / Back keys to Flutter's
   * pointer instead of whichever view has focus (the web page would otherwise
   * swallow them). The on-screen keyboard still receives them first while open.
   */
  override fun dispatchKeyEvent(event: KeyEvent): Boolean {
    val channel = tvChannel
    if (tvCursorMode && channel != null && event.keyCode in TV_CURSOR_KEYS) {
      if (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP) {
        channel.invokeMethod("key", mapOf(
            "code" to event.keyCode,
            "down" to (event.action == KeyEvent.ACTION_DOWN),
            "repeat" to event.repeatCount))
      }
      return true
    }
    return super.dispatchKeyEvent(event)
  }

  /** Pulls the target URL out of an `mrplay://open?url=...` shortcut intent. */
  private fun extractShortcutUrl(intent: Intent?): String? {
    val data = intent?.data ?: return null
    if (data.scheme != "mrplay") return null
    return data.getQueryParameter("url")
  }

  /** Handles shortcut taps while the app is already running. */
  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    extractShortcutUrl(intent)?.let { url ->
      pendingShortcutUrl = null
      try {
        appChannel?.invokeMethod("openUrl", url)
      } catch (_: RuntimeException) {
        // Flutter engine not ready yet — the pending URL path covers it.
      }
    }
  }

  /** Enters the system Picture-in-Picture overlay for the whole activity. */
  @Suppress("DEPRECATION")
  private fun enterPiPMode() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
        !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
      return
    }
    val params = PictureInPictureParams.Builder()
        .setAspectRatio(Rational(16, 9))
        .build()
    enterPictureInPictureMode(params)
  }

  override fun onPictureInPictureModeChanged(
      isInPictureInPictureMode: Boolean, newConfig: Configuration) {
    super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      try {
        mediaChannel?.invokeMethod("pipModeChanged", isInPictureInPictureMode)
      } catch (_: RuntimeException) {
        // Flutter engine not ready yet — ignore.
      }
    }
  }

  override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
    io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin.unregisterNativeAdFactory(
        flutterEngine, "mrplayNative")
    super.cleanUpFlutterEngine(flutterEngine)
  }

  override fun onDestroy() {
    MediaSessionManager.clearNowPlaying(this)
    MediaSessionManager.release()
    super.onDestroy()
  }

  companion object {
    private val TV_CURSOR_KEYS = setOf(
        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN,
        KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
        KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_BUTTON_A,
        KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_PAGE_DOWN,
        KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_CHANNEL_DOWN,
        // The focused web page would otherwise swallow the remote's Back.
        KeyEvent.KEYCODE_BACK)
  }
}
