# Lintendo

Lintendo is an open-source hands-on challenge platform prototype for Linux,
DevOps, infrastructure, and SRE skills.

This repository currently contains the V0 vertical slice:

- Bash runtime orchestration
- Incus system-container backend only
- Eight scenarios across Linux, Docker and networking; newly authored quests
  and unresolved candidates are marked `needs-incus-test` in the catalogue
- Baseline, incident, and solution verification
- Minimal inspectable local state, detached play and resume

The prototype is intentionally small. It does not implement search, publishing,
accounts, hosted environments, leaderboards, hints, or additional isolation
backends.

## Requirements

V0 is designed to run on a Linux host with Incus initialized.

For a dedicated integration host, provide:

- Debian 13 or compatible Linux host
- `bash`, `flock` (util-linux)
- `incus` CLI configured for the current user
- Internet access from Incus instances
- Ability to launch `images:debian/13`
- Host `wget` for host-perspective HTTP verification

`wget` is isolated to the scenario host verifier scripts so it can later be
replaced by a self-contained verifier.

## Usage

On a **dedicated Debian 13 x86_64 lab machine**, inspect the preparation plan
before opting in to package installation or Incus admin group membership
(root-equivalent access). The runtime must already be cloned. Existing Incus
configuration is left unchanged.

```sh
./lintendo prepare
./lintendo prepare --apply
```

Reconnect after group changes. If an existing daemon needs initialization,
configure it manually. Never run arbitrary/unreviewed scenarios or use a
shared production host for labs.

Local Linux runtime:

```sh
./lintendo list
./lintendo describe linux/silent-service
./lintendo play linux/silent-service
./lintendo play linux/forbidden-config
./lintendo play linux/restless-worker
./lintendo play docker/unreachable-database
./lintendo play docker/read-only-reports
./lintendo play linux/stalled-timer
./lintendo play networking/misdirected-proxy
./lintendo play networking/unresolved-service
./lintendo verify
./lintendo status
./lintendo destroy
```

Only one quest is active per state directory, so destroy the previous quest
before starting another. Use detached play and resume to keep an environment
between sessions:

```sh
./lintendo play linux/silent-service --detach
./lintendo status
./lintendo resume
```

An interrupted initialization remains in phase `preparing`. It cannot be
resumed or verified; use `destroy` to clean up. If deletion fails, state stays
on disk so you can retry; `LINTENDO_PRESERVE_ON_FAILURE=1` preserves failed
instances for diagnostics. In interactive play, a closed input stream or SSH
disconnect does not count as consent to verify or destroy. Explicit Enter
still accepts the displayed default. Detached initialization failures attempt
cleanup unless preservation is requested. A failed learner shell does not
delete the quest.
Mutating commands are serialized by a state lock (including interactive play);
`status` can inspect state during play. The project and ownership marker are
recorded at launch; runtime operations explicitly target that local project.
Legacy state without an ownership marker requires manual inspection before
cleanup; see [runtime recovery](runtime/README.md#instance-ownership-and-recovery).

Use `--verbose` with `play` to show safe lifecycle milestones while still
hiding setup command output:

```sh
./lintendo play linux/silent-service --verbose
```

Remote Play V0 from Windows uses OpenSSH to invoke an existing Linux runtime:

```powershell
.\lintendo.cmd machine add phoenix --runtime-path /home/jv/Lintendo
.\lintendo.cmd machine check phoenix
.\lintendo.cmd machine doctor phoenix
.\lintendo.cmd machine prepare phoenix
.\lintendo.cmd list --machine phoenix
.\lintendo.cmd describe linux/silent-service --machine phoenix
.\lintendo.cmd play linux/silent-service --machine phoenix
.\lintendo.cmd play linux/silent-service --verbose --machine phoenix
.\lintendo.cmd resume --machine phoenix
.\lintendo.cmd status --machine phoenix
.\lintendo.cmd destroy --machine phoenix
```

If `lintendo` is installed on the remote user's `PATH`, `--runtime-path` can be
omitted. Machine configuration is stored locally in:

```text
%APPDATA%\Lintendo\machines.json
```

State is stored at:

```text
${LINTENDO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/lintendo}/state
```

## Tests

Static tests that do not require Incus:

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\static.ps1
powershell -ExecutionPolicy Bypass -File .\tests\controller.ps1
```

Additional Bash tests that do not require Incus:

```sh
tests/play-output.sh
tests/static.sh
tests/capabilities.sh
tests/ip-discovery.sh
tests/lifecycle.sh
tests/catalog.sh
tests/prepare.sh
tests/smoke-safety.sh
tests/constraints.sh
python3 tests/pty-lock.py # optional local Linux PTY regression
python3 tests/isolation-audit.py # read-only checker negative fixtures; no Incus
```

Interactive integration tests require a disposable Linux + Incus host, an interactive terminal and explicit opt-in:

```sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/silent-service-smoke.sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/forbidden-config-smoke.sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/restless-worker-smoke.sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/unreachable-database-smoke.sh
```


Automated full-lifecycle smoke tests (real disposable Incus guests, explicit opt-in):

```sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/automated-smoke.sh
```

These tests use a separate temporary state directory, prove verification fails
before a repair and passes after it, and attempt cleanup on exit. They pull
packages and images. CI additionally uses an isolated loopback OpenSSH
server to exercise a real learner PTY and disconnection recovery; the
runner harness is not for personal or existing lab machines. Hosted CI also
has a daemon outage/recovery test and an effective isolation audit. **Never
run the daemon outage harness on an existing machine.** See [validation status](docs/VALIDATION.md) for test gates
and [scenario authoring](docs/SCENARIO-AUTHORING.md) for the quest contract.
See the [alpha release checklist](docs/ALPHA-RELEASE.md) before publishing.
