#!/bin/bash
# Exercise the same account boundary as the kiosk: stats only sees file metadata.
set -euo pipefail
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
mkdir "$temporary/bin"
export PATH=$temporary/bin:$PATH
cat >"$temporary/bin/top" <<'STUB'
#!/bin/bash
echo "CPU usage: 1.0% user, 2.0% sys, 97.4% idle"
STUB
cat >"$temporary/bin/memory_pressure" <<'STUB'
#!/bin/bash
echo "System-wide memory free percentage: 87%"
STUB
cat >"$temporary/bin/df" <<'STUB'
#!/bin/bash
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/disk3s5 100000000 70000000 30000000 70% /System/Volumes/Data"
STUB
cat >"$temporary/bin/curl" <<'STUB'
#!/bin/bash
[[ ${@: -1} == http://127.0.0.1:3773/ ]] && exit "${T3:-0}"
exit 1
STUB
cat >"$temporary/bin/pgrep" <<'STUB'
#!/bin/bash
[[ $* == '-u figma -x Figma' ]] && exit "${FIGMA:-0}"
exit 2
STUB
cat >"$temporary/bin/stat" <<'STUB'
#!/bin/bash
case ${@: -1} in
  */docker) echo "${SIZE:-3} $(($(date +%s) - ${DOCKER_AGE:-0}))" ;;
  */skills) echo "${SIZE:-3} $(($(date +%s) - ${SKILLS_AGE:-0}))" ;;
  */summary.json) echo "${SIZE:-10} $(($(date +%s) - ${SCAN_AGE:-0}))" ;;
esac
STUB
cat >"$temporary/bin/head" <<'STUB'
#!/bin/bash
echo '{"pendingSince":1793678400,"failed":false}'
STUB
chmod +x "$temporary/bin/"*

DOCKER_AGE=60 SKILLS_AGE=600 bash mini-stats | jq -e '. == {
  cpu:3, memory:13, diskGB:30, t3:true, docker:true, figma:true, skills:true, updates:{pendingSince:1793678400,failed:false}
}' >/dev/null
SCAN_AGE=86400 T3=28 FIGMA=1 DOCKER_AGE=90 SKILLS_AGE=900 bash mini-stats | jq -e '. == {
  cpu:3, memory:13, diskGB:30, t3:false, docker:false, figma:false, skills:false, updates:null
}' >/dev/null
SIZE=0 bash mini-stats | jq -e '.docker == false and .skills == false and .updates == null' >/dev/null
for command in df stat memory_pressure top; do
  printf '#!/bin/bash\nexit 1\n' >"$temporary/bin/$command"
done
FIGMA=2 bash mini-stats | jq -e '. == {
  cpu:null, memory:null, diskGB:null, t3:true, docker:null, figma:null, skills:null, updates:null
}' >/dev/null
echo "test-mini-stats: ok"
