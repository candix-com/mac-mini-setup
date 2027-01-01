# Mac mini setup

Step 1 once. Steps 2 to 4 on each Mac mini, mini-1 first. Then [GITHUB.md](GITHUB.md) once per repo the agents work on. How it's built and why: [NOTES.md](NOTES.md).

## 1. Tailscale policy

On your laptop:

1. Open https://login.tailscale.com/admin/acls/file.
2. If you never changed your policy, replace all of it with [policy.json](policy.json). Otherwise, ask Claude to add the `tagOwners`, `postures`, `grants` and `ssh` entries of policy.json to your policy without removing any of yours, and paste the result.
3. Click **Save**.
4. Open https://login.tailscale.com/admin/dns. Under **HTTPS Certificates**, click **Enable HTTPS**.

## 2. macOS

1. Plug in the Ethernet cable, a screen, a keyboard and a mouse, then the power.
2. On the setup screens:
   - Create the account with full name `Admin` and account name `admin`. Save its password in your password manager.
   - Turn FileVault on, with a recovery key. Save the key in your password manager.
   - Skip everything else.

## 3. Run the script

1. Open Terminal: press Cmd-Space, type `Terminal`, press Enter.
2. Paste this and press Enter:
   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/candix-com/mac-mini-setup/main/setup.sh)"
   ```
3. Do what it asks, to the end.

## 4. Your laptop

1. Turn on the Tailscale app, logged in with your account.
2. In Terminal, with the Mac mini's number in place of `<n>`:
   ```bash
   ssh -a dev@mini-<n> '.local/bin/t3 auth pairing create --base-url https://$(/opt/homebrew/bin/tailscale status --json | /usr/bin/jq -r ".CertDomains[0]")'
   ```
   It prints a link that lasts 5 minutes. Open https://app.t3.codes, go to **Settings** → **Environments** → **Add environment** and paste the link. Never open the link itself (NOTES.md).
3. In T3 Code, open a terminal on that Mac mini and log in to Claude: paste `claude auth login` and press Enter. Click the link it prints, approve it in the browser with your Candix Claude account, copy the code the page shows, paste it in the terminal and press Enter.
4. Codex, on the Azure credits. Give the Mac mini its own Azure identity:
   1. Open https://shell.azure.com and log in with your Candix Microsoft account. If it asks, choose **Bash**.
   2. Paste this, with the Mac mini's number in place of `<n>`, and press Enter:
      ```bash
      az ad sp create-for-rbac --name mini-<n> --role "Cognitive Services OpenAI User" --scopes "$(az cognitiveservices account list --query "[?name=='candix-resource'].id" --output tsv)"
      ```
   3. It prints a warning, then a block that starts with `{` and ends with `}`. Copy that block, braces included.
   4. In the T3 Code terminal of step 3, paste this and press Enter:
      ```bash
      mkdir -p ~/.codex && cat > ~/.codex/azure.json
      ```
   5. Paste the block, press Enter, then press Ctrl-D.
5. Antigravity, on the Google credits. Give the Mac mini its own Google identity:
   1. Open https://console.cloud.google.com/iam-admin/serviceaccounts/create?project=candix.
   2. In **Service account name**, type `mini-<n>`, with the Mac mini's number in place of `<n>`. Click **Create and continue**.
   3. Click **Select a role**, type `Agent Platform User`, click the role with exactly that name, then click **Done**.
   4. In the list, click the account you just created. Click the **Keys** tab, then **Add key** → **Create new key** → **JSON** → **Create**. A file downloads.
   5. In the Downloads folder, right-click the downloaded file and choose **Open With** → **TextEdit**. Press Command-A, then Command-C.
   6. In the T3 Code terminal of step 3, paste this and press Enter:
      ```bash
      mkdir -p ~/.config/gcloud && stty -icanon && cat > ~/.config/gcloud/application_default_credentials.json
      ```
   7. Press Command-V. The key appears on the screen. Then press Ctrl-C, not Ctrl-D.
   8. Save the downloaded file in your password manager as `mini-<n>`, then delete it from Downloads.
6. Check it: start three threads on that Mac mini, one with Claude, one with Codex and one with Antigravity, and send each `hi`. Each should answer. If a thread shows a **Sign in** button for Cloudflare, Mobbin, PostHog or Sentry, click it and log in. What you grant on a consent screen is the only limit on what the agents can change there (NOTES.md): on Cloudflare's, grant read-only permissions, and on Sentry's, untick **Manage Projects & Teams** and **Approve Snapshots**.

Then do the other steps the script printed at the end. Next Mac mini: step 2.

## Dashboard

Mini-1 shows up to six machines. The clock is the time of the last sample. A red row needs attention now. Amber marks a warning. Read across the row for all failures, even when the name shows only the most urgent one. A question mark means the check is unavailable.

- **T3 Code** checks the local web server. **Docker** checks for a successful ping through Colima in the last 90 seconds.
- **Figma** checks that the app is running as `figma`. Check the Desktop Bridge separately if an agent can't reach a file. **Skills** checks for a successful sync in the last 15 minutes.
- **CPU** turns amber at 85% and **RAM** at 90%. A busy CPU alone doesn't raise a warning on the machine. **Free disk** turns amber below 20 GB and red below 10 GB.
- **Update lag** shows how long the longest outstanding package upgrade has been visible to the mini. A complete scan with no upgrades shows **0d**. A newly detected upgrade shows **<1d**. The cell turns amber at **30d**. Failed, missing or day-old scans show **Unknown**.

The mini [records when each package first appears](https://github.com/munki/munki/blob/9edc461f1139da2c8bf46cd0d23624e736d8c153/code/client/munkilib/installinfo.py#L184-L236) and [uses the earliest outstanding date](https://github.com/munki/munki/blob/9edc461f1139da2c8bf46cd0d23624e736d8c153/code/client/munkilib/installinfo.py#L87-L117), following Munki. A newer release or partial upgrade leaves the clock running until a successful scan finds the package current or removed. The first scan can underestimate the age of an existing backlog. [Homebrew](https://github.com/Homebrew/brew/blob/c73a9bb7bd5a078c59ec0797ee3017658dee28fa/Library/Homebrew/cmd/outdated.rb#L188-L225) omits release dates and [npm's latest tag](https://docs.npmjs.com/cli/v11/commands/npm-outdated/) can move independently of publication dates.

Every six hours the mini runs `brew outdated --json=v2` and `npm outdated --global --json --ignore-scripts` as `admin`. The checks install nothing. They follow the managers' normal upgrade policies and skip pinned packages. New packages appear automatically. Standalone installers, macOS and tools managed outside these sources need separate checks. To identify pending packages, run `brew outdated` and `npm outdated -g` as `admin` on the mini.

If a mini stops answering, its readings disappear. If the whole dashboard stops receiving samples for 30 seconds, check Tailscale and the `stats` session on mini-1.

To install dashboard changes from `main` on existing minis, run [step 3](#3-run-the-script) again on each mini. This restarts T3. Allow five minutes for the first skills sync. Log out of `stats` on mini-1 and back in to reload the dashboard.

## Daily use

| Do this                                               | How                                                                                                                                                                                                                                                                                                                                               |
| ----------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Update the tools, monthly, on each Mac mini           | `ssh admin@mini-<n> 'PATH=/opt/homebrew/bin:$PATH; brew upgrade; npm update -g --ignore-scripts figma-console-mcp'`, then `ssh -a dev@mini-<n> 'PATH=/opt/homebrew/bin:$PATH colima update; .local/bin/claude update; .local/bin/t3 update'`, then `ssh -t admin@mini-<n> sudo launchctl kickstart -k system/com.candix.t3`, then reconnect Figma |
| Update the tools and rerun setup on every Mac mini    | On your laptop, in Terminal: `./update-all-minis`, or `./update-all-minis 2 4` for only some. It asks for admin's password once, does one Mac mini at a time, restarts T3 on each and stops at the first failure. Then reconnect Figma                                                                                                            |
| Update macOS on a Mac mini                            | `ssh admin@mini-<n>`, `softwareupdate -l`, then `sudo softwareupdate -i 'LABEL' -R --user admin` with the label it showed, then reconnect Figma                                                                                                                                                                                                   |
| Restart a Mac mini                                    | `ssh admin@mini-<n>`, then `sudo fdesetup authrestart`, then reconnect Figma                                                                                                                                                                                                                                                                      |
| Reconnect Figma                                       | On mini-1 after a restart, log in as `stats` first (`open vnc://stats@mini-1`), so the dashboard gets the screen. Then `open vnc://figma@mini-<n>`, and choose **Log in as yourself** if it asks. If `figma` is still logged in, Apple menu → **Log Out figma** and log in again. Follow the steps that open                                      |
| See a Mac mini's screen                               | `open vnc://mini-<n>`, log in as `admin`, choosing **Log in as yourself** if it asks, then Apple menu → **Log Out admin**                                                                                                                                                                                                                         |
| After a power cut                                     | Each Mac mini waits for a FileVault password. mini-1: log in as `stats`, then reconnect Figma. The others: plug in a screen, keyboard and mouse, log in as `figma` and follow the steps that open.                                                                                                                                                |
| Update Tailscale, after a Tailscale security bulletin | At the Mac mini, logged in as `admin`, in Terminal: `brew unpin tailscale && brew upgrade tailscale && sudo brew services restart tailscale && brew pin tailscale`                                                                                                                                                                                |

If `ssh admin@…` shows a Tailscale link, open it and log in.
