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
  candidate `5238456` ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50451422953)).
  Recheck for later runtime changes.
- [x] All eight automated Incus quest lifecycles passed at `5238456`
  ([Actions](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50451422960)):
  failure before repair, successful fresh operation after repair and cleanup.
  The PostgreSQL process was verified confined in enforce mode in CI.
- [ ] Test the real `prepare` plan and opt-in application on a fresh disposable
  Debian 13 x86_64 machine. Verify a second execution does not overwrite
  existing daemon configuration.
- [ ] Confirm no quest enables privileged Incus or nested Docker, mounts host
  files/sockets, or weakens host confinement. Confirm the PostgreSQL
  compatibility profile is enforced, if retained.
- [ ] From real Windows PowerShell, register a disposable Linux host; check
  actual SSH, readiness, list/describe, interactive play, detach/resume,
  verification, status, destruction.
- [ ] Interrupt SSH while preparing and while in a shell; ensure partial
  state is recoverable, concurrent operations fail safely, and cleanup
  retains state when ownership or daemon access can't be established.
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

## Publication notes

Describe the candidate as an experimental local training platform, not
production infrastructure or an environment for hostile learners.
Document supported distributions, known incompatibilities, state location
and manual recovery. Use the validated scenario count, not the number
of manifests, to describe confirmed support.

See [validation evidence](VALIDATION.md), [authoring](SCENARIO-AUTHORING.md)
and [runtime recovery](../runtime/README.md).
