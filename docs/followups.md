# After the first build

## The CI test step proves almost nothing

`build.yml` runs two named test files, the older verification ones, and nothing
else. A green run therefore proves the app compiles and packages, not that the
newer suites pass. The suites are run locally before a push; widening the CI step
to the whole `test/` directory needs the older failing tests dealt with first,
so it belongs in its own change and not in a push that is meant to ship a build.

Order of work: get the full `test/` directory green locally, then replace the two
named files with the directory, then the build step means what it looks like.
