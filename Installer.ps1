# ============================================================
#  Installs SystemWidget.exe (uiAccess) - RUN AS ADMINISTRATOR
#  1. builds SystemWidget.cs with the csc.exe shipped in Windows
#  2. creates/reuses a local certificate and signs the exe
#  3. trusts that certificate on this machine (required by uiAccess)
#  4. installs into Program Files and starts it
#
#  Keep this file ASCII-only: PowerShell 5.1 reads a BOM-less .ps1 as
#  ANSI, so an accented character here would corrupt the script.
# ============================================================
#  -Quiet: run by the widget's Update entry. No window, no prompt; every
#  step and any failure goes to the widget's log instead.
# ============================================================
param([switch]$Quiet)

# Builds 2026.09.13 to 2026.12.15 start this script as a plain powershell.exe
# from the elevated widget. With Windows Terminal as the default terminal that
# console never shows, and the script used to sit stuck on its first output
# line - the Update entry looked dead. So the first thing it does, before
# printing anything, is restart itself with no console at all, exactly the way
# newer widgets launch it. A newer widget passes -Quiet and skips this.
if (-not $Quiet) {
    try {
        $self = Get-CimInstance Win32_Process -Filter "ProcessId=$PID" -ErrorAction Stop
        $parent = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $self.ParentProcessId) -ErrorAction Stop
        if ($parent.Name -eq 'SystemWidget.exe') {
            $relaunch = New-Object System.Diagnostics.ProcessStartInfo
            $relaunch.FileName = 'powershell.exe'
            $relaunch.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $MyInvocation.MyCommand.Path + '" -Quiet'
            $relaunch.UseShellExecute = $false
            $relaunch.CreateNoWindow = $true
            [void][System.Diagnostics.Process]::Start($relaunch)
            exit 0
        }
    } catch { }
}

$ErrorActionPreference = 'Stop'
$logFile = Join-Path $env:APPDATA 'SystemWidget\log.txt'

function Note($message) {
    Write-Host $message
    if ($Quiet) {
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path $logFile) | Out-Null
            Add-Content -Path $logFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  install: ' + $message.Trim())
        } catch { }
    }
}

function Fail($message) {
    if ($Quiet) {
        Note ('FAILED - ' + $message)
        exit 1
    }
    Write-Host "`n[ERROR] $message" -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

try {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
    $source = Join-Path $here 'SystemWidget.cs'
    $manifest = Join-Path $here 'app.manifest'
    $sensorLib = Join-Path $here 'lib\LibreHardwareMonitorLib.dll'
    # LibreHardwareMonitor 0.9.6 plus the assemblies it loads at runtime.
    $libNames = @(
        'LibreHardwareMonitorLib.dll', 'HidSharp.dll', 'System.Memory.dll',
        'System.Runtime.CompilerServices.Unsafe.dll', 'System.Buffers.dll',
        'RAMSPDToolkit-NDD.dll', 'DiskInfoToolkit.dll', 'BlackSharp.Core.dll'
    )
    $libFiles = $libNames | ForEach-Object { Join-Path $here ('lib\' + $_) }
    if (-not (Test-Path $source) -or -not (Test-Path $manifest)) {
        Fail 'SystemWidget.cs or app.manifest not found next to this script.'
    }
    foreach ($libFile in $libFiles) {
        if (-not (Test-Path $libFile)) { Fail ('Missing library: ' + $libFile) }
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Fail 'This script must run as administrator (use Installer.bat).'
    }

    Note '1/8 Stopping running instances...'
    Get-Process -Name 'SystemWidget' -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
    # Builds up to 2026.12.14 could leave installers stuck in an invisible
    # console (the Windows Terminal hand-off failed from the elevated widget).
    # Clear any that are still waiting, so they never wake up and race us.
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*systemwidget-update*Installer.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 400

    # Builds up to 2026.08.24 embedded LibreHardwareMonitor 0.9.3, which
    # installs WinRing0 - a driver on Microsoft's vulnerable-driver blocklist
    # (CVE-2020-14979: any local process can reach ring 0 through it). It was
    # registered here as the service R0SystemWidget. Remove it on the way in,
    # otherwise updating leaves the hole open on every machine that ran an
    # older build.
    # Never Stop-Service here: it waits for the service to report STOPPED, and
    # a kernel driver whose file Defender has already quarantined never does -
    # the installer then hangs forever printing "waiting for the service".
    # sc.exe stop asks and returns; sc.exe delete succeeds even on a service
    # that refuses to stop, in which case Windows finishes the removal at the
    # next reboot. Either way the driver is gone and cannot be loaded again.
    Note '2/8 Removing the old WinRing0 driver, if present...'
    $legacyService = Get-Service -Name 'R0SystemWidget' -ErrorAction SilentlyContinue
    if ($legacyService) {
        & sc.exe stop 'R0SystemWidget' | Out-Null
        Start-Sleep -Milliseconds 600
        & sc.exe delete 'R0SystemWidget' | Out-Null
        $stillThere = Get-Service -Name 'R0SystemWidget' -ErrorAction SilentlyContinue
        if ($stillThere) {
            Note '      service R0SystemWidget marked for removal (completes at the next reboot).'
        }
        else {
            Note '      service R0SystemWidget deleted.'
        }
    }
    # The .sys file stays locked while the service sits in STOP_PENDING, so a
    # plain delete silently fails and the vulnerable driver survives on disk.
    # Hand it to Windows instead: MoveFileEx with DELAY_UNTIL_REBOOT queues the
    # deletion, and the file is gone before anything could load it again.
    $legacySys = Join-Path (Join-Path $env:ProgramFiles 'SystemWidget') 'SystemWidget.sys'
    if (Test-Path $legacySys) {
        Remove-Item $legacySys -Force -ErrorAction SilentlyContinue
        if (Test-Path $legacySys) {
            try {
                Add-Type -Namespace Win32 -Name Files -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool MoveFileEx(string existing, string newName, int flags);
'@ -ErrorAction Stop
                # 4 = MOVEFILE_DELAY_UNTIL_REBOOT, a null target means delete
                if ([Win32.Files]::MoveFileEx($legacySys, $null, 4)) {
                    Note '      SystemWidget.sys will be deleted at the next reboot.'
                }
            } catch { }
        }
    }

    Note '3/8 Building...'
    $framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
    if (-not (Test-Path (Join-Path $framework 'csc.exe'))) {
        $framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319'
    }
    $compiler = Join-Path $framework 'csc.exe'
    if (-not (Test-Path $compiler)) {
        Fail 'C# compiler (.NET Framework 4) not found.'
    }

    $temporaryExe = Join-Path $env:TEMP 'SystemWidget.exe'
    Remove-Item $temporaryExe -Force -ErrorAction SilentlyContinue
    $wpf = Join-Path $framework 'WPF'
    # /codepage:65001 is a safety net: the source is UTF-8 with a BOM, but an
    # editor that strips the BOM would otherwise mangle the translated strings.
    & $compiler /nologo /target:winexe /out:$temporaryExe /win32manifest:$manifest /codepage:65001 `
        /r:System.dll /r:System.Core.dll /r:System.Xaml.dll `
        /r:System.Runtime.Serialization.dll /r:Microsoft.CSharp.dll `
        /r:System.Management.dll `
        /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll `
        /r:"$here\lib\LibreHardwareMonitorLib.dll" `
        /r:"$wpf\PresentationFramework.dll" /r:"$wpf\PresentationCore.dll" `
        /r:"$wpf\WindowsBase.dll" $source
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $temporaryExe)) {
        Fail 'Build failed (see messages above).'
    }

    Note '4/8 Local signing certificate...'
    $subject = 'CN=SystemWidget Local'
    $certificate = Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
        Where-Object { $_.Subject -eq $subject -and $_.HasPrivateKey } |
        Select-Object -First 1
    if (-not $certificate) {
        $certificate = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject `
            -CertStoreLocation 'Cert:\LocalMachine\My' -NotAfter (Get-Date).AddYears(10)
    }

    Note '5/8 Trusting the certificate...'
    $certificateFile = Join-Path $env:TEMP 'SystemWidgetLocal.cer'
    Export-Certificate -Cert $certificate -FilePath $certificateFile | Out-Null
    Import-Certificate -FilePath $certificateFile `
        -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null
    Import-Certificate -FilePath $certificateFile `
        -CertStoreLocation 'Cert:\LocalMachine\TrustedPublisher' | Out-Null
    Remove-Item $certificateFile -Force -ErrorAction SilentlyContinue

    Note '6/8 Signing and installing...'
    $signature = Set-AuthenticodeSignature -FilePath $temporaryExe `
        -Certificate $certificate -HashAlgorithm SHA256
    if ($signature.Status -ne 'Valid') {
        Fail ('Invalid signature: ' + $signature.StatusMessage)
    }
    $destinationDirectory = Join-Path $env:ProgramFiles 'SystemWidget'
    New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
    Copy-Item $temporaryExe (Join-Path $destinationDirectory 'SystemWidget.exe') -Force
    Copy-Item $libFiles $destinationDirectory -Force
    Remove-Item $temporaryExe -Force -ErrorAction SilentlyContinue

    # LibreHardwareMonitor 0.9.6 reads the CPU sensor through PawnIO, the
    # signed driver that replaced WinRing0. PawnIO ships as its own installer,
    # so fetch the official signed build and run it quietly. Everything is
    # checked before anything executes: exact SHA-256 of the pinned release,
    # then the Authenticode signature. Without PawnIO the widget still runs -
    # the CPU thermometer simply stays blank.
    Note '7/8 CPU sensor driver (PawnIO)...'
    $pawnKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO'
    )
    $pawnInstalled = $false
    foreach ($pawnKey in $pawnKeys) {
        if (Test-Path $pawnKey) { $pawnInstalled = $true }
    }
    if ($pawnInstalled) {
        Note '      PawnIO already installed.'
    }
    else {
        $pawnUrl = 'https://github.com/namazso/PawnIO.Setup/releases/download/2.2.0/PawnIO_setup.exe'
        $pawnSha = '1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032'
        $pawnExe = Join-Path $env:TEMP 'PawnIO_setup.exe'
        try {
            Remove-Item $pawnExe -Force -ErrorAction SilentlyContinue
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $pawnUrl -OutFile $pawnExe -UseBasicParsing
            $hash = (Get-FileHash $pawnExe -Algorithm SHA256).Hash
            if ($hash -ne $pawnSha) { throw ('unexpected SHA-256: ' + $hash) }
            $pawnSignature = Get-AuthenticodeSignature $pawnExe
            if ($pawnSignature.Status -ne 'Valid') { throw ('signature ' + $pawnSignature.Status) }
            Write-Host ('      signed by ' + $pawnSignature.SignerCertificate.Subject)
            $run = Start-Process $pawnExe -ArgumentList '/quiet', '/norestart' -Wait -PassThru
            if ($run.ExitCode -ne 0 -and $run.ExitCode -ne 3010) {
                throw ('installer returned ' + $run.ExitCode)
            }
            Note '      PawnIO installed.'
        }
        catch {
            Note ('      PawnIO skipped (' + $_.Exception.Message + ').')
            Write-Host '      CPU thermometer stays blank; install PawnIO from https://pawnio.eu to enable it.'
        }
        finally {
            Remove-Item $pawnExe -Force -ErrorAction SilentlyContinue
        }
    }

    Note '8/8 Starting...'
    # Started from this elevated script, the widget gets the administrator
    # rights the embedded sensor library needs to read the CPU temperature.
    Start-Process (Join-Path $destinationDirectory 'SystemWidget.exe')
    if ($Quiet) {
        Note 'done - new version started'
        exit 0
    }
    Write-Host "`n[OK] System Widget is installed and running." -ForegroundColor Green
    Write-Host 'Right-click the widget for language, opacity, autostart and quit.'
    Read-Host 'Press Enter to close'
}
catch {
    Fail $_.Exception.Message
}
