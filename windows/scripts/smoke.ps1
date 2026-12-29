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
$first = Start-Process -FilePath $exe -PassThru

function Wait-PulseWindow([int] $width) {
    $end = (Get-Date).AddSeconds(45)
    do {
        if ($first.HasExited) { throw "Desktop process exited with code $($first.ExitCode)" }
        if ((Test-Path $schedule) -and [PulseWindows]::Visible($first.Id, $width)) {
            Write-Host "Verified live WebView window at logical width $width and persisted schedule"
            return
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $end)
    throw "Timed out waiting for desktop width $width. Schedule present: $(Test-Path $schedule)"
}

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
