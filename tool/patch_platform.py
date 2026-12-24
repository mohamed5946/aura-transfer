"""Patch flutter-create scaffolding for Aura (run in CI after flutter create).
Usage: patch_platform.py android|windows <app_dir> <repo_root>
"""
import pathlib, re, sys
platform, app, root = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])

if platform == 'android':
    manifest = app/'android/app/src/main/AndroidManifest.xml'
    s = manifest.read_text()
    perms = [
        'android.permission.INTERNET',
        'android.permission.ACCESS_WIFI_STATE',
        'android.permission.CHANGE_WIFI_MULTICAST_STATE',
        'android.permission.CAMERA',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.SYSTEM_ALERT_WINDOW',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.REQUEST_INSTALL_PACKAGES',
    ]
    inject = ''.join(f'    <uses-permission android:name="{p}" />\n' for p in perms)
    if 'ACCESS_WIFI_STATE' not in s:
        s = s.replace('<application', inject + '    <application', 1)
    s = s.replace('android:label="aura_mobile"', 'android:label="Aura"')
    if 'usesCleartextTraffic' not in s:
        s = s.replace('<application', '<application\n        android:usesCleartextTraffic="true"', 1)
    if 'OverlayService' not in s:
        s = s.replace('</application>',
            '        <service android:name="flutter.overlay.window.flutter_overlay_window.OverlayService" android:exported="false" />\n    </application>', 1)
    manifest.write_text(s)

    # applicationId + signing (key.properties written by CI from secrets)
    for gradle in [app/'android/app/build.gradle.kts', app/'android/app/build.gradle']:
        if not gradle.exists():
            continue
        g = gradle.read_text()
        g = g.replace('com.mohamed.aura_mobile', 'com.mohamed.aura')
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
