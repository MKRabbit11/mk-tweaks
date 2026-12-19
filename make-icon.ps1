# Draws the PC Tweaker icon (a performance gauge in the app's own accent blue) at every
# size Windows asks for, then packs them into a single multi-size .ico.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$out = Join-Path $PSScriptRoot 'pctweaker.ico'
$sizes = 16,20,24,32,40,48,64,128,256

function New-IconBitmap([int]$S) {
  $bmp = New-Object Drawing.Bitmap($S, $S, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode     = 'AntiAlias'
  $g.InterpolationMode = 'HighQualityBicubic'
  $g.PixelOffsetMode   = 'HighQuality'
  $g.Clear([Drawing.Color]::Transparent)

  $tiny = $S -le 24

  # --- rounded-square body, the same near-black as the app window, lit slightly from the top.
  # Below 32 px there is no room for a body AND a readable dial, so the tiny sizes are the
  # bare gauge on transparency - that is what shows in Explorer lists and the title bar.
  if (-not $tiny) {
    $pad = $S * 0.035
    $r   = [float]($S * 0.235)
    $x0 = [float]$pad; $y0 = [float]$pad; $w = [float]($S - 2*$pad); $h = [float]($S - 2*$pad)
    $body = New-Object Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $body.AddArc($x0,       $y0,       $d, $d, 180, 90)
    $body.AddArc($x0+$w-$d, $y0,       $d, $d, 270, 90)
    $body.AddArc($x0+$w-$d, $y0+$h-$d, $d, $d, 0,   90)
    $body.AddArc($x0,       $y0+$h-$d, $d, $d, 90,  90)
    $body.CloseFigure()
    $rect = New-Object Drawing.RectangleF($x0, $y0, $w, $h)
    $bg = New-Object Drawing.Drawing2D.LinearGradientBrush(
            $rect,
            [Drawing.Color]::FromArgb(255, 38, 43, 58),
            [Drawing.Color]::FromArgb(255, 13, 15, 21),
            [Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $g.FillPath($bg, $body)
    $bp = New-Object Drawing.Pen([Drawing.Color]::FromArgb(255, 58, 66, 86), [float]([Math]::Max(1, $S*0.012)))
    $g.DrawPath($bp, $body); $bp.Dispose()
    $bg.Dispose(); $body.Dispose()
  }

  # --- the gauge: lower-left round to lower-right, needle sitting high in the blue
  $cx = [float]($S * 0.5)
  $cy = [float]($S * $(if ($tiny) { 0.625 } else { 0.605 }))
  $rad = [float]($S * $(if ($tiny) { 0.375 } else { 0.315 }))
  $arcRect = New-Object Drawing.RectangleF(($cx-$rad), ($cy-$rad), ($rad*2), ($rad*2))
  $start = 150.0; $full = 240.0; $value = 176.0   # ~73% of the dial

  # the unfilled part of the dial - dropped on the small sizes, where it only muddies the shape
  if (-not $tiny) {
    $tp = New-Object Drawing.Pen([Drawing.Color]::FromArgb(255, 51, 58, 76), [float]($S * 0.105))
    $tp.StartCap = 'Round'; $tp.EndCap = 'Round'
    $g.DrawArc($tp, $arcRect, $start, $full); $tp.Dispose()
  }

  # the filled part, accent blue running into cyan the way a bar fills up
  $vw = [float]($S * $(if ($tiny) { 0.165 } else { 0.105 }))
  $gb = New-Object Drawing.Drawing2D.LinearGradientBrush(
          (New-Object Drawing.RectangleF(($cx-$rad), ($cy-$rad), ($rad*2), ($rad*2))),
          [Drawing.Color]::FromArgb(255, 0, 132, 255),
          [Drawing.Color]::FromArgb(255, 60, 220, 255),
          45.0)
  $vp = New-Object Drawing.Pen($gb, $vw)
  $vp.StartCap = 'Round'; $vp.EndCap = 'Round'
  $g.DrawArc($vp, $arcRect, $start, $value)
  $vp.Dispose(); $gb.Dispose()

  # --- needle, pointing at the top of the filled range
  $ang = ($start + $value) * [Math]::PI / 180.0
  $nl = [float]($rad * 0.94)
  $nx = [float]($cx + [Math]::Cos($ang) * $nl)
  $ny = [float]($cy + [Math]::Sin($ang) * $nl)
  $np = New-Object Drawing.Pen([Drawing.Color]::FromArgb(255, 234, 238, 247), [float]($S * $(if ($tiny) { 0.135 } else { 0.085 })))
  $np.StartCap = 'Round'; $np.EndCap = 'Round'
  $g.DrawLine($np, $cx, $cy, $nx, $ny); $np.Dispose()

  # hub
  $hr = [float]($S * $(if ($tiny) { 0.105 } else { 0.07 }))
  $hb = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(255, 234, 238, 247))
  $g.FillEllipse($hb, ($cx-$hr), ($cy-$hr), ($hr*2), ($hr*2)); $hb.Dispose()

  $g.Dispose()
  return $bmp
}

# A classic DIB frame: 40-byte header, bottom-up BGRA pixels, then an empty AND mask.
# PNG-compressed frames look right in Explorer but System.Drawing.Icon decodes them as
# garbage, and the tray icon goes through that class - so only 256 is stored as PNG.
function Get-DibBytes([Drawing.Bitmap]$bmp) {
  $S = $bmp.Width
  $rect = New-Object Drawing.Rectangle(0, 0, $S, $S)
  $data = $bmp.LockBits($rect, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $px = New-Object byte[] ($S * $S * 4)
  for ($y = 0; $y -lt $S; $y++) {
    $src = [IntPtr]::Add($data.Scan0, $y * $data.Stride)
    [Runtime.InteropServices.Marshal]::Copy($src, $px, $y * $S * 4, $S * 4)
  }
  $bmp.UnlockBits($data)

  $maskRow = [int][Math]::Ceiling($S / 32.0) * 4
  $ms = New-Object IO.MemoryStream
  $bw = New-Object IO.BinaryWriter($ms)
  $bw.Write([uint32]40); $bw.Write([int32]$S); $bw.Write([int32]($S * 2))
  $bw.Write([uint16]1);  $bw.Write([uint16]32); $bw.Write([uint32]0)
  $bw.Write([uint32]($S * $S * 4)); $bw.Write([int32]0); $bw.Write([int32]0)
  $bw.Write([uint32]0); $bw.Write([uint32]0)
  for ($y = $S - 1; $y -ge 0; $y--) { $bw.Write($px, $y * $S * 4, $S * 4) }   # DIBs run bottom-up
  $bw.Write((New-Object byte[] ($maskRow * $S)))
  $bw.Flush()
  $bytes = $ms.ToArray()
  $bw.Dispose(); $ms.Dispose()
  return ,$bytes
}

# --- render every size
$frames = @()
$bmps = @()
foreach ($s in $sizes) {
  $b = New-IconBitmap $s
  $bmps += $b
  if ($s -ge 256) {
    $ms = New-Object IO.MemoryStream
    $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $frames += ,@($s, $ms.ToArray())
    $ms.Dispose()
  } else {
    $frames += ,@($s, (Get-DibBytes $b))
  }
}

# --- pack: ICONDIR, one ICONDIRENTRY each, then the frames
function Pack-Ico($chosen) {
  $fs = New-Object IO.MemoryStream
  $bw = New-Object IO.BinaryWriter($fs)
  $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$chosen.Count)
  $offset = 6 + 16 * $chosen.Count
  foreach ($f in $chosen) {
    $s = [int]$f[0]; $bytes = [byte[]]$f[1]
    $dim = [byte]$(if ($s -ge 256) { 0 } else { $s })
    $bw.Write($dim); $bw.Write($dim); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$bytes.Length); $bw.Write([uint32]$offset)
    $offset += $bytes.Length
  }
  foreach ($f in $chosen) { $bw.Write([byte[]]$f[1]) }
  $bw.Flush()
  $out = $fs.ToArray()
  $bw.Dispose(); $fs.Dispose()
  return ,$out
}

[IO.File]::WriteAllBytes($out, (Pack-Ico $frames))

# The window and tray icons live inside OptimizeV1.ps1 as base64, because the script runs from
# a copy extracted into ProgramData with no .ico file beside it. A title bar and a tray slot
# never ask for more than 64 px, so the big frames are left out to keep the script small.
$small = @($frames | Where-Object { [int]$_[0] -le 64 })
[IO.File]::WriteAllText(
  (Join-Path $PSScriptRoot 'icon-b64.txt'),
  [Convert]::ToBase64String((Pack-Ico $small)))

# --- a preview sheet so the icon can be eyeballed at real sizes
$sheet = New-Object Drawing.Bitmap(900, 300, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
$sg = [Drawing.Graphics]::FromImage($sheet)
$sg.SmoothingMode = 'AntiAlias'
$sg.Clear([Drawing.Color]::FromArgb(255, 24, 26, 33))
$sg.DrawImage($bmps[$bmps.Count-1], 24, 22, 256, 256)
$f1 = New-Object Drawing.Font('Segoe UI', 9)
$fb = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(255, 150, 157, 175))
$x = 320; $y = 60
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $s = $sizes[$i]
  if ($s -gt 128) { continue }
  $sg.DrawImage($bmps[$i], $x, ($y + (128 - $s)), $s, $s)
  $sg.DrawString("$s", $f1, $fb, ($x + [Math]::Max(0, ($s/2 - 8))), ($y + 136))
  $x += $s + 18
}
$sg.DrawString('PC Tweaker icon - 16 to 256 px', (New-Object Drawing.Font('Segoe UI', 11)),
  (New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(255,230,233,240))), 320, 236)
$f1.Dispose(); $fb.Dispose(); $sg.Dispose()
$sheet.Save((Join-Path $PSScriptRoot 'preview.png'), [Drawing.Imaging.ImageFormat]::Png)
$sheet.Dispose()
foreach ($b in $bmps) { $b.Dispose() }

"ico written: $out  ($((Get-Item $out).Length) bytes, $($frames.Count) sizes)"
