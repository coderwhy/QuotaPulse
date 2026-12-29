# Run only in the disposable Windows CI user profile. No user registry changes.
$ErrorActionPreference = "Stop"
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'This smoke test requires GitHub Actions.' }

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PulseWindows {
    private delegate bool Callback(IntPtr hwnd, IntPtr data);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Callback fn, IntPtr data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] private static extern bool GetClientRect(IntPtr hwnd, out Rect r);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr hwnd);
    private struct Rect { public int left, top, right, bottom; }
    public static bool Visible(int pid, int width) {
        bool found = false;
        EnumWindows((hwnd, data) => {
            uint owner;
            GetWindowThreadProcessId(hwnd, out owner);
            Rect r;
            if (owner == pid && IsWindowVisible(hwnd) && GetClientRect(hwnd, out r)) {
                double logicalWidth = r.right * 96.0 / GetDpiForWindow(hwnd);
                if (Math.Abs(logicalWidth - width) <= 2 && r.bottom > 100) found = true;
            }
            return !found;
        }, IntPtr.Zero);
        return found;
    }
}
'@

$exe = (Resolve-Path 'src-tauri/target/release/quota-pulse.exe').Path
$schedule = Join-Path $env:LOCALAPPDATA 'com.coderwhy.quotapulse/schedule.json'
$preferences = Join-Path (Split-Path $schedule) 'preferences.json'

function Wait-PulseWindow([int] $width, [bool] $automatic = $true) {
    $end = (Get-Date).AddSeconds(45)
    do {
        if ($first.HasExited) { throw "Desktop process exited with code $($first.ExitCode)" }
        if (((Test-Path $schedule) -eq $automatic) -and [PulseWindows]::Visible($first.Id, $width)) {
            Write-Host "Verified live WebView window at logical width $width, automatic polling $automatic"
            return
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $end)
    throw "Timed out waiting for desktop width $width. Schedule present: $(Test-Path $schedule)"
}

# Exercise both startup paths in the disposable runner profile. Never overwrite existing state.
if ((Test-Path $preferences) -or (Test-Path $schedule)) { throw 'Expected a clean CI profile' }
New-Item -ItemType Directory -Force -Path (Split-Path $schedule) | Out-Null
Set-Content -Path $preferences -Value '{"autoRefreshEnabled":false}' -Encoding utf8NoBOM
$first = Start-Process -FilePath $exe -PassThru
try {
    Wait-PulseWindow 344 $false
    Start-Sleep -Seconds 11
    if ($first.HasExited -or (Test-Path $schedule)) { throw 'Manual-only startup failed' }
    Write-Host 'Verified manual-only startup across a local clock tick without scheduling'
} finally {
    if (!$first.HasExited) { $first.Kill(); $first.WaitForExit() }
}

# An older preferences object without the new key should retain default polling.
Set-Content -Path $preferences -Value '{}' -Encoding utf8NoBOM
$first = Start-Process -FilePath $exe -PassThru
try {
    Wait-PulseWindow 344
    $second = Start-Process -FilePath $exe -PassThru
    if (!$second.WaitForExit(15000) -or $second.ExitCode -ne 0) { throw 'Second launch did not hand off' }
    Wait-PulseWindow 700
} finally {
    foreach ($process in @($first, $second)) {
        if ($process -and !$process.HasExited) { $process.Kill() }
    }
}
