<#
.SYNOPSIS
    ล้างไฟล์ขยะใน Temp Folder พร้อมแถบ Progress (ไม่มีปุ่ม / ไม่ถามยืนยัน)

.DESCRIPTION
    - ล้างไฟล์/โฟลเดอร์ทั้งหมดใน Temp ของผู้ใช้ปัจจุบัน (%LOCALAPPDATA%\Temp) ทันที
      ถ้ารันในสิทธิ์ Administrator จะรวม C:\Windows\Temp ด้วย
    - แสดงหน้าต่าง Progress (ไม่มีปุ่ม) พร้อมจำนวนที่ลบ/ขนาดที่คืน/จำนวนที่ข้าม
      เมื่อเสร็จจะค้างผลไว้ครู่หนึ่งแล้วปิดหน้าต่างเอง
    - ไฟล์ที่ลบไม่ได้ (กำลังใช้งาน/ไม่มีสิทธิ์) จะถูกข้ามเงียบ ๆ โดยไม่แสดง error
    - บันทึกผลการทำงานลง %LOCALAPPDATA%\CleanTempContextMenu\clean-temp.log

.PARAMETER Quiet
    ไม่แสดงหน้าต่าง Progress พิมพ์สรุปเป็นข้อความออกทาง output แทน (สำหรับ automation/ทดสอบ)

.PARAMETER TempPath
    ระบุโฟลเดอร์ Temp ที่ต้องการล้างเอง (ใช้สำหรับทดสอบ)

.PARAMETER NoLog
    ไม่ต้องเขียน log
#>
[CmdletBinding()]
param(
    [switch]$Quiet,
    [string[]]$TempPath,
    [switch]$NoLog
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-IsElevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------- สถานะหน้าต่าง Progress (script scope) ----------
$script:uiForm = $null
$script:uiStatus = $null
$script:uiDetail = $null
$script:uiBar = $null
$script:uiStats = $null

function Update-ProgressUi {
    param(
        [string]$Status,
        [string]$Detail,
        [int]$Value = -1,
        [int]$Maximum = -1,
        [string]$Stats
    )
    if ($null -eq $script:uiForm) { return }
    if ($PSBoundParameters.ContainsKey('Status')) { $script:uiStatus.Text = $Status }
    if ($PSBoundParameters.ContainsKey('Detail')) { $script:uiDetail.Text = $Detail }
    if ($PSBoundParameters.ContainsKey('Stats')) { $script:uiStats.Text = $Stats }
    if ($Maximum -ge 0) { $script:uiBar.Maximum = [Math]::Max(1, $Maximum) }
    if ($Value -ge 0) { $script:uiBar.Value = [Math]::Min($Value, $script:uiBar.Maximum) }
    [System.Windows.Forms.Application]::DoEvents()
}

function Close-ProgressUi {
    param([int]$HoldMs = 0)
    if ($null -eq $script:uiForm) { return }
    if ($HoldMs -gt 0) {
        $until = (Get-Date).AddMilliseconds($HoldMs)
        while ((Get-Date) -lt $until) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 25
        }
    }
    try {
        $script:uiForm.Close()
        $script:uiForm.Dispose()
    }
    catch { }
    $script:uiForm = $null
}

function New-ProgressUi {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'ล้าง Temp Folder'
    $form.ClientSize = New-Object System.Drawing.Size(440, 156)
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedSingle
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ControlBox = $false
    $form.TopMost = $true
    $form.ShowInTaskbar = $false
    $form.BackColor = [System.Drawing.SystemColors]::Window

    $lblStatus = New-Object System.Windows.Forms.Label
    $lblStatus.Location = New-Object System.Drawing.Point(16, 14)
    $lblStatus.Size = New-Object System.Drawing.Size(408, 26)
    $lblStatus.Font = [System.Drawing.Font]::new('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
    $lblStatus.Text = 'กำลังล้าง Temp Folder...'

    $lblDetail = New-Object System.Windows.Forms.Label
    $lblDetail.Location = New-Object System.Drawing.Point(16, 42)
    $lblDetail.Size = New-Object System.Drawing.Size(408, 20)
    $lblDetail.Font = [System.Drawing.Font]::new('Segoe UI', 8.5)
    $lblDetail.ForeColor = [System.Drawing.SystemColors]::GrayText
    $lblDetail.AutoEllipsis = $true
    $lblDetail.Text = 'เตรียมรายการ...'

    $bar = New-Object System.Windows.Forms.ProgressBar
    $bar.Location = New-Object System.Drawing.Point(16, 70)
    $bar.Size = New-Object System.Drawing.Size(408, 22)
    $bar.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
    $bar.Minimum = 0
    $bar.Maximum = 1
    $bar.Value = 0

    $lblStats = New-Object System.Windows.Forms.Label
    $lblStats.Location = New-Object System.Drawing.Point(16, 102)
    $lblStats.Size = New-Object System.Drawing.Size(408, 40)
    $lblStats.Font = [System.Drawing.Font]::new('Segoe UI', 9)
    $lblStats.Text = ''

    $form.Controls.AddRange(@($lblStatus, $lblDetail, $bar, $lblStats))

    $script:uiForm = $form
    $script:uiStatus = $lblStatus
    $script:uiDetail = $lblDetail
    $script:uiBar = $bar
    $script:uiStats = $lblStats

    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
}

# ---------- เลือกโฟลเดอร์เป้าหมาย ----------
if ($TempPath -and $TempPath.Count -gt 0) {
    $targets = @($TempPath)
}
else {
    $targets = @([System.IO.Path]::GetTempPath())
    $winTemp = Join-Path $env:WINDIR 'Temp'
    if ((Test-IsElevated) -and (Test-Path -LiteralPath $winTemp)) {
        $targets += $winTemp
    }
}

$targets = @($targets | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique)

if (-not $Quiet) {
    New-ProgressUi
}

if ($targets.Count -eq 0) {
    if ($Quiet) {
        Write-Output 'deleted=0 freedMB=0 skipped=0 (no target)'
    }
    else {
        Update-ProgressUi -Status 'ไม่พบโฟลเดอร์ Temp ที่จะล้าง' -Detail '' -Value 0 -Maximum 1 -Stats ''
        Close-ProgressUi -HoldMs 1200
    }
    exit 0
}

# ---------- เก็บรายการทั้งหมด (ระดับบนสุดของแต่ละ Temp) ----------
$work = New-Object 'System.Collections.Generic.List[System.IO.FileSystemInfo]'
$skipped = New-Object 'System.Collections.Generic.List[string]'

foreach ($dir in $targets) {
    try {
        $items = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
    }
    catch {
        $skipped.Add("$dir (อ่านโฟลเดอร์ไม่ได้)")
        continue
    }
    foreach ($i in $items) { $work.Add($i) }
}

$total = $work.Count
Update-ProgressUi -Status 'กำลังล้าง Temp Folder...' -Detail 'เตรียมการ...' -Value 0 -Maximum ([Math]::Max(1, $total)) -Stats ("ลบแล้ว 0 / {0} รายการ · คืนพื้นที่ 0 MB · ข้าม {1} รายการ" -f $total, $skipped.Count)

# ---------- ล้าง ----------
$deletedCount = 0
$deletedBytes = [int64]0
$index = 0

foreach ($item in $work) {
    $index++

    $size = [int64]0
    try {
        if ($item.PSIsContainer) {
            $isReparse = ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
            if (-not $isReparse) {
                $sum = (Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                    Measure-Object -Property Length -Sum).Sum
                if ($null -ne $sum) { $size = [int64]$sum }
            }
        }
        else {
            $size = [int64]$item.Length
        }
    }
    catch {
        $size = [int64]0
    }

    try {
        Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
        $deletedCount++
        $deletedBytes += $size
    }
    catch {
        $skipped.Add($item.FullName)
    }

    if (-not $Quiet) {
        $freedSoFar = [math]::Round($deletedBytes / 1MB, 2)
        $detail = [string]$item.FullName
        if ($detail.Length -gt 72) { $detail = '...' + $detail.Substring($detail.Length - 69) }
        Update-ProgressUi -Detail $detail -Value $index -Stats ("ลบแล้ว {0} / {1} รายการ · คืนพื้นที่ {2} MB · ข้าม {3} รายการ" -f $deletedCount, $total, $freedSoFar, $skipped.Count)
    }
}

$freedMB = [math]::Round($deletedBytes / 1MB, 2)
$summaryLine = 'deleted={0} freedMB={1} skipped={2}' -f $deletedCount, $freedMB, $skipped.Count

# ---------- บันทึก log ----------
if (-not $NoLog) {
    try {
        $logDir = Join-Path $env:LOCALAPPDATA 'CleanTempContextMenu'
        if (-not (Test-Path -LiteralPath $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }
        $logFile = Join-Path $logDir 'clean-temp.log'
        $logLines = @(('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $summaryLine))
        foreach ($s in $skipped) { $logLines += "    skipped: $s" }
        Add-Content -LiteralPath $logFile -Value $logLines -Encoding UTF8
    }
    catch { }
}

# ---------- สรุปผล ----------
if ($Quiet) {
    Write-Output $summaryLine
}
else {
    Update-ProgressUi -Status 'ล้าง Temp Folder เสร็จสิ้น' -Detail ("ลบแล้ว {0} รายการ · คืนพื้นที่ {1} MB · ข้าม {2} รายการ" -f $deletedCount, $freedMB, $skipped.Count) -Value $total -Maximum ([Math]::Max(1, $total)) -Stats 'ปิดหน้าต่างอัตโนมัติ...'
    Close-ProgressUi -HoldMs 1800
}

exit 0
