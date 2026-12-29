#Requires -Version 5.1
<#
.SYNOPSIS
  Install Go + XGo for Inflowenger XGo plugins (Windows).

.EXAMPLE
  .\scripts\install.ps1
  .\scripts\install.ps1 -Force -Yes
  irm https://raw.githubusercontent.com/Inflowenger/xgo-plugin-sdk/main/scripts/install.ps1 | iex

.NOTES
  Env: GO_VERSION (default 1.27.5), XGO_VERSION (default 1.8.0)
#>
[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$Yes,
    [string]$GoVersion = $(if ($env:GO_VERSION) { $env:GO_VERSION } else { "1.27.5" }),
    [string]$XgoVersion = $(if ($env:XGO_VERSION) { $env:XGO_VERSION } else { "1.8.0" })
)

$ErrorActionPreference = "Stop"
$MinGoMajor = 1
$MinGoMinor = 27

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "OK  $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "!!  $Message" -ForegroundColor Yellow }
function Die([string]$Message)        { Write-Host "error: $Message" -ForegroundColor Red; exit 1 }

function Confirm-Step([string]$Prompt) {
    if ($Yes -or $env:ASSUME_YES -eq "1") { return $true }
    $ans = Read-Host "$Prompt [y/N]"
    return ($ans -match '^[Yy]$')
}

function Test-Command([string]$Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Get-GoVersionParts {
    if (-not (Test-Command go)) { return $null }
    $raw = (& go env GOVERSION 2>$null)
    if (-not $raw) {
        $line = (& go version 2>$null)
        if ($line -match 'go([0-9]+\.[0-9]+)') { $raw = "go$($Matches[1])" }
    }
    if (-not $raw) { return $null }
    $raw = $raw -replace '^go', ''
    $parts = $raw.Split('.')
    return @{
        Major = [int]$parts[0]
        Minor = [int]$parts[1]
        Raw   = $raw
    }
}

function Test-GoMeetsMin {
    $v = Get-GoVersionParts
    if (-not $v) { return $false }
    if ($v.Major -gt $MinGoMajor) { return $true }
    return ($v.Major -eq $MinGoMajor -and $v.Minor -ge $MinGoMinor)
}

function Get-CpuArch {
    $a = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
    switch -Regex ($a) {
        'x64|amd64' { return 'amd64' }
        'arm64'     { return 'arm64' }
        'x86'       { return '386' }
        default     { Die "unsupported architecture: $a" }
    }
}

function Install-Go {
    if ((Test-GoMeetsMin) -and -not $Force) {
        Write-Ok "Go already installed: $(go version)"
        return
    }

    $arch = Get-CpuArch
    if ($arch -eq '386') { Die "Go 1.27 Windows installer script targets amd64/arm64" }

    if (Test-Command winget) {
        Write-Step "Installing Go via winget"
        if (Confirm-Step "Install GoLang.Go with winget?") {
            & winget install -e --id GoLang.Go --accept-package-agreements --accept-source-agreements
            # Refresh PATH for this session from Machine + User
            $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                        [System.Environment]::GetEnvironmentVariable("Path", "User")
            if (Test-GoMeetsMin) {
                Write-Ok "Go installed: $(go version)"
                return
            }
            Write-Warn "winget finished but go is not on PATH yet — trying MSI fallback"
        }
    }

    $msi = "go${GoVersion}.windows-${arch}.msi"
    $url = "https://go.dev/dl/$msi"
    $dest = Join-Path $env:TEMP $msi
    Write-Step "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing

    if (-not (Confirm-Step "Run Go MSI installer ($msi)?")) {
        Die "aborted Go install"
    }
    Write-Step "Running MSI (quiet)"
    $p = Start-Process msiexec.exe -ArgumentList "/i `"$dest`" /qn /norestart" -Wait -PassThru
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        Die "msiexec failed with exit code $($p.ExitCode)"
    }

    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (-not (Test-Command go)) {
        Die "go not found after MSI install — open a new PowerShell and re-run, or add C:\Program Files\Go\bin to PATH"
    }
    Write-Ok "Go installed: $(go version)"
}

function Install-Xgo {
    if ((Test-Command xgo) -and -not $Force) {
        $ver = (& xgo version 2>$null | Select-Object -First 1)
        Write-Ok "XGo already installed: $ver"
        return
    }

    if (Test-Command winget) {
        Write-Step "Installing XGo via winget (goplus.xgo)"
        if (Confirm-Step "Install goplus.xgo with winget?") {
            & winget install -e --id goplus.xgo --accept-package-agreements --accept-source-agreements
            $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                        [System.Environment]::GetEnvironmentVariable("Path", "User")
            if (Test-Command xgo) {
                Write-Ok "XGo installed: $((& xgo version) | Select-Object -First 1)"
                return
            }
            Write-Warn "winget finished but xgo not on PATH — trying zip fallback"
        }
    }

    $arch = Get-CpuArch
    $zip = "xgo${XgoVersion}.windows-${arch}.zip"
    $url = "https://github.com/goplus/xgo/releases/download/v${XgoVersion}/$zip"
    $tmp = Join-Path $env:TEMP "xgo-install"
    $zipPath = Join-Path $env:TEMP $zip
    $prefix = Join-Path $env:LOCALAPPDATA "xgo"

    Write-Step "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing

    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    New-Item -ItemType Directory -Path $tmp | Out-Null
    Expand-Archive -Path $zipPath -DestinationPath $tmp -Force

    $xgoExe = Get-ChildItem -Path $tmp -Recurse -Filter xgo.exe | Select-Object -First 1
    if (-not $xgoExe) { Die "xgo.exe not found inside $zip" }

    New-Item -ItemType Directory -Path (Join-Path $prefix "bin") -Force | Out-Null
    Copy-Item $xgoExe.FullName (Join-Path $prefix "bin\xgo.exe") -Force
    $gopExe = Join-Path $xgoExe.DirectoryName "gop.exe"
    if (Test-Path $gopExe) {
        Copy-Item $gopExe (Join-Path $prefix "bin\gop.exe") -Force
    }

    $binDir = Join-Path $prefix "bin"
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$binDir*") {
        [System.Environment]::SetEnvironmentVariable("Path", "$userPath;$binDir", "User")
        Write-Ok "Added $binDir to user PATH"
    }
    $env:Path = "$binDir;$env:Path"

    if (-not (Test-Command xgo)) {
        Die "xgo not found after install — open a new PowerShell (PATH refresh)"
    }
    Write-Ok "XGo installed: $((& xgo version) | Select-Object -First 1)"
}

Write-Step "Inflowenger XGo toolchain installer (Windows)"
Write-Step "Go>=$MinGoMajor.$MinGoMinor  XGo~$XgoVersion  arch=$(Get-CpuArch)"

Install-Go
Install-Xgo

Write-Host ""
Write-Ok "Toolchain ready"
Write-Host "  $(go version)"
Write-Host "  $((& xgo version) | Select-Object -First 1)"
Write-Host @"

Next:
  1. Open a new PowerShell so PATH updates apply
  2. Scaffold a plugin:
       .\scripts\new-plugin.ps1 my-plugin
  3. Put PLUGIN_ID / INFRA_CRED / INFRA_URL in .env.inflow
  4. Run:
       cd my-plugin; xgo run .

"@
