"""Read-only audit of actual effective isolation in the disposable CI matrix.

Not a sandbox for hostile code, a production host security scanner, or a
runtime dependency. Strictly checks the eight known scenario configurations.
"""
import json
import os
import re
import subprocess
import sys


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def enabled(config, key):
    return str(config.get(key, "")).lower() in ("true", "yes", "1", "on")


def check_incus(instance, quest):
    require(instance.get("type") == "container", "expected Incus system container")
    config = instance["expanded_config"]
    devices = instance["expanded_devices"]
    require(not enabled(config, "security.privileged"), "privileged Incus guest")
    require(enabled(config, "security.nesting") == quest.startswith("docker/"),
            "unexpected nesting capability")
    # A raw or interception override may weaken isolation. No current
    # scenario needs these settings; inspect expanded (inherited) config.
    require(not any(k.startswith(("raw.", "security.syscalls.")) for k in config),
            "unexpected raw or syscall policy override")
    require(not enabled(config, "security.devlxd.images"), "guest image export enabled")
    require(len(devices) == 2, "unexpected inherited Incus device")
    disks = [d for d in devices.values() if d.get("type") == "disk"]
    nics = [d for d in devices.values() if d.get("type") == "nic"]
    require(len(disks) == 1 and len(nics) == 1, "expected only root disk and NIC")
    root = disks[0]
    require(root.get("path") == "/" and root.get("pool") and not root.get("source"),
            "unexpected source for Incus root disk")
    require(nics[0].get("network") or nics[0].get("nictype") == "bridged",
            "expected managed/bridged guest NIC")


def check_docker(containers, quest):
    # Names and allowed guest-local storage paths are scenario-owned.
    expected = {
        "docker/unreachable-database": {
            "postgres": {("volume", "blackmesa-postgres-data", "/var/lib/postgresql/data")},
            "payments-api": set(),
        },
        "docker/read-only-reports": {
            "report-worker": {("bind", "/var/lib/blackmesa/reports", "/reports")},
        },
    }[quest]
    by_name = {c["Name"].lstrip("/"): c for c in containers}
    require(set(by_name) == set(expected) and len(by_name) == len(containers),
            "unexpected nested Docker container")
    for name, c in by_name.items():
        host = c["HostConfig"]
        require(not host["Privileged"], f"{name}: privileged Docker")
        for key in ("CapAdd", "Devices", "DeviceRequests", "DeviceCgroupRules"):
            require(not host.get(key), f"{name}: unexpected {key}")
        for key in ("NetworkMode", "PidMode", "IpcMode", "UTSMode", "UsernsMode"):
            require(host.get(key) != "host", f"{name}: {key} uses host namespace")
        opts = set(host.get("SecurityOpt") or [])
        profile = "lintendo-postgres" if name == "postgres" else "docker-default"
        require(opts == ({"apparmor=lintendo-postgres"} if name == "postgres" else set()),
                f"{name}: unexpected security override")
        require(c["AppArmorProfile"] == profile, f"{name}: unexpected AppArmor profile")
        mounts = {(m["Type"], m.get("Name") if m["Type"] == "volume" else m.get("Source"),
                   m["Destination"]) for m in c["Mounts"]}
        require(mounts == expected[name] and len(mounts) == len(c["Mounts"]),
                f"{name}: unexpected or missing storage mount")
        require(c["State"]["Running"], f"{name}: not running")


def run(*args):
    return subprocess.check_output(args, text=True, timeout=30)


def main():
    require(os.environ.get("GITHUB_ACTIONS") == "true"
            and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and os.environ.get("LINTENDO_RUN_INCUS_TESTS") == "1",
            "audit of host process confinement requires a disposable CI runner")
    name, quest = sys.argv[1:]
    require(re.fullmatch(r"lintendo-[a-z0-9-]+", name), "invalid instance name")
    instance = "local:" + name
    candidates = json.loads(run("incus", "list", "local:", name, "--format", "json"))
    matches = [c for c in candidates if c["name"] == name]
    require(len(matches) == 1, "expected exactly one tracked Incus instance")
    guest = matches[0]
    check_incus(guest, quest)
    # Inspect actual guest init process from the host, not the namespace-local
    # label which might hide the outer Incus AppArmor layer.
    pid = guest["state"]["pid"]
    require(isinstance(pid, int) and pid > 1, "missing guest init PID")
    label = run("sudo", "cat", f"/proc/{pid}/attr/current").strip()
    require(name in label and "(enforce)" in label, "Incus init not in expected enforced profile")
    print(f"PASS: {quest}: effective Incus devices/config and enforced init AppArmor", flush=True)
    if quest.startswith("docker/"):
        names = run("incus", "exec", instance, "--", "docker", "ps", "-a",
                    "--format", "{{.Names}}").splitlines()
        require(names and all(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]+", n) for n in names),
                "invalid nested container names")
        containers = json.loads(run("incus", "exec", instance, "--", "docker", "inspect", *names))
        check_docker(containers, quest)
        for c in containers:
            name = c["Name"].lstrip("/")
            profile = c["AppArmorProfile"]
            label = run("incus", "exec", instance, "--", "docker", "exec", name,
                        "cat", "/proc/self/attr/current").strip()
            require(re.search(r"(^|//&)" + re.escape(profile) + r" \(enforce\)$", label),
                    f"{name}: AppArmor profile not enforced in actual container")
        print(f"PASS: {quest}: nested Docker privileges, storage, namespaces and AppArmor",
              flush=True)


if __name__ == "__main__":
    main()
