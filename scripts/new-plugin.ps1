#Requires -Version 5.1
<#
.SYNOPSIS
  Scaffold a new Inflowenger XGo plugin inside this repo (easiest path).

.EXAMPLE
  .\scripts\new-plugin.ps1 my-plugin
  .\scripts\new-plugin.ps1 my-plugin -Author "you"
  .\scripts\new-plugin.ps1 my-plugin -Standalone -Module github.com/you/my-plugin

.NOTES
  Default: same module as this repo (like examples/echo).
  Run from repo root: xgo run ./plugins/my-plugin

  -Standalone: own go.mod + go.work entry for a separate module.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Name,

    [Parameter(Position = 1)]
    [string]$OutDir = "",

    [string]$Module = "",
    [string]$Author = $(if ($env:USERNAME) { $env:USERNAME } else { "you" }),
    [switch]$Standalone
)

$ErrorActionPreference = "Stop"

function Die([string]$Message) { Write-Host "error: $Message" -ForegroundColor Red; exit 1 }
function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message) { Write-Host "OK  $Message" -ForegroundColor Green }

if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
    Die "go not found — run .\scripts\install.ps1"
}
if (-not (Get-Command xgo -ErrorAction SilentlyContinue)) {
    Die "xgo not found — run .\scripts\install.ps1"
}

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Template = Join-Path $Root "templates\plugin"
if (-not (Test-Path $Template)) { Die "missing template at $Template" }

if (-not $OutDir) { $OutDir = Join-Path $Root "plugins\$Name" }
if (-not $Module) { $Module = "github.com/example/$Name" }

$IntroName = ($Name.ToUpper() -replace '-', '.' -replace '[^A-Z0-9._]+', '.')
while ($IntroName -match '\.\.') { $IntroName = $IntroName -replace '\.\.+', '.' }
$IntroName = $IntroName.Trim('.')
if (-not $IntroName) { $IntroName = "MY.PLUGIN" }

if (Test-Path $OutDir) { Die "target already exists: $OutDir" }
New-Item -ItemType Directory -Path $OutDir | Out-Null

$main = Get-Content (Join-Path $Template "main.xgo") -Raw
$main = $main.Replace("{{PLUGIN_NAME}}", $IntroName).Replace("{{AUTHOR}}", $Author)
Set-Content -Path (Join-Path $OutDir "main.xgo") -Value $main -NoNewline

Copy-Item (Join-Path $Template "env.inflow.example") (Join-Path $OutDir ".env.inflow.example")
Copy-Item (Join-Path $Template "gitignore") (Join-Path $OutDir ".gitignore")

$envFile = Join-Path $OutDir ".env.inflow"
if (-not (Test-Path $envFile)) {
    Copy-Item (Join-Path $OutDir ".env.inflow.example") $envFile
}

# Relative path from repo root (forward slashes for go / xgo)
$rel = $OutDir
if ($rel.StartsWith($Root, [System.StringComparison]::OrdinalIgnoreCase)) {
    $rel = $OutDir.Substring($Root.Length).TrimStart('\', '/')
}
$rel = $rel -replace '\\', '/'
if (-not $rel) { $rel = "plugins/$Name" }

if ($Standalone) {
    Write-Step "standalone module: $Module"
    Push-Location $OutDir
    try {
        & go mod init $Module | Out-Null

        @"
package main

import (
	_ "github.com/Inflowenger/go-plugin-sdk/sdkv1"
	_ "github.com/inflowenger/xgo-plugin-sdk/xgosdk"
)
"@ | Set-Content -Path "deps.go" -Encoding utf8

        Add-Content -Path "go.mod" -Value @"

require github.com/inflowenger/xgo-plugin-sdk v0.0.0

replace github.com/inflowenger/xgo-plugin-sdk => $($Root -replace '\\','/')
"@

        & go get github.com/Inflowenger/go-plugin-sdk@latest
        & go get github.com/Inflowenger/go-plugin-sdk/sdkv1@latest
        & go get github.com/inflowenger/xgo-plugin-sdk@v0.0.0
    }
    finally {
        Pop-Location
    }

    Push-Location $Root
    try {
        if (-not (Test-Path "go.work")) {
            Write-Step "creating go.work"
            & go work init . $rel
        } else {
            Write-Step "adding $rel to go.work"
            & go work use $rel
        }
    }
    finally {
        Pop-Location
    }

    $runHint = "cd $OutDir; xgo run ."
} else {
    $runHint = "xgo run ./$rel"
}

Write-Host ""
Write-Ok "Plugin scaffolded at $OutDir"
Write-Host @"

  main.xgo              event-style handlers (edit me)
  .env.inflow           fill PLUGIN_ID / INFRA_CRED / INFRA_URL
  .env.inflow.example   template for teammates

Run (from repo root unless -Standalone):
  # edit $OutDir\.env.inflow first
  $runHint

Tips:
  - Every handler must end with job.done / job.doneWithError exactly once
  - p.start() returns immediately — keep select {} at the bottom
  - Forms / middleware / context cmds stay on sdkv1 — import and call through

"@
