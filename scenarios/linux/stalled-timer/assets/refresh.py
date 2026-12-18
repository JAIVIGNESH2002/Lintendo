from pathlib import Path
import os

directory = Path("/var/lib/inventory-refresh")
counter = directory / "count"
value = int(counter.read_text()) if counter.exists() else 0
pending = directory / "count.tmp"
pending.write_text(str(value + 1) + "\n")
os.replace(pending, counter)
