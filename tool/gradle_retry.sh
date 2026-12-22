#!/usr/bin/env bash
# Maven Central throttles shared runners: a dependency download comes back HTTP 429 and Gradle
# gives up, and Gradle's own retry waits 100ms, which is inside the same throttle window. The
# retry therefore has to happen out here, with real gaps, so somebody else's rate limit costs a
# few minutes instead of a whole run.
#
# Usage: tool/gradle_retry.sh flutter build apk --release ...
set -uo pipefail
gaps=(30 60)
for attempt in 1 2 3; do
  echo "== attempt ${attempt} of 3: $*"
  if "$@"; then
    echo "== attempt ${attempt} succeeded"
    exit 0
  fi
  if [ "${attempt}" -eq 3 ]; then
    echo "::error::build failed on all 3 attempts"
    exit 1
  fi
  gap=${gaps[$((attempt - 1))]}
  echo "== attempt ${attempt} failed, waiting ${gap}s before attempt $((attempt + 1))"
  sleep "${gap}"
done
