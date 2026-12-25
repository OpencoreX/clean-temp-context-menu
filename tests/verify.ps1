#requires -Version 5.1
<#
    ชุดทดสอบจริงสำหรับ clean-temp-context-menu (แบบไม่มีปุ่ม/ไม่มีกล่องยืนยัน + มี Progress)
    - ทดสอบการล้างบน sandbox (ไม่แตะ Temp จริงของผู้ใช้)
    - ทดสอบว่าหน้าต่าง Progress โผล่จริง, ไม่มี dialog ถามยืนยัน, และปิดเองโดยไม่ต้องกดอะไร
    - ทดสอบ install / รันคำสั่งจริงจาก registry / uninstall
    รัน:  powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\verify.ps1
#>
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$cleanScript = Join-Path $projectRoot 'clean-temp.ps1'
$installScript = Join-Path $projectRoot 'install.ps1'
$uninstallScript = Join-Path $projectRoot 'uninstall.ps1'
$sandboxRoot = Join-Path $PSScriptRoot 'sandbox'

$script:pass = 0
$script:fail = 0

function Assert-True {
    param([bool]$Condition, [string]$Name)
    if ($Condition) {
        $script:pass++
        Write-Host "PASS: $Name" -ForegroundColor Green
    }
    else {
        $script:fail++
        Write-Host "FAIL: $Name" -ForegroundColor Red
    }
}

function New-Sandbox {
    param([string]$Name)
    $path = Join-Path $sandboxRoot $Name
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    New-Item -ItemType Directory -Path (Join-Path $path 'sub\deep') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $path 'a.txt') -Value 'hello' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $path 'sub\deep\note.txt') -Value 'nested' -Encoding ASCII
    $bytes = New-Object byte[] (256 * 1024)
    [System.IO.File]::WriteAllBytes((Join-Path $path 'sub\deep\big.bin'), $bytes)
    Set-Content -LiteralPath (Join-Path $path 'locked.txt') -Value 'locked' -Encoding ASCII
    return $path
}

# Win32 helper: หา window ที่มองเห็นได้ของ process และอ่าน title/class
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class WinDlg
{
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);

    public static IntPtr FindVisibleWindow(uint pid)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            uint wpid;
            GetWindowThreadProcessId(h, out wpid);
            if (wpid == pid && IsWindowVisible(h))
            {
                StringBuilder cls = new StringBuilder(64);
                GetClassName(h, cls, cls.Capacity);
                if (cls.ToString() == "ConsoleWindowClass") { return true; }
                found = h;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static string GetTitle(IntPtr h)
    {
        StringBuilder sb = new StringBuilder(512);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }

    public static string GetClass(IntPtr h)
    {
        StringBuilder sb = new StringBuilder(256);
        GetClassName(h, sb, sb.Capacity);
        return sb.ToString();
    }
}
'@

if (Test-Path -LiteralPath $sandboxRoot) { Remove-Item -LiteralPath $sandboxRoot -Recurse -Force }
New-Item -ItemType Directory -Path $sandboxRoot -Force | Out-Null

try {
    # ---------- Test 1: Quiet ลบได้ + ไฟล์ถูกล็อกถูกข้ามเงียบ ๆ ----------
    $sb = New-Sandbox 'force'
    $fs = [System.IO.File]::Open((Join-Path $sb 'locked.txt'), 'Open', 'Read', 'Read')
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleanScript -Quiet -NoLog -TempPath $sb
        $code = $LASTEXITCODE
    }
    finally { $fs.Close() }

    Assert-True ($code -eq 0) 'T1 exit code 0 (Quiet)'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb 'a.txt'))) 'T1 a.txt deleted'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb 'sub'))) 'T1 nested folder deleted'
    Assert-True (Test-Path -LiteralPath (Join-Path $sb 'locked.txt')) 'T1 locked.txt skipped (in use)'
    $outText = ($out | Out-String).Trim()
    Assert-True ($outText -match 'deleted=2 freedMB=0\.25 skipped=1') "T1 summary matches actual (got: $outText)"

    # รอบสอง: ปลดล็อกแล้วล้างซ้ำ ต้องไม่เหลืออะไร
    $out2 = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleanScript -Quiet -NoLog -TempPath $sb
    $out2Text = ($out2 | Out-String).Trim()
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb 'locked.txt'))) 'T2 locked.txt deleted after release'
    Assert-True ($out2Text -match 'deleted=1 freedMB=0 skipped=0') "T2 summary (got: $out2Text)"

    # ---------- Test 2b: เขียน log ถูก format ----------
    $sbLog = New-Sandbox 'logtest'
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $cleanScript -Quiet -TempPath $sbLog
    $logFile = Join-Path $env:LOCALAPPDATA 'CleanTempContextMenu\clean-temp.log'
    $lastLine = if (Test-Path -LiteralPath $logFile) { (Get-Content -LiteralPath $logFile -Encoding UTF8 | Select-Object -Last 1) } else { '' }
    Assert-True ($lastLine -match '^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] deleted=3 freedMB=0\.25 skipped=0$') "T2b log line format (got: $lastLine)"

    # ---------- Test 3: หน้าต่าง Progress (ไม่มีปุ่ม) โผล่จริง, ไม่มี dialog ถาม, ปิดเอง ----------
    $sb3 = New-Sandbox 'progress'
    $many = Join-Path $sb3 'many'
    New-Item -ItemType Directory -Path $many -Force | Out-Null
    for ($i = 0; $i -lt 250; $i++) {
        Set-Content -LiteralPath (Join-Path $many ("f{0}.txt" -f $i)) -Value 'x' -Encoding ASCII
    }
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-WindowStyle','Hidden','-STA','-ExecutionPolicy','Bypass','-File', ('"' + $cleanScript + '"'), '-NoLog', '-TempPath', ('"' + $sb3 + '"')) -PassThru

    $deadline = (Get-Date).AddSeconds(40)
    $seenProgress = $false
    $seenDialog = $false
    $wrongTitle = ''
    while ((Get-Date) -lt $deadline -and -not $p.HasExited) {
        $h = [WinDlg]::FindVisibleWindow([uint32]$p.Id)
        if ($h -ne [IntPtr]::Zero) {
            $title = [WinDlg]::GetTitle($h)
            $cls = [WinDlg]::GetClass($h)
            if ($cls -eq '#32770') { $seenDialog = $true }
            elseif ($title -eq 'ล้าง Temp Folder') { $seenProgress = $true }
            else { $wrongTitle = "$cls|$title" }
        }
        Start-Sleep -Milliseconds 20
    }
    if (-not $p.WaitForExit(15000)) { $p.Kill() }

    Assert-True $seenProgress 'T3 progress window "ล้าง Temp Folder" appeared'
    Assert-True (-not $seenDialog) 'T3 no confirmation dialog (#32770) appeared'
    Assert-True ($wrongTitle -eq '') "T3 no unexpected window (got: $wrongTitle)"
    Assert-True ($p.HasExited -and $p.ExitCode -eq 0) 'T3 process exited 0 by itself (no button click)'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb3 'a.txt'))) 'T3 files deleted'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb3 'many'))) 'T3 many folder deleted'

    # ---------- Test 4: Quiet ไม่เปิดหน้าต่างเลย ----------
    $sb4 = New-Sandbox 'quiet'
    $p4 = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-WindowStyle','Hidden','-ExecutionPolicy','Bypass','-File', ('"' + $cleanScript + '"'), '-Quiet', '-NoLog', '-TempPath', ('"' + $sb4 + '"')) -PassThru
    $sawWindow4 = $false
    while (-not $p4.HasExited) {
        if ([WinDlg]::FindVisibleWindow([uint32]$p4.Id) -ne [IntPtr]::Zero) { $sawWindow4 = $true }
        Start-Sleep -Milliseconds 10
    }
    Assert-True (-not $sawWindow4) 'T4 Quiet shows no visible window'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb4 'a.txt'))) 'T4 Quiet deletes files'

    # ---------- Test 5: ติดตั้ง registry ----------
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) 'T5 install.ps1 exit 0'
    $roots = @(
        'HKCU:\Software\Classes\DesktopBackground\Shell\CleanTempFolder',
        'HKCU:\Software\Classes\Directory\Background\shell\CleanTempFolder',
        'HKCU:\Software\Classes\Directory\shell\CleanTempFolder'
    )
    foreach ($k in $roots) {
        Assert-True (Test-Path -LiteralPath $k) "T5 key exists: $k"
        $label = (Get-ItemProperty -LiteralPath $k).'(default)'
        $cmd = (Get-ItemProperty -LiteralPath (Join-Path $k 'command')).'(default)'
        Assert-True ($label -eq 'ล้าง Temp Folder') "T5 label correct: $k"
        Assert-True ($cmd -like '*clean-temp.ps1*') "T5 command points to script: $k"
    }

    # ---------- Test 6: รันคำสั่งจริงจาก registry (ต่อท้ายด้วย sandbox args) ----------
    $cmd6 = (Get-ItemProperty -LiteralPath (Join-Path $roots[0] 'command')).'(default)'
    $sb6 = New-Sandbox 'registry-command'
    $full = $cmd6 + ' -Quiet -NoLog -TempPath "' + $sb6 + '"'
    & cmd.exe /c $full | Out-Null
    $code6 = $LASTEXITCODE
    Assert-True ($code6 -eq 0) 'T6 registry command runs OK'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb6 'a.txt'))) 'T6 registry command actually deletes'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $sb6 'sub'))) 'T6 registry command deletes nested folder'

    # ---------- Test 7: ถอนการติดตั้ง ----------
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uninstallScript | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) 'T7 uninstall.ps1 exit 0'
    foreach ($k in $roots) {
        Assert-True (-not (Test-Path -LiteralPath $k)) "T7 key removed: $k"
    }

    # ---------- T8: ติดตั้งกลับเป็นสถานะสุดท้าย ----------
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installScript | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) 'T8 final install exit 0'
    $finalCmd = (Get-ItemProperty -LiteralPath (Join-Path $roots[0] 'command')).'(default)'
    Assert-True ($finalCmd -like '*clean-temp.ps1*') 'T8 final state installed'
}
finally {
    if (Test-Path -LiteralPath $sandboxRoot) { Remove-Item -LiteralPath $sandboxRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ''
Write-Host ("RESULT: pass={0} fail={1}" -f $script:pass, $script:fail)
if ($script:fail -gt 0) { exit 1 }
exit 0
