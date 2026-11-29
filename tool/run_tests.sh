#!/usr/bin/env bash
# Exact offline test invocation. Run from the app root: bash tool/run_tests.sh
# No network is used. Fixtures: ad_campaign_test needs FX_COVER; render files hold several scenes
# that each need their own EasyLocalization setup, so they run one scene at a time (--plain-name).
set -u
fail=0
run() { echo "== $*"; flutter test "$@" || { echo "FAILED: $*"; fail=1; }; }
for f in test/*_test.dart; do
  case "$f" in
    test/ad_campaign_test.dart) run "$f" --dart-define=FX_COVER=photos/x.jpg ;;
    test/reaction_strip_test.dart)
      run "$f" --plain-name "not reacted"
      run "$f" --plain-name "slide over"
      run "$f" --plain-name "lift without"
      run "$f" --plain-name "already reacted"
      run "$f" --plain-name "right to left" ;;
    test/strip_viewer_render_test.dart) echo "skip $f (golden render, local only: run with --update-goldens and inspect the PNGs)" ;;
    *) run "$f" ;;
  esac
done
echo; [ $fail = 0 ] && echo "all listed runs passed" || echo "some runs failed (see FAILED lines); classify before claiming anything"
exit $fail
