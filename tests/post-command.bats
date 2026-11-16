#!/usr/bin/env bats

setup() {
  export PATH="$PWD/tests/bin:$PATH"
  export FAKE_CURL_LOG="$BATS_TEST_TMPDIR/curl.log"
  export FAKE_AGENT_LOG="$BATS_TEST_TMPDIR/agent.log"
  printf 'hello' > "$BATS_TEST_TMPDIR/report.txt"
}

@test "GIVEN a file and options WHEN post-command runs THEN it posts to /api/files and records the link" {
  export BUILDKITE_PLUGIN_BREWPAGE_PATH="$BATS_TEST_TMPDIR/report.txt"
  export BUILDKITE_PLUGIN_BREWPAGE_NAMESPACE="public"
  export BUILDKITE_PLUGIN_BREWPAGE_TTL="1"
  export BUILDKITE_STEP_ID="s1"

  run "$PWD/hooks/post-command"

  [ "$status" -eq 0 ] || { echo "exit status $status, output: $output"; false; }
  [ "${lines[1]}" = "brewpage: publishing $BATS_TEST_TMPDIR/report.txt (file) to https://brewpage.app" ] || { echo "publish line: ${lines[1]}"; false; }
  [ "${lines[2]}" = "brewpage: link: https://brewpage.app/public/abc123" ] || { echo "link line: ${lines[2]}"; false; }
  grep -qx 'brewpage-buildkite-plugin/1.0.0 (+https://brewpage.app)' "$FAKE_CURL_LOG" || { echo "User-Agent missing"; false; }
  grep -qx 'https://brewpage.app/api/files?ns=public&ttl=1' "$FAKE_CURL_LOG" || { echo "URL missing"; cat "$FAKE_CURL_LOG"; false; }
  [ "$(head -n 1 "$FAKE_AGENT_LOG")" = "meta-data set brewpage-link https://brewpage.app/public/abc123" ] || { echo "meta-data: $(cat "$FAKE_AGENT_LOG")"; false; }
}

@test "GIVEN no path WHEN post-command runs THEN it fails with exit 2 and no request" {
  unset BUILDKITE_PLUGIN_BREWPAGE_PATH

  run "$PWD/hooks/post-command"

  [ "$status" -eq 2 ] || { echo "exit status $status, output: $output"; false; }
  [ "${lines[1]}" = "brewpage: error: path is required" ] || { echo "error line: ${lines[1]}"; false; }
  [ ! -e "$FAKE_CURL_LOG" ] || { echo "curl was called"; false; }
}
