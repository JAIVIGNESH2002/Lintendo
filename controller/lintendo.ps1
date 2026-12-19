$ErrorActionPreference = "Stop"
Set-PSDebug -Off

function Usage {
  @"
Usage:
  lintendo machine add <name> [--host <host>] [--user <user>] [--port <port>] [--identity <path>] [--runtime-path <path>]
  lintendo machine list
  lintendo machine remove <name>
  lintendo machine check <name>
  lintendo machine doctor <name>
  lintendo machine prepare <name> [--apply] (alias: machine setup)

  lintendo list --machine <name>
  lintendo describe <quest> --machine <name>
  lintendo play <quest> [--verbose] [--detach] --machine <name>
  lintendo resume --machine <name>
  lintendo status --machine <name>
  lintendo verify --machine <name>
  lintendo destroy --machine <name>

Remote Play V0 uses OpenSSH and an existing Lintendo runtime on the remote Linux machine.
"@
}

function Config-Dir {
  if ($env:LINTENDO_CONTROLLER_HOME) {
    return $env:LINTENDO_CONTROLLER_HOME
  }
  return Join-Path $env:APPDATA "Lintendo"
}

function Config-Path {
  return Join-Path (Config-Dir) "machines.json"
}

function Load-Config {
  $path = Config-Path
  if (!(Test-Path $path)) {
    return [ordered]@{ machines = @{} }
  }
  $raw = Get-Content -Raw $path
  if ([string]::IsNullOrWhiteSpace($raw)) {
    return [ordered]@{ machines = @{} }
  }
  $data = $raw | ConvertFrom-Json
  $machines = @{}
  if ($data.machines) {
    $data.machines.PSObject.Properties | ForEach-Object {
      $machines[$_.Name] = $_.Value
    }
  }
  return [ordered]@{ machines = $machines }
}

function Save-Config($config) {
  $dir = Config-Dir
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $out = [ordered]@{ machines = [ordered]@{} }
  foreach ($key in ($config.machines.Keys | Sort-Object)) {
    $out.machines[$key] = $config.machines[$key]
  }
  $out | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 (Config-Path)
}

function Require-Name($name) {
  if ([string]::IsNullOrWhiteSpace($name) -or $name -match '[^A-Za-z0-9_.-]') {
    throw "Invalid machine name: $name"
  }
}

function Parse-Options($argv, $start, $allowed) {
  $options = @{}
  $positionals = @()
  $i = $start
  $names = @{
    "--host" = "host"; "--user" = "user"; "--port" = "port"
    "--identity" = "identity"; "--runtime-path" = "runtime_path"; "--machine" = "machine"
  }
  while ($i -lt $argv.Count) {
    $arg = $argv[$i]
    if ($arg -in $allowed) {
      $key = $names[$arg]
      if ($options.ContainsKey($key)) { throw "Duplicate option: $arg" }
      $i++
      if ($i -ge $argv.Count -or [string]::IsNullOrWhiteSpace($argv[$i]) -or $argv[$i].StartsWith("--")) {
        throw "Missing value for $arg"
      }
      $options[$key] = $argv[$i]
    } else {
      $positionals += $arg
    }
    $i++
  }
  return @{ options = $options; positionals = $positionals }
}

function Validate-Machine($machine) {
  # A target beginning with '-' can otherwise be interpreted as an SSH option.
  if ($machine.host -notmatch '^[A-Za-z0-9][A-Za-z0-9_.:-]*$' -and
      $machine.host -notmatch '^\[[0-9A-Fa-f:]+\]$') { throw "Invalid SSH host" }
  if ($machine.user -and $machine.user -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*$') { throw "Invalid SSH user" }
  if ($machine.port -and ($machine.port -notmatch '^\d+$' -or
      [int64]$machine.port -lt 1 -or [int64]$machine.port -gt 65535)) { throw "Invalid SSH port" }
}

function Get-Machine($name) {
  Require-Name $name
  $config = Load-Config
  if (!$config.machines.ContainsKey($name)) {
    throw "Unknown machine: $name"
  }
  return $config.machines[$name]
}

function Ssh-Args($machine, [bool]$tty) {
  Validate-Machine $machine
  $sshArgs = @("-o", "ConnectTimeout=10")
  if ($tty) { $sshArgs += "-t" }
  if ($machine.port) {
    $sshArgs += @("-p", [string]$machine.port)
  }
  if ($machine.identity) {
    $sshArgs += @("-i", [string]$machine.identity)
  }
  $target = [string]$machine.host
  if ($machine.user) {
    $target = "$($machine.user)@$target"
  }
  $sshArgs += @("--", $target)
  return $sshArgs
}

function Shell-Quote($value) {
  return "'" + ([string]$value).Replace("'", "'\''") + "'"
}

function Remote-Lintendo-Command($machine, $runtimeArgs) {
  $joinedArgs = ($runtimeArgs | ForEach-Object { Shell-Quote $_ }) -join " "
  if ($machine.runtime_path) {
    $path = Shell-Quote $machine.runtime_path
    return "cd -- $path && ./lintendo $joinedArgs"
  }
  return "lintendo $joinedArgs"
}

function Ssh-Executable {
  if ($env:LINTENDO_SSH) {
    return $env:LINTENDO_SSH
  }
  return "ssh"
}

function Invoke-Ssh($machine, $remoteCommand, [bool]$tty) {
  $sshArgs = Ssh-Args $machine $tty
  $sshArgs += $remoteCommand
  $sshExe = Ssh-Executable
  & $sshExe @sshArgs
}

function Ok-Mark {
  return [string][char]0x2713
}

function Fail-Mark {
  return [string][char]0x2717
}

function Invoke-Ssh-Capture($machine, $remoteCommand, [bool]$tty) {
  $sshArgs = Ssh-Args $machine $tty
  $sshArgs += $remoteCommand
  $sshExe = Ssh-Executable
  # Windows PowerShell can turn native stderr into error records when
  # redirecting it. Capture it as diagnostics while preserving exit status.
  Get-Command $sshExe -ErrorAction Stop | Out-Null
  $ErrorActionPreference = "Continue"
  $PSNativeCommandUseErrorActionPreference = $false
  $output = & $sshExe @sshArgs 2>&1
  return [pscustomobject]@{
    code = $LASTEXITCODE
    output = @($output | ForEach-Object { [string]$_ })
  }
}

function Machine-Add($argv) {
  if ($argv.Count -lt 1) { throw "machine add requires a name" }
  $name = $argv[0]
  Require-Name $name
  $parsed = Parse-Options $argv 1 @("--host", "--user", "--port", "--identity", "--runtime-path")
  if ($parsed.positionals.Count) { throw "Unexpected machine add arguments: $($parsed.positionals -join ' ')" }
  $options = $parsed.options
  $machine = [ordered]@{
    name = $name
    host = $(if ($options.host) { $options.host } else { $name })
  }
  if ($options.user) { $machine.user = $options.user }
  if ($options.port) { $machine.port = $options.port }
  if ($options.identity) { $machine.identity = $options.identity }
  if ($options.runtime_path) { $machine.runtime_path = $options.runtime_path }

  Validate-Machine $machine
  $config = Load-Config
  $config.machines[$name] = [pscustomobject]$machine
  Save-Config $config
  Write-Host "Machine added: $name"
}

function Machine-List {
  $config = Load-Config
  foreach ($name in ($config.machines.Keys | Sort-Object)) {
    $machine = $config.machines[$name]
    $runtime = if ($machine.runtime_path) { $machine.runtime_path } else { "(PATH)" }
    Write-Host "$name`t$($machine.host)`t$runtime"
  }
}

function Machine-Remove($argv) {
  if ($argv.Count -ne 1) { throw "machine remove requires a name" }
  $name = $argv[0]
  Require-Name $name
  $config = Load-Config
  if (!$config.machines.ContainsKey($name)) {
    throw "Unknown machine: $name"
  }
  $config.machines.Remove($name)
  Save-Config $config
  Write-Host "Machine removed: $name"
}

function Machine-Check($argv) {
  if ($argv.Count -ne 1) { throw "machine check requires a name" }
  $machine = Get-Machine $argv[0]

  Invoke-Ssh $machine "true" $false
  $code = $LASTEXITCODE
  if ($code -ne 0) { throw "Cannot connect to $($machine.name) over SSH" }
  Write-Host ("{0} SSH connection works" -f (Ok-Mark))

  Invoke-Ssh $machine 'uname -s | grep -qx Linux' $false
  $code = $LASTEXITCODE
  if ($code -ne 0) { throw "Connected to $($machine.name), but remote OS is not Linux" }
  Write-Host ("{0} Remote OS is Linux" -f (Ok-Mark))

  if ($machine.runtime_path) {
    $runtimeCheck = "test -x $(Shell-Quote $machine.runtime_path)/lintendo"
  } else {
    $runtimeCheck = 'command -v lintendo >/dev/null 2>&1'
  }
  Invoke-Ssh $machine $runtimeCheck $false
  $code = $LASTEXITCODE
  if ($code -ne 0) { throw "Connected to $($machine.name), but Lintendo runtime was not found" }
  Write-Host ("{0} Lintendo runtime exists/reachable" -f (Ok-Mark))

  Invoke-Ssh $machine 'command -v incus >/dev/null 2>&1 && incus list local: --format csv >/dev/null' $false
  $code = $LASTEXITCODE
  if ($code -ne 0) { throw "Connected to $($machine.name), but Incus is not usable by this user" }
  Write-Host ("{0} Incus is usable by remote user" -f (Ok-Mark))
}

function Doctor-Ok($message) {
  Write-Host ("  {0} {1}" -f (Ok-Mark), $message)
}

function Doctor-Fail($message, $hint = $null) {
  Write-Host ("  {0} {1}" -f (Fail-Mark), $message)
  if ($hint) {
    Write-Host "    Hint: $hint"
  }
  return $false
}

function Doctor-Skip($message) {
  Write-Host "  - $message"
}

function Test-Remote($machine, $command) {
  $result = Invoke-Ssh-Capture $machine $command $false
  return ($result.code -eq 0)
}

function Machine-Doctor($argv) {
  if ($argv.Count -ne 1) { throw "machine doctor requires a name" }
  $machine = Get-Machine $argv[0]
  $ready = $true

  Write-Host "Checking $($machine.name)..."
  Write-Host ""
  Write-Host "Connection"

  $ssh = Invoke-Ssh-Capture $machine "true" $false
  if ($ssh.code -ne 0) {
    $ready = Doctor-Fail "SSH connection failed" "Confirm host, port, username, key, and authorized_keys on the remote machine."
    Write-Host ""
    Write-Host ("{0} Machine is not ready for Lintendo" -f (Fail-Mark))
    return 1
  }
  Doctor-Ok "SSH reachable"

  $platform = Invoke-Ssh-Capture $machine "uname -s; uname -m" $false
  $os = if ($platform.output.Count -ge 1) { $platform.output[0].Trim() } else { "" }
  $arch = if ($platform.output.Count -ge 2) { $platform.output[1].Trim() } else { "" }
  if ($platform.code -ne 0 -or $os -ne "Linux") {
    $ready = Doctor-Fail "Remote OS is not Linux" "Lintendo V0 expects a Linux host with Incus."
    Write-Host ""
    Write-Host "Permissions"
    Doctor-Skip "sudo not checked"
    Write-Host ""
    Write-Host "Incus"
    Doctor-Skip "Incus not checked"
    Write-Host ""
    Write-Host "Lintendo"
    Doctor-Skip "Runtime not checked"
    Write-Host ""
    Write-Host ("{0} Machine is not ready for Lintendo" -f (Fail-Mark))
    return 1
  }

  if ($arch -in @("x86_64", "amd64")) {
    Doctor-Ok "Linux x86_64"
  } else {
    $ready = Doctor-Fail "Unsupported architecture: $arch" "This V0 runtime targets Linux x86_64; see the validation ledger for tested hosts."
  }

  Write-Host ""
  Write-Host "Permissions"
  if (& Test-Remote -machine $machine -command "command -v sudo") {
    Doctor-Ok "sudo available"
  } else {
    $ready = Doctor-Fail "sudo not available" "Install/configure sudo manually if you need to prepare this host."
  }

  Write-Host ""
  Write-Host "Incus"
  if (!(& Test-Remote -machine $machine -command "command -v incus")) {
    $ready = Doctor-Fail "Incus not installed" "Install Incus on the remote Linux host."
    Doctor-Skip "Incus user membership not checked"
    Doctor-Skip "Current session access not checked"
    Doctor-Skip "Incus daemon access not checked"
    Doctor-Skip "Incus initialization not checked"
    Doctor-Skip "Storage not checked"
    Doctor-Skip "Networking not checked"
  } else {
    Doctor-Ok "Incus installed"

    $configuredMember = 'id -nG $(id -un) | grep -qw incus-admin'
    if (& Test-Remote -machine $machine -command $configuredMember) {
      Doctor-Ok "user listed in incus-admin"
    } else {
      $ready = Doctor-Fail "user is not listed in incus-admin" "Add the remote user to incus-admin, then start a new login session."
    }

    $effectiveMember = "id -nG | grep -qw incus-admin"
    if (& Test-Remote -machine $machine -command $effectiveMember) {
      Doctor-Ok "current session has incus-admin"
    } else {
      $ready = Doctor-Fail "current session lacks incus-admin" "Log out and reconnect after adding the user to incus-admin."
    }

    $incusAccess = & Test-Remote -machine $machine -command "incus list local: --format csv"
    if ($incusAccess) {
      Doctor-Ok "Incus daemon access (local)"

      if (& Test-Remote -machine $machine -command "incus profile show local:default") {
        Doctor-Ok "Default profile accessible"
      } else {
        $ready = Doctor-Fail "Incus not initialized" "Run Incus initialization manually on the host."
      }

      $storageCheck = "incus storage list local: --format csv | grep -q ."
      if (& Test-Remote -machine $machine -command $storageCheck) {
        Doctor-Ok "Storage available"
      } else {
        $ready = Doctor-Fail "No usable storage pool" "Create or initialize an Incus storage pool."
      }

      $networkCheck = "incus network list local: --format csv | grep -q " + ",bridge,YES,"
      if (& Test-Remote -machine $machine -command $networkCheck) {
        Doctor-Ok "Networking available"
      } else {
        $ready = Doctor-Fail "No usable managed bridge network" "Create or initialize an Incus managed bridge network."
      }
    } else {
      $ready = Doctor-Fail "Current user cannot access Incus daemon" "Do not use sudo for Lintendo runs; fix normal Incus access for this user."
      Doctor-Skip "Incus initialization not checked"
      Doctor-Skip "Storage not checked"
      Doctor-Skip "Networking not checked"
    }
  }

  Write-Host ""
  Write-Host "Lintendo"
  if (& Test-Remote -machine $machine -command 'command -v bash && command -v flock && command -v wget') {
    Doctor-Ok "Host runtime dependencies available"
  } else {
    $ready = Doctor-Fail "Host runtime dependencies missing" "Install bash, util-linux (flock), and wget."
  }
  if ($machine.runtime_path) {
    $runtimeCheck = "test -x $(Shell-Quote $machine.runtime_path)/lintendo"
  } else {
    $runtimeCheck = "command -v lintendo"
  }
  if (& Test-Remote -machine $machine -command $runtimeCheck) {
    Doctor-Ok "Runtime available"
  } else {
    $ready = Doctor-Fail "Runtime not found" "Clone/sync Lintendo to the configured runtime path, or update the machine config."
  }

  Write-Host ""
  if ($ready) {
    Write-Host ("{0} Machine is ready for Lintendo" -f (Ok-Mark))
    return 0
  }

  Write-Host ("{0} Machine is not ready for Lintendo" -f (Fail-Mark))
  return 1
}

function Machine-Prepare($argv) {
  if ($argv.Count -lt 1 -or $argv.Count -gt 2 -or ($argv.Count -eq 2 -and $argv[1] -ne "--apply")) {
    throw "machine prepare requires a name and optional --apply"
  }
  $machine = Get-Machine $argv[0]
  $apply = ($argv.Count -eq 2)
  $runtimeArgs = @("prepare")
  if ($apply) { $runtimeArgs += "--apply" }
  $remoteCommand = Remote-Lintendo-Command $machine $runtimeArgs
  Invoke-Ssh $machine $remoteCommand $apply
  exit $LASTEXITCODE
}

function Remote-Runtime($command, $argv) {
  $parsed = Parse-Options $argv 0 @("--machine")
  $machineName = $parsed.options.machine
  if (!$machineName) {
    throw "Remote Play V0 requires --machine for controller commands on Windows"
  }
  $machine = Get-Machine $machineName
  $runtimeArgs = @($command) + $parsed.positionals
  $remoteCommand = Remote-Lintendo-Command $machine $runtimeArgs
  $needsTty = ($command -eq "resume" -or ($command -eq "play" -and "--detach" -notin $parsed.positionals))
  Invoke-Ssh $machine $remoteCommand $needsTty
  exit $LASTEXITCODE
}

try {
  if ($args.Count -eq 0 -or $args[0] -in @("-h", "--help", "help")) {
    Usage
    exit 0
  }

  switch ($args[0]) {
    "machine" {
      if ($args.Count -lt 2) { throw "machine requires a subcommand" }
      $rest = @($args | Select-Object -Skip 2)
      switch ($args[1]) {
        "add" { Machine-Add $rest }
        "list" { if ($rest.Count) { throw "machine list takes no arguments" }; Machine-List }
        "remove" { Machine-Remove $rest }
        "check" { Machine-Check $rest }
        "doctor" { exit (Machine-Doctor $rest) }
        "prepare" { Machine-Prepare $rest }
        "setup" { Machine-Prepare $rest }
        default { throw "Unknown machine subcommand: $($args[1])" }
      }
    }
    "play" {
      if ($args.Count -lt 2) { throw "play requires a quest id" }
      $quest = $args[1]
      $rest = @($args | Select-Object -Skip 2)
      Remote-Runtime "play" (@($quest) + $rest)
    }
    "list" { Remote-Runtime "list" (@($args | Select-Object -Skip 1)) }
    "describe" { Remote-Runtime "describe" (@($args | Select-Object -Skip 1)) }
    "resume" { Remote-Runtime "resume" (@($args | Select-Object -Skip 1)) }
    "status" { Remote-Runtime "status" (@($args | Select-Object -Skip 1)) }
    "verify" { Remote-Runtime "verify" (@($args | Select-Object -Skip 1)) }
    "destroy" { Remote-Runtime "destroy" (@($args | Select-Object -Skip 1)) }
    default { throw "Unknown command: $($args[0])" }
  }
} catch {
  Write-Error $_.Exception.Message
  exit 1
}
