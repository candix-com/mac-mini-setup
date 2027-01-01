# Notes

Five Mac minis run coding agents around the clock. You drive them from your laptop's browser. This repo sets one up from scratch and keeps the reasons.

## Files

- `setup.sh` sets up one Mac mini. It can be run again: it skips what is done and rewrites the settings.
- `policy.json` is the Tailscale policy: who may reach the Mac minis.
- `azure-token` gets Codex a token for the Mac mini's Azure identity.
- `dashboard.html`, `dashboard.sh`, `dashboard-data.sh` and `mini-stats` are the dashboard on mini-1's screen.

## Users

- `admin` installs and updates. It is the only one with sudo.
- `dev` runs the agents. It can't use sudo, nobody knows its password, and it can't log in at the screen. Its programs start at boot, with nobody logged in.
- `figma` stays logged in with Figma open, because Figma only runs in a login session.
- `stats` only shows the dashboard.

## Getting in

- Tailscale is the only way in. The firewall blocks every incoming connection, and the Tailscale policy lets in only the tailnet's owner and the other Mac minis. SSH from the owner works only from a Mac.
- The Mac minis reach each other over SSH, as `dev`, and T3 Code, so agents on one can work on the others. The cost: an agent that goes wrong on one can act on all of them.
- The disk is encrypted with FileVault, so a stolen Mac mini gives nothing. The cost: after a power cut, someone types a password at each Mac mini.
- macOS updates restart the Mac, so you install them yourself.

## Agents

- T3 Code runs on each Mac mini as `dev`. You open it at app.t3.codes, which shows all five. Never open it from a Mac mini: an agent could change the copy its Mac mini serves, and the page holds every Mac mini's login.
- Three providers: Claude, on the Candix Claude account. Codex, on Azure OpenAI, so it spends the Azure credits. Antigravity, on Google Cloud, so it spends the Google credits.
- Each Mac mini has its own Azure and Google identity, `mini-<n>`, so its use shows under its name and one can be cut off alone. The Azure secret expires after a year.
- Codex asks Azure for a model by name, so deploy `gpt-6.3-astra` and `gpt-6-luna` under those exact names. T3 writes titles, branch names and commit messages with `gpt-6-luna`.
- All three providers' agents load the candix skills from `~/.candix-skills`, which is reset to GitHub's `main` every 5 minutes. Work on the skills in another clone. Claude loads them as plugins, Codex through the link `~/.agents/skills` and Antigravity through `~/.gemini/config/skills.json`. Only Claude gets what a plugin holds besides skills: the hook that loads `principles` and the seven reviewer subagents.
- T3 Code gives every agent the same five MCP servers: Cloudflare, Figma, Mobbin, PostHog and Sentry. In Figma, they work in the files open in `figma`'s session, where a plugin has to run. In PostHog they get only the read-only tools. In Sentry and Cloudflare they can do what the sign-in granted, so grant read-only permissions in Cloudflare and leave project management out in Sentry. The connectors of the Claude account are off, so a Mac mini's MCP servers don't depend on which Claude account is signed in.
- Docker runs through Colima, because Docker Desktop needs its user logged in, and `dev` can't be. If Docker stops, its job restarts it within about two minutes. Agents must not start Colima: T3 Code kills what a Claude agent started when its task ends.

## What the agents can and can't do

- They can't change what belongs to `admin`: T3's policy, Claude Code's managed settings, Codex's system settings. Those turn off telemetry and allow only the three providers. One gap: Codex's own settings file outranks the system one, so an agent can still change Codex's settings. Another: the skills clone, Codex's link to it and Antigravity's file belong to `dev`, so an agent can change them, and the 5-minute reset undoes only what it changed in the clone.
- They can read every credential in `dev`'s home: the GitHub token for Owen's account, the Claude login, the Azure secret and the Google key. The Google role allows everything in Vertex AI, not only the models.
- They can't merge their own work: the `main` ruleset (GITHUB.md) requires a pull request someone else approves, and secrets reach only jobs on `main`.

## Rules

- Run `dev`'s commands over `ssh -a dev@`, never with `sudo` from `admin`: an agent could make them ask for admin's password. `setup.sh` still breaks this rule (issue #37).
- There are no backups. The code lives on GitHub.
