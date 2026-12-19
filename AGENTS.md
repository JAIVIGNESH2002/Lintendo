# Lintendo development contract

- Keep V0 intentionally small: Bash orchestration, Incus system containers,
  scenario-owned lifecycle/behavioral verification, and a PowerShell OpenSSH
  controller. Avoid architectural rewrites or extra services.
- Treat scenario content as trusted local code. Never execute unfamiliar
  contributed scenarios or use privileged guests, host mounts or host sockets.
- Never run host provisioning or integration tests on an existing user machine
  without explicit permission. Use only throwaway lab resources and isolated state.
- Add tests for runtime and controller changes. Run Bash syntax and the local
  mock suites before committing; use actual Incus/Windows labs only when available.
- Track missing environment-specific validation in docs/VALIDATION.md; mark
  new scenarios with validation: needs-incus-test in quest.yaml until tested.
- Keep baseline, incident verification and solution verification independent.
  Check recovery behavior, not simply source text or a running process.
- Work on a review branch; don't merge to master without user review.
- Document assumptions, implementation changes, and remaining test gates.
