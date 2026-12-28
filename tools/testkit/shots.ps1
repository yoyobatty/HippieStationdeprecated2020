# Pictures of a DreamSeeker's game window by PrintWindow, one every EveryMs, until StopFile turns up: shots.ps1 <pid> <folder> <everyMs> <stopFile>
# Used by tools/testkit/film_bot.py --gym. shot.ps1 starts a new PowerShell for each picture, about one a second at best, too slow
# for a boss fight. This one stays up and writes frame_NNNNN.png plus times.txt (frame number and Unix ms) in the folder.
param([int]$ClientPid, [string]$Folder, [int]$EveryMs, [string]$StopFile, [int]$MaxFrames = 20000, [switch]$WholeWindow)
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TkShots {
	[StructLayout(LayoutKind.Sequential)]
	public struct RECT { public int l, t, r, b; }
	[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
	[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
	[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
	[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
	[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int how);
}
"@
# With the display scaled (125%), the window's size comes back too small and the right and bottom are cut off. Off by default: film_bot.py's
# crops were measured on the cut picture.
if ($WholeWindow) { [TkShots]::SetProcessDPIAware() | Out-Null }
$p = Get-Process -Id $ClientPid -ErrorAction SilentlyContinue
if (-not $p -or $p.MainWindowHandle -eq 0) { Write-Output "error: no window for pid $ClientPid"; exit 1 }
$h = $p.MainWindowHandle
# A minimized window gives a blank picture. It's shown once without taking the keyboard, as shot.ps1 does.
if ([TkShots]::IsIconic($h)) {
	[TkShots]::ShowWindow($h, 4) | Out-Null
	Start-Sleep -Milliseconds 1500
}
$times = Join-Path $Folder "times.txt"
Set-Content -Path $times -Value $null
$n = 0
$clock = [Diagnostics.Stopwatch]::StartNew()
while (-not (Test-Path $StopFile) -and $n -lt $MaxFrames) {
	$due = $n * $EveryMs
	$wait = $due - $clock.ElapsedMilliseconds
	if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
	$r = New-Object TkShots+RECT
	[TkShots]::GetWindowRect($h, [ref]$r) | Out-Null
	$w = $r.r - $r.l
	$hh = $r.b - $r.t
	if ($w -le 0 -or $hh -le 0) { break }
	$bitmap = New-Object Drawing.Bitmap $w, $hh
	$g = [Drawing.Graphics]::FromImage($bitmap)
	$dc = $g.GetHdc()
	[TkShots]::PrintWindow($h, $dc, 2) | Out-Null
	$g.ReleaseHdc($dc)
	$g.Dispose()
	$bitmap.Save((Join-Path $Folder ("frame_{0:D5}.png" -f $n)), [Drawing.Imaging.ImageFormat]::Png)
	$bitmap.Dispose()
	Add-Content -Path $times -Value ("{0} {1}" -f $n, [DateTimeOffset]::Now.ToUnixTimeMilliseconds())
	$n++
}
Write-Output "ok $n frames"
