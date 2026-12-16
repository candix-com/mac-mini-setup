# Mac mini setup

Step 1 once. Steps 2 to 5 on each Mac mini, mini-1 first. Then [GITHUB.md](GITHUB.md) once per repo the agents work on. Why it's set up this way: [NOTES.md](NOTES.md).

## 1. Tailscale policy

On your laptop:

1. Open https://login.tailscale.com/admin/acls/file.
2. If you never changed your policy, replace all of it with [policy.json](policy.json). Otherwise, ask Claude to add the `groups`, `tagOwners`, `postures`, `grants` and `ssh` entries of policy.json to your policy without removing any of yours, and paste the result.
3. In `group:owner`, replace `you@candix.com` with the email you log in to Tailscale with.
4. Click **Save**.
5. Open https://login.tailscale.com/admin/dns. Under **HTTPS Certificates**, click **Enable HTTPS**.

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
3. Along the way:
   1. Type the Mac mini's number: `1` for the one with the screen, then `2`, `3`, and so on.
   2. Type admin's password.
   3. mini-1 only: type a new password for `stats`, then admin's password. Save stats' password in your password manager. If FileVault then asks for a user name, type `admin`, then the passwords it asks for.
   4. A Tailscale tab opens: log in with your account, click **Connect**.
   5. GitHub: copy the code it shows, press Enter, log in to GitHub as Owen (`owreed`), paste the code, click **Authorize**. If it asks to authenticate Git with your GitHub credentials, answer **Yes**. If no browser opens, open https://github.com/login/device.
   6. If Sharing settings open: turn on **Screen Sharing**, then press Enter in Terminal.
4. When it says **Done**: Apple menu → **Log Out admin**. On every Mac mini but mini-1, unplug the screen, keyboard and mouse.

## 4. Dashboard (mini-1 only)

1. Log in as `stats`. The dashboard opens in Chrome, full screen. If Chrome first asks whether to open it, click **Open**.
2. Plug the screen's USB cable into the power strip, not into the Mac mini.
3. Unplug the keyboard and mouse.

## 5. Your laptop

1. Turn on the Tailscale app, logged in with your account.
2. In Terminal, with the Mac mini's number in place of `<n>`:
   ```bash
   ssh -a dev@mini-<n> '.local/bin/t3 auth pairing create --base-url https://$(/opt/homebrew/bin/tailscale status --json | /usr/bin/jq -r ".CertDomains[0]")'
   ```
   It prints a link that lasts 5 minutes. Open https://app.t3.codes, go to **Settings** → **Environments** → **Add environment** and paste the link. Never open the link itself (NOTES.md).
3. In T3 Code, open a terminal on that Mac mini and log in to Claude twice, first Work, then Personal: `CLAUDE_CONFIG_DIR=~/.claude-work claude auth login`, then `CLAUDE_CONFIG_DIR=~/.claude-personal claude auth login`. Each time click the link, approve it in the browser with that account and paste the code back. With only one account, log in to it both times.
4. In Azure Cloud Shell (https://shell.azure.com), create that Mac mini's identity for Codex:
   ```bash
   az ad sp create-for-rbac --name mini-<n> --role "Cognitive Services OpenAI User" --scopes "$(az cognitiveservices account list --query "[?name=='candix-resource'].id" --output tsv)"
   ```
   In the same T3 Code terminal, run `mkdir -p ~/.codex && cat > ~/.codex/azure.json`, paste what the command printed, press Enter, then Ctrl-D.
5. In the Google Cloud console, in the `candix` project, create a service account named `mini-<n>` with the Agent Platform User role, and a JSON key for it. In the same terminal, save that key for Antigravity: run `mkdir -p ~/.config/gcloud && cat > ~/.config/gcloud/application_default_credentials.json`, paste the contents of the key file, press Enter, then Ctrl-D. Then, in T3 Code's provider settings for that Mac mini, install Antigravity.

Next Mac mini: step 2.

## Daily use

| Do this                                               | How                                                                                                                                                                                                                               |
| ----------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Drive the agents                                      | https://app.t3.codes, which shows every Mac mini. Pick Work, Personal, Codex or Antigravity when you start a thread.                                                                                                              |
| Update the tools, monthly, on each Mac mini           | `ssh admin@mini-<n> /opt/homebrew/bin/brew upgrade`, then `ssh -a dev@mini-<n> 'PATH=/opt/homebrew/bin:$PATH colima update; .local/bin/t3 update'`, then `ssh -t admin@mini-<n> sudo launchctl kickstart -k system/com.candix.t3` |
| Update macOS on a Mac mini                            | `ssh admin@mini-<n>`, `softwareupdate -l`, then `sudo softwareupdate -i 'LABEL' -R --user admin` with the label it showed                                                                                                         |
| Restart a Mac mini                                    | `ssh admin@mini-<n>`, then `sudo fdesetup authrestart`                                                                                                                                                                            |
| See a Mac mini's screen                               | `open vnc://mini-<n>`, log in as `admin`, then Apple menu → **Log Out admin**                                                                                                                                                     |
| After a power cut                                     | Each Mac mini waits for a FileVault password. mini-1: log in as `stats`. The others: plug in a screen and keyboard, log in as `admin`, then Apple menu → **Log Out admin**.                                                       |
| Update Tailscale, after a Tailscale security bulletin | At the Mac mini, logged in as `admin`, in Terminal: `brew unpin tailscale && brew upgrade tailscale && sudo brew services restart tailscale && brew pin tailscale`                                                                |

If `ssh admin@…` shows a Tailscale link, open it and log in.
