"""Local PTY regression with a fake Incus client (no daemon or guests)."""
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import tempfile
import time


def expect(fd, needle, timeout=5):
    data = b""
    deadline = time.monotonic() + timeout
    while needle not in data and time.monotonic() < deadline:
        if select.select([fd], [], [], 0.1)[0]:
            data += os.read(fd, 4096)
    assert needle in data, data


def main():
    os.chdir(Path(__file__).resolve().parent.parent)
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        fake = work / "incus"
        fake.write_text("#!/bin/bash\nread -r input\n"
                        "[ \"$input\" = hello ] || exit 1\n"
                        "echo MOCK_SHELL_READY\nexec sleep 300\n")
        fake.chmod(0o700)
        lock = work / "lock"
        pid, fd = pty.fork()
        if pid == 0:
            os.environ["PATH"] = str(work) + ":" + os.environ["PATH"]
            os.environ["MOCK_LOCK"] = str(lock)
            os.execl("/bin/bash", "bash", "-c",
                     'source runtime/lib/lifecycle.sh; exec 9>"$MOCK_LOCK"; '
                     'flock -n 9; lintendo_open_learner_shell ignored')
        reaped = False
        try:
            os.write(fd, b"hello\n")
            expect(fd, b"MOCK_SHELL_READY")
            os.close(fd)
            fd = None
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                child, status = os.waitpid(pid, os.WNOHANG)
                if child:
                    reaped = True
                    assert os.waitstatus_to_exitcode(status) == 129, status
                    break
                time.sleep(0.1)
            assert reaped, "runtime did not exit after PTY hangup"
            with lock.open("a") as handle:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            print("PASS: learner input reaches child; PTY hangup releases operation lock")
        finally:
            if fd is not None:
                os.close(fd)
            # This process group belongs only to the private mock PTY.
            try:
                os.killpg(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            if not reaped:
                os.waitpid(pid, 0)


if __name__ == "__main__":
    main()
