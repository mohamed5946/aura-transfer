"""Patch flutter-create scaffolding for Aura (run in CI after flutter create).
Usage: patch_platform.py android|windows <app_dir> <repo_root>
"""
import pathlib, re, sys
platform, app, root = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])

KOTLIN_MAIN_ACTIVITY = r'''
package com.mohamed.aura

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // Lay the window out into the camera cutout area so Android
        // reports the DisplayCutout and the island can hug the camera.
        // Without this, getCutout() returned "no display cutout" on a
        // punch-hole phone and the island fell back to a pill below it.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val attrs = window.attributes
            attrs.layoutInDisplayCutoutMode =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            window.attributes = attrs
        }
        // Edge-to-edge from the native side too, before Flutter's
        // SystemChrome call, so cutout insets are reported from the
        // first frame instead of arriving late (or never on XOS).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try { window.setDecorFitsSystemWindows(false) } catch (_: Exception) { }
        }
        // Hold a multicast lock so UDP discovery packets are delivered
        // (CHANGE_WIFI_MULTICAST_STATE permission is declared).
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wifi.createMulticastLock("aura-discovery").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) { }
    }

    override fun onDestroy() {
        try { multicastLock?.release() } catch (_: Exception) { }
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_NAME = "com.mohamed.aura/live_updates"
        private const val NOTIF_CHANNEL = "aura_transfers"
        private const val NOTIF_ID = 45455
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getCutout" -> result.success(getCutout())
                        "canPostPromoted" -> result.success(canPostPromoted())
                        "showProgress" -> {
                            showProgress(
                                call.argument<String>("title") ?: "Aura transfer",
                                call.argument<String>("text") ?: "",
                                call.argument<Int>("percent") ?: 0,
                                call.argument<String>("shortText") ?: "",
                                call.argument<Boolean>("incoming") ?: false
                            )
                            result.success(true)
                        }
                        "finish" -> {
                            finishNotification(
                                call.argument<String>("title") ?: "Aura",
                                call.argument<String>("text") ?: "",
                                call.argument<Boolean>("success") ?: false
                            )
                            result.success(true)
                        }
                        "cancel" -> {
                            notificationManager().cancel(NOTIF_ID)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("aura_live_updates", e.message, null)
                }
            }
    }

    private fun notificationManager(): NotificationManager =
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = notificationManager()
            if (nm.getNotificationChannel(NOTIF_CHANNEL) == null) {
                // IMPORTANCE_DEFAULT (never MIN) so Live Update promotion
                // is not disqualified by the channel.
                val channel = NotificationChannel(
                    NOTIF_CHANNEL, "Aura transfers",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
                channel.description = "File transfer progress"
                channel.setShowBadge(false)
                nm.createNotificationChannel(channel)
            }
        }
    }

    private fun contentIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun getCutout(): Map<String, Any> {
        val density = resources.displayMetrics.density
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return mapOf("found" to false, "reason" to "sdk<28", "density" to density)
        }
        // Source 1: window insets (needs layoutInDisplayCutoutMode, set in
        // onCreate). Source 2: current window metrics (API 30+).
        // Source 3: the display's own cutout, independent of window layout.
        var cutout = window.decorView.rootWindowInsets?.displayCutout
        if (cutout == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                cutout = windowManager.currentWindowMetrics.windowInsets.displayCutout
            } catch (_: Exception) { }
        }
        if (cutout == null) {
            try {
                @Suppress("DEPRECATION")
                cutout = windowManager.defaultDisplay?.cutout
            } catch (_: Exception) { }
        }
        if (cutout == null) {
            return mapOf("found" to false, "reason" to "no display cutout from insets/metrics/display", "density" to density)
        }
        val rects = cutout.boundingRects
        if (rects.isEmpty()) {
            // Fall back to safe insets: a top safe inset on a centre
            // punch-hole phone approximates the camera position.
            val top = cutout.safeInsetTop
            if (top > 0) {
                val cx = resources.displayMetrics.widthPixels / 2
                val half = top / 2
                return mapOf(
                    "found" to true, "reason" to "safe-inset fallback",
                    "density" to density,
                    "left" to cx - half, "top" to 0,
                    "right" to cx + half, "bottom" to top
                )
            }
            return mapOf("found" to false, "reason" to "cutout has no bounding rects", "density" to density)
        }
        // Topmost rect is the punch-hole camera on centre-cutout phones.
        val r = rects.minByOrNull { it.top } ?: rects[0]
        return mapOf(
            "found" to true, "reason" to "ok", "density" to density,
            "left" to r.left, "top" to r.top, "right" to r.right, "bottom" to r.bottom
        )
    }

    private fun canPostPromoted(): Map<String, Any> {
        val sdk = Build.VERSION.SDK_INT
        if (sdk < 36) {
            return mapOf(
                "sdk" to sdk, "canPost" to false,
                "reason" to "Android < 16: standard ongoing progress notification"
            )
        }
        return try {
            val m = NotificationManager::class.java.getMethod("canPostPromotedNotifications")
            val can = m.invoke(notificationManager()) as? Boolean ?: false
            mapOf(
                "sdk" to sdk, "canPost" to can,
                "reason" to if (can) "promotion allowed" else "promotion disabled by user/system; standard notification shown"
            )
        } catch (e: Exception) {
            mapOf("sdk" to sdk, "canPost" to false, "reason" to "check failed: " + e.message)
        }
    }

    private fun showProgress(title: String, text: String, percent: Int, shortText: String, incoming: Boolean) {
        ensureChannel()
        val pct = percent.coerceIn(0, 100)
        val builder = Notification.Builder(this, NOTIF_CHANNEL)
            .setSmallIcon(
                if (incoming) android.R.drawable.stat_sys_download
                else android.R.drawable.stat_sys_upload
            )
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentIntent(contentIntent())
        if (Build.VERSION.SDK_INT >= 36) {
            applyLiveUpdateStyle(builder, pct, shortText)
        } else {
            builder.setProgress(100, pct, false)
        }
        notificationManager().notify(NOTIF_ID, builder.build())
    }

    // Android 16 Live Updates APIs, called reflectively: promotion request,
    // short critical text for the status-bar chip, and ProgressStyle.
    // No custom RemoteViews, not colorized, contentTitle set, ongoing:
    // all promotion requirements. If the user demoted/disabled promotion,
    // the system simply shows the standard notification; transfer is
    // unaffected either way.
    private fun applyLiveUpdateStyle(builder: Notification.Builder, pct: Int, shortText: String) {
        try {
            Notification.Builder::class.java
                .getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType)
                .invoke(builder, true)
        } catch (_: Exception) { }
        try {
            if (shortText.isNotEmpty()) {
                Notification.Builder::class.java
                    .getMethod("setShortCriticalText", String::class.java)
                    .invoke(builder, shortText)
            }
        } catch (_: Exception) { }
        try {
            val styleClass = Class.forName("android.app.Notification\$ProgressStyle")
            val style = styleClass.getDeclaredConstructor().newInstance()
            styleClass.getMethod("setProgress", Int::class.javaPrimitiveType)
                .invoke(style, pct)
            Notification.Builder::class.java
                .getMethod("setStyle", Notification.Style::class.java)
                .invoke(builder, style)
        } catch (_: Exception) {
            builder.setProgress(100, pct, false)
        }
    }

    private fun finishNotification(title: String, text: String, success: Boolean) {
        ensureChannel()
        val builder = Notification.Builder(this, NOTIF_CHANNEL)
            .setSmallIcon(
                if (success) android.R.drawable.stat_sys_download_done
                else android.R.drawable.stat_notify_error
            )
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentIntent(contentIntent())
        notificationManager().notify(NOTIF_ID, builder.build())
    }
}
'''


if platform == 'android':
    manifest = app/'android/app/src/main/AndroidManifest.xml'
    s = manifest.read_text()
    perms = [
        'android.permission.INTERNET',
        'android.permission.ACCESS_WIFI_STATE',
        'android.permission.CHANGE_WIFI_MULTICAST_STATE',
        'android.permission.CAMERA',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.POST_PROMOTED_NOTIFICATIONS',
        'android.permission.REQUEST_INSTALL_PACKAGES',
    ]
    inject = ''.join(f'    <uses-permission android:name="{p}" />\n' for p in perms)
    if 'ACCESS_WIFI_STATE' not in s:
        s = s.replace('<application', inject + '    <application', 1)
    s = s.replace('android:label="aura_mobile"', 'android:label="Aura"')
    if 'usesCleartextTraffic' not in s:
        s = s.replace('<application', '<application\n        android:usesCleartextTraffic="true"', 1)
    # v1.0.2 route 2: no overlay service/permission; Live Updates instead.
    manifest.write_text(s)

    # applicationId + signing (key.properties written by CI from secrets)
    for gradle in [app/'android/app/build.gradle.kts', app/'android/app/build.gradle']:
        if not gradle.exists():
            continue
        g = gradle.read_text()
        g = g.replace('com.mohamed.aura_mobile', 'com.mohamed.aura')
        # arm64-v8a ONLY (Mohamed's standing rule): --target-platform only
        # filters Flutter's own libs; plugin AARs (e.g. ML Kit barhopper)
        # still ship armeabi-v7a/x86_64 .so files unless abiFilters strips
        # them. This is what makes the APK/update actually small.
        if 'abiFilters' not in g:
            if gradle.suffix == '.kts':
                g = g.replace('defaultConfig {',
                    'defaultConfig {\n        ndk { abiFilters += listOf("arm64-v8a") }', 1)
            else:
                g = g.replace('defaultConfig {',
                    "defaultConfig {\n        ndk { abiFilters 'arm64-v8a' }", 1)
        # abiFilters alone did not strip plugin AAR libs in CI (APK stayed
        # 34.4 MB with armeabi/x86_64 .so files), so also exclude them at
        # packaging time. arm64-v8a only, per Mohamed's standing rule.
        if 'jniLibs' not in g:
            if gradle.suffix == '.kts':
                g = g.replace('buildTypes {',
                    'packaging { jniLibs { excludes += listOf("lib/armeabi-v7a/**", "lib/x86_64/**", "lib/x86/**") } }\n    buildTypes {', 1)
            else:
                g = g.replace('buildTypes {',
                    "packagingOptions { exclude 'lib/armeabi-v7a/**'; exclude 'lib/x86_64/**'; exclude 'lib/x86/**' }\n    buildTypes {", 1)
        g = g.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 36')
        g = g.replace('compileSdkVersion flutter.compileSdkVersion', 'compileSdkVersion 36')
        if gradle.suffix == '.kts':
            if 'key.properties' not in g:
                g = 'import java.io.FileInputStream\nimport java.util.Properties\n\n' + g
                g = g.replace('android {',
                    'val keystoreProperties = Properties()\n'
                    'val keystorePropertiesFile = rootProject.file("key.properties")\n'
                    'if (keystorePropertiesFile.exists()) { keystoreProperties.load(FileInputStream(keystorePropertiesFile)) }\n\n'
                    'android {', 1)
                g = g.replace('buildTypes {',
                    'signingConfigs {\n'
                    '        create("release") {\n'
                    '            keyAlias = keystoreProperties["keyAlias"] as String?\n'
                    '            keyPassword = keystoreProperties["keyPassword"] as String?\n'
                    '            storeFile = keystoreProperties["storeFile"]?.let { file(it) }\n'
                    '            storePassword = keystoreProperties["storePassword"] as String?\n'
                    '        }\n'
                    '    }\n'
                    '    buildTypes {', 1)
                g = g.replace('signingConfig = signingConfigs.getByName("debug")',
                              'signingConfig = signingConfigs.getByName("release")')
        else:
            if 'key.properties' not in g:
                g = 'import java.io.FileInputStream\nimport java.util.Properties\n\n' + g
                g = g.replace('android {',
                    'def keystoreProperties = new Properties()\n'
                    'def keystorePropertiesFile = rootProject.file("key.properties")\n'
                    'if (keystorePropertiesFile.exists()) { keystoreProperties.load(new FileInputStream(keystorePropertiesFile)) }\n\n'
                    'android {', 1)
                g = g.replace('buildTypes {',
                    'signingConfigs {\n'
                    '        release {\n'
                    '            keyAlias keystoreProperties["keyAlias"]\n'
                    '            keyPassword keystoreProperties["keyPassword"]\n'
                    '            storeFile keystoreProperties["storeFile"] ? file(keystoreProperties["storeFile"]) : null\n'
                    '            storePassword keystoreProperties["storePassword"]\n'
                    '        }\n'
                    '    }\n'
                    '    buildTypes {', 1)
                g = g.replace('signingConfig signingConfigs.debug',
                              'signingConfig signingConfigs.release')
        gradle.write_text(g)
        print('patched', gradle)

    # CRITICAL (v1.0.0 launch crash): flutter create generated MainActivity
    # under com.mohamed.aura_mobile, but applicationId/namespace above were
    # renamed to com.mohamed.aura, so the manifest's .MainActivity resolved
    # to com.mohamed.aura.MainActivity — a class that did not exist — and R8
    # shrank the real MainActivity away. The app died on open with
    # ClassNotFoundException ("application has stopped"). Move the Kotlin/
    # Java sources into the renamed package so manifest and class agree.
    import shutil
    for src_root in [app/'android/app/src/main/kotlin',
                     app/'android/app/src/main/java']:
        old_dir = src_root/'com/mohamed/aura_mobile'
        new_dir = src_root/'com/mohamed/aura'
        if old_dir.exists():
            new_dir.mkdir(parents=True, exist_ok=True)
            for f in old_dir.iterdir():
                text = f.read_text()
                text = text.replace('package com.mohamed.aura_mobile',
                                    'package com.mohamed.aura')
                (new_dir/f.name).write_text(text)
                f.unlink()
                print('moved', f.name, '-> com.mohamed.aura')
            old_dir.rmdir()

    # Theme-level cutout mode as well as the runtime window attribute:
    # some OEM skins only honour the theme item.
    for styles in [app/'android/app/src/main/res/values/styles.xml',
                   app/'android/app/src/main/res/values-night/styles.xml']:
        if styles.exists():
            sx = styles.read_text()
            if 'windowLayoutInDisplayCutoutMode' not in sx:
                sx = sx.replace('</style>',
                    '        <item name="android:windowLayoutInDisplayCutoutMode">always</item>\n    </style>', 1)
                styles.write_text(sx)
                print('cutout mode added to', styles)

    # v1.0.2: native Live Updates + DisplayCutout channel in MainActivity.
    # Android 16+: promoted ongoing notification (POST_PROMOTED_NOTIFICATIONS
    # + setRequestPromotedOngoing + ProgressStyle + setShortCriticalText),
    # accessed reflectively so the same APK runs cleanly on Android 15,
    # where it falls back to a standard ongoing progress notification.
    main_activity = app/'android/app/src/main/kotlin/com/mohamed/aura/MainActivity.kt'
    main_activity.parent.mkdir(parents=True, exist_ok=True)
    main_activity.write_text(KOTLIN_MAIN_ACTIVITY)
    print('MainActivity with Live Updates channel written')

    # Belt and braces: never let R8 rename/remove the launcher activity.
    proguard = app/'android/app/proguard-rules.pro'
    keep = '-keep class com.mohamed.aura.MainActivity { *; }\n'
    existing = proguard.read_text() if proguard.exists() else ''
    if 'com.mohamed.aura.MainActivity' not in existing:
        proguard.write_text(existing + keep)
        print('proguard keep rule added')
    print('android manifest patched')

if platform == 'windows':
    # Window title is set in Dart; just confirm runner exists.
    print('windows runner present:', (app/'windows').exists())
