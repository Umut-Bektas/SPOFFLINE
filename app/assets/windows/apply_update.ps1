param(
    [Parameter(Mandatory = $true)]
    [string]$InstallerPath,
    [Parameter(Mandatory = $true)]
    [string]$ApplicationPath,
    [bool]$IsTurkish = $false
)

$ErrorActionPreference = "Stop"
$logDirectory = Join-Path $env:LOCALAPPDATA "spoffline\update-logs"
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss-fff"
$helperLog = Join-Path $logDirectory "update-$timestamp.log"
$installerLog = Join-Path $logDirectory "installer-$timestamp.log"

try {
    New-Item -ItemType Directory -Force -Path $logDirectory | Out-Null
    Add-Content -Path $helperLog -Encoding UTF8 -Value "Starting update at $(Get-Date -Format o)"

    if (!(Test-Path -LiteralPath $InstallerPath -PathType Leaf)) {
        throw "Downloaded installer was not found."
    }
    if (!(Test-Path -LiteralPath $ApplicationPath -PathType Leaf)) {
        throw "The current application executable was not found."
    }

    $applicationName = [IO.Path]::GetFileNameWithoutExtension($ApplicationPath)
    $closeDeadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $runningApplications = @(
            Get-Process -Name $applicationName -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.Path -and
                    [string]::Equals(
                        $_.Path,
                        $ApplicationPath,
                        [System.StringComparison]::OrdinalIgnoreCase
                    )
                }
        )
        if ($runningApplications.Count -eq 0) {
            break
        }
        if ([DateTime]::UtcNow -ge $closeDeadline) {
            throw "The application did not close in time for the update."
        }
        Start-Sleep -Milliseconds 250
    } while ($true)

    $arguments = @(
        "/SILENT",
        "/SP-",
        "/NORESTART",
        "/LOG=`"$installerLog`""
    )
    Add-Content -Path $helperLog -Encoding UTF8 -Value "Running installer; log: $installerLog"
    $setup = Start-Process `
        -FilePath $InstallerPath `
        -ArgumentList $arguments `
        -WorkingDirectory (Split-Path -Parent $InstallerPath) `
        -Wait `
        -PassThru
    if ($setup.ExitCode -ne 0) {
        throw "Installer exited with code $($setup.ExitCode). See $installerLog."
    }

    Add-Content -Path $helperLog -Encoding UTF8 -Value "Installation completed successfully."
    Start-Process -FilePath $ApplicationPath -WorkingDirectory (Split-Path -Parent $ApplicationPath)
}
catch {
    $detail = $_.Exception.Message
    $message = if ($IsTurkish) {
        "Güncelleme tamamlanamadı: $detail`n`nAyrıntı günlüğü: $helperLog`nKurulum günlüğü: $installerLog`nMevcut sürüm yeniden açılmaya çalışılacak."
    } else {
        "The update could not be completed: $detail`n`nDetails: $helperLog`nInstaller log: $installerLog`nThe current version will be reopened if possible."
    }

    try {
        Add-Content -Path $helperLog -Encoding UTF8 -Value "Update failed: $detail"
    }
    catch {
        $message += "`n`nCould not write the update log: $($_.Exception.Message)"
    }

    try {
        if (Test-Path -LiteralPath $ApplicationPath -PathType Leaf) {
            Start-Process -FilePath $ApplicationPath -WorkingDirectory (Split-Path -Parent $ApplicationPath)
        }
    }
    catch {
        $message += "`n`nCould not restart the current version: $($_.Exception.Message)"
    }

    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        [System.Windows.Forms.MessageBox]::Show(
            $message,
            "spoffline update",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    catch {
        Write-Error $message
    }
    exit 1
}
