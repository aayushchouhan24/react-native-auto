$ErrorActionPreference = 'Stop'

$platform = 'platforms;android-37.0'
$buildTools = 'build-tools;37.0.0'
$systemImage = 'system-images;android-37.0;default;x86_64'
$jdkUrl = 'https://aka.ms/download-jdk/microsoft-jdk-17-windows-x64.zip'
$toolsUrl = 'https://dl.google.com/android/repository/commandlinetools-win-14742923_latest.zip'
$toolsMajor = 20

# Full paths: Git for Windows can put its own tar first on PATH, and that one cannot read zip files.
$curl = "$env:SystemRoot\System32\curl.exe"
$tar = "$env:SystemRoot\System32\tar.exe"

function Assert-ExitCode([string]$Step) {
    if ($LASTEXITCODE -ne 0) { throw "$Step failed (exit code $LASTEXITCODE)." }
}

# Runs a program and returns its output, or $null when it cannot start.
function Get-Output([string]$File, [string[]]$Arguments) {
    # Windows PowerShell turns redirected stderr into errors, which 'Stop' would make fatal.
    $ErrorActionPreference = 'Continue'
    # Converting each line to text drops the error formatting it adds to them.
    try { return ((& $File @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n") } catch { return $null }
}

# Unpacks a zip that holds a single top-level folder, so that folder becomes $Destination.
function Install-Zip([string]$Url, [string]$Destination) {
    $stage = "$Destination.download"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force $stage | Out-Null
    & $curl -fL --retry 3 --progress-bar -o "$stage\package.zip" $Url
    Assert-ExitCode "Download of $Url"
    & $tar -xf "$stage\package.zip" -C $stage
    Assert-ExitCode "Extraction of $Url"
    $folder = Get-ChildItem $stage -Directory | Select-Object -First 1
    # Move-Item into an existing folder nests instead of replacing.
    if (Test-Path $Destination) { Remove-Item $Destination -Recurse -Force }
    Move-Item $folder.FullName $Destination
    Remove-Item $stage -Recurse -Force
}

# Runs the JDK, because a damaged one can still have all its files.
function Test-Jdk17([string]$Path) {
    return [bool]($Path -and ((Get-Output "$Path\bin\javac.exe" '-version') -match '(?m)^javac 17[.\s]'))
}

function Test-Tools([string]$Path) {
    if ((Get-Output "$Path\bin\sdkmanager.bat" '--version') -match '(?m)^(\d+)\.\d') { return [int]$Matches[1] -ge $toolsMajor }
    return $false
}

function Test-Adb { return [bool]((Get-Output "$sdk\platform-tools\adb.exe" '--version') -match 'Android Debug Bridge') }
function Test-Emulator { return [bool]((Get-Output "$sdk\emulator\emulator.exe" '-version') -match 'emulator version') }

function Test-Writable([string]$Path) {
    try {
        New-Item -ItemType Directory -Force $Path | Out-Null
        $probe = Join-Path $Path ".react-native-auto-$PID"
        [IO.File]::WriteAllText($probe, '')
        Remove-Item $probe -Force
        return $true
    } catch { return $false }
}

function Install-Packages([string[]]$Packages) {
    # Inner quotes keep cmd.exe from splitting the names at each semicolon.
    $quoted = @($Packages | ForEach-Object { "`"$_`"" })
    & "$toolsDir\bin\sdkmanager.bat" @quoted | Out-Host
    if ($LASTEXITCODE -eq 0) { return }
    # A running adb locks its own files, and it restarts by itself when needed.
    Write-Host 'Install failed. Stopping adb and trying once more...'
    Get-Output "$sdk\platform-tools\adb.exe" 'kill-server' | Out-Null
    & "$toolsDir\bin\sdkmanager.bat" @quoted | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Android SDK package install failed. Close Android Studio and running emulators, check your disk space and internet or proxy, then run this again.' }
}

function Approve-Licenses {
    # A pipe from PowerShell adds hidden bytes before the first answer in UTF-8 consoles, so cmd.exe reads a file instead.
    $answers = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($answers, "y`r`n" * 100)
        # Variables keep paths with spaces or symbols safe inside the command.
        $env:RN_AUTO_TOOL = "$toolsDir\bin\sdkmanager.bat"
        $env:RN_AUTO_ANSWERS = $answers
        & "$env:SystemRoot\System32\cmd.exe" /d /c '"%RN_AUTO_TOOL%" --licenses < "%RN_AUTO_ANSWERS%"' | Out-Null
    } finally { Remove-Item $answers -Force }
    if (-not (Test-Path "$sdk\licenses\android-sdk-license")) { throw "Could not accept the Android SDK licenses. Run this, then try again: $toolsDir\bin\sdkmanager.bat --licenses" }
}

function Add-UserPath([string[]]$Entries) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
    # Read unexpanded so existing entries such as %USERPROFILE%\bin survive.
    $current = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $parts = @($current -split ';' | Where-Object { $_ })
    $missing = @($Entries | Where-Object { $parts -notcontains $_ })
    if ($missing.Count) { $key.SetValue('Path', (($parts + $missing) -join ';'), 'ExpandString') }
    $key.Close()
}

Write-Host "`n[1/4] JDK 17"
Get-Output $curl @('-sfIL', '--retry', '2', '-m', '30', 'https://dl.google.com/android/repository/repository2-3.xml') | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Cannot reach dl.google.com. Check your internet connection, firewall or proxy, then run this again.' }

$arm = $false
try {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $arm = $cpu.Architecture -eq 12
    # Windows reports the firmware setting as off while a hypervisor is running.
    if (-not $arm -and -not $cpu.VirtualizationFirmwareEnabled -and -not (Get-CimInstance Win32_ComputerSystem).HypervisorPresent) {
        Write-Host 'Warning: virtualization is off, so the emulator will not start. Turn on Intel VT-x or AMD-V (SVM) in your BIOS. A connected phone works without it.'
    }
} catch { Write-Host 'Could not read the processor details. Continuing.' }

$jdk = "$env:LOCALAPPDATA\Programs\jdk-17"
$candidates = @($env:JAVA_HOME, $jdk) + @(Get-ChildItem "$env:ProgramFiles\*\*jdk*17*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
$javaHome = $candidates | Where-Object { Test-Jdk17 $_ } | Select-Object -First 1
if ($javaHome) {
    Write-Host "Already installed: $javaHome"
} else {
    Install-Zip $jdkUrl $jdk
    if (-not (Test-Jdk17 $jdk)) { throw "The new JDK in $jdk does not run. Antivirus software may be blocking it." }
    $javaHome = $jdk
}
if ($env:JAVA_HOME -and $env:JAVA_HOME -ne $javaHome) {
    Write-Host "Changing your JAVA_HOME. The old value was: $env:JAVA_HOME"
}
$env:JAVA_HOME = $javaHome

Write-Host "`n[2/4] Android command-line tools"
$defaultSdk = "$env:LOCALAPPDATA\Android\Sdk"
$sdk = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, $defaultSdk) | Where-Object { $_ } | Select-Object -First 1
$sdk = $sdk.TrimEnd('\')
if (-not (Test-Writable $sdk)) {
    Write-Host "Cannot write to $sdk, so the SDK goes to $defaultSdk"
    $sdk = $defaultSdk
    if (-not (Test-Writable $sdk)) { throw "Cannot write to $sdk either." }
}
$toolsDir = "$sdk\cmdline-tools\latest"
if (Test-Tools $toolsDir) {
    Write-Host "Already installed: $toolsDir"
} else {
    Install-Zip $toolsUrl $toolsDir
    if (-not (Test-Tools $toolsDir)) { throw "The new Android tools in $toolsDir do not run." }
}

$paths = @("$javaHome\bin", "$toolsDir\bin", "$sdk\platform-tools", "$sdk\emulator")
Add-UserPath $paths
# These calls also tell Windows to refresh the environment, which covers the Path change above.
[Environment]::SetEnvironmentVariable('JAVA_HOME', $javaHome, 'User')
[Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'User')
# Android builds stop when this older variable names a different SDK.
if ($env:ANDROID_SDK_ROOT -and $env:ANDROID_SDK_ROOT.TrimEnd('\') -ne $sdk) {
    Write-Host "Changing your ANDROID_SDK_ROOT. The old value was: $env:ANDROID_SDK_ROOT"
    [Environment]::SetEnvironmentVariable('ANDROID_SDK_ROOT', $sdk, 'User')
    $env:ANDROID_SDK_ROOT = $sdk
}
$env:ANDROID_HOME = $sdk
$env:Path = ($paths -join ';') + ";$env:Path"

Write-Host "`n[3/4] Android SDK packages"
Approve-Licenses
$packages = @($platform, $buildTools, 'platform-tools')
if (-not $arm) { $packages += 'emulator', $systemImage }
Install-Packages $packages

# sdkmanager skips a damaged package that it already recorded, so remove it first.
if (-not (Test-Adb)) {
    Write-Host 'Repairing adb...'
    if (Test-Path "$sdk\platform-tools") { Remove-Item "$sdk\platform-tools" -Recurse -Force }
    Install-Packages 'platform-tools'
}
if (-not $arm -and -not (Test-Emulator)) {
    Write-Host 'Repairing the emulator...'
    if (Test-Path "$sdk\emulator") { Remove-Item "$sdk\emulator" -Recurse -Force }
    Install-Packages 'emulator'
}

if ($arm) {
    Write-Host 'Google has no Android emulator for Windows on ARM. Connect a phone to run your app.'
} else {
    # avdmanager lists only working devices. A broken one keeps its name, so try the next name and leave its data alone.
    $names = 'my_avd', 'my_avd_2', 'my_avd_3'
    $avd = @(& "$toolsDir\bin\avdmanager.bat" list avd -c) | Where-Object { $names -contains $_ } | Select-Object -First 1
    if ($avd) {
        Write-Host "Emulator $avd already exists"
    } else {
        foreach ($name in $names) {
            & "$toolsDir\bin\avdmanager.bat" create avd -n $name -k "`"$systemImage`"" -d pixel_4
            if ($LASTEXITCODE -eq 0) { $avd = $name; break }
        }
        if (-not $avd) { throw 'Emulator creation failed.' }
    }
}

Write-Host "`n[4/4] Checking the setup"
if (-not (Test-Jdk17 $javaHome)) { throw 'JDK check failed.' }
if (-not (Test-Adb)) { throw 'adb check failed.' }
if (-not $arm) {
    if (-not (Test-Emulator)) { throw 'Emulator check failed.' }
    Get-Output "$sdk\emulator\emulator.exe" '-accel-check' | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'Warning: the emulator has no hardware acceleration. Turn on virtualization in your BIOS and "Windows Hypervisor Platform" in Windows Features, then restart. A connected phone works without it.'
    }
}

# The CLI reads this to create an app without a new terminal.
if ($env:RN_AUTO_ENV) { [IO.File]::WriteAllText($env:RN_AUTO_ENV, "$javaHome`n$sdk`n") }

Write-Host "`nSetup complete. Open a new terminal to use the new variables."
