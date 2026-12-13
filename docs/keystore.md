# The release keystore

Everything the app is signed with comes from one Android keystore. It is not in this repository
and never should be. It exists in the GitHub repository secrets for
`mahmoud242014/alsroriAppios`, and the android job of `.github/workflows/build.yml` writes it to
the runner for the length of a build and deletes it afterwards.

## The three secrets

| Secret | What it holds |
| --- | --- |
| `ALSORI_KEYSTORE_BASE64` | The whole keystore file (`.jks`), base64 encoded. Decode it and it is the keystore. |
| `ALSORI_KEYSTORE_PASSWORD` | The keystore's store password, and the key password: the workflow writes the same value to both `storePassword` and `keyPassword` in `android/key.properties`. |
| `ALSORI_KEY_ALIAS` | The alias of the signing key inside the keystore. |

There is no fourth secret. The keystore's file name on the runner is chosen by the workflow
(`$RUNNER_TEMP/alsrori-release.jks`), so it carries nothing worth keeping.

## Recovering it

1. GitHub, repository `mahmoud242014/alsroriAppios`, Settings, Secrets and variables, Actions.
2. Open `ALSORI_KEYSTORE_BASE64` and copy the value.
3. `printf '%s' '<the value>' | base64 -d > alsrori-release.jks` gives the keystore back.
4. The password and the alias come from the other two secrets.

Check the recovered file with `keytool -list -v -keystore alsrori-release.jks`: the certificate
SHA-256 must be
`75ed7fd0b15457c5d7ec184b7abd3e0b2b633e2f1db7f43ec95964110afebcec`. Every build since the release
key was first used prints the same digest in its run log under "APK identity and signing
certificate", so a recovered file can be checked against any of those runs.

## Why it matters

The certificate is the app's identity to every phone that installed it and, if Play App Signing is
enrolled, it is the upload key. Lose it before enrolling in Play App Signing and the app can never
be updated again, only replaced under a new package name. A copy kept somewhere other than GitHub
secrets is the only thing that makes it recoverable if that account is ever lost.
