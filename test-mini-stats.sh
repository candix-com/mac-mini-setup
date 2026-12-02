#!/bin/bash
# Runs mini-stats with stubbed top and memory_pressure, and checks its JSON.
set -euo pipefail
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
mkdir "$temporary/bin"
printf '#!/bin/bash\necho "CPU usage: 1.0%% user, 2.0%% sys, 97.4%% idle"\n' >"$temporary/bin/top"
printf '#!/bin/bash\necho "System-wide memory free percentage: 87%%"\n' >"$temporary/bin/memory_pressure"
chmod +x "$temporary/bin/"*
PATH=$temporary/bin:$PATH bash mini-stats | /usr/bin/jq -e '. == {cpu: 3, memory: 13}' >/dev/null
echo "test-mini-stats: ok"
