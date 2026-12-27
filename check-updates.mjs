// launchd runs this as the Homebrew owner. Query the managers, never install anything.
import { spawnSync } from 'node:child_process';
import { chmodSync, readFileSync, renameSync, writeFileSync } from 'node:fs';

const now = Math.floor(Date.now() / 1000);
process.chdir(process.argv[2]);

function query(command, args) {
  const { status, stdout, stderr } = spawnSync(command, args, { encoding: 'utf8', timeout: 120000 });
  // npm returns 1 for both pending updates and errors. Only accept actual package results.
  const result = JSON.parse(stdout);
  const pending = command === 'npm' && status === 1 && Object.keys(result).length > 0;
  if ((status !== 0 && !pending) || /falling back to cached version/i.test(stderr)) {
    throw new Error('Update query failed');
  }
  return result;
}

// Like Munki's save_pending_update_times, track each package by name while it remains
// outdated. Neither a newer release nor an incomplete upgrade resets the clock.
const sources = {
  brew() {
    const { formulae, casks } = query('brew', ['outdated', '--json=v2']);
    return Object.entries({ formulae, casks }).flatMap(([kind, items]) => items.filter(p => !p.pinned).map(p => {
      if (!p.name || !p.installed_versions?.length) throw new Error('Incomplete Homebrew data');
      return [kind, p.name];
    }));
  },
  npm() {
    const packages = query('npm', ['outdated', '--global', '--json', '--ignore-scripts']);
    if (!packages || typeof packages !== 'object' || Array.isArray(packages)) throw new Error('Invalid npm data');
    return Object.entries(packages).map(([name, pkg]) => {
      if (!pkg.current || !pkg.wanted) throw new Error('Incomplete npm data');
      return [name];
    });
  },
};

function save(file, data, mode) {
  writeFileSync(file + '.tmp', JSON.stringify(data), { mode: 0o600 });
  chmodSync(file + '.tmp', mode);
  renameSync(file + '.tmp', file);
}

let history = {};
try {
  history = JSON.parse(readFileSync('history.json', 'utf8'));
} catch (error) {
  if (error.code !== 'ENOENT') throw error;
}

let failed = false;
let pendingSince = null;
for (const [name, scan] of Object.entries(sources)) {
  try {
    const entries = scan().map(id => {
      const key = JSON.stringify(id);
      const since = history[name]?.[key] ?? now;
      if (!Number.isSafeInteger(since) || since <= 0 || since > now) throw new Error('Invalid update history');
      return [key, since];
    });
    history[name] = Object.fromEntries(entries);
    for (const since of Object.values(history[name])) {
      if (pendingSince === null || since < pendingSince) pendingSince = since;
    }
  } catch {
    // Keep this source's first-seen dates through failures. Never report a failed scan as clear.
    console.error(`${name} update check failed`);
    failed = true;
  }
}

save('history.json', history, 0o600);
// A complete scan with no pending updates is the only way to report zero lag.
save('summary.json', failed ? { failed } : { failed, pendingSince }, 0o644);
