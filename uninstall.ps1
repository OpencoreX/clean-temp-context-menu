<#
.SYNOPSIS
    ถอนเมนูคลิกขวา "ล้าง Temp Folder" ที่ติดตั้งด้วย install.ps1
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$verbKey = 'CleanTempFolder'
$rootKeys = @(
    'HKCU:\Software\Classes\DesktopBackground\Shell',
    'HKCU:\Software\Classes\Directory\Background\shell',
    'HKCU:\Software\Classes\Directory\shell'
)

foreach ($root in $rootKeys) {
    $key = Join-Path $root $verbKey
    if (Test-Path -LiteralPath $key) {
        Remove-Item -LiteralPath $key -Recurse -Force
        Write-Host "ลบเมนูแล้ว: $key"
    }
    else {
        Write-Host "ไม่มีอยู่ (ข้าม): $key"
    }
}
