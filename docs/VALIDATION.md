# Weekend handoff — validation ledger

Baseline: master at `4eb1777` (machine readiness doctor).
This is still a V0 prototype, not a production-ready release. **All eight
quests, effective isolation audits, OpenSSH recovery and real daemon outage
recovery passed hosted integration at test checkpoint `4cb9002` (runtime
unchanged from `a958200`).** The target Debian 13 host and actual Windows
SSH/interactive gates remain open.

Local checks: nine Bash suites pass, including smoke-test state isolation.
Both PowerShell suites passed using PowerShell 7.5.4 on Linux and through
GitHub Actions on Windows. The Linux and Windows check jobs and eight
quest jobs passed again at test checkpoint `4cb9002`. Real Incus integration runs each quest in a
separate Ubuntu 24.04 GitHub-hosted VM with Incus 6.0. All eight quests use Debian 13 guests.
This is not a substitute for provisioning a Debian 13 host or a real Windows
OpenSSH/controller session.

| Area | Evidence / required follow-up |
| --- | --- |
| Lifecycle fail-fast, atomic state, failed cleanup, lock, detach and resume | Bash failure-injection/mocked tests in `tests/lifecycle.sh`, including EOF and explicit detached-failure cleanup. Local PTY regression and hosted OpenSSH recovery passed. Real daemon outage/recovery passed at `4cb9002`; target-host validation remains gated. |
| Instance ownership / fixed project | Mocked stale token, project override, launch collision, access failure and legacy state. Real non-default-project lifecycle passed, including wrong-token refusal and caller-project override. Default project lookup was fixed for Incus 6.0 and passed on all other matrix jobs. |
| Quest catalogue / manifest validation | `tests/catalog.sh`, Bash syntax and Python compilation. |
| Host preparation | Mocked plan/apply, preservation of existing configuration, unsupported OS; **NEEDS-HOST-TEST** on a throwaway Debian 13 VM, never on PHOENIX first. |
| Controller argument validation, remote forwarding, explicit preparation | Mocked SSH tests; **NEEDS-WINDOWS-TEST** on Windows PowerShell + actual SSH connection. |
| Original four quests | All four passed real lifecycle on the final test matrix. Unreachable Database verified a fresh database-backed operation and retained its AppArmor confinement, original database, application and payment record; target-host/interactive tests remain. |
| Scenario preservation constraints | Mocked replacement database, altered code, lost historical record, changed worker image, archive loss and lost confinement rejected. Real solution verification passed for both Docker quests with the stronger checks. Deliberate destructive constraint violations tested only by mocks. |
| Stalled Timer | Real lifecycle and actual guest restart passed, including two fresh refreshes after restart; interactive play remains gated. |
| Misdirected Proxy | Real lifecycle passed (baseline, injected HTTP 502, repair, fresh verification, cleanup); interactive play remains gated. |
| Read-Only Reports | Real lifecycle passed (nested Docker, reproduced read-only incident, fresh report, archive retained, cleanup); original-image-ID check passed on the final matrix; interactive play remains gated. |
| Unresolved Service | Real lifecycle passed (name lookup, direct dependency, injected HTTP 503, repair, fresh verification, cleanup); interactive play remains gated. |
| Effective isolation | **PASS in hosted CI**: all eight expanded Incus configurations and actual init profiles, before and after repair; both Docker quests checked expected containers, mounts, privileges, namespaces and enforced profiles. Negative fixture tests reject unsafe inherited settings. **NEEDS-HOST-TEST** for actual target profile/configuration; this is not a runtime enforcement boundary. |
| Actual daemon outage | **PASS in hosted CI**: stop Incus and active socket units, verify/resume/destroy fail, status shows unavailable, exact state retained, restore same owned instance, verify repaired service and destroy. Never run this harness on an existing machine. |
| CI | Linux and Windows checks passed; automated disposable Incus matrix **8/8** plus SSH and daemon recovery passed at `4cb9002`. |
| Interactive smoke scripts | Explicit opt-in, independent temporary state, failed cleanup retains recovery state. Mock regression suite `tests/smoke-safety.sh`; **NEEDS-WINDOWS-TEST** for interactive use. |

## Recorded CI evidence

- [First Incus matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50449322969):
  runner preparation exposed unsupported CSV column flags in Incus 6.0. Fixed
  in the runner, Linux preparation and Windows doctor.
- [Second Incus matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50449571806):
  seven quests completed full lifecycle, one failed during PostgreSQL startup.
  The smoke harness independently checks failed verification before repair,
  successful verification afterward and absence of the destroyed instance.
- [Third Incus matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50449910155):
  seven quests passed again, including timer persistence after guest restart.
  Unreachable Database failed at initialization: PostgreSQL could not create
  its Unix-domain socket in `/run/postgresql` (permission denied). Container
  logs are captured before cleanup; the failure is a test gate, not an
  accepted incident. This resembles a [reported nested AppArmor issue](https://github.com/docker-library/postgres/discussions/1375),
  now confirmed by the fourth run below.
- [Fourth Incus matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50450271669):
  7/8 again; the kernel audit directly confirmed `docker-default` in the nested
  Incus AppArmor namespace denies Unix stream socket creation (protocol
  match failure). This is not a PostgreSQL directory permission problem.
- [Ubuntu guest compatibility experiment](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50450686310):
  Docker 29.1.3/runc 1.3.4 failed earlier, while reopening a namespaced sysctl
  file. Reverted the guest back to Debian 13. The Debian Docker 26.1.5
  profile generator lacks an explicit ABI declaration; current upstream
  Moby uses `abi/3.0` when available. The new scenario-specific PostgreSQL
  profile is derived from Docker 26.1.5 default policy (same deny rules,
  explicitly named and ABI-pinned). It is loaded solely inside the quest
  guest and verified in enforce mode (successful final matrix below). Do not use privileged nested Docker,
  unconfined AppArmor profiles or disable host confinement to pass this test.
- [Ownership and constraints matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50451220251):
  the Silent Service job created a separate Incus project, rejected a bogus
  ownership token, verified with a changed caller project and destroyed only
  its tracked guest. Other jobs exposed that Incus 6.0 lacks `project get-current`;
  project discovery now uses the CSV project list's current-project marker.
- [All-eight-quest Incus matrix](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50451422960):
  **8/8 passed** at `5238456` on separate Ubuntu 24.04 hosted VMs running Incus
  6.0 with Debian 13 guests. The database job logged preserved original DB
  and payment record, preserved supplied code/image, enforced PostgreSQL
  AppArmor and a successful fresh database-backed operation; rejected the
  uncorrected incident and removed the test instance. Reports verified the
  original image ID and archive. Silent Service again denied wrong-token
  cleanup and honored its saved non-default project; the timer again passed
  after reboot.
- [Linux and Windows checks at 5238456](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50451422953):
  both jobs passed, including the consolidated Bash constraint tests and
  mocked Windows doctor commands targeting local Incus.
- [Linux and Windows checks at 80164a4](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476324214):
  both jobs passed after the EOF confirmation fix.
- [Updated Incus matrix at 80164a4](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476324206):
  **8/8 quest jobs passed** again. The separate OpenSSH disconnection
  job passed real PTY play, concurrent mutation refusal, exit without
  verification, and disconnect at the destroy prompt; it then failed because
  disconnect inside the learner shell left the operation lock held over 60s.
  Initialization interruption was not reached. The next runtime candidate
  explicitly supervises the local Incus client on SSH hangup.
- [SSH hangup fix at a958200](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476797079):
  all eight quest jobs passed again; real loopback OpenSSH with a disposable
  Incus daemon passed four cases:
  interactive play/exit without verification and concurrent mutation refusal;
  disconnect at the destroy confirmation retaining the repaired guest;
  abrupt learner-shell disconnect releasing the lock, permitting verify and
  explicit destroy; and interrupted preparation retaining `preparing`
  state, refusing resume/verify and allowing explicit cleanup. The last
  case uses a bounded test-only package-install barrier after real guest
  launch. This is Linux OpenSSH, not the Windows controller or a Debian host
  certification. All nine Bash suites, the local PTY regression and both
  PowerShell suites also passed ([CI](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50476797116)).
- [Real daemon recovery and effective isolation at 4cb9002](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50485114113):
  **9/9 jobs passed** (eight quest lifecycles and combined SSH/daemon recovery).
  Both phases of each quest audit actual expanded Incus config/devices and
  the init process's host-visible AppArmor label. Both Docker quests passed
  nested container privilege, storage, namespace and actual AppArmor profile
  checks before and after repair. No host socket mounts were present; report
  bind storage is inside the guest and PostgreSQL uses its named guest volume.
  On the recovery runner the daemon was stopped for real, state retained
  byte-for-byte, and the same repaired quest verified after daemon recovery
  and was explicitly destroyed. Linux/Windows checks, PTY regression and
  negative isolation fixtures passed ([CI](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50485114129)).
- [Earlier Linux and Windows CI](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50449571748):
  all jobs passed on `70de6a8` and [again on `cdbaf8e`](https://github.com/JAIVIGNESH2002/Lintendo/actions/runs/50449910162).

The database quest and four newly authored quests retain
`needs-incus-test` because hosted automation is not the same as manual
play or target-host validation. No markers have been silently cleared.
See [alpha release checklist](ALPHA-RELEASE.md) for remaining gates.

The integration jobs are limited to the review branch (or manual dispatch),
only run on disposable GitHub-hosted Ubuntu VMs, and do not access PHOENIX or
Akamai Lab. Do not run the runner-preparation script on a personal host.

## First real lab session

1. Review this branch and run the Linux and Windows mocked suites.
2. On a disposable Debian 13 x86_64 VM, clone the branch; run
   `./lintendo prepare` and review its proposed changes. Only then consider
   `./lintendo prepare --apply`. Confirm existing configured machines are
   unchanged; if Incus is already installed but not initialized, initialize it
   manually. Reconnect after any group change; run the controller doctor.
3. In the lab, run `LINTENDO_RUN_INCUS_TESTS=1 tests/integration/automated-smoke.sh`.
   It creates a separate state directory and tears down only its tracked guest.
4. Repeat interactive play on Windows with `--machine`, exit without verifying,
   resume, verify after fixing, then destroy. Exercise SSH disconnection during
   preparation, ensure `status` reports phase, and retry cleanup.
5. Confirm original application constraints and each new quest's incident,
   baseline and verification on the target host. The timer restart passed
   in hosted CI; repeat on the target host. Confirm the database compatibility profile is enforced on the
   target host without weakening isolation.
6. Remove each new scenario's validation marker only after recording actual
   Incus results and completing the remaining interactive play checks. Until then
   the marker indicates the scenario is still a candidate, even if CI passed.

The preparation command explicitly requires Debian 13 x86_64 and an existing
checkout. It installs missing dependencies and adds the current user to
`incus-admin` only in apply mode; group membership is root-equivalent. Existing
Incus configurations are not reinitialized. For initialization details see the
[Incus initialization reference](https://linuxcontainers.org/incus/docs/main/howto/initialize/).

Not in scope: hosted environments, accounts, quest publication/registry, multiple
parallel quests per runtime, automatic sync/upgrades of remote checkouts, and
additional backends. Those should be separate design decisions.
