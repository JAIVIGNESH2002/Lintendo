# Authoring scenarios

Lintendo runs trusted local scenarios in disposable, unprivileged Incus system
containers. The host scripts run as the invoking host user (not in the guest).
Only install or run scenarios whose code you have reviewed. Incus access can be
equivalent to root on the host; do not offer this prototype to untrusted users.

## Layout

Choose a lowercase kebab-case ID in the form `category/quest-name`. Create:

```text
scenarios/category/quest-name/
  quest.yaml
  assets/
  guest/setup.sh
  guest/baseline.sh
  guest/inject.sh
  host/baseline.sh
  host/incident-check.sh
  host/verify.sh
```

The current manifest parser supports the repository's deliberately restricted
YAML layout (not arbitrary YAML):

```yaml
id: category/quest-name
name: Your quest title
image: images:debian/13
validation: needs-incus-test
dependencies:
  packages:
    - python3
mission: |
  Describe the symptom, objective and constraints, not the solution.
```

Use `environment: / capabilities: / - nesting` (matching the Docker quest's
indentation) only when nested containers are essential. Do not enable privileged
containers or mount the host's filesystem, sockets, credentials or home folders.
Asset files are copied flat to `/opt/blackmesa/` in the guest.

## Lifecycle contracts

1. Setup installs and configures a healthy application.
2. Guest baseline checks local functionality; host baseline checks the same
   functionality from the host's perspective.
3. Injection introduces the intended failure without disrupting unrelated
   dependencies or making the guest inaccessible.
4. Incident check proves that the specific failure exists, not merely that any
   command fails. A healthy dependency should still work.
5. Verification checks real recovered behavior and preserves mission
   constraints where practical. It must return nonzero before repair.

Use `set -euo pipefail`, time-bounded probes and explicit error handling.
Avoid leaking repairs in learner-facing output. Exit zero only when the
contract is satisfied. Host scripts receive the local-qualified Incus instance reference and IP as positional
arguments and via environment variables; `INCUS_PROJECT` is pinned to the
recorded project. Guest scripts receive the bare instance
name and IP through environment variables. Never read runtime state directly
from a quest. A scenario may use any required asset names.

## Validation

Run `tests/catalog.sh` and the mocked/other static tests first. On a dedicated
Debian 13 lab host with initialized Incus, run:

```sh
LINTENDO_RUN_INCUS_TESTS=1 tests/integration/automated-smoke.sh category/quest-name
```

Add the known repair to the smoke harness, then prove incident verification
fails before the repair, passes afterward, and cleanup works. Independently
attempt the scenario through interactive play; confirm instructions are
sufficient without giving away the cause. Keep `validation: needs-incus-test`
until the real end-to-end validation has passed; document the result in
`docs/VALIDATION.md`.
