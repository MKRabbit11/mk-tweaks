# Builds MK-Tweaks.exe from OptimizeV1.ps1 + main.go. Needs Go (https://go.dev/dl).
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$e=$null; [void][Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\OptimizeV1.ps1",[ref]$null,[ref]$e)
if($e.Count){ $e | % { Write-Host "$($_.Extent.StartLineNumber): $($_.Message)" }; throw 'Script has syntax errors.' }
$env:CGO_ENABLED='0'; $env:GOOS='windows'; $env:GOARCH='amd64'
go build -trimpath -ldflags='-s -w' -o MK-Tweaks.exe .
# Go cannot embed a Windows icon itself, and the build above rewrites the whole file,
# so the icon resource goes in afterwards. icon.ico is produced by make-icon.ps1.
& (Join-Path $PSScriptRoot 'set-icon.ps1')
# Name, maker and version, shown under Properties > Details.
& (Join-Path $PSScriptRoot 'set-version.ps1')
Get-Item MK-Tweaks.exe | Select-Object Name,Length

