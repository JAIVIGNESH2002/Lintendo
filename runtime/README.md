# Runtime

The V0 runtime is a small Bash orchestration layer around Incus system
containers.

Lifecycle:

1. Resolve and validate a local scenario.
2. Create an Incus instance.
3. Install declared packages inside the instance.
4. Copy only scenario assets into the instance.
5. Execute guest lifecycle scripts through `incus exec ... -- bash -s`.
6. Execute host verifiers from the host perspective.
7. Hand the learner an interactive shell.
8. Verify final state on request.
9. Destroy the disposable environment on request.

Scenario lifecycle scripts receive a tiny explicit interface:

- `LINTENDO_INSTANCE_NAME`
- `LINTENDO_INSTANCE_IP`
- `LINTENDO_SCENARIO_DIR`

Host scripts also receive the Incus instance reference and IP as positional arguments.
The host reference is explicitly `local:<name>`, and `INCUS_PROJECT` is pinned
to the recorded project. Guest scripts still receive the bare instance name:

```sh
host/verify.sh "$LINTENDO_INSTANCE_NAME" "$LINTENDO_INSTANCE_IP"
```

Scripts must not read Lintendo's internal state file. Scenario files are trusted
local code; host scripts run under the invoking user. Assets and service names
belong to scenarios, not the runtime.

State is written atomically before instance launch (phase `preparing`), then
updated to `ready` after incident verification. Interrupted initialization
remains distinguishable from ready quests. An unsuccessful deletion retains
state. Mutating operations use a nonblocking `flock` lock per state directory;
status is read-only. `play --detach` skips the interactive shell, and
`resume` opens an existing ready environment. Confirmation prompts accept
the default only after an explicit Enter; EOF is not consent. A detached
initialization failure attempts cleanup by design unless
`LINTENDO_PRESERVE_ON_FAILURE=1` is set. Interactive initialization failure
without confirmation retains its state.

After a disconnect, run `status` in a new session. If a mutating operation
still holds the lock, wait for it to finish and retry; never remove the lock
file to bypass it. A ready environment can be resumed or verified. A
preparing environment cannot be resumed or verified; use explicit
`destroy` after inspecting status. If daemon access or ownership cannot be
confirmed, destruction refuses and state remains for recovery.

## Instance ownership and recovery

New sessions record the Incus project and a random session UUID before launch.
The same UUID is set on the instance as `user.lintendo.session`. All lifecycle
operations target the local Incus daemon and the stored project rather than
a subsequently selected default remote or project. A missing or mismatched
ownership token fails closed, retains state, and blocks verification, shell
entry and destruction. A confirmed absent instance can be cleared through
`destroy`; an unsuccessful daemon query cannot.

State from an older runtime has no ownership proof. `status` reports its
metadata, but `resume`, `verify` and `destroy` decline to operate on it.
Finish/clean up an old session using the original runtime version **after**
independently confirming the machine, project and instance, or have an Incus
administrator inspect it. Once no old quest exists, archive its state file
from the state directory before starting a fresh quest. Never blindly
re-label an existing instance as owned by Lintendo.

This is protection against accidental state reuse, not a security boundary
against a privileged Incus administrator who can change instance metadata
or replace containers concurrently. Keep a state directory on its intended
machine; don't share it between hosts.

The runtime uses the selected Incus project's configured default profile.
Before creating a quest, check that the host administrator's profile has
only the intended pooled root disk and bridged NIC and does not enable
privileged guests, add host mounts/sockets, or override confinement. A
clean CI runner's effective configuration is not proof of safety on a
customized host; the CI audit is not a runtime policy-enforcement boundary.

For development instructions see [scenario authoring](../docs/SCENARIO-AUTHORING.md)
and the [validation ledger](../docs/VALIDATION.md).

