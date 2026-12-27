#!/bin/bash
# Run the real scanner with package managers that never contact a registry.
set -euo pipefail
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
mkdir "$temporary/bin" "$temporary/reports"
export PATH=$temporary/bin:$PATH
cat >"$temporary/bin/brew" <<'STUB'
#!/bin/bash
[[ $* == 'outdated --json=v2' ]] || exit 2
cat ../brew.json
STUB
cat >"$temporary/bin/npm" <<'STUB'
#!/bin/bash
[[ $* == 'outdated --global --json --ignore-scripts' ]] || exit 2
cat ../npm.json
exit "${NPM_STATUS:-1}"
STUB
chmod +x "$temporary/bin/"*
report=$temporary/reports
scan() {
  node check-updates.mjs "$report"
  jq -e "$1" "$report/summary.json" >/dev/null
}
echo '{"formulae":[{"name":"new-tool","installed_versions":["1"],"current_version":"2"},
  {"name":"fixed","pinned":true,"installed_versions":["2"]}],
  "casks":[{"name":"new-app","installed_versions":["4"]}]}' >"$temporary/brew.json"
echo '{"@scope/another-tool":{"current":"1","wanted":"2"}}' >"$temporary/npm.json"
scan '.failed == false and (.pendingSince | type == "number")'
jq -e '(.brew | length) == 2 and (.npm | length) == 1' "$report/history.json" >/dev/null
[[ $(stat -f %Lp "$report/history.json") == 600 && $(stat -f %Lp "$report/summary.json") == 644 ]]

# Simulate ten outstanding upgrades, with a 27-day-old first sighting and a newer npm upgrade.
now=$(date +%s)
oldest=$((now - 27*86400))
newer=$((now - 5*86400))
jq --argjson oldest "$oldest" --argjson newer "$newer" \
  '.brew |= map_values($oldest) | .npm |= map_values($newer)' "$report/history.json" >"$temporary/older"
mv "$temporary/older" "$report/history.json"
jq '.formulae[0].current_version = "3" | .formulae += [range(7) | {name: ("tool-" + tostring), installed_versions:["1"]}]' \
  "$temporary/brew.json" >"$temporary/new"
mv "$temporary/new" "$temporary/brew.json"
scan ". == {failed:false,pendingSince:$oldest}"
jq -e '(.brew | length) + (.npm | length) == 10' "$report/history.json" >/dev/null

# A failed scan hides the value and preserves the first sighting. Updating just one manager
# reveals the oldest remaining upgrade, even if an installed version has changed.
echo '{"error":{"code":"EFAIL"}}' >"$temporary/npm.json"
scan '. == {failed:true}' 2>"$temporary/log"
grep -q 'npm update check failed' "$temporary/log"
echo '{"formulae":[],"casks":[]}' >"$temporary/brew.json"
echo '{"@scope/another-tool":{"current":"2","wanted":"3"}}' >"$temporary/npm.json"
scan ". == {failed:false,pendingSince:$newer}"
echo '{}' >"$temporary/npm.json"
NPM_STATUS=0 scan '. == {failed:false,pendingSince:null}'
echo '{"@scope/another-tool":{"current":"3","wanted":"4"}}' >"$temporary/npm.json"
scan ".pendingSince >= $now"

# Run the dashboard's lag calculation without starting the kiosk.
node --input-type=module <<'JS'
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const script = readFileSync('dashboard.html', 'utf8').split('<script>')[1].split('</script>')[0];
const document = { querySelector() {}, createElement: () => ({}), head: { append() {} } };
const context = { document, setInterval() {} };
runInNewContext(script, context);
const day = 86400, now = 1800000000;
const lag = age => context.updateLag({ failed: false, pendingSince: age === null ? null : now - age }, now);
assert.equal(lag(null).text, '0d');
assert.equal(lag(0).text, '&lt;1d');
assert.equal(lag(5 * day).text, '5d');
assert.equal(lag(27 * day).text, '27d');
assert.equal(lag(30 * day - 1).state, undefined);
assert.equal(lag(30 * day).state, 'warn');
for (const data of [null, {failed: true}, {failed: false}, {failed: false, pendingSince: now + 1}]) {
  assert.equal(context.updateLag(data, now).text, 'Unknown');
}
JS
echo "test-updates: ok"
