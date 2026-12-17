# Notes

What the code doesn't tell you.

- There are three users. `admin` installs and updates. `dev` runs the agents: it can't use sudo, nobody knows its password, and it only logs in over Tailscale SSH. `stats` shows the dashboard.
- Tailscale is the only way in. The firewall blocks every incoming connection, and the Tailscale policy lets in only you, from a Mac.
- What the agents must not change belongs to `admin`: T3's policy, Claude Code's managed settings and Codex's system settings. Codex's own `~/.codex/config.toml` outranks the system one, so an agent can still change Codex's settings.
- The agents can read every credential in `dev`'s home: the `gh` token for Owen's GitHub account, which can change workflow files too, the Claude login, the Azure secret and the Google key. The Google role allows everything in Vertex AI, not only the models. The `main` ruleset (GITHUB.md) is what keeps an agent from merging its own work.
- The Azure secret in `~/.codex/azure.json` expires after a year.
- Run `dev`'s commands over `ssh -a dev@`, never with `sudo` from `admin`: an agent could make them ask for admin's password. setup.sh still breaks this rule (issue #37).
- Open T3 at app.t3.codes, never from a Mac mini: an agent could change the copy its Mac mini serves, and the page holds every Mac mini's login.
- Codex asks Azure for a model by name, so deploy `gpt-6.3-astra` and `gpt-6-luna` under those exact names. T3 writes titles, branch names and commit messages with `gpt-6-luna`.
- `~/.candix-skills` is reset to GitHub's `main` every 5 minutes. Work on the skills in another clone.
- There are no backups. The code lives on GitHub.
