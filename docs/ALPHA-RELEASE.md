# V0 OSS alpha release checklist

This is a release candidate workflow, not a release announcement. Keep the
review branch and PR in draft until the blocking gates below are complete.
Do not tag or publish a release before maintainer review.

## Scope

- Local Bash runtime, unprivileged Incus system containers, scenario-owned
  setup/baseline/incident/solution checks.
- Eight quest candidates, one active session per state directory, recoverable
  detach/resume and explicit destruction.
- Windows OpenSSH controller for existing Linux runtimes; no automatic
  repository synchronization, hosted accounts, untrusted scenario execution,
  multi-tenant security boundary or external registry.
- Supported preparation target: dedicated Debian 13 x86_64 host with normal
  Incus access for the learner. Hosted Ubuntu runner results are regression
  evidence, not target-host certification.

## Blocking release gates

- [x] All nine Bash checks and both PowerShell checks passed at runtime
  candidate `a958200`, together with a local PTY hangup regression ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476797116)).
  Recheck for later runtime changes.
- [x] All eight automated Incus quest lifecycles passed at `a958200`
  ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476797079)):
  failure before repair, successful fresh operation after repair and cleanup.
  The PostgreSQL process was verified confined in enforce mode in CI.
- [ ] Test the real `prepare` plan and opt-in application on a fresh disposable
  Debian 13 x86_64 machine. Verify a second execution does not overwrite
  existing daemon configuration.
- [x] Hosted audit: all eight effective Incus configurations and init
  AppArmor enforcement, both Docker configurations and actual inner profiles
  passed before and after repair at test checkpoint `4cb9002`
  ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50485114113)).
- [ ] Repeat effective isolation inspection on the dedicated target host;
  custom default profiles can inherit host devices or unsafe options.
- [ ] From real Windows PowerShell, register a disposable Linux host; check
  actual SSH, readiness, list/describe, interactive play, detach/resume,
  verification, status, destruction.
- [x] Real Linux OpenSSH interruption during preparation, learner shell and
  destroy confirmation, concurrent mutation refusal, retained state and
  explicit cleanup passed at `a958200`
  ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476797079)).
- [x] Real Incus daemon outage/recovery passed at `4cb9002` on a disposable
  runner: unavailable status, mutating operations refuse, exact state retained,
  daemon restored, same repaired quest verifies, explicit destroy succeeds.
  ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50485114113)).
- [ ] Repeat interruption through Windows on target host. Never induce a daemon
  outage on a shared/existing lab machine.
- [ ] Manually play each new/changed candidate from its mission alone (no
  repair script); verify useful symptoms, appropriate difficulty, constraints,
  and no answer leakage. Record results in the validation ledger.
- [ ] Confirm legacy state recovery instructions before updating a machine
  with an existing quest. Do not upgrade an active old session blindly.
- [ ] Review the final diff, licensing/attribution for bundled assets,
  documentation, commands, limitations, and third-party package/image sources.
- [ ] Maintainer approves candidate commit, merges review PR, decides version
  and publishes release notes. Remove validation markers only for tested
  quests with recorded evidence.

## Manual test sequence

On a fresh, dedicated lab host (not a shared or production host):

1. Clone the review branch, inspect `./lintendo prepare`, then opt in to
   `./lintendo prepare --apply` only after approval of its changes.
2. Reconnect the learner user and check the local daemon, storage and network.
3. Run the nine mock suites and
   `LINTENDO_RUN_INCUS_TESTS=1 tests/integration/automated-smoke.sh`.
4. Use the Windows controller against this host. Stop after a failed gate;
   record observed error and the exact commit, OS, Incus version and quest.
5. Destroy test guests and decommission the disposable host.

## Target-host acceptance worksheet

Record the candidate commit, host distribution/version, architecture, Incus
version, storage driver, Windows PowerShell version and OpenSSH version
before testing. Record each result as PASS, FAIL or BLOCKED, with the
command and diagnostic output (redact private host details and credentials).
Use a new disposable Debian 13 VM; do not modify a currently active quest or
existing lab host during preparation testing.

| Test | Expected observation |
| --- | --- |
| Fresh host: `./lintendo prepare` | Plan only; no package installs, group changes, pool or network creation. |
| Approved `./lintendo prepare --apply`, then new SSH login | Incus, wget and flock are available; default local storage/network/profile are usable; learner has Incus access. |
| Inspect the Incus default profile before creating a quest | Only a pooled root disk and intended bridged NIC; no privileged mode, host mounts/sockets, raw LXC overrides, or weakened confinement. Stop and correct the dedicated host configuration before proceeding if needed. |
| Review and repeat preparation | Existing pool, network and profile configuration remain unchanged. Capture `incus storage list`, `incus network list`, and `incus profile show default` before and after. |
| Controller machine add/check/doctor | Connects with the intended SSH identity and verifies the checkout, dependencies, daemon access, storage and network. |
| Controller list/describe | Eight quests visible with candidate markers; mission contains symptoms/constraints, not repair steps. |
| Controller interactive play and exit | Learner receives real guest terminal; explicit `n` at verify retains the quest. `status` reports ready. |
| Controller detached play then resume | Detached command succeeds without allocating a PTY; resume opens the same existing guest, not a new one. |
| Verify before/after manual repair | Uncorrected incident returns failure; repair succeeds with meaningful fresh operation and preserved constraints. |
| Concurrent mutation | While interactive shell is open, a second terminal's play/resume/verify/destroy refuse; status remains readable. |
| Drop Windows SSH during shell or destroy prompt | Wait for the mutation lock to release. Status still reports ready, resume works, and no implicit destruction occurs. |
| Drop Windows SSH once phase is preparing | After the operation settles, partial state is distinguishable; if still preparing, resume/verify refuse and explicit destroy can clean up. |
| Effective quest isolation | Inspect `incus config show local:<instance> --expanded` on the dedicated host; nesting is present only for Docker quests, and the running outer/inner AppArmor profiles are enforced. Confirm only the scenario's guest-local Docker mounts are present. |
| Explicit destroy | Only tracked guest is removed and state cleared; second status reports no active quest. |

Example controller commands (replace host/user/path with the disposable lab's
actual values, using an already trusted host key and SSH identity):

```powershell
.\lintendo.cmd machine add alpha-lab --host "lab.example.invalid" --user "learner" --runtime-path /home/learner/Lintendo
.\lintendo.cmd machine check alpha-lab
.\lintendo.cmd machine doctor alpha-lab
.\lintendo.cmd list --machine alpha-lab
.\lintendo.cmd describe linux/silent-service --machine alpha-lab
.\lintendo.cmd play linux/silent-service --machine alpha-lab
.\lintendo.cmd status --machine alpha-lab
.\lintendo.cmd resume --machine alpha-lab
.\lintendo.cmd verify --machine alpha-lab
.\lintendo.cmd destroy --machine alpha-lab
```

Run the detached variant in a separate clean session:
`.\lintendo.cmd play linux/silent-service --detach --machine alpha-lab`.
Clean up between quests. The automated smoke harness contains repair scripts,
so do not read it before the independent manual learner-experience check.


## Publication notes

Describe the candidate as an experimental local training platform, not
production infrastructure or an environment for hostile learners.
Document supported distributions, known incompatibilities, state location
and manual recovery. Use the validated scenario count, not the number
of manifests, to describe confirmed support.

See [validation evidence](VALIDATION.md), [authoring](SCENARIO-AUTHORING.md)
and [runtime recovery](../runtime/README.md).
