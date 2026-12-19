"""Negative fixtures for the read-only CI isolation audit (no Incus access)."""
import copy
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent / "integration"))
from isolation_audit import check_docker, check_incus


def reject(check, value, quest, mutate):
    changed = copy.deepcopy(value)
    mutate(changed)
    try:
        check(changed, quest)
    except ValueError:
        return
    raise AssertionError("unsafe configuration accepted")


def main():
    linux = "linux/silent-service"
    docker = "docker/read-only-reports"
    guest = {
        "type": "container",
        "expanded_config": {"user.lintendo.session": "test"},
        "expanded_devices": {
            "root": {"type": "disk", "path": "/", "pool": "default"},
            "eth0": {"type": "nic", "network": "incusbr0"},
        },
    }
    check_incus(guest, linux)
    for key, value in (("security.privileged", "true"), ("security.nesting", "true"),
                       ("raw.lxc", "unsafe"), ("security.syscalls.intercept.mknod", "true")):
        reject(check_incus, guest, linux, lambda g: g["expanded_config"].update({key: value}))
    reject(check_incus, guest, linux,
           lambda g: g["expanded_devices"].update(
               {"host": {"type": "disk", "source": "/", "path": "/host"}}))
    reject(check_incus, guest, linux,
           lambda g: g["expanded_devices"]["root"].update({"source": "/host"}))
    guest["expanded_config"]["security.nesting"] = "true"
    check_incus(guest, docker)

    worker = {
        "Name": "/report-worker",
        "HostConfig": {"Privileged": False, "SecurityOpt": None, "NetworkMode": "default"},
        "AppArmorProfile": "docker-default",
        "Mounts": [{"Type": "bind", "Source": "/var/lib/blackmesa/reports", "Destination": "/reports"}],
        "State": {"Running": True},
    }
    check_docker([worker], docker)
    for key, value in (("Privileged", True), ("CapAdd", ["SYS_ADMIN"]),
                       ("PidMode", "host"), ("NetworkMode", "host"),
                       ("SecurityOpt", ["seccomp=unconfined"]), ("Devices", [{"PathOnHost": "/dev/kvm"}])):
        reject(check_docker, [worker], docker, lambda c: c[0]["HostConfig"].update({key: value}))
    reject(check_docker, [worker], docker,
           lambda c: c[0].update({"AppArmorProfile": "unconfined"}))
    reject(check_docker, [worker], docker,
           lambda c: c[0]["Mounts"].append(
               {"Type": "bind", "Source": "/var/run/docker.sock", "Destination": "/var/run/docker.sock"}))
    reject(check_docker, [worker], docker, lambda c: c[0]["Mounts"][0].update({"Source": "/"}))
    reject(check_docker, [worker], docker, lambda c: c.append(dict(worker, Name="/other")))
    print("PASS: isolation audit accepts intended configuration and rejects unsafe fixtures")


if __name__ == "__main__":
    main()
