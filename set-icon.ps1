# Writes icon.ico into MK-Tweaks.exe as a Windows icon resource, so Explorer, the taskbar
# and any shortcut show it. Go cannot embed resources on its own, and `go build` rewrites the
# whole file, so build.ps1 runs this afterwards - never before.
param(
  [string]$Exe  = (Join-Path $PSScriptRoot 'MK-Tweaks.exe'),
  [string]$Icon = (Join-Path $PSScriptRoot 'icon.ico')
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $Exe))  { throw "No exe at $Exe" }
if (-not (Test-Path $Icon)) { throw "No icon at $Icon" }

if (-not ('PCT.Res' -as [type])) {
  Add-Type -Namespace PCT -Name Res -MemberDefinition @'
[DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
public static extern IntPtr BeginUpdateResourceW(string f, bool deleteExisting);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool UpdateResourceW(IntPtr h, IntPtr type, IntPtr name, ushort lang, byte[] data, uint len);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool EndUpdateResourceW(IntPtr h, bool discard);
'@
}

# --- read the .ico and split it back into its frames
$b = [IO.File]::ReadAllBytes($Icon)
if ($b[2] -ne 1 -or $b[3] -ne 0) { throw "$Icon is not an icon file" }
$count = [BitConverter]::ToUInt16($b, 4)
$frames = @()
for ($i = 0; $i -lt $count; $i++) {
  $e = 6 + 16 * $i
  $len = [BitConverter]::ToUInt32($b, $e + 8)
  $off = [BitConverter]::ToUInt32($b, $e + 12)
  $data = New-Object byte[] $len
  [Array]::Copy($b, $off, $data, 0, $len)
  $frames += ,@{ dir = $b[$e..($e+7)]; data = $data }   # first 8 bytes of the entry carry w/h/planes/bits
}

# --- the RT_GROUP_ICON directory: same entries, but each points at a resource id instead of an offset
$ms = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter($ms)
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$count)
for ($i = 0; $i -lt $count; $i++) {
  $bw.Write([byte[]]$frames[$i].dir)
  $bw.Write([uint32]$frames[$i].data.Length)
  $bw.Write([uint16]($i + 1))
}
$bw.Flush(); $group = $ms.ToArray(); $bw.Dispose(); $ms.Dispose()

$RT_ICON = [IntPtr]3; $RT_GROUP_ICON = [IntPtr]14; $LANG = [uint16]0x0409

$h = [PCT.Res]::BeginUpdateResourceW($Exe, $false)
if ($h -eq [IntPtr]::Zero) { throw "Could not open $Exe for resource update (is it running?)" }
try {
  for ($i = 0; $i -lt $count; $i++) {
    $d = [byte[]]$frames[$i].data
    if (-not [PCT.Res]::UpdateResourceW($h, $RT_ICON, [IntPtr]($i + 1), $LANG, $d, [uint32]$d.Length)) {
      throw "UpdateResource failed on icon frame $($i + 1)"
    }
  }
  if (-not [PCT.Res]::UpdateResourceW($h, $RT_GROUP_ICON, [IntPtr]1, $LANG, $group, [uint32]$group.Length)) {
    throw 'UpdateResource failed on the icon group'
  }
} catch {
  [void][PCT.Res]::EndUpdateResourceW($h, $true)   # discard, so a half-written exe never ships
  throw
}
if (-not [PCT.Res]::EndUpdateResourceW($h, $false)) { throw 'EndUpdateResource failed' }

"icon embedded: $count frames into $Exe"

