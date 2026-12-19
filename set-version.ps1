# Writes the app's name, maker and version into MK-Tweaks.exe, so Windows shows them under
# Properties > Details. The version is read from OptimizeV1.ps1. build.ps1 runs this after set-icon.ps1.
param(
  [string]$Exe    = (Join-Path $PSScriptRoot 'MK-Tweaks.exe'),
  [string]$Script = (Join-Path $PSScriptRoot 'OptimizeV1.ps1')
)
$ErrorActionPreference = 'Stop'
$m = Select-String -LiteralPath $Script -Pattern "^\`$script:AppVersion = '(\d+)\.(\d+)'" | Select-Object -First 1
if (-not $m) { throw 'No AppVersion found in the script' }
$major = [uint32]$m.Matches[0].Groups[1].Value; $minor = [uint32]$m.Matches[0].Groups[2].Value; $text = "$major.$minor.0.0"

if (-not ('PCT.VerRes' -as [type])) {
  Add-Type -Namespace PCT -Name VerRes -MemberDefinition @"
[DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
public static extern IntPtr BeginUpdateResourceW(string f, bool deleteExisting);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool UpdateResourceW(IntPtr h, IntPtr type, IntPtr name, ushort lang, byte[] data, uint len);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool EndUpdateResourceW(IntPtr h, bool discard);
"@
}

# One block of a VS_VERSIONINFO resource: length, value length, type, name, value, children (each 4-byte aligned)
function New-Block([string]$Key, [byte[]]$Value, [int]$ValueLength, [int]$Type, [object[]]$Children) {
  $b = New-Object Collections.Generic.List[byte]
  $b.AddRange([byte[]](0, 0)); $b.AddRange([BitConverter]::GetBytes([uint16]$ValueLength)); $b.AddRange([BitConverter]::GetBytes([uint16]$Type))
  $b.AddRange([Text.Encoding]::Unicode.GetBytes($Key + [char]0))
  while ($b.Count % 4) { $b.Add(0) }
  if ($Value) { $b.AddRange($Value) }
  foreach ($c in $Children) { while ($b.Count % 4) { $b.Add(0) }; $b.AddRange([byte[]]$c) }
  $n = [BitConverter]::GetBytes([uint16]$b.Count); $b[0] = $n[0]; $b[1] = $n[1]
  return , $b.ToArray()
}

$names = [ordered]@{
  CompanyName      = 'MKRabbit11'
  FileDescription  = 'MK Tweaks - Windows gaming tune-up app'
  FileVersion      = $text
  InternalName     = 'MK-Tweaks'
  LegalCopyright   = 'Copyright (c) 2026 MKRabbit11'
  OriginalFilename = 'MK-Tweaks.exe'
  ProductName      = 'MK Tweaks'
  ProductVersion   = $text
  Comments         = 'Source code: https://github.com/MKRabbit11/mk-tweaks'
}
$strings = @(foreach ($k in $names.Keys) { $v = $names[$k] + [char]0; , (New-Block $k ([Text.Encoding]::Unicode.GetBytes($v)) $v.Length 1 @()) })
$table = New-Block '040904B0' $null 0 1 $strings
$sfi = New-Block 'StringFileInfo' $null 0 1 @(, $table)
$var = New-Block 'Translation' ([byte[]](0x09, 0x04, 0xB0, 0x04)) 4 0 @()
$vfi = New-Block 'VarFileInfo' $null 0 1 @(, $var)
$hi = [uint32]($major * 65536 + $minor); $fixed = New-Object Collections.Generic.List[byte]
foreach ($d in [uint32]4277077181, [uint32]65536, $hi, [uint32]0, $hi, [uint32]0, [uint32]63, [uint32]0, [uint32]262148, [uint32]1, [uint32]0, [uint32]0, [uint32]0) { $fixed.AddRange([BitConverter]::GetBytes([uint32]$d)) }
$data = New-Block 'VS_VERSION_INFO' $fixed.ToArray() 52 0 @($sfi, $vfi)

$h = [PCT.VerRes]::BeginUpdateResourceW($Exe, $false)
if ($h -eq [IntPtr]::Zero) { throw "Could not open $Exe for resource update (is it running?)" }
$ok = [PCT.VerRes]::UpdateResourceW($h, [IntPtr]16, [IntPtr]1, [uint16]0x0409, $data, [uint32]$data.Length)
if (-not [PCT.VerRes]::EndUpdateResourceW($h, (-not $ok)) -or -not $ok) { throw 'Could not write the version details' }
if ((Get-Item -LiteralPath $Exe).VersionInfo.FileVersion -ne $text) { throw 'The version details do not read back' }
"version details written: $text"