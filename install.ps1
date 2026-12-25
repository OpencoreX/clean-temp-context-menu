<#
.SYNOPSIS
    ติดตั้งเมนูคลิกขวา "ล้าง Temp Folder" (ระดับผู้ใช้ HKCU ไม่ต้องใช้สิทธิ์ Admin)

.DESCRIPTION
    เพิ่มเมนู 3 ตำแหน่ง:
      1) คลิกขวาที่พื้นหลัง Desktop
      2) คลิกขวาที่พื้นที่ว่างในโฟลเดอร์ (File Explorer)
      3) คลิกขวาที่ไอคอนโฟลเดอร์
    คำสั่งที่ผูกไว้: powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "<script>"
    ถอนได้ด้วย uninstall.ps1
#>
[CmdletBinding()]
param(
    [string]$Label = 'ล้าง Temp Folder',
    [string]$Icon = '%SystemRoot%\System32\cleanmgr.exe,0'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path $PSScriptRoot 'clean-temp.ps1'
if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "ไม่พบสคริปต์: $scriptPath"
}

$verbKey = 'CleanTempFolder'
$command = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $scriptPath + '"'

$rootKeys = @(
    'HKCU:\Software\Classes\DesktopBackground\Shell',
    'HKCU:\Software\Classes\Directory\Background\shell',
    'HKCU:\Software\Classes\Directory\shell'
)

foreach ($root in $rootKeys) {
    $key = Join-Path $root $verbKey
    $cmdKey = Join-Path $key 'command'
    New-Item -Path $key -Force | Out-Null
    Set-ItemProperty -Path $key -Name '(default)' -Value $Label
    Set-ItemProperty -Path $key -Name 'Icon' -Value $Icon
    New-Item -Path $cmdKey -Force | Out-Null
    Set-ItemProperty -Path $cmdKey -Name '(default)' -Value $command
    Write-Host "ติดตั้งเมนูแล้ว: $key"
}

Write-Host "คำสั่ง: $command"
