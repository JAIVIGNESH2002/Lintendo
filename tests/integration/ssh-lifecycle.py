"""Exercise real Linux OpenSSH + Incus; invoked only by the CI runner harness."""
import getpass
import os
from pathlib import Path
import select
import shlex
import shutil
import subprocess
import sys
import time

QUEST = "linux/silent-service"
MARKER_COMMAND = "printf '\\n%s%s\\n' LINTENDO_ SHELL_READY"


class Session:
    def __init__(self, command):
        self.proc = subprocess.Popen(
            command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, bufsize=0,
        )
        self.output = b""
        self.pos = 0

    def __enter__(self):
        return self

    def __exit__(self, kind, value, traceback):
        if kind:
            print(self.output[-12000:].decode(errors="replace"), flush=True)
        self.disconnect()
        self.proc.stdin.close()
        self.proc.stdout.close()

    def expect(self, marker, timeout=60):
        needle = marker.encode()
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            found = self.output.find(needle, self.pos)
            if found >= 0:
                self.pos = found + len(needle)
                return
            if select.select([self.proc.stdout], [], [], 0.25)[0]:
                data = os.read(self.proc.stdout.fileno(), 65536)
                if not data:
                    break
                self.output += data
        raise AssertionError(f"PTY did not produce {marker!r}; ssh status {self.proc.poll()}")

    def send(self, command):
        self.proc.stdin.write((command + "\n").encode())
        self.proc.stdin.flush()

    def disconnect(self):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.wait(timeout=10)

    def finish(self):
        # Continue draining the PTY while waiting for the SSH exit code.
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if select.select([self.proc.stdout], [], [], 0.25)[0]:
                data = os.read(self.proc.stdout.fileno(), 65536)
                if not data:
                    assert self.proc.wait(timeout=5) == 0, "interactive SSH failed"
                    return
                self.output += data
        raise AssertionError("interactive SSH did not exit")


def main():
    if (os.environ.get("GITHUB_ACTIONS"), os.environ.get("RUNNER_ENVIRONMENT"),
            os.environ.get("LINTENDO_RUN_INCUS_TESTS")) != ("true", "github-hosted", "1"):
        sys.exit("This test requires a disposable GitHub-hosted runner")
    work = Path(sys.argv[1]).resolve()
    port = sys.argv[2]
    state = work / "state"
    repo = Path(__file__).resolve().parents[2]
    incus = shutil.which("incus")
    assert incus
    ssh = [
        "ssh", "-F", "/dev/null", "-i", str(work / "client"),
        "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes",
        "-o", "StrictHostKeyChecking=yes", "-o", "UserKnownHostsFile=" + str(work / "known_hosts"),
        "-o", "GlobalKnownHostsFile=/dev/null", "-o", "ConnectTimeout=5",
        "-o", "ControlMaster=no", "-p", port,
    ]
    target = getpass.getuser() + "@127.0.0.1"
    prefix = (
        f"cd -- {shlex.quote(str(repo))} && "
        f"export LINTENDO_STATE_DIR={shlex.quote(str(state))} INCUS_PROJECT=default && "
        "unset LINTENDO_PRESERVE_ON_FAILURE && "
    )

    def cmd(args, tty=False, extra=""):
        return [*ssh, "-tt" if tty else "-T", target,
                prefix + extra + "exec " + shlex.join(args)]

    def run(*args, contains=None, success=True):
        result = subprocess.run(cmd(args), stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, timeout=90)
        assert (result.returncode == 0) == success, (args, result.returncode, result.stdout)
        if contains:
            assert contains in result.stdout, (args, result.stdout)
        return result.stdout

    def lock_released():
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            result = subprocess.run(["flock", "-n", str(state / "lock"), "true"])
            if result.returncode == 0:
                return
            time.sleep(0.5)
        subprocess.run(["lslocks", "-o", "PID,COMMAND,PATH"], check=False)
        subprocess.run(["ps", "-eo", "pid,ppid,pgid,sid,tty,stat,comm"], check=False)
        raise AssertionError("operation lock remained held after SSH disconnect")

    def shell_ready(session):
        session.expect("Entering learner shell.", timeout=420)
        session.expect("# ", timeout=30)
        session.send(MARKER_COMMAND)
        session.expect("LINTENDO_SHELL_READY")

    def assert_guest(phase):
        values = dict(line.split("=", 1) for line in (state / "state").read_text().splitlines())
        assert values["phase"] == phase, values
        run("./lintendo", "status", contains="Phase: " + phase)
        marker = run("incus", "config", "get", "local:" + values["instance_name"],
                     "user.lintendo.session").strip()
        assert marker == values["session_id"], "tracked guest not found"
        return values["instance_name"]

    def assert_destroyed(name):
        assert not (state / "state").exists(), "state remains after destroy"
        remaining = run("incus", "list", "local:", name, "--format", "csv", "-c", "n")
        assert name not in remaining.splitlines(), "guest remains after destroy"

    run("incus", "list", "local:", "--format", "csv")
    try:
        with Session(cmd(["./lintendo", "play", QUEST], tty=True)) as session:
            shell_ready(session)
            name = assert_guest("ready")
            for args in (["resume"], ["verify"], ["destroy"], ["play", QUEST, "--detach"]):
                run("./lintendo", *args, contains="another quest operation is running", success=False)
            session.send("exit")
            session.expect("Verify solution? [Y/n]")
            session.send("n")
            session.finish()
        assert_guest("ready")
        print("PASS: real SSH PTY play, concurrent mutation refused, exit without verification", flush=True)

        with Session(cmd(["./lintendo", "resume"], tty=True)) as session:
            shell_ready(session)
            session.send("sed -i 's/127.0.0.1/0.0.0.0/' /opt/blackmesa/status-server.py "
                         "&& systemctl restart blackmesa.service && sleep 1 && " + MARKER_COMMAND)
            session.expect("LINTENDO_SHELL_READY")
            session.send("exit")
            session.expect("Verify solution? [Y/n]")
            session.send("y")
            session.expect("INCIDENT RESOLVED")
            session.expect("Destroy environment? [Y/n]")
            session.disconnect()
        lock_released()
        assert_guest("ready")
        run("./lintendo", "verify", contains="INCIDENT RESOLVED")
        print("PASS: disconnect at destroy confirmation preserves repaired guest", flush=True)

        with Session(cmd(["./lintendo", "resume"], tty=True)) as session:
            shell_ready(session)
            session.disconnect()
        lock_released()
        assert_guest("ready")
        run("./lintendo", "verify", contains="INCIDENT RESOLVED")
        run("./lintendo", "destroy", contains="Destroyed environment")
        assert_destroyed(name)
        print("PASS: abrupt learner-shell disconnect, recovery and explicit destruction", flush=True)

        # Make a deterministic interruption point after actual guest creation.
        # The test-only wrapper intercepts package installation and cannot run
        # indefinitely. Every other Incus call goes to the real local daemon.
        wrappers = work / "bin"
        wrappers.mkdir()
        barrier = work / "package-stage"
        wrapper = wrappers / "incus"
        wrapper.write_text("#!/usr/bin/env bash\n"
                           "if [[ \"$*\" == *'apt-get update'* ]]; then\n"
                           f"  touch {shlex.quote(str(barrier))}\n"
                           "  sleep 15\n  exit 97\nfi\n"
                           f"exec {shlex.quote(incus)} \"$@\"\n")
        wrapper.chmod(0o700)
        extra = f"export PATH={shlex.quote(str(wrappers))}:$PATH; "
        with Session(cmd(["./lintendo", "play", QUEST], tty=True, extra=extra)) as session:
            session.expect("Preparing quest", timeout=420)
            deadline = time.monotonic() + 10
            while not barrier.exists() and time.monotonic() < deadline:
                time.sleep(0.1)
            assert barrier.exists(), "package stage not reached"
            name = assert_guest("preparing")
            run("./lintendo", "destroy", contains="another quest operation is running", success=False)
            session.disconnect()
        lock_released()
        assert_guest("preparing")
        for op in ("resume", "verify"):
            run("./lintendo", op, contains="quest initialization did not finish", success=False)
        run("./lintendo", "destroy", contains="Destroyed environment")
        assert_destroyed(name)
        print("PASS: interrupted initialization retains partial state; explicit cleanup", flush=True)
    finally:
        if (state / "state").exists():
            lock_released()
            run("./lintendo", "destroy", contains="Destroyed environment")


if __name__ == "__main__":
    main()
