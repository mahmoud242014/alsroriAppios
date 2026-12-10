"""Check that the built release APKs carry the Firebase config push registration needs.

The device registers with Firebase's sender id, which reaches the APK from
android/app/google-services.json through the com.google.gms.google-services plugin. A build that
skipped the plugin still installs and still asks OneSignal to register, but with an empty sender,
which OneSignal answers with "Invalid Google Project Number". Reading resources.arsc here puts the
answer in the run log, so the artifact never has to be downloaded to know.
"""
import glob
import sys
import zipfile

NEEDLES = ['google_app_id', 'gcm_defaultSenderId', '814933263679']


def main() -> int:
    apks = sorted(glob.glob('build/app/outputs/flutter-apk/*-release.apk'))
    if not apks:
        print('no release APK found to check')
        return 1
    missing = []
    for apk in apks:
        try:
            with zipfile.ZipFile(apk) as z:
                if 'resources.arsc' not in z.namelist():
                    print(f'{apk}: no resources.arsc')
                    missing.append(apk)
                    continue
                data = z.read('resources.arsc')
        except Exception as e:  # a broken zip is a failed check, not a crash
            print(f'{apk}: could not be read ({e})')
            missing.append(apk)
            continue
        text = data.decode('utf-8', 'ignore') + data.decode('utf-16-le', 'ignore')
        found = {n: (n in text) for n in NEEDLES}
        print(f'{apk}: {found}')
        if not all(found.values()):
            missing.append(apk)
    if missing:
        print('Firebase config missing from: ' + ', '.join(missing))
        return 1
    print('Firebase config present in every APK')
    return 0


if __name__ == '__main__':
    sys.exit(main())
