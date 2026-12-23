#Requires -Version 5.1
# termi_theme.ps1: TermiTheme for Windows. Run it through termi-theme.cmd,
# which works from both cmd and PowerShell.
#
# Themes Windows Terminal (all open windows change right away) and the classic
# console that cmd and PowerShell windows use outside Windows Terminal (new
# windows only). Keep THEMES in step with termi_theme.py.

$ErrorActionPreference = 'Stop'
$Version = '1.1.0'
$E = [char]27

# palette: black red green yellow blue magenta cyan white, then bright versions
$Themes = [ordered]@{
    matrix    = @{ About = 'Classic green phosphor on black'; Bg = '#000000'; Fg = '#00ff41'
        Palette = -split '#0d0208 #ff3b3b #00c936 #b6e300 #00a86b #5fd38d #2ee6a6 #b8f5c4 #3f6b4a #ff6b6b #00ff41 #dcff50 #19e68c #8dffb5 #7dffd0 #eaffee' }
    ghost     = @{ About = 'Icy cyan on midnight blue'; Bg = '#050b14'; Fg = '#9be8ff'
        Palette = -split '#0a1422 #ff5370 #2ee6a6 #ffd166 #3fa7ff #b18cff #00e5ff #cfeefc #4d6a88 #ff7d93 #6dffc8 #ffe29a #7cc4ff #cdb3ff #7af2ff #ffffff' }
    bloodmoon = @{ About = 'Red team crimson on black'; Bg = '#0a0000'; Fg = '#ff5c5c'
        Palette = -split '#1a0505 #ff2222 #c9a227 #ff9f1c #ff6b6b #e0529c #ff8c69 #f5cccc #7d4545 #ff5555 #e8c547 #ffbf69 #ff9494 #ff85c0 #ffb199 #fff0f0' }
    cyberpunk = @{ About = 'Neon pink and cyan on deep purple'; Bg = '#0d0221'; Fg = '#f2e9ff'
        Palette = -split '#1b0b3b #ff2a6d #05ffa1 #fcee0c #2d9bff #ff4fd8 #01f9ff #d9cdf5 #6b5a99 #ff6b98 #6dffc6 #fff66b #7abfff #ff8ae6 #83fcff #ffffff' }
    amber     = @{ About = '1980s amber CRT monitor'; Bg = '#0f0800'; Fg = '#ffb000'
        Palette = -split '#1c1000 #ff5a36 #d4a017 #ffcc33 #e08e00 #ff8c42 #f0c060 #ffe0a3 #7f6030 #ff8566 #f2c230 #ffdd66 #ffae33 #ffab73 #ffd98a #fff4db' }
    'hackers-pub' = @{ About = 'Neon hacker den: green with electric accents'; Bg = '#0a0d0f'; Fg = '#39ff14'
        Palette = -split '#151b20 #ff2e5f #39ff14 #ffe740 #00a8ff #ff2bd6 #00f0ff #c5d1db #56636e #ff6b8f #8aff6e #fff38a #5cc8ff #ff7ae6 #73f7ff #ffffff' }
}

$StateDir = Join-Path $env:LOCALAPPDATA 'termi-theme'
$BackupFile = Join-Path $StateDir 'backup.json'
$InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\termi-theme'
$ConsoleRoot = 'Registry::HKEY_CURRENT_USER\Console'
$WtNames = 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white'
# The classic console orders its 16 colors differently: console slot -> palette index
$ConsoleOrder = 0, 4, 2, 6, 1, 5, 3, 7, 8, 12, 10, 14, 9, 13, 11, 15

$Banner = @'
 _____                   _     _____ _
|_   _|__ _ __ _ __ ___ (_)   |_   _| |__   ___ _ __ ___   ___
  | |/ _ \ '__| '_ ` _ \| |_____| | | '_ \ / _ \ '_ ` _ \ / _ \
  | |  __/ |  | | | | | | |_____| | | | | |  __/ | | | | |  __/
  |_|\___|_|  |_| |_| |_|_|     |_| |_| |_|\___|_| |_| |_|\___|
'@

function Say([string]$text) { [Console]::Out.WriteLine($text) }
function Warn([string]$text) { [Console]::Error.WriteLine($text) }

function Get-Rgb([string]$hex) {
    foreach ($i in 1, 3, 5) { [Convert]::ToInt32($hex.Substring($i, 2), 16) }
}

function Write-Utf8([string]$path, [string]$text) {
    [IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding $false))
}

# --- Windows API: color escape codes in the classic console, PATH refresh ---

function Get-Native {
    if (-not ('TermiTheme.Native' -as [type])) {
        Add-Type -Namespace TermiTheme -Name Native -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int handle);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr handle, out uint mode);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr handle, uint mode);
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, UIntPtr wParam,
    string lParam, uint flags, uint timeout, out UIntPtr result);
'@
    }
}

function Enable-VT {
    # Windows Terminal always understands escape codes; the classic console
    # needs them switched on.
    if ($env:WT_SESSION -or -not $IsWindowsHost) { return }
    try {
        Get-Native
        $handle = [TermiTheme.Native]::GetStdHandle(-11)
        [uint32]$mode = 0
        if ([TermiTheme.Native]::GetConsoleMode($handle, [ref]$mode)) {
            [void][TermiTheme.Native]::SetConsoleMode($handle, $mode -bor 4)
        }
    } catch { }
}

function Send-EnvChange {
    # Tells Explorer the user PATH changed, so new windows see it.
    try {
        Get-Native
        $result = [UIntPtr]::Zero
        [void][TermiTheme.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero,
            'Environment', 2, 5000, [ref]$result)
    } catch { }
}

# --- backup -----------------------------------------------------------------

function Read-Backup {
    $backup = @{ current = $null; terminal = @(); console = @() }
    if (Test-Path -LiteralPath $BackupFile) {
        $data = ConvertFrom-Json ([IO.File]::ReadAllText($BackupFile))
        $backup.current = $data.current
        $backup.terminal = @($data.terminal | Where-Object { $_ })
        $backup.console = @($data.console | Where-Object { $_ })
    }
    $backup
}

function Save-Backup($backup) {
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    Write-Utf8 $BackupFile (ConvertTo-Json $backup -Depth 10)
}

# --- Windows Terminal -------------------------------------------------------

function Get-WtTargets {
    $base = $env:LOCALAPPDATA
    $packaged = { param($package) [IO.Path]::Combine($base, 'Packages', $package, 'LocalState', 'settings.json') }
    @(
        @{ Label = 'Windows Terminal'; Path = & $packaged 'Microsoft.WindowsTerminal_8wekyb3d8bbwe' }
        @{ Label = 'Windows Terminal Preview'; Path = & $packaged 'Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe' }
        @{ Label = 'Windows Terminal'; Path = [IO.Path]::Combine($base, 'Microsoft', 'Windows Terminal', 'settings.json') }
    ) | Where-Object { Test-Path -LiteralPath $_.Path }
}

function Remove-JsonExtras([string]$text, [bool]$commas) {
    # Windows Terminal allows comments and trailing commas in settings.json;
    # ConvertFrom-Json in PowerShell 5.1 does not. Strings are left untouched.
    $out = New-Object System.Text.StringBuilder $text.Length
    $i = 0; $n = $text.Length; $inString = $false
    while ($i -lt $n) {
        $c = $text[$i]
        if ($inString) {
            [void]$out.Append($c)
            if ($c -eq [char]'\' -and $i + 1 -lt $n) { [void]$out.Append($text[$i + 1]); $i += 2; continue }
            if ($c -eq [char]'"') { $inString = $false }
            $i++; continue
        }
        if ($c -eq [char]'"') { $inString = $true }
        elseif (-not $commas -and $c -eq [char]'/' -and $i + 1 -lt $n -and $text[$i + 1] -eq [char]'/') {
            while ($i -lt $n -and $text[$i] -ne [char]"`n") { $i++ }
            continue
        }
        elseif (-not $commas -and $c -eq [char]'/' -and $i + 1 -lt $n -and $text[$i + 1] -eq [char]'*') {
            $end = $text.IndexOf('*/', $i + 2)
            $i = if ($end -lt 0) { $n } else { $end + 2 }
            continue
        }
        elseif ($commas -and $c -eq [char]',') {
            $j = $i + 1
            while ($j -lt $n -and [char]::IsWhiteSpace($text[$j])) { $j++ }
            if ($j -lt $n -and ($text[$j] -eq [char]'}' -or $text[$j] -eq [char]']')) { $i++; continue }
        }
        [void]$out.Append($c); $i++
    }
    $out.ToString()
}

function Read-Jsonc([string]$path) {
    $text = Remove-JsonExtras ([IO.File]::ReadAllText($path)) $false
    ConvertFrom-Json (Remove-JsonExtras $text $true)
}

function Set-Prop($object, [string]$name, $value) {
    # Changes a property in place (keeping its position) or adds it at the end.
    $property = $object.PSObject.Properties[$name]
    if ($property) { $property.Value = $value }
    else { Add-Member -InputObject $object -NotePropertyName $name -NotePropertyValue $value }
}

function Get-WtDefaults($settings) {
    $profiles = $settings.profiles
    if ($profiles -is [array]) { throw 'its profiles use an old format; update Windows Terminal first' }
    if ($null -eq $profiles) { $profiles = [pscustomobject]@{}; Set-Prop $settings 'profiles' $profiles }
    if ($null -eq $profiles.defaults) { Set-Prop $profiles 'defaults' ([pscustomobject]@{}) }
    $profiles.defaults
}

function Get-OtherSchemes($settings) {
    $settings.schemes | Where-Object { $_ -and $_.name -notlike 'TermiTheme *' }
}

function New-WtScheme([string]$schemeName, $theme) {
    $scheme = [ordered]@{
        name = $schemeName; background = $theme.Bg; foreground = $theme.Fg
        cursorColor = $theme.Fg; selectionBackground = $theme.Palette[8]
    }
    for ($i = 0; $i -lt 8; $i++) {
        $scheme[$WtNames[$i]] = $theme.Palette[$i]
        $scheme['bright' + $WtNames[$i].Substring(0, 1).ToUpper() + $WtNames[$i].Substring(1)] = $theme.Palette[$i + 8]
    }
    [pscustomobject]$scheme
}

function Set-WtTheme($target, [string]$name, $theme, $backup) {
    # Returns how many profiles set their own color scheme (and so keep it).
    $path = $target.Path
    $settings = Read-Jsonc $path
    $defaults = Get-WtDefaults $settings
    if (-not ($backup.terminal | Where-Object { $_.path -eq $path })) {
        # Remember the original once, so 'reset' returns to the true original.
        $original = $defaults.PSObject.Properties['colorScheme']
        $backup.terminal = @($backup.terminal) + [pscustomobject]@{
            path = $path; had = [bool]$original; scheme = $(if ($original) { $original.Value })
        }
        $copy = "$path.termi-theme-backup"
        if (-not (Test-Path -LiteralPath $copy)) { Copy-Item -LiteralPath $path -Destination $copy }
        Save-Backup $backup
    }
    $schemeName = "TermiTheme $name"
    Set-Prop $settings 'schemes' (@(Get-OtherSchemes $settings) + (New-WtScheme $schemeName $theme))
    Set-Prop $defaults 'colorScheme' $schemeName
    Write-Utf8 $path (ConvertTo-Json $settings -Depth 100)
    @($settings.profiles.list | Where-Object { $_ -and $_.PSObject.Properties['colorScheme'] }).Count
}

function Reset-WtTheme($entry) {
    if (-not (Test-Path -LiteralPath $entry.path)) { return }
    $settings = Read-Jsonc $entry.path
    Set-Prop $settings 'schemes' @(Get-OtherSchemes $settings)
    $defaults = Get-WtDefaults $settings
    if ($entry.had) { Set-Prop $defaults 'colorScheme' $entry.scheme }
    else { $defaults.PSObject.Properties.Remove('colorScheme') }
    Write-Utf8 $entry.path (ConvertTo-Json $settings -Depth 100)
}

# --- classic console (cmd and PowerShell windows outside Windows Terminal) ---

function Get-ConsoleKeys {
    # The main key plus per-program keys, which override it. %%Startup holds
    # the default-terminal choice, not colors.
    if (-not (Test-Path -LiteralPath $ConsoleRoot)) { New-Item -Path $ConsoleRoot -Force | Out-Null }
    $ConsoleRoot
    Get-ChildItem -LiteralPath $ConsoleRoot | Where-Object { $_.PSChildName -notlike '%%*' } |
        ForEach-Object { "$ConsoleRoot\$($_.PSChildName)" }
}

function Get-ConsoleValues($theme) {
    # Colors are stored as 0x00BBGGRR. Slot 0 is the background and slot 7 the
    # text color, picked by ScreenColors = 0x07.
    $values = [ordered]@{}
    for ($slot = 0; $slot -lt 16; $slot++) {
        $color = switch ($slot) { 0 { $theme.Bg } 7 { $theme.Fg } default { $theme.Palette[$ConsoleOrder[$slot]] } }
        $r, $g, $b = Get-Rgb $color
        $values['ColorTable{0:D2}' -f $slot] = $r + ($g -shl 8) + ($b -shl 16)
    }
    $values['ScreenColors'] = 0x07
    $values
}

function Set-ConsoleTheme($theme, $backup) {
    $values = Get-ConsoleValues $theme
    $keys = @(Get-ConsoleKeys)
    $known = @{}
    foreach ($entry in $backup.console) { $known["$($entry.key)|$($entry.name)"] = $true }
    $added = $false
    foreach ($key in $keys) {
        $item = Get-Item -LiteralPath $key
        foreach ($name in $values.Keys) {
            if (-not $known.ContainsKey("$key|$name")) {
                $backup.console = @($backup.console) + [pscustomobject]@{ key = $key; name = $name; value = $item.GetValue($name) }
                $added = $true
            }
        }
    }
    if ($added) { Save-Backup $backup }
    foreach ($key in $keys) {
        foreach ($name in $values.Keys) {
            Set-ItemProperty -LiteralPath $key -Name $name -Value $values[$name] -Type DWord
        }
    }
}

# --- commands ---------------------------------------------------------------

function Show-Help {
    Say @'
Usage: termi-theme [command]

  (no command)    open the menu
  list            show all themes
  apply <theme>   apply a theme, e.g. termi-theme apply matrix
  reset           restore your original colors
  rain            matrix rain (press any key to stop)
  install         copy termi-theme to your user folder and add it to PATH
  uninstall       reset colors and remove termi-theme
  help            show this help
  --version       show the version
'@
}

function Show-List {
    Enable-VT
    $current = (Read-Backup).current
    foreach ($name in $Themes.Keys) {
        $theme = $Themes[$name]
        $swatch = ''
        foreach ($color in @($theme.Bg, $theme.Fg) + $theme.Palette[1..6]) {
            $r, $g, $b = Get-Rgb $color
            $swatch += "$E[48;2;$r;$g;${b}m  "
        }
        $mark = if ($current -eq $name) { '*' } else { ' ' }
        Say ("{0} {1,-11} {2}$E[0m  {3}" -f $mark, $name, $swatch, $theme.About)
    }
}

function Invoke-Apply([string]$name) {
    if (-not $IsWindowsHost) { Warn 'termi_theme.ps1 is for Windows. On Linux use termi-theme.'; return 1 }
    $theme = $Themes[$name]
    $backup = Read-Backup
    $done = New-Object System.Collections.Generic.List[string]
    $failed = $false
    foreach ($target in @(Get-WtTargets)) {
        try {
            $own = Set-WtTheme $target $name $theme $backup
            if (-not $done.Contains($target.Label)) { $done.Add($target.Label) }
            if ($own -gt 0) { Warn "Note: $own $($target.Label) profile(s) set their own color scheme and keep it." }
        } catch {
            $failed = $true
            Warn "Could not theme $($target.Label): $($_.Exception.Message)"
        }
    }
    try {
        Set-ConsoleTheme $theme $backup
        $done.Add('the classic console')
    } catch {
        $failed = $true
        Warn "Could not theme the classic console: $($_.Exception.Message)"
    }
    if ($done.Count -eq 0) { Warn 'No terminal could be themed.'; return 1 }
    $backup.current = $name
    Save-Backup $backup
    Say "Theme '$name' applied to $($done -join ' and ')."
    if ($done -like 'Windows Terminal*') { Say 'Windows Terminal changes right away.' }
    Say 'For cmd and PowerShell windows outside Windows Terminal, open a new window to see it.'
    [int]$failed
}

function Invoke-Reset {
    if (-not (Test-Path -LiteralPath $BackupFile)) {
        Say 'Nothing to reset: no theme has been applied.'
        return 0
    }
    $backup = Read-Backup
    foreach ($entry in $backup.terminal) { Reset-WtTheme $entry }
    foreach ($entry in $backup.console) {
        if (-not (Test-Path -LiteralPath $entry.key)) { continue }
        if ($null -eq $entry.value) {
            Remove-ItemProperty -LiteralPath $entry.key -Name $entry.name -ErrorAction SilentlyContinue
        } else {
            Set-ItemProperty -LiteralPath $entry.key -Name $entry.name -Value ([int]$entry.value) -Type DWord
        }
    }
    Remove-Item -LiteralPath $BackupFile
    Say 'Original terminal colors restored.'
    0
}

function Start-Rain {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        Warn 'rain needs an interactive terminal'
        return 1
    }
    Enable-VT
    $chars = '01ABCDEF$#@%&*+=<>?/'
    $rows = [Console]::WindowHeight
    $cols = [Console]::WindowWidth
    $random = New-Object System.Random
    $drops = @{}
    for ($x = 1; $x -le $cols; $x += 2) { $drops[$x] = $random.Next(1, $rows + 1) }
    $ctrlC = [Console]::TreatControlCAsInput
    [Console]::TreatControlCAsInput = $true   # Ctrl+C stops it like any other key
    [Console]::Write("$E[?1049h$E[?25l$E[2J")
    try {
        while (-not [Console]::KeyAvailable) {
            $frame = New-Object System.Text.StringBuilder
            for ($x = 1; $x -le $cols; $x += 2) {
                $y = $drops[$x]
                # bright head, green body behind it, erased tail
                if ($y -ge 1 -and $y -le $rows) {
                    [void]$frame.Append("$E[$y;${x}H$E[1;97m").Append($chars[$random.Next($chars.Length)])
                }
                if ($y -gt 1 -and $y - 1 -le $rows) {
                    [void]$frame.Append("$E[$($y - 1);${x}H$E[0;32m").Append($chars[$random.Next($chars.Length)])
                }
                $tail = $y - 14
                if ($tail -ge 1 -and $tail -le $rows) { [void]$frame.Append("$E[$tail;${x}H ") }
                $drops[$x] = if ($tail -gt $rows) { 1 - $random.Next(10) } else { $y + 1 }
            }
            [Console]::Write($frame.ToString())
            Start-Sleep -Milliseconds 50
        }
        [void][Console]::ReadKey($true)
    } finally {
        [Console]::Write("$E[0m$E[?25h$E[?1049l")
        [Console]::TreatControlCAsInput = $ctrlC
    }
    0
}

function Show-Menu {
    Enable-VT
    Say "$E[1;32m$Banner$E[0m"
    Show-List
    Say ''
    $names = @($Themes.Keys)
    for ($i = 0; $i -lt $names.Count; $i++) { Say ('  [{0}] {1}' -f ($i + 1), $names[$i]) }
    Say "  [m] matrix rain`n  [r] reset to original`n  [q] quit`n"
    [Console]::Out.Write('termi-theme > ')
    $choice = [Console]::In.ReadLine()
    if ($null -eq $choice) { return 0 }
    $choice = $choice.Trim()
    if ($choice -eq 'm') { return Start-Rain }
    if ($choice -eq 'r') { return Invoke-Reset }
    if ($choice -eq 'q' -or $choice -eq '') { return 0 }
    if ($choice -match '^[1-9]$' -and [int]$choice -le $names.Count) {
        return Invoke-Apply $names[[int]$choice - 1]
    }
    Warn "Unknown choice: $choice"
    1
}

function Get-UserPath {
    @((Get-Item -LiteralPath 'Registry::HKEY_CURRENT_USER\Environment').GetValue(
            'Path', '', 'DoNotExpandEnvironmentNames') -split ';' | Where-Object { $_ })
}

function Set-UserPath([string[]]$parts) {
    Set-ItemProperty -LiteralPath 'Registry::HKEY_CURRENT_USER\Environment' -Name Path `
        -Value ($parts -join ';') -Type ExpandString
    Send-EnvChange
}

function Install-Self {
    if (-not $IsWindowsHost) { Warn 'install is for Windows only.'; return 1 }
    $here = Split-Path -Parent $PSCommandPath
    if ($here -ne $InstallDir) {
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        foreach ($file in 'termi_theme.ps1', 'termi-theme.cmd') {
            Copy-Item -LiteralPath (Join-Path $here $file) -Destination $InstallDir -Force
        }
    }
    $parts = Get-UserPath
    if ($parts -notcontains $InstallDir) { Set-UserPath ($parts + $InstallDir) }
    Say "Installed to $InstallDir"
    Say 'Open a new cmd or PowerShell window, then run: termi-theme'
    0
}

function Uninstall-Self {
    if (-not $IsWindowsHost) { Warn 'uninstall is for Windows only.'; return 1 }
    if (Test-Path -LiteralPath $BackupFile) { [void](Invoke-Reset) }
    $parts = Get-UserPath
    if ($parts -contains $InstallDir) { Set-UserPath @($parts | Where-Object { $_ -ne $InstallDir }) }
    if (Test-Path -LiteralPath $InstallDir) { Remove-Item -LiteralPath $InstallDir -Recurse -Force }
    if ((Test-Path -LiteralPath $StateDir) -and -not (Get-ChildItem -LiteralPath $StateDir)) {
        Remove-Item -LiteralPath $StateDir
    }
    Say 'TermiTheme removed.'
    0
}

# --- main -------------------------------------------------------------------

$IsWindowsHost = [Environment]::OSVersion.Platform -eq 'Win32NT'
if ($PSVersionTable.PSVersion.Major -lt 6) {
    # Stops PowerShell 5.1 from writing arrays as {"value": [...], "Count": n}.
    Remove-TypeData -TypeName System.Array -ErrorAction SilentlyContinue
}

$argv = @($args)
$command = if ($argv.Count) { [string]$argv[0] } else { 'menu' }
try {
    $code = switch ($command) {
        'menu' { Show-Menu }
        'list' { Show-List; 0 }
        'names' { foreach ($name in $Themes.Keys) { Say $name }; 0 }
        'apply' {
            $name = if ($argv.Count -gt 1) { ([string]$argv[1]).ToLower() } else { '' }
            if ($Themes.Contains($name)) { Invoke-Apply $name }
            else { Warn "Choose a theme: $(@($Themes.Keys) -join ', ')"; 2 }
        }
        'reset' { Invoke-Reset }
        'rain' { Start-Rain }
        'install' { Install-Self }
        'uninstall' { Uninstall-Self }
        { $_ -in 'help', '-h', '--help', '/?' } { Show-Help; 0 }
        '--version' { Say "termi-theme $Version"; 0 }
        default { Show-Help; 2 }
    }
    exit [int]$code
} catch {
    Warn "termi-theme: $($_.Exception.Message)"
    exit 1
}
