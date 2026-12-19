#!/usr/bin/env bash
set -euo pipefail
# A wrong local name override takes precedence without disrupting guest DNS.
sed -i 's/^127\.0\.0\.1 inventory\.lintendo\.test$/127.0.0.2 inventory.lintendo.test/' /etc/hosts
grep -Fxq '127.0.0.2 inventory.lintendo.test' /etc/hosts
