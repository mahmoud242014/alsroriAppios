# After the first build

## The CI test step proves almost nothing

`build.yml` runs two named test files, the older verification ones, and nothing
else. A green run therefore proves the app compiles and packages, not that the
newer suites pass. The suites are run locally before a push; widening the CI step
to the whole `test/` directory needs the older failing tests dealt with first,
so it belongs in its own change and not in a push that is meant to ship a build.

Order of work: get the full `test/` directory green locally, then replace the two
named files with the directory, then the build step means what it looks like.

## The release notes describe the wrong build (fixed 2.2.12)

The notes text in `build.yml` is hardcoded to a version and build number, so it
kept saying "2.2.1, build 3001" while the APK attached to it was 2.2.0 build 3000.
The APK is what installs, so this misleads rather than breaks, but a release page
that names the wrong build is exactly what makes someone doubt their own install
three months later. Read the version from pubspec, or from the APK the job just
built, instead of typing it into the workflow.

It was worse than mislabelling: the tag was hardcoded too, so the 2.2.12 run
published its universal APK onto the v2.2.11 release with `--clobber` and
replaced the file that release had been handing out. The 2.2.11 file was
restored from the run's own artifact and checked by hash. The step now reads
`version:` out of pubspec.yaml for the tag, the title and the notes, so a bump
to pubspec is the only place a version is written.

## Gifts inside a call (parked, do not start without the go-ahead)

The app has live-room gifts and feed gifts and no call gifts, and it is not a
test gap: the app's API has no call-gift route. The site's path is
`includes/ajax/chat/call2.php` with three actions, a gift list, a send and a
poll, the wallet charged through the same helper the live rooms use, and a
`conversations_call_gifts` table behind it. When it is started, the site is the
contract: read those three actions and that table, and build the sheet and the
overlay on the drawing code the live gifts already use (`GiftLook`,
`LiveGiftEvent`, `GiftOverlay`) rather than a second gift model.

Parked on purpose. The studio's filters are parked on the same rule: a filter
that looks right on the host's own screen and does not reach the viewer is worse
than no filter, so nothing here ships against a maybe.

## The three files are published by the run itself

A `publish` job now runs after both builds are green, takes this run's own artifacts, renames
the arm64 split and the IPA to their versioned names, and publishes all three: `app-release.apk`,
`Alsrori-<version>-build<code>-arm64.apk` and `Alsrori-<version>-unsigned.ipa`. The tag, the
title and the notes come from `pubspec.yaml`.

It never replaces a published file. For each of the three it compares the asset's digest on the
release with the digest of the file it just built: equal means it leaves the asset alone, a
different digest fails the run and prints both, and a file the release does not have yet is
added. A release whose title names another version fails before anything is uploaded.

The hand route still exists and is still correct when the automated path has a bad day: add an
asset with `POST https://uploads.github.com/repos/<owner>/<repo>/releases/<id>/assets?name=<name>`
and check it by downloading it anonymously and hashing it. Adding a name that already exists is
rejected by the API, so the hand route cannot silently replace a file either.
