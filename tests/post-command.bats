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
  grep -qx 'brewpage-buildkite-plugin/1.1.0 (+https://brewpage.app)' "$FAKE_CURL_LOG" || { echo "User-Agent missing"; false; }
  grep -qx 'https://brewpage.app/api/files?ns=public&ttl=1' "$FAKE_CURL_LOG" || { echo "URL missing"; cat "$FAKE_CURL_LOG"; false; }
  [ "$(grep -A 3 -x -e --connect-timeout "$FAKE_CURL_LOG" | tr '\n' ' ')" = "--connect-timeout 10 --max-time 300 " ] || { echo "time limits missing"; cat "$FAKE_CURL_LOG"; false; }
  [ "$(head -n 1 "$FAKE_AGENT_LOG")" = "meta-data set brewpage-link https://brewpage.app/public/abc123" ] || { echo "meta-data: $(cat "$FAKE_AGENT_LOG")"; false; }
}

@test "GIVEN show-manage-url WHEN post-command runs THEN the manage link is printed only with true and never reaches the agent" {
  export BUILDKITE_PLUGIN_BREWPAGE_PATH="$BATS_TEST_TMPDIR/report.txt"
  hidden="brewpage: manage link: not printed (private: anyone who has it can edit or delete); to get one, set show-manage-url to true or publish with an owner token"
  while IFS='|' read -r option expected; do
    export BUILDKITE_PLUGIN_BREWPAGE_SHOW_MANAGE_URL="$option"
    : > "$FAKE_AGENT_LOG"

    run "$PWD/hooks/post-command"

    [ "$status" -eq 0 ] || { echo "option '$option': exit status $status, output: $output"; false; }
    [ "$(grep -F -e 'manage' <<< "$output")" = "$expected" ] || { echo "option '$option': $output"; false; }
    [ "$(grep -c -F -e 'manage' "$FAKE_AGENT_LOG")" -eq 0 ] || { echo "option '$option': agent got $(cat "$FAKE_AGENT_LOG")"; false; }
  done <<EOF
|$hidden
false|$hidden
true|brewpage: manage link (private: anyone who has it can edit or delete): https://brewpage.app/manage/k
EOF
}

@test "GIVEN no path WHEN post-command runs THEN it fails with exit 2 and no request" {
  unset BUILDKITE_PLUGIN_BREWPAGE_PATH

  run "$PWD/hooks/post-command"

  [ "$status" -eq 2 ] || { echo "exit status $status, output: $output"; false; }
  [ "${lines[1]}" = "brewpage: error: path is required" ] || { echo "error line: ${lines[1]}"; false; }
  [ ! -e "$FAKE_CURL_LOG" ] || { echo "curl was called"; false; }
}

@test "GIVEN curl gets no answer WHEN post-command runs THEN it fails once and says whether a page may exist" {
  export BUILDKITE_PLUGIN_BREWPAGE_PATH="$BATS_TEST_TMPDIR/report.txt"
  may_exist="brewpage: error: it may already be published: check before you run this again, a second run can publish it twice"
  while IFS='|' read -r code first second; do
    export FAKE_CURL_EXIT="$code"
    : > "$FAKE_CURL_LOG"

    run "$PWD/hooks/post-command"

    [ "$status" -eq 1 ] || { echo "curl $code: exit status $status, output: $output"; false; }
    [ "${lines[2]}" = "brewpage: error: $first" ] || { echo "curl $code: first line: ${lines[2]}"; false; }
    [ "${lines[3]:-}" = "$second" ] || { echo "curl $code: second line: ${lines[3]:-}"; false; }
    [ "$(grep -cx 'https://brewpage.app/api/files' "$FAKE_CURL_LOG")" -eq 1 ] || { echo "curl $code: not exactly one request"; false; }
  done <<EOF
28|request to https://brewpage.app timed out (limits: 10 s to connect, 300 s in total)|$may_exist
52|request to https://brewpage.app failed (curl exit 52)|$may_exist
7|could not connect to https://brewpage.app (curl exit 7); nothing was sent, so nothing was published|
EOF
}
