$ErrorActionPreference = "SilentlyContinue"

function Get-Signature {
    param ([string[]]$FilePath)
    if (!(Test-Path -PathType Leaf -Path $FilePath)) {
        return "File Not Found"
    }

    $sig = (Get-AuthenticodeSignature -FilePath $FilePath).Status
    switch ($sig) {
        "Valid"         { return "Valid Signature" }
        "NotSigned"     { return "Not Signed" }
        "HashMismatch"  { return "Hash Mismatch" }
        "NotTrusted"    { return "Not Trusted" }
        default         { return "Invalid/Unknown" }
    }
}

Clear-Host

Write-Host ""
Write-Host ""
Write-Host -ForegroundColor Cyan " ________   ________  _____ ______   ________           ________  ________  _____ ______           _________  ________  ________  ___          "
Write-Host -ForegroundColor Cyan "|\   ___  \|\   __  \|\   _ \  _   \|\   ____\         |\   __  \|\   __  \|\   _ \  _   \        |\___   ___\\   __  \|\   __  \|\  \         "
Write-Host -ForegroundColor Cyan "\ \  \\ \  \ \  \|\ /\ \  \\\__\ \  \ \  \___|_        \ \  \|\ /\ \  \|\  \ \  \\\__\ \  \       \|___ \  \_\ \  \|\  \ \  \|\  \ \  \        "
Write-Host -ForegroundColor Cyan " \ \  \\ \  \ \   __  \ \  \\|__| \  \ \_____  \        \ \   __  \ \   __  \ \  \\|__| \  \           \ \  \ \ \  \\\  \ \  \\\  \ \  \       "
Write-Host -ForegroundColor Cyan "  \ \  \\ \  \ \  \|\  \ \  \    \ \  \|____|\  \        \ \  \|\  \ \  \ \  \ \  \    \ \  \           \ \  \ \ \  \\\  \ \  \\\  \ \  \____  "
Write-Host -ForegroundColor Cyan "   \ \__\\ \__\ \_______\ \__\    \ \__\____\_\  \        \ \_______\ \__\ \__\ \__\    \ \__\           \ \__\ \ \_______\ \_______\ \_______\"
Write-Host -ForegroundColor Cyan "    \|__| \|__|\|_______|\|__|     \|__|\_________\        \|_______|\|__|\|__|\|__|     \|__|            \|__|  \|_______|\|_______|\|_______|"
Write-Host -ForegroundColor Cyan "                                       \|_________|                                                                                           "
Write-Host ""
Write-Host -ForegroundColor White "   made by nbm - " -NoNewLine
Write-Host -ForegroundColor Black "self explanatory, its a bam tool!"
Write-Host ""

function Test-Admin {
    $currentUser = New-Object Security.Principal.WindowsPrincipal $([Security.Principal.WindowsIdentity]::GetCurrent())
    return $currentUser.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)
}
if (!(Test-Admin)) {
    Write-Warning "please run this script as admin"
    Start-Sleep 5
    Exit
}

$sw = [Diagnostics.Stopwatch]::StartNew()

if (!(Get-PSDrive -Name HKLM -PSProvider Registry)) {
    Try { New-PSDrive -Name HKLM -PSProvider Registry -Root HKEY_LOCAL_MACHINE }
    Catch { Write-Warning "couldn't mount hklm:" }
}

$bamKeys = "bam", "bam\state"
try {
    $users = foreach ($k in $bamKeys) {
        Get-ChildItem -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$k\UserSettings\" | Select-Object -ExpandProperty PSChildName
    }
} catch {
    Write-Warning "bam key not found or unsupported system"
    Exit
}

$paths = "HKLM:\SYSTEM\CurrentControlSet\Services\bam\", "HKLM:\SYSTEM\CurrentControlSet\Services\bam\state\"
$tz = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\TimeZoneInformation"
$bias = -([convert]::ToInt32([convert]::ToString($tz.ActiveTimeBias, 2), 2))
$day = -([convert]::ToInt32([convert]::ToString($tz.DaylightBias, 2), 2))

$bamResults = foreach ($sid in $users) {
    foreach ($path in $paths) {
        $props = Get-Item -Path "$path\UserSettings\$sid" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Property
        Write-Host "reading $path\UserSettings\$sid" -ForegroundColor Gray

        try {
            $objSID = New-Object System.Security.Principal.SecurityIdentifier($sid)
            $user = $objSID.Translate([System.Security.Principal.NTAccount]).Value
        } catch { $user = "" }

        foreach ($prop in $props) {
            $val = Get-ItemProperty -Path "$path\UserSettings\$sid" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty $prop
            if ($val.Length -eq 24) {
                $hex = [System.BitConverter]::ToString($val[7..0]) -replace "-", ""
                $utc = [DateTime]::FromFileTimeUtc([Convert]::ToInt64($hex, 16))
                $local = $utc.AddMinutes($bias)
                $device = (Split-Path -Path $prop | ConvertFrom-String -Delimiter "\").P3
                if ($device -match '\d') {
                    $short = $prop.Remove(23).TrimStart("\Device\HarddiskVolume")
                    $leaf = Split-Path -Leaf $prop
                    $cut = $prop.Remove(1, 23)
                    $fullPath = Join-Path -Path "C:" -ChildPath $cut
                    $sig = Get-Signature -FilePath $fullPath
                } else {
                    $short = ""
                    $leaf = $prop
                    $cut = ""
                    $fullPath = ""
                    $sig = ""
                }

                [pscustomobject]@{
                    'Examiner Time'             = $local.ToString("yyyy-MM-dd HH:mm:ss")
                    'Last Execution Time (UTC)' = $utc.ToString("yyyy-MM-dd HH:mm:ss")
                    'Last Execution User Time'  = $local.ToString("yyyy-MM-dd HH:mm:ss")
                    Application                 = $leaf
                    Path                        = $fullPath
                    Signature                   = $sig
                    User                        = $user
                    SID                         = $sid
                    Regpath                     = $path
                }
            }
        }
    }
}

$bamResults | Out-GridView -PassThru -Title "bam entries ($($bamResults.Count)) - timezone: $($tz.TimeZoneKeyName)"
$sw.Stop()
Write-Host ""
Write-Host "done in $($sw.Elapsed.TotalMinutes.ToString('0.00')) minutes" -ForegroundColor Yellow
