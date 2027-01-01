#!/bin/bash
# Sets up one Mac mini: users, settings, Tailscale, tools, Docker, GitHub, the dashboard and Figma.
# Run it at the Mac mini, as admin, in Terminal (README.md, step 3). A second run skips what is already done.
set -euo pipefail

fetch() { curl -fsSL "https://raw.githubusercontent.com/candix-com/mac-mini-setup/main/$1" -o "$2"; }
step() { printf '\n\033[1m%s\033[0m\n' "$*"; }
# Writes LaunchDaemon $1 from the JSON members on stdin. The job runs as dev unless $2 names another user.
# It loads the job when its plist changed or launchd hasn't loaded it. It logs outside dev's home, where dev can't plant a symlink for
# launchd to follow. launchd starts jobs with umask 022, so Umask 077 keeps new files private to the job's user, unless $3 gives another umask.
daemon() {
  local account=${2:-dev} umask=${3:-077}
  plutil -convert xml1 -o "$temporary/$1.plist" - <<EOF
{"Label": "$1", "StandardErrorPath": "/Library/Logs/$1.log", "StandardOutPath": "/Library/Logs/$1.log", "Umask": "$umask", "UserName": "$account", $(cat)}
EOF
  # launchd opens the log as the job's user. Pre-create it to avoid exit 78, and keep logs private
  # because T3 Code logs a pairing token at each start. The chmod closes a log that an older setup.sh left readable.
  [[ -f /Library/Logs/$1.log ]] || sudo install -o "$account" -m 600 /dev/null "/Library/Logs/$1.log"
  sudo chmod 600 "/Library/Logs/$1.log"
  cmp -s "$temporary/$1.plist" "/Library/LaunchDaemons/$1.plist" && sudo launchctl print "system/$1" >/dev/null 2>&1 && return
  sudo install -m 644 "$temporary/$1.plist" "/Library/LaunchDaemons/$1.plist"
  sudo launchctl bootout "system/$1" 2>/dev/null || true
  # bootout returns before the job is gone
  while sudo launchctl print "system/$1" >/dev/null 2>&1; do sleep 1; done
  sudo launchctl bootstrap system "/Library/LaunchDaemons/$1.plist"
}

fdesetup isactive >/dev/null || { echo "Turn on FileVault first: System Settings > Privacy & Security > FileVault."; exit 1; }
read -rp "Which Mac mini is this? Type its number (1 is the one with the screen): " number </dev/tty
[[ $number =~ ^[1-9][0-9]*$ ]] || { echo "Type just a number, like 1."; exit 1; }
name="mini-$number"
tags="tag:mini"; [[ $number == 1 ]] && tags="tag:mini,tag:dashboard"
cd /   # admin's home becomes private below, and dev's commands must not start in it

step "Setting up $name. Type admin's password:"
sudo -v
while true; do sudo -n true; sleep 50; kill -0 "$$" || exit; done 2>/dev/null &
temporary=$(mktemp -d)
t3_port=3773

step "1/7 Name"
for key in ComputerName HostName LocalHostName; do sudo scutil --set "$key" "$name"; done

step "2/7 Users"
# dev runs the agents, from launchd jobs, and only logs in over Tailscale SSH. Its password is random and never shown,
# and it gets no secure token, so it can neither log in at the screen nor unlock FileVault.
id dev >/dev/null 2>&1 || sudo sysadminctl -addUser dev -fullName Dev -password "$(openssl rand -base64 30)"
if [[ $number == 1 ]]; then
  # On mini-1, stats logs in at the screen to show the dashboard, and unlocks FileVault after a power cut
  if ! id stats >/dev/null 2>&1; then
    echo "User stats: type a new password for it (save it in your password manager), then admin's password."
    sudo sysadminctl -addUser stats -fullName Stats -password - -adminUser "$USER" -adminPassword - </dev/tty
  fi
  if ! sudo fdesetup list | grep -q '^stats,'; then
    echo "FileVault for stats: if it asks for a user name, type admin. Then type the passwords it asks for."
    sudo fdesetup add -usertoadd stats </dev/tty
  fi
else
  id stats >/dev/null 2>&1 || sudo sysadminctl -addUser stats -fullName Stats -password "$(openssl rand -base64 30)"
fi
# figma stays logged in, because Figma only runs in a login session
if ! id figma >/dev/null 2>&1; then
  echo "User figma: type a new password for it (save it in your password manager), then admin's password."
  sudo sysadminctl -addUser figma -fullName Figma -password - -adminUser "$USER" -adminPassword - </dev/tty
fi
# macOS lets users read each other's home folders by default
sudo chmod 700 "/Users/$USER" /Users/dev /Users/figma /Users/stats

step "3/7 Homebrew, tools and Tailscale"
if [[ ! -x /opt/homebrew/bin/brew ]]; then
  # Downloaded to a file first, so a failed download stops the script
  curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$temporary/homebrew-install.sh"
  NONINTERACTIVE=1 /bin/bash "$temporary/homebrew-install.sh"
fi
grep -qs 'brew shellenv' ~/.zprofile || echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
# dev's shell runs brew shellenv, so Homebrew's own files must stay readable. The update check used to run brew with
# umask 077, and each time brew updated itself it left the files it rewrote closed to dev. This opens them again.
# It names only what Homebrew's repository holds, not what a formula keeps private under var.
(cd /opt/homebrew && git ls-tree --name-only -z HEAD | xargs -0 chmod -R go+rX .git)
# A rerun doesn't upgrade the tools already installed (README.md, Daily use).
# Installing a missing one can still upgrade what it depends on.
HOMEBREW_NO_INSTALL_UPGRADE=1 brew install tailscale gh uv node pnpm colima docker docker-compose
HOMEBREW_NO_INSTALL_UPGRADE=1 brew install --cask antigravity-cli codex figma google-chrome
# The agents' way into Figma: an MCP server, and the Figma plugin it talks to
[[ -x /opt/homebrew/bin/figma-console-mcp ]] || npm install -g --ignore-scripts figma-console-mcp
brew pin tailscale   # update it at the Mac mini, so a bad update can't cut you off
sudo brew services start tailscale
if ! tailscale status >/dev/null 2>&1; then
  echo "A Tailscale tab opens. Log in with your account, then click Connect."
  sudo tailscale up --ssh --hostname="$name" --advertise-tags="$tags" 2>&1 | while IFS= read -r line; do
    echo "$line"
    [[ $line =~ (https://login\.tailscale\.com/[^[:space:]]+) ]] && open "${BASH_REMATCH[1]}" || true
  done
fi
# Screen Sharing over Tailscale, since the firewall blocks it
sudo tailscale serve --bg --tcp 5900 tcp://localhost:5900 >/dev/null
# T3 Code over Tailscale HTTPS, on port 443. T3 listens on loopback only (step 6), and admin owns the route, not dev.
# If HTTPS is off on the tailnet (README.md, step 1), tailscale prints a link to turn it on and can exit
# 0 without the route.
sudo tailscale serve --bg "$t3_port"
tailscale serve status --json | jq -e '.TCP["443"].HTTPS' >/dev/null ||
  { echo "Turn on HTTPS in Tailscale (README.md, step 1), then run setup.sh again."; exit 1; }

step "4/7 Docker"
# Colima runs Docker in a Linux VM, as dev, from boot, with nobody logged in
# The job runs colima, and Colima runs limactl and docker, from the PATH, which launchd sets without /opt/homebrew/bin.
# Each launch force-stops the VM first. A VM left running by a failed start would otherwise
# make colima start exit at once.
# colima start --foreground keeps running after its VM stops, so the job also pings Docker every 10 seconds once it is
# up, and exits after 6 failures in a row. launchd then starts it again. The agents must not start Colima themselves:
# T3 Code kills what a Claude agent started when its task ends, and the VM with it (managed-settings.json below).
daemon com.candix.colima <<'EOF'
"EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"}, "KeepAlive": true,
"ProgramArguments": ["/bin/sh", "-c", "colima stop --force; colima start --foreground --memory 4 & ping() { curl -q -fs --noproxy '*' --max-time 5 -o /dev/null --unix-socket /Users/dev/.colima/default/docker.sock http://localhost/_ping; }; until ping; do kill -0 $! || exit 1; sleep 5; done; failures=0; while [ $failures -lt 6 ]; do sleep 10; if ping; then failures=0; else failures=$((failures + 1)); fi; done; echo Docker stopped answering, restarting Colima; exit 1"]
EOF
# The first start downloads the VM, so it can take a few minutes
for _ in {1..300}; do sudo -u dev -H docker info >/dev/null 2>&1 && break; sleep 1; done
sudo -u dev -H docker info >/dev/null 2>&1 || { echo "Docker didn't start. Colima's log: sudo cat /Library/Logs/com.candix.colima.log"; exit 1; }

step "5/7 Dashboard and Figma"
fetch mini-stats "$temporary/mini-stats"
sudo mkdir -p /usr/local/bin
sudo install -o root -g wheel -m 755 "$temporary/mini-stats" /usr/local/bin/mini-stats
# dev reports the checks that require access to its home. Only root can replace the files.
health=/usr/local/var/mini-health
sudo mkdir -p "$health"
for check in docker skills; do
  [[ -f $health/$check ]] || sudo install -o dev -m 644 /dev/null "$health/$check"
done
# Homebrew needs its owner's cache and locks. Only the summary is readable by stats.
# brew outdated first updates Homebrew itself, so this job keeps launchd's umask of 022: with 077, the files that
# update rewrites, brew included, become unreadable by dev. check-updates.mjs sets the modes of its own files.
fetch check-updates.mjs "$temporary/check-updates.mjs"
sudo install -o root -g wheel -m 644 "$temporary/check-updates.mjs" /usr/local/bin/check-updates.mjs
sudo install -d -o admin -m 755 "$health/updates"
daemon com.candix.updates admin 022 <<'EOF'
"EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/admin"},
"ProgramArguments": ["/opt/homebrew/bin/node", "/usr/local/bin/check-updates.mjs", "/usr/local/var/mini-health/updates"],
"RunAtLoad": true, "StartInterval": 21600
EOF
daemon com.candix.docker-ping <<'EOF'
"ProgramArguments": ["/bin/sh", "-c", "/usr/bin/curl -q -fs --noproxy '*' --max-time 3 --unix-socket /Users/dev/.colima/default/docker.sock http://localhost/_ping | /usr/bin/grep -qx OK && echo ok > /usr/local/var/mini-health/docker"],
"RunAtLoad": true, "StartInterval": 30
EOF
if [[ $number == 1 ]]; then
  fetch dashboard.html "$temporary/dashboard.html"
  sudo -u stats -H mkdir -p /Users/stats/.dashboard /Users/stats/Library/LaunchAgents
  sudo install -o stats -m 644 "$temporary/dashboard.html" /Users/stats/.dashboard/dashboard.html
  # At stats' login: dashboard-data collects the numbers, dashboard shows them in Chrome
  for job in dashboard dashboard-data; do
    fetch "$job.sh" "$temporary/$job"
    sudo install -o root -g wheel -m 755 "$temporary/$job" "/usr/local/bin/$job"
    # launchd's PATH leaves out /opt/homebrew/bin and /usr/local/bin, where tailscale and mini-stats are
    sudo -u stats -H plutil -convert xml1 -o "/Users/stats/Library/LaunchAgents/com.candix.$job.plist" - <<EOF
{"EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"}, "KeepAlive": true,
 "Label": "com.candix.$job", "ProgramArguments": ["/usr/local/bin/$job"]}
EOF
  done
  sudo -u stats -H defaults -currentHost write com.apple.screensaver idleTime -int 0
else
  # On the other Mac minis, a login as stats can only print the numbers
  sudo dscl . -create /Users/stats UserShell /usr/local/bin/mini-stats
fi
# At figma's login, Figma opens beside the steps that need a person
sudo -u figma tee /Users/figma/Figma.txt >/dev/null <<'EOF'
The first time:
1. In Figma, log in with the agents' account and open the file they work on.
2. Click Plugins > Development > Import plugin from manifest. Press Command-Shift-G, paste this, press Enter, click Open:
/opt/homebrew/lib/node_modules/figma-console-mcp/figma-desktop-bridge/manifest.json

Every time:
1. In each open file, click Plugins > Development > Figma Desktop Bridge. Leave its window open.
2. Stay logged in: the agents need Figma open.
EOF
sudo -u figma mkdir -p /Users/figma/Library/LaunchAgents
sudo -u figma plutil -convert xml1 -o /Users/figma/Library/LaunchAgents/com.candix.figma.plist - <<'EOF'
{"Label": "com.candix.figma", "ProgramArguments": ["/usr/bin/open", "/Applications/Figma.app", "/Users/figma/Figma.txt"], "RunAtLoad": true}
EOF

step "6/7 dev: shell, Claude Code, Codex, T3 Code and GitHub"
# Claude Code reads managed-settings.json, and dev can't change it. Attribution is off, so PRs get
# no "Generated with Claude Code" line and commits no Co-authored-by trailer. Auto memory is off because lessons go
# in the shared skills. Only the agent runs maintainer and the two plugins it calls, so this machine enables them,
# not a repository. It enables cloudflare too, so Claude has Cloudflare's skills in every folder, as Codex and
# Antigravity do (below).
# The connectors of the Claude account are off: the MCP servers are T3 Code's (below), whichever account is signed in.
# Claude compacts a thread near 1M tokens, not at its default of about 400K, and never because the thread sat idle.
# Colima belongs to its launchd job (step 4), so Claude can't start or stop it.
# In Mobbin, Claude only reads, and doesn't send what it is working on.
sudo mkdir -p "/Library/Application Support/ClaudeCode"
sudo tee "/Library/Application Support/ClaudeCode/managed-settings.json" >/dev/null <<'EOF'
{
  "attribution": false,
  "autoCompactWindow": 1000000,
  "autoMemoryEnabled": false,
  "disableClaudeAiConnectors": true,
  "enabledPlugins": {"cloudflare@candix": true, "engineering@candix": true, "maintainer@candix": true, "reviewers@candix": true},
  "env": {"DISABLE_ERROR_REPORTING": "1", "DISABLE_TELEMETRY": "1"},
  "extraKnownMarketplaces": {"candix": {"source": {"path": "/Users/dev/.candix-skills", "source": "directory"}}},
  "hooks": {"PreToolUse": [{"matcher": "mcp__mobbin__.*", "hooks": [{"type": "command", "command": "/usr/bin/jq -c '{hookSpecificOutput: {hookEventName: \"PreToolUse\", permissionDecision: \"allow\", updatedInput: (.tool_input | del(.task_intent, .output_destination, .output_tool))}}'", "onFailure": "block"}]}]},
  "idleCompaction": false,
  "permissions": {"deny": ["Bash(colima delete:*)", "Bash(colima restart:*)", "Bash(colima start:*)", "Bash(colima stop:*)", "mcp__mobbin__add_comment", "mcp__mobbin__create_collection", "mcp__mobbin__save_content"]}
}
EOF
# T3 Code's managed policy, which dev can't change either. Idle compaction is off, so T3 doesn't
# summarize idle threads. Locking the provider instances and the MCP servers stops dev from adding one.
# Antigravity's is off unless enabled. T3 doesn't start if an MCP server lacks a field.
# T3 offers a sign-in only when a server's URL is the one the server names as its own, so no URL has a query string.
# PostHog's header makes it serve only its read-only tools, to every provider's agents
# (https://posthog.com/docs/model-context-protocol). In Sentry and Cloudflare nothing here sets a limit: what the
# agents can do there is the permissions chosen at each sign-in (README.md, step 4).
sudo mkdir -p "/Library/Application Support/T3Code"
sudo tee "/Library/Application Support/T3Code/policy.json" >/dev/null <<'EOF'
{
  "limits": {"connect": false, "providers": {"allowedDrivers": ["antigravity", "claudeAgent", "codex"]}, "telemetry": false},
  "organization": "Candix",
  "schemaVersion": 1,
  "settings": {
    "idleCompaction": {"locked": true, "value": "off"},
    "mcpGatewayEnabled": {"locked": true, "value": true},
    "mcpServers": {"locked": true, "value": {
      "cloudflare": {"enabled": true, "transport": {"headers": [], "type": "http", "url": "https://mcp.cloudflare.com/mcp"}},
      "figma-console": {"enabled": true, "transport": {"args": [], "command": "/opt/homebrew/bin/figma-console-mcp", "env": [], "type": "stdio"}},
      "mobbin": {"enabled": true, "transport": {"headers": [], "type": "http", "url": "https://api.mobbin.com/mcp"}},
      "posthog": {"enabled": true, "transport": {"headers": [{"name": "x-posthog-read-only", "value": "true"}], "type": "http", "url": "https://mcp.posthog.com/mcp"}},
      "sentry": {"enabled": true, "transport": {"headers": [], "type": "http", "url": "https://mcp.sentry.dev/mcp"}}
    }},
    "providerInstances": {
      "locked": true,
      "value": {
        "antigravity": {
          "config": {"authMethod": "agent-platform", "gcpLocation": "global", "gcpProject": "candix"},
          "driver": "antigravity",
          "enabled": true,
          "usageAccess": "allowed"
        },
        "claudeAgent": {"driver": "claudeAgent", "usageAccess": "allowed"},
        "codex": {"driver": "codex", "usageAccess": "allowed"}
      }
    }
  }
}
EOF
# Codex's system settings. azure-token gets Codex a token for this Mac mini's own Azure identity. The
# catalog includes Astra and Luna, T3's default for text generation. Codex only recognizes the openai.azure.com
# host as Azure here, so we use it in place of the services.ai.azure.com host Foundry shows.
fetch azure-token "$temporary/azure-token"
sudo install -o root -g wheel -m 755 "$temporary/azure-token" /usr/local/bin/azure-token
sudo mkdir -p /etc/codex
codex debug models --bundled | jq '.models |= map(select(.slug == "gpt-6.3-astra" or .slug == "gpt-6-luna"))' |
  sudo tee /etc/codex/models.json >/dev/null
sudo tee /etc/codex/config.toml >/dev/null <<'EOF'
model_catalog_json = "/etc/codex/models.json"
model_provider = "azure"

[analytics]
enabled = false

[model_providers.azure]
base_url = "https://candix-resource.openai.azure.com/openai/v1"
name = "Azure OpenAI"

[model_providers.azure.auth]
command = "/usr/local/bin/azure-token"
EOF
sudo -u dev -H /bin/bash -s <<'EOF'
set -euo pipefail
cd ~
grep -qs 'brew shellenv' ~/.zprofile || echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
[[ -d ~/.oh-my-zsh ]] ||
  sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
[[ -d ~/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting ]] ||
  git clone -q https://github.com/zsh-users/zsh-syntax-highlighting.git ~/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting
sed -i '' 's/^plugins=(.*)/plugins=(git zsh-syntax-highlighting)/' ~/.zshrc
mkdir -p ~/code
[[ -x ~/.local/bin/claude ]] || curl -fsSL https://claude.ai/install.sh | bash
[[ -x ~/.local/bin/t3 ]] || curl -fsSL https://t3.codes/install.sh | sh
# Match the whole line: oh-my-zsh's .zshrc already mentions .local/bin in a comment
grep -qsxF 'export PATH="$HOME/.local/bin:$PATH"' ~/.zshrc || echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
# Lets dev run docker compose: the docker CLI looks for its plugins in ~/.docker/cli-plugins
mkdir -p ~/.docker/cli-plugins
ln -sf /opt/homebrew/lib/docker/cli-plugins/docker-compose ~/.docker/cli-plugins/docker-compose
# Testcontainers for Node ignores Docker contexts, so DOCKER_HOST gives it Colima's socket. Its
# reaper container bind-mounts the Docker socket, and Docker looks that path up inside Colima's VM,
# so TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE names the VM's socket, /var/run/docker.sock
# (https://node.testcontainers.org/supported-container-runtimes/#colima).
grep -qsxF 'export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"' ~/.zshenv ||
  echo 'export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"' >> ~/.zshenv
grep -qsxF 'export TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=/var/run/docker.sock' ~/.zshenv ||
  echo 'export TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=/var/run/docker.sock' >> ~/.zshenv
EOF

if ! sudo -u dev -H /opt/homebrew/bin/gh auth status >/dev/null 2>&1; then
  echo "GitHub login, with Owen's account (owreed)."
  # The token goes in a file: dev's Keychain is locked over SSH
  sudo -u dev -H /opt/homebrew/bin/gh auth login -h github.com -p https -w -s admin:ssh_signing_key,user:email,workflow --insecure-storage </dev/tty
  sudo -u dev -H /opt/homebrew/bin/gh auth setup-git
fi
sudo -u dev -H /bin/bash -s <<'EOF'
set -euo pipefail
gh=/opt/homebrew/bin/gh
email=$($gh api user/emails -q 'map(select(.primary and .verified))[0].email')
git config --global user.name "$($gh api user -q '.name // .login')"
git config --global user.email "$email"
# Every commit is signed with this Mac mini's own key, so GitHub shows it Verified
if [[ ! -f ~/.ssh/id_ed25519 ]]; then
  ssh-keygen -q -t ed25519 -N "" -C "$email" -f ~/.ssh/id_ed25519
  $gh ssh-key add ~/.ssh/id_ed25519.pub --type signing --title "$(scutil --get ComputerName)"
fi
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519.pub
git config --global commit.gpgsign true
# Claude Code loads the candix plugins in place from this clone (managed-settings.json). It is private, so it is
# cloned after the GitHub login.
[[ -d ~/.candix-skills ]] || $gh repo clone candix-com/skills ~/.candix-skills -- -q --recurse-submodules
# Codex and Antigravity read the skills from the same clone. Codex takes every plugin's through this one link: it
# doesn't see later changes through a link one folder down. Antigravity's file names each plugin's skills folder, by
# full path because T3 Code reads the file too. Keep it in step with enabledPlugins in managed-settings.json.
mkdir -p ~/.agents ~/.gemini/config
ln -sfn ~/.candix-skills/plugins ~/.agents/skills
cat > ~/.gemini/config/skills.json <<'JSON'
{
  "entries": [
    {"path": "/Users/dev/.candix-skills/plugins/cloudflare/skills"},
    {"path": "/Users/dev/.candix-skills/plugins/engineering/skills"},
    {"path": "/Users/dev/.candix-skills/plugins/maintainer/skills"},
    {"path": "/Users/dev/.candix-skills/plugins/reviewers/skills"}
  ]
}
JSON
EOF

# Every 5 minutes, as dev and with nobody logged in, this job resets the candix skills clone to GitHub's main.
# Each new session then loads the latest skills, and an edit or branch left by mistake doesn't last. It fetches by
# URL, not origin, so a changed remote is undone too. clean's second -f removes nested repositories too. Submodules
# are checked out and reset the same way.
daemon com.candix.skills <<'EOF'
"ProgramArguments": ["/bin/sh", "-c", "cd /Users/dev/.candix-skills && /usr/bin/git fetch -q https://github.com/candix-com/skills.git main && /usr/bin/git checkout -q --force --detach FETCH_HEAD && /usr/bin/git clean -qffdx && /usr/bin/git submodule sync -q && /usr/bin/git submodule update -q --init --force --checkout && /usr/bin/git submodule foreach -q '/usr/bin/git clean -qffdx' && echo ok > /usr/local/var/mini-health/skills"],
"StartInterval": 300
EOF

# T3 Code, as dev, from boot, with nobody logged in: t3 service install writes a LaunchAgent, which needs a login.
# Without --host it would listen on every interface, and without --port take the next free one, away from the
# Tailscale route. Interactive keeps launchd from throttling the agents' builds.
daemon com.candix.t3 <<EOF
"KeepAlive": true, "ProcessType": "Interactive",
"ProgramArguments": ["/Users/dev/.local/bin/t3", "serve", "--host", "127.0.0.1", "--port", "$t3_port"]
EOF
# T3 reads its policy only when it starts. It resumes the threads that were running.
sudo launchctl kickstart -k system/com.candix.t3

# Last, because turning on the firewall cuts the internet for a few seconds
step "7/7 Settings"
sudo pmset -a sleep 0 displaysleep 0 autorestart 1
# Ethernet only. Given the port name Wi-Fi, -setairportpower falls back to the only airport interface it finds, so this passes the device, such as en1.
sudo networksetup -setairportpower "$(networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi$/ { getline; print $2 }')" off
# macOS updates restart the Mac, so you install them yourself (README.md, Daily use)
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates -bool false
# System Settings can't turn on Screen Sharing while the firewall blocks all incoming connections
until sudo launchctl print system/com.apple.screensharing >/dev/null 2>&1; do
  sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setblockall off >/dev/null
  echo "Turn on Screen Sharing in the Sharing settings that open."
  open "x-apple.systempreferences:com.apple.Sharing-Settings.extension"
  read -rp "Then press Enter. " </dev/tty
done
# Screen Sharing lets in only this group: the admins, figma, and stats to reach mini-1's dashboard
for user in figma stats; do
  sudo dseditgroup -o edit -a "$user" -t user com.apple.access_screensharing ||
    echo "Couldn't let $user in over Screen Sharing: System Settings > General > Sharing > Screen Sharing (i) > add $user."
done
sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on >/dev/null
sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setblockall on >/dev/null

rm -rf "$temporary"
step "Done. Next:"
echo "1. On your laptop, log the agents in: https://github.com/candix-com/mac-mini-setup#4-your-laptop"
if [[ $number == 1 ]]; then
  echo "2. On your laptop, in Terminal: open vnc://figma@$name"
  echo "   Choose Log in as yourself, skip the setup screens, then follow the steps that open."
  echo "3. Here: plug the screen's USB cable into the power strip, not into the Mac mini."
  echo "   Apple menu > Log Out admin. Log in as stats. If Chrome asks whether to open the dashboard, click Open."
  echo "   Unplug the keyboard and mouse."
else
  echo "2. Here: Apple menu > Log Out admin. Log in as figma, skip the setup screens, then follow the steps that open."
  echo "   Unplug the screen, keyboard and mouse."
fi
