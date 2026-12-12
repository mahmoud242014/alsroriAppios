# After the first build

## The CI test step proves almost nothing

`build.yml` runs two named test files, the older verification ones, and nothing
else. A green run therefore proves the app compiles and packages, not that the
newer suites pass. The suites are run locally before a push; widening the CI step
to the whole `test/` directory needs the older failing tests dealt with first,
so it belongs in its own change and not in a push that is meant to ship a build.

Order of work: get the full `test/` directory green locally, then replace the two
named files with the directory, then the build step means what it looks like.

## The release notes describe the wrong build

The notes text in `build.yml` is hardcoded to a version and build number, so it
kept saying "2.2.1, build 3001" while the APK attached to it was 2.2.0 build 3000.
The APK is what installs, so this misleads rather than breaks, but a release page
that names the wrong build is exactly what makes someone doubt their own install
three months later. Read the version from pubspec, or from the APK the job just
built, instead of typing it into the workflow.
