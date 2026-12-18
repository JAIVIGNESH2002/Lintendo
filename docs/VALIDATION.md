# Weekend handoff — validation ledger

Baseline: master at `4eb1777` (machine readiness doctor).
This is still a V0 prototype with eight candidate quests; the branch is not a production-ready release.

Local checks: all seven Bash suites and both PowerShell suites passed using
PowerShell 7.5.4 on Linux. No real Incus, Windows OpenSSH, or fresh host
provisioning was exercised.

| Area | Evidence / required follow-up |
| --- | --- |
| Lifecycle fail-fast, atomic state, failed cleanup, lock, detach and resume | Bash failure-injection/mocked tests in `tests/lifecycle.sh`; **NEEDS-INCUS-TEST** for real interruption, PTY and daemon failure. |
| Quest catalogue / manifest validation | `tests/catalog.sh`, Bash syntax and Python compilation. |
| Host preparation | Mocked plan/apply, preservation of existing configuration, unsupported OS; **NEEDS-HOST-TEST** on a throwaway Debian 13 VM, never on PHOENIX first. |
| Controller argument validation, remote forwarding, explicit preparation | Mocked SSH tests; **NEEDS-WINDOWS-TEST** on Windows PowerShell + actual SSH connection. |
| Original four quests | **NEEDS-INCUS-TEST** regression following runtime changes; previously developed quests remain in catalogue. |
| Stalled Timer | **NEEDS-INCUS-TEST**; visible manifest marker. Verify two new refreshes and reboot persistence. |
| Misdirected Proxy | **NEEDS-INCUS-TEST**; visible manifest marker. Verify specific HTTP 502, repair through port 80 and loopback-only backend. |
| Read-Only Reports | **NEEDS-INCUS-TEST**; visible manifest marker. Verify read-only bind mount incident, original image and data preservation, successful fresh report. |
| Unresolved Service | **NEEDS-INCUS-TEST**; visible manifest marker. Verify name lookup, healthy direct dependency, HTTP 503 before repair and healthy response after. |
| CI | Workflow added; Windows and Linux checks; **NEEDS-CI-RUN** after publishing. |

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
   baseline and verification; test reboot persistence for the timer.
6. Remove each new scenario's validation marker only after recording actual
   Incus results.

The preparation command explicitly requires Debian 13 x86_64 and an existing
checkout. It installs missing dependencies and adds the current user to
`incus-admin` only in apply mode; group membership is root-equivalent. Existing
Incus configurations are not reinitialized. For initialization details see the
[Incus initialization reference](https://linuxcontainers.org/incus/docs/main/howto/initialize/).

Not in scope: hosted environments, accounts, quest publication/registry, multiple
parallel quests per runtime, automatic sync/upgrades of remote checkouts, and
additional backends. Those should be separate design decisions.
