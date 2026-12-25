#Requires -Version 5.1
# termi_theme.ps1: TermiTheme for Windows. Run it through termi-theme.cmd,
# which works from both cmd and PowerShell.
#
# Themes Windows Terminal (all open windows change right away) and the classic
# console that cmd and PowerShell windows use outside Windows Terminal (new
# windows only). Themes and logo art come from themes.json and art.json, shared
# with the Linux version. This file stays ASCII: other characters are built
# with [char], so Windows PowerShell 5.1 reads it correctly.

$ErrorActionPreference = 'Stop'
$Version = '2.1.0'
$Url = 'github.com/brianmagala/termi-theme'
$E = [char]27
$Here = Split-Path -Parent $PSCommandPath

function Get-Dir([string]$value, [string]$fallback) { if ($value) { $value } else { $fallback } }
$LocalData = Get-Dir $env:LOCALAPPDATA ([IO.Path]::Combine($HOME, '.local', 'share'))
$RoamingData = Get-Dir $env:APPDATA ([IO.Path]::Combine($HOME, '.config'))
$StateDir = Join-Path $LocalData 'termi-theme'
$BackupFile = Join-Path $StateDir 'backup.json'
$InstallDir = [IO.Path]::Combine($LocalData, 'Programs', 'termi-theme')
$UserDir = Join-Path $RoamingData 'termi-theme'
$UserThemes = Join-Path $UserDir 'themes'
$SettingsFile = Join-Path $UserDir 'config.json'
$ConsoleRoot = 'Registry::HKEY_CURRENT_USER\Console'
$EnvKey = 'Registry::HKEY_CURRENT_USER\Environment'
$WtNames = 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white'
$AnsiNames = 'black', 'red', 'green', 'yellow', 'blue', 'magenta', 'cyan', 'white'
# The classic console orders its 16 colors differently: console slot -> palette index
$ConsoleOrder = 0, 4, 2, 6, 1, 5, 3, 7, 8, 12, 10, 14, 9, 13, 11, 15
$Formats = 'kitty', 'alacritty', 'konsole', 'xfce4', 'windows-terminal', 'wezterm', 'iterm2', 'vscode', 'xresources', 'termux'
$Commands = 'list', 'apply', 'install', 'preview', 'random', 'reset', 'export', 'create', 'import', 'splash',
    'prompt', 'auto', 'snake', 'doctor', 'completion', 'setup', 'uninstall', 'help'

# Characters outside ASCII, by code point.
$Ch = @{
    Block = [string][char]0x2588; Upper = [string][char]0x2580; Dot = [string][char]0x00B7
    Arrow = [string][char]0x25BA; Bullet = [string][char]0x25CF; Line = [string][char]0x2500
    Corner = [string][char]0x250C; Foot = [string][char]0x2514; Bar = [string][char]0x2502
    Shade = [string][char]0x2591; Up = [string][char]0x2191; Down = [string][char]0x2193
    Times = [string][char]0x00D7; Cut = [string][char]0x2026
}

# --- colors: everything wears one theme --------------------------------------
$TcCache = @{}
function Tc([string]$fg, [string]$bg, [switch]$Bold) {
    $key = "$fg$bg$Bold"
    if (-not $TcCache.ContainsKey($key)) {
        $r, $g, $b = Get-Rgb $fg
        $r2, $g2, $b2 = Get-Rgb $bg
        $TcCache[$key] = "$E[0;$(if ($Bold) { '1;' })38;2;$r;$g;$b;48;2;$r2;$g2;${b2}m"
    }
    $TcCache[$key]
}
function Get-Ink([string]$color, [switch]$Bold) {
    # A #rrggbb text color on the terminal's own background.
    $r, $g, $b = Get-Rgb $color
    "$E[0;$(if ($Bold) { '1;' })38;2;$r;$g;${b}m"
}
function Get-Mix([string]$a, [string]$b, [double]$part) {
    # The color that lies part of the way from $a to $b.
    $x = @(Get-Rgb $a); $y = @(Get-Rgb $b)
    '#{0:x2}{1:x2}{2:x2}' -f @(foreach ($i in 0, 1, 2) { [int][math]::Round($x[$i] + ($y[$i] - $x[$i]) * $part) })
}
function Get-Gradient([string[]]$stops, [int]$n) {
    for ($i = 0; $i -lt $n; $i++) {
        $at = $i * ($stops.Count - 1) / [math]::Max($n - 1, 1)
        $k = [math]::Min([int][math]::Floor($at), $stops.Count - 2)
        Get-Mix $stops[$k] $stops[$k + 1] ($at - $k)
    }
}
$DefaultTheme = 'hackers-pub'
$TrailLength = 18

function Set-Look($theme) {
    # Makes every style the menu, the boot screen and the snake are drawn with
    # from one theme, so a theme looks like itself everywhere.
    $p = $theme.Palette; $bg = $theme.Bg; $fg = $theme.Fg
    # The color people know the theme by: the first vivid one of these.
    $accent = $fg
    foreach ($color in $theme.Cursor, $fg, $p[5]) {
        $range = Get-Rgb $color | Measure-Object -Maximum -Minimum
        if ($range.Maximum - $range.Minimum -ge 96) { $accent = $color; break }
    }
    $second = $p[6]; $white = $p[15]
    $script:Look = @{ Bg = $bg; Fg = $fg; Accent = $accent; Second = $second; Red = $p[9]; White = $white
        Logo = @(Get-Gradient @($second, $accent) 6)
        Glitch = @($p[9], $accent, $second, $white, $p[13])
        Life = @($accent, (Get-Mix $bg $accent 0.35), (Get-Mix $bg $fg 0.08))   # alive, just died, empty
        Chosen = (Get-Mix $bg $accent 0.28); Chrome = (Get-Mix $bg $fg 0.18) }
    $script:CText = Tc $fg $bg; $script:CSoft = Tc (Get-Mix $bg $fg 0.85) $bg
    $script:CDim = Tc (Get-Mix $bg $fg 0.55) $bg; $script:CDark = Tc (Get-Mix $bg $fg 0.24) $bg
    $script:CShadow = Tc (Get-Mix $bg $fg 0.16) $bg; $script:CBase = Tc (Get-Mix $bg $accent 0.45) $bg
    $script:CAccent = Tc $accent $bg; $script:CAccentB = Tc $accent $bg -Bold
    $script:CSecond = Tc $second $bg; $script:CSecondB = Tc $second $bg -Bold
    $script:CGold = Tc $p[11] $bg; $script:CGoldB = Tc $p[11] $bg -Bold
    $script:CWhiteB = Tc $white $bg -Bold; $script:CRedB = Tc $p[9] $bg -Bold
    $script:CMagentaB = Tc $p[13] $bg -Bold; $script:CBlueB = Tc $p[12] $bg -Bold
    $script:CGlint = Tc (Get-Mix $second $white 0.6) $bg -Bold
    $script:LogoStyles = @($script:Look.Logo | ForEach-Object { Tc $_ $bg -Bold })
    $script:SnakeStyles = @(Get-Gradient @($white, $second, $accent, (Get-Mix $bg $accent 0.35)) 12 | ForEach-Object { Tc $_ $bg })
    $colors = @(Get-Gradient @($white, $second, $accent) $TrailLength)
    $script:Trail = @(for ($i = 0; $i -lt $TrailLength; $i++) { Tc $colors[$i] $bg -Bold:($i -lt 6) })
    $script:NoiseStyles = @(foreach ($part in 0.3, 0.45, 0.6) { Tc (Get-Mix $bg $accent $part) $bg })
    # Rain falls behind other things, so it stays darker than they are.
    $script:RainStyles = @(Tc $accent $bg -Bold) + @(foreach ($part in 0.55, 0.42, 0.32, 0.22, 0.16, 0.1) { Tc (Get-Mix $bg $accent $part) $bg })
}

function Set-CurrentLook($themes) {
    $current = [string](Read-Backup).current
    Set-Look $themes[$(if ($themes.Contains($current)) { $current } else { $DefaultTheme })]
}

$Noise = '01$#@%&*<>/\|=+;:{}[]'

function Say([string]$text) { [Console]::Out.WriteLine($text) }
function Warn([string]$text) { [Console]::Error.WriteLine($text) }
function Num([int64]$n) { [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:N0}', $n) }
function Human([int64]$n) {
    if ($n -lt 10000) { "$(Num $n) B" }
    else { [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.0} kB', $n / 1000) }
}

function Get-Rgb([string]$hex) {
    foreach ($i in 1, 3, 5) { [Convert]::ToInt32($hex.Substring($i, 2), 16) }
}

function Write-Utf8([string]$path, [string]$text, [switch]$Bom) {
    [IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding ([bool]$Bom)))
}

function Read-Json([string]$path) { ConvertFrom-Json ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)) }

function Find-Data([string]$name) {
    foreach ($dir in $Here, $InstallDir) {
        $path = Join-Path $dir $name
        if (Test-Path -LiteralPath $path) { return $path }
    }
    throw "$name is missing next to termi_theme.ps1; reinstall termi-theme"
}

function Get-Who {
    $user = Get-Dir $env:USERNAME ([Environment]::UserName)
    $hostName = Get-Dir $env:COMPUTERNAME ([Environment]::MachineName)
    "$user@$($hostName.ToLower())"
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
    # needs them switched on. Block and box characters need UTF-8 output.
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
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
    # Tells Explorer the user environment changed, so new windows see it.
    if (-not $IsWindowsHost) { return }
    try {
        Get-Native
        $result = [UIntPtr]::Zero
        [void][TermiTheme.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero,
            'Environment', 2, 5000, [ref]$result)
    } catch { }
}

# --- themes -----------------------------------------------------------------

function ConvertTo-Theme([string]$name, $data, [bool]$user = $false) {
    if ($name -cnotmatch '^[a-z0-9][a-z0-9-]{0,19}$') {
        throw "bad theme name '$name': use 1-20 lowercase letters, digits and dashes"
    }
    $palette = @($data.palette)
    if ($data.palette -is [string]) { $palette = @(-split $data.palette) }
    if ($palette.Count -ne 16) { throw "${name}: 'palette' needs 16 colors" }
    $cursor = if ($data.cursor) { $data.cursor } else { $data.fg }
    foreach ($color in @($data.bg, $data.fg, $cursor) + $palette) {
        if ([string]$color -notmatch '^#[0-9a-fA-F]{6}$') { throw "${name}: '$color' is not a #rrggbb color" }
    }
    $about = if ($data.about) { ([string]$data.about).Trim() } else { 'Custom theme' }
    @{ About = $about.Substring(0, [math]::Min(60, $about.Length)); Bg = $data.bg.ToLower(); Fg = $data.fg.ToLower()
        Cursor = $cursor.ToLower(); Palette = @($palette | ForEach-Object { $_.ToLower() }); User = $user }
}

function Get-Themes([switch]$BuiltinOnly) {
    $themes = [ordered]@{}
    foreach ($property in (Read-Json (Find-Data 'themes.json')).PSObject.Properties) {
        $themes[$property.Name] = ConvertTo-Theme $property.Name $property.Value
    }
    if (-not $BuiltinOnly -and (Test-Path -LiteralPath $UserThemes)) {
        foreach ($file in @(Get-ChildItem -LiteralPath $UserThemes -Filter '*.json' | Sort-Object Name)) {
            try {
                $data = Read-Json $file.FullName
                $name = if ($data.name) { [string]$data.name } else { $file.BaseName }
                if ($themes.Contains($name) -and -not $themes[$name].User) { throw "'$name' is a built-in theme name" }
                $themes[$name] = ConvertTo-Theme $name $data $true
            } catch { Warn "termi-theme: skipping $($file.FullName): $($_.Exception.Message)" }
        }
    }
    $themes
}

function Get-Slug([string]$text) {
    $slug = ($text.ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
    $slug.Substring(0, [math]::Min(20, $slug.Length)).Trim('-')
}

function Save-UserTheme([string]$name, $theme) {
    New-Item -ItemType Directory -Force -Path $UserThemes | Out-Null
    $path = Join-Path $UserThemes "$name.json"
    $body = [ordered]@{ name = $name; about = $theme.About; bg = $theme.Bg; fg = $theme.Fg
        cursor = $theme.Cursor; palette = @($theme.Palette) }
    Write-Utf8 $path (ConvertTo-Json $body -Depth 5)
    $path
}

# --- settings and backup ----------------------------------------------------

function Read-Settings {
    $settings = @{ splash = $false; prompt = $false; auto = $null; fx = $true; cmd_prompt = $null; had_cmd_prompt = $false }
    if (Test-Path -LiteralPath $SettingsFile) {
        foreach ($p in (Read-Json $SettingsFile).PSObject.Properties) { $settings[$p.Name] = $p.Value }
    }
    $settings
}

function Save-Settings($settings) {
    New-Item -ItemType Directory -Force -Path $UserDir | Out-Null
    Write-Utf8 $SettingsFile (ConvertTo-Json $settings -Depth 5)
}

function Get-SnakeBest {
    # The best snake score so far.
    try { [math]::Max(0, [int](Read-Settings).snake_best) } catch { 0 }
}

function Save-SnakeBest([int]$score) {
    # A score is not worth stopping the game for, so problems are ignored.
    try { $settings = Read-Settings; $settings.snake_best = $score; Save-Settings $settings } catch { }
}

function Read-Backup {
    $backup = @{ current = $null; terminal = @(); console = @() }
    if (Test-Path -LiteralPath $BackupFile) {
        $data = Read-Json $BackupFile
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
    $base = $LocalData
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
        cursorColor = $theme.Cursor; selectionBackground = $theme.Palette[8]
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

# --- applying ---------------------------------------------------------------

function Get-Targets {
    $labels = New-Object System.Collections.Generic.List[string]
    foreach ($target in @(Get-WtTargets)) { if (-not $labels.Contains($target.Label)) { $labels.Add($target.Label) } }
    if ($IsWindowsHost) { $labels.Add('the classic console') }
    $labels.ToArray()
}

function Set-WindowColors($theme) {
    # Recolors this window at once, where the terminal supports it.
    if ([Console]::IsOutputRedirected) { return }
    $codes = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt 16; $i++) { [void]$codes.Append("$E]4;$i;$($theme.Palette[$i])$([char]7)") }
    [void]$codes.Append("$E]10;$($theme.Fg)$([char]7)$E]11;$($theme.Bg)$([char]7)$E]12;$($theme.Cursor)$([char]7)")
    [Console]::Write($codes.ToString())
}

function Reset-WindowColors {
    if (-not [Console]::IsOutputRedirected) { [Console]::Write("$E]104$([char]7)$E]110$([char]7)$E]111$([char]7)$E]112$([char]7)") }
}

function Invoke-ApplyCore([string]$name, $themes) {
    # Applies a theme everywhere it can; returns @{ Lines; Code }.
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $IsWindowsHost) {
        $lines.Add('Could not apply: termi_theme.ps1 is for Windows. On Linux use termi-theme.')
        return @{ Lines = $lines.ToArray(); Code = 1 }
    }
    $theme = $themes[$name]
    $backup = Read-Backup
    $done = New-Object System.Collections.Generic.List[string]
    $failed = 0
    foreach ($target in @(Get-WtTargets)) {
        try {
            $own = Set-WtTheme $target $name $theme $backup
            if (-not $done.Contains($target.Label)) { $done.Add($target.Label) }
            if ($own -gt 0) { $lines.Add("Note: $own $($target.Label) profile(s) set their own color scheme and keep it.") }
        } catch {
            $failed++
            $lines.Add("Could not theme $($target.Label): $($_.Exception.Message)")
        }
    }
    try {
        Set-ConsoleTheme $theme $backup
        $done.Add('the classic console')
    } catch {
        $failed++
        $lines.Add("Could not theme the classic console: $($_.Exception.Message)")
    }
    if ($done.Count -eq 0) { $lines.Add('No supported terminal could be themed.'); return @{ Lines = $lines.ToArray(); Code = 1 } }
    $backup.current = $name
    Save-Backup $backup
    $lines.Add("Theme '$name' applied to $($done -join ' and ').")
    if ($done -like 'Windows Terminal*') { $lines.Add('Windows Terminal changes right away; other windows when reopened.') }
    else { $lines.Add('Open a new window to see it everywhere.') }
    @{ Lines = $lines.ToArray(); Code = [int]($failed -gt 0) }
}

function Invoke-ResetCore {
    if (-not (Test-Path -LiteralPath $BackupFile)) {
        return @{ Lines = @('Nothing to reset: no theme has been applied.'); Code = 0 }
    }
    $backup = Read-Backup
    $lines = New-Object System.Collections.Generic.List[string]
    $failed = $false
    foreach ($entry in $backup.terminal) {
        try { Reset-WtTheme $entry } catch { $failed = $true; $lines.Add("Could not reset Windows Terminal: $($_.Exception.Message)") }
    }
    foreach ($entry in $backup.console) {
        try {
            if (-not (Test-Path -LiteralPath $entry.key)) { continue }
            if ($null -eq $entry.value) {
                Remove-ItemProperty -LiteralPath $entry.key -Name $entry.name -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -LiteralPath $entry.key -Name $entry.name -Value ([int]$entry.value) -Type DWord
            }
        } catch { $failed = $true; $lines.Add("Could not reset the classic console: $($_.Exception.Message)") }
    }
    if ($failed) {
        $lines.Add("Some colors could not be restored; run 'termi-theme reset' again.")
        return @{ Lines = $lines.ToArray(); Code = 1 }
    }
    Remove-Item -LiteralPath $BackupFile
    $lines.Add('Original terminal colors restored.')
    @{ Lines = $lines.ToArray(); Code = 0 }
}

function Write-Result($result) {
    foreach ($line in $result.Lines) { if ($line -like 'Could not*' -or $line -like 'No supported*') { Warn $line } else { Say $line } }
    $result.Code
}

function Invoke-Apply([string]$name, $themes) {
    $result = Invoke-ApplyCore $name $themes
    if ($result.Code -eq 0 -or ($result.Lines -like "*applied*")) { Enable-VT; Set-WindowColors $themes[$name] }
    Write-Result $result
}

function Invoke-Reset {
    $result = Invoke-ResetCore
    Enable-VT
    Reset-WindowColors
    Write-Result $result
}

# --- day/night --------------------------------------------------------------

function ConvertTo-Clock([string]$text) {
    if ($text -notmatch '^([01]?\d|2[0-3]):([0-5]\d)$') { throw "'$text' is not a time like 07:00" }
    [int]$Matches[1] * 60 + [int]$Matches[2]
}

function Get-AutoChoice($auto, [datetime]$now = (Get-Date)) {
    $minute = $now.Hour * 60 + $now.Minute
    $day = ConvertTo-Clock $auto.day_start
    $night = ConvertTo-Clock $auto.night_start
    $isDay = if ($day -lt $night) { $minute -ge $day -and $minute -lt $night } else { -not ($minute -ge $night -and $minute -lt $day) }
    if ($isDay) { $auto.day } else { $auto.night }
}

# --- export -----------------------------------------------------------------

function Get-Export([string]$name, $theme, [string]$format) {
    $p = $theme.Palette; $bg = $theme.Bg; $fg = $theme.Fg; $cursor = $theme.Cursor
    $title = "TermiTheme $name"
    $nl = "`n"
    switch ($format) {
        'kitty' {
            $lines = @("# ${title}: $($theme.About)", "foreground $fg", "background $bg", "cursor $cursor",
                "selection_background $($p[8])", "selection_foreground $fg")
            for ($i = 0; $i -lt 16; $i++) { $lines += "color$i $($p[$i])" }
            return ($lines -join $nl) + $nl
        }
        'alacritty' {
            $lines = @("# ${title}: $($theme.About)", '[colors.primary]', "background = `"$bg`"", "foreground = `"$fg`"", '',
                '[colors.cursor]', "cursor = `"$cursor`"", "text = `"$bg`"")
            foreach ($pair in @(@('normal', 0), @('bright', 8))) {
                $lines += ''; $lines += "[colors.$($pair[0])]"
                for ($i = 0; $i -lt 8; $i++) { $lines += "$($AnsiNames[$i]) = `"$($p[$i + $pair[1]])`"" }
            }
            return ($lines -join $nl) + $nl
        }
        'konsole' {
            $text = "[General]${nl}Description=$title${nl}Opacity=1$nl"
            $entries = [ordered]@{ Background = $bg; BackgroundIntense = $bg; Foreground = $fg; ForegroundIntense = $fg }
            for ($i = 0; $i -lt 8; $i++) { $entries["Color$i"] = $p[$i]; $entries["Color${i}Intense"] = $p[$i + 8] }
            foreach ($key in $entries.Keys) { $text += "$nl[$key]${nl}Color=$((Get-Rgb $entries[$key]) -join ',')$nl" }
            return $text
        }
        'xfce4' {
            return "[Scheme]${nl}Name=$title${nl}ColorForeground=$fg${nl}ColorBackground=$bg${nl}ColorCursor=$cursor${nl}ColorPalette=$($p -join ';')$nl"
        }
        'windows-terminal' { return (ConvertTo-Json (New-WtScheme $title $theme) -Depth 3) + $nl }
        'wezterm' {
            $quote = { param($colors) '[' + (($colors | ForEach-Object { "`"$_`"" }) -join ', ') + ']' }
            return "[colors]${nl}foreground = `"$fg`"${nl}background = `"$bg`"${nl}cursor_bg = `"$cursor`"${nl}" +
                "cursor_border = `"$cursor`"${nl}cursor_fg = `"$bg`"${nl}selection_bg = `"$($p[8])`"${nl}" +
                "selection_fg = `"$fg`"${nl}ansi = $(& $quote $p[0..7])${nl}brights = $(& $quote $p[8..15])${nl}${nl}" +
                "[metadata]${nl}name = `"$title`"$nl"
        }
        'iterm2' {
            $inv = [Globalization.CultureInfo]::InvariantCulture
            $entry = {
                param($key, $color)
                $r, $g, $b = Get-Rgb $color
                $f = { param($v) ($v / 255).ToString('0.000000', $inv) }
                "`t<key>$key</key>$nl`t<dict>$nl`t`t<key>Blue Component</key>$nl`t`t<real>$(& $f $b)</real>$nl" +
                "`t`t<key>Color Space</key>$nl`t`t<string>sRGB</string>$nl" +
                "`t`t<key>Green Component</key>$nl`t`t<real>$(& $f $g)</real>$nl" +
                "`t`t<key>Red Component</key>$nl`t`t<real>$(& $f $r)</real>$nl`t</dict>$nl"
            }
            $body = ''
            for ($i = 0; $i -lt 16; $i++) { $body += & $entry "Ansi $i Color" $p[$i] }
            $body += (& $entry 'Background Color' $bg) + (& $entry 'Foreground Color' $fg)
            $body += (& $entry 'Cursor Color' $cursor) + (& $entry 'Selection Color' $p[8])
            return "<?xml version=`"1.0`" encoding=`"UTF-8`"?>$nl<!DOCTYPE plist PUBLIC `"-//Apple//DTD PLIST 1.0//EN`" " +
                "`"http://www.apple.com/DTDs/PropertyList-1.0.dtd`">$nl<plist version=`"1.0`">$nl<dict>$nl$body</dict>$nl</plist>$nl"
        }
        'vscode' {
            $colors = [ordered]@{ 'terminal.background' = $bg; 'terminal.foreground' = $fg; 'terminalCursor.foreground' = $cursor }
            for ($i = 0; $i -lt 8; $i++) {
                $cap = $AnsiNames[$i].Substring(0, 1).ToUpper() + $AnsiNames[$i].Substring(1)
                $colors["terminal.ansi$cap"] = $p[$i]
                $colors["terminal.ansiBright$cap"] = $p[$i + 8]
            }
            return (ConvertTo-Json ([ordered]@{ 'workbench.colorCustomizations' = $colors }) -Depth 3) + $nl
        }
        'xresources' {
            $lines = @("! $title", "*.foreground: $fg", "*.background: $bg", "*.cursorColor: $cursor")
            for ($i = 0; $i -lt 16; $i++) { $lines += "*.color${i}: $($p[$i])" }
            return ($lines -join $nl) + $nl
        }
        'termux' {
            $lines = @("# $title", "foreground=$fg", "background=$bg", "cursor=$cursor")
            for ($i = 0; $i -lt 16; $i++) { $lines += "color$i=$($p[$i])" }
            return ($lines -join $nl) + $nl
        }
    }
    throw "unknown format '$format'; choose from: $($Formats -join ', ')"
}

# --- shell integration: PowerShell profiles and the cmd prompt --------------

$RcStart = '# >>> termi-theme >>>'
$RcEnd = '# <<< termi-theme <<<'

function Get-Launcher {
    $installed = Join-Path $InstallDir 'termi-theme.cmd'
    if (Test-Path -LiteralPath $installed) { $installed } else { Join-Path $Here 'termi-theme.cmd' }
}

function Get-ProfilePaths {
    # The all-hosts profile of Windows PowerShell 5.1 and of PowerShell 7.
    $docs = [Environment]::GetFolderPath('MyDocuments')
    if (-not $docs) { $docs = $HOME }
    (Join-Path $docs 'WindowsPowerShell\profile.ps1'), (Join-Path $docs 'PowerShell\profile.ps1')
}

function Test-ProfilesRun {
    $policy = [string](Get-ExecutionPolicy)
    $policy -notin 'Restricted', 'AllSigned', 'Undefined' -or -not $IsWindowsHost
}

function Get-PromptScript {
    $c = $Ch
    $lines = @(
        '# termi-theme hacker prompt for PowerShell. Turn it off with: termi-theme prompt off',
        'function global:prompt {',
        '    $ok = $?',
        '    $e = [char]27',
        '    $branch = $null',
        '    if (Get-Command git -ErrorAction SilentlyContinue) { $branch = git symbolic-ref --short HEAD 2>$null }',
        '    $path = $ExecutionContext.SessionState.Path.CurrentLocation.Path',
        '    if ($HOME -and $path.StartsWith($HOME)) { $path = "~" + $path.Substring($HOME.Length) }',
        "    `$line = `"`$e[32m$($c.Corner)$($c.Line)$($c.Line)(`$e[1;34m`$env:USERNAME@`$env:COMPUTERNAME`$e[0;32m)-[`$e[1;37m`$path`$e[0;32m]`"",
        "    if (`$branch) { `$line += `"-[`$e[35m`$branch`$e[32m]`" }",
        "    if (-not `$ok) { `$line += `"-[`$e[31mx`$e[32m]`" }",
        "    `"`$line``n`$e[32m$($c.Foot)$($c.Line)`$e[1;34mPS>`$e[0m `"",
        '}'
    )
    ($lines -join "`r`n") + "`r`n"
}

function Get-CmdPrompt {
    # cmd's PROMPT codes: $E escape, $P path, $_ new line, $$ a dollar sign.
    '$E[32m' + $Ch.Corner + $Ch.Line + $Ch.Line + '($E[1;34m%USERNAME%@%COMPUTERNAME%$E[0;32m)-[$E[1;37m$P$E[0;32m]$_' +
        '$E[32m' + $Ch.Foot + $Ch.Line + '$E[1;34m$$$E[0m '
}

function Sync-Shell($settings) {
    # Writes or removes the termi-theme block in the PowerShell profiles, and
    # sets or restores the cmd prompt. Returns what changed.
    $changed = New-Object System.Collections.Generic.List[string]
    $wanted = $settings.splash -or $settings.prompt -or $settings.auto
    $promptFile = Join-Path $UserDir 'prompt.ps1'
    if ($settings.prompt) {
        New-Item -ItemType Directory -Force -Path $UserDir | Out-Null
        Write-Utf8 $promptFile (Get-PromptScript) -Bom
    } elseif (Test-Path -LiteralPath $promptFile) { Remove-Item -LiteralPath $promptFile }
    $block = @($RcStart, "# Managed by termi-theme: 'splash off', 'prompt off' and 'auto off' remove it.")
    if ($settings.splash -or $settings.auto) {
        $launcher = (Get-Launcher).Replace("'", "''")
        $block += "if (`$Host.Name -eq 'ConsoleHost' -and -not `$env:TERMI_THEME_HOOKED -and (Test-Path -LiteralPath '$launcher')) { `$env:TERMI_THEME_HOOKED = '1'; & '$launcher' hook }"
    }
    if ($settings.prompt) {
        $file = $promptFile.Replace("'", "''")
        $block += "if (Test-Path -LiteralPath '$file') { . '$file' }"
    }
    $block += $RcEnd
    foreach ($path in Get-ProfilePaths) {
        $exists = Test-Path -LiteralPath $path
        $old = ''; $bom = $true
        if ($exists) {
            $bytes = [IO.File]::ReadAllBytes($path)
            $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
            $old = [IO.File]::ReadAllText($path)
        }
        $new = [regex]::Replace($old, '(\r?\n)*' + [regex]::Escape($RcStart) + '[\s\S]*?' + [regex]::Escape($RcEnd) + '\r?\n?', "`r`n")
        if ($old -notmatch [regex]::Escape($RcStart)) { $new = $old }
        $new = $new.TrimEnd("`r", "`n")
        if ($wanted) { $new = $(if ($new) { "$new`r`n`r`n" } else { '' }) + ($block -join "`r`n") }
        if ($new) { $new += "`r`n" }
        if ($new -eq $old -or -not ($wanted -or $exists)) { continue }
        if ($new) {
            # Keeps the file's own encoding; new files get a BOM, which
            # Windows PowerShell 5.1 needs to read anything but ASCII.
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
            Write-Utf8 $path $new -Bom:$bom
        } else {
            # Nothing but our block was in it: the file was ours.
            Remove-Item -LiteralPath $path
            $dir = Split-Path -Parent $path
            if (-not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir }
        }
        $changed.Add($path)
    }
    if ($IsWindowsHost) {
        $envItem = Get-Item -LiteralPath $EnvKey
        $current = $envItem.GetValue('PROMPT', $null, 'DoNotExpandEnvironmentNames')
        $ours = Get-CmdPrompt
        if ($settings.prompt -and $current -ne $ours) {
            if (-not $settings.had_cmd_prompt) { $settings.cmd_prompt = $current; $settings.had_cmd_prompt = $true }
            Set-ItemProperty -LiteralPath $EnvKey -Name PROMPT -Value $ours -Type ExpandString
            $changed.Add('the cmd prompt'); Send-EnvChange
        } elseif (-not $settings.prompt -and $current -eq $ours) {
            if ($null -ne $settings.cmd_prompt) { Set-ItemProperty -LiteralPath $EnvKey -Name PROMPT -Value $settings.cmd_prompt -Type ExpandString }
            else { Remove-ItemProperty -LiteralPath $EnvKey -Name PROMPT }
            $settings.cmd_prompt = $null; $settings.had_cmd_prompt = $false
            $changed.Add('the cmd prompt'); Send-EnvChange
        }
    }
    , $changed.ToArray()
}

function Set-Feature([string]$key, $value) {
    $settings = Read-Settings
    $settings[$key] = $value
    if (($settings.splash -or $settings.prompt -or $settings.auto) -and -not (Test-ProfilesRun)) {
        throw ("PowerShell's execution policy ($(Get-ExecutionPolicy)) stops profile scripts from running. " +
            'Allow your own scripts first: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned')
    }
    $changed = Sync-Shell $settings
    Save-Settings $settings
    $changed
}

function Invoke-Hook {
    try {
        $settings = Read-Settings
        if ($settings.auto) {
            $themes = Get-Themes
            $want = Get-AutoChoice $settings.auto
            if ($themes.Contains($want) -and $want -ne (Read-Backup).current) { [void](Invoke-Apply $want $themes) }
        }
        if ($settings.splash -and -not [Console]::IsOutputRedirected) { [void](Start-Splash -Quick) }
    } catch { Warn "termi-theme hook: $($_.Exception.Message)" }
    0
}

function Get-Completion {
@"
# PowerShell completion for termi-theme. Add it to your profile:
#   termi-theme completion powershell | Out-String | Invoke-Expression
Register-ArgumentCompleter -Native -CommandName termi-theme, termi-theme.cmd -ScriptBlock {
    param(`$word, `$ast, `$cursor)
    `$parts = @(`$ast.CommandElements | ForEach-Object { `$_.ToString() })
    `$position = if (`$word) { `$parts.Count - 1 } else { `$parts.Count }
    `$themes = { @(& termi-theme.cmd names 2>`$null) }
    `$options = switch (`$position) {
        1 { '$($Commands -join "', '")' }
        2 {
            switch (`$parts[1]) {
                { `$_ -in 'apply', 'install', 'preview', 'export', 'auto' } { & `$themes }
                'splash' { 'on', 'off', '--quick' }
                'prompt' { 'on', 'off' }
                'completion' { 'powershell' }
            }
        }
        3 {
            switch (`$parts[1]) {
                'export' { '$($Formats -join "', '")' }
                'auto' { & `$themes }
                'create' { '--from' }
            }
        }
    }
    @(`$options) | Where-Object { `$_ -like "`$word*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new(`$_, `$_, 'ParameterValue', `$_)
    }
}
"@
}

# --- drawing ------------------------------------------------------------------

$Buf = New-Object System.Text.StringBuilder 65536
function Put([int]$r, [int]$c, [string]$style, [string]$text) {
    [void]$script:Buf.Append("$E[$($r + 1);$($c + 1)H").Append($style).Append($text)
}
function Put-Clip([int]$r, [int]$c, [string]$style, [string]$text, [int]$max) {
    if ($max -le 0) { return }
    if ($text.Length -gt $max) { $text = $text.Substring(0, $max) }
    Put $r $c $style $text
}
function Clear-Row([int]$r, [int]$c, [int]$n, [string]$style = $CText) {
    if ($n -gt 0) { [void]$script:Buf.Append("$E[$($r + 1);$($c + 1)H").Append($style).Append(' ' * $n) }
}
function Send-Frame {
    if ($script:Buf.Length) { [Console]::Write($script:Buf.ToString()); [void]$script:Buf.Clear() }
}

function Get-Art { Read-Json (Find-Data 'art.json') }

function Get-LogoRows($rows, [double]$t, [double]$sweep, [bool]$shadow, $reveal) {
    # Text for each row of the logo: gradient letters, a dark drop shadow, a
    # glint at $sweep, and random noise for cells not yet revealed at time $t.
    $h = $rows.Count
    $w = 0; foreach ($row in $rows) { $w = [math]::Max($w, $row.Length) }
    $random = $script:Random
    $out = New-Object System.Collections.Generic.List[string]
    $count = if ($shadow) { $h + 1 } else { $h }
    for ($r = 0; $r -lt $count; $r++) {
        $sb = New-Object System.Text.StringBuilder
        $last = ''
        for ($c = 0; $c -le $w; $c++) {
            $char = ' '; $style = $CText
            $main = if ($r -lt $h -and $c -lt $rows[$r].Length) { $rows[$r][$c] } else { ' ' }
            if ($r -lt $h -and $c -lt $w -and $t -lt $reveal[$r * $w + $c]) {
                $char = $Noise[$random.Next($Noise.Length)]; $style = $NoiseStyles[$random.Next(3)]
            } elseif ($main -ne ' ') {
                $char = $main
                $d = [math]::Abs(($c - $r) - $sweep)
                $style = if ($d -lt 1.5) { $CWhiteB } elseif ($d -lt 3.5) { $CGlint }
                         else { $LogoStyles[[int][math]::Floor($c * 6 / $w)] }
            } elseif ($r -gt 0 -and $c -gt 0 -and ($c - 1) -lt $rows[$r - 1].Length -and $rows[$r - 1][$c - 1] -ne ' ' `
                    -and $t -ge $reveal[($r - 1) * $w + $c - 1]) {
                $char = $rows[$r - 1][$c - 1]; $style = $CShadow
            }
            if ($style -ne $last) { [void]$sb.Append($style); $last = $style }
            [void]$sb.Append($char)
        }
        $out.Add($sb.ToString())
    }
    , $out.ToArray()
}

function New-Reveal([int]$count, [double]$scale = 1.0) {
    $times = New-Object double[] $count
    for ($i = 0; $i -lt $count; $i++) { $times[$i] = (0.05 + 0.7 * $script:Random.NextDouble()) * $scale }
    , $times
}

function Get-BorderCells([int]$rows, [int]$cols) {
    $rs = New-Object System.Collections.Generic.List[int]
    $cs = New-Object System.Collections.Generic.List[int]
    for ($c = 0; $c -lt $cols; $c++) { $rs.Add(0); $cs.Add($c) }
    for ($r = 1; $r -lt $rows; $r++) { $rs.Add($r); $cs.Add($cols - 1) }
    for ($c = $cols - 2; $c -ge 0; $c--) { $rs.Add($rows - 1); $cs.Add($c) }
    for ($r = $rows - 2; $r -ge 1; $r--) { $rs.Add($r); $cs.Add(0) }
    $pos = @(for ($i = 0; $i -lt $rs.Count; $i++) { "$E[$($rs[$i] + 1);$($cs[$i] + 1)H" })
    @{ R = $rs.ToArray(); C = $cs.ToArray(); Pos = $pos; N = $rs.Count; P = $TrailLength; Step = 3 }
}

function Show-Border($b) {
    for ($i = 0; $i -lt $b.N; $i++) { Put $b.R[$i] $b.C[$i] $CBase '$' }
    Step-Border $b 0
}

function Step-Border($b, [int]$step = -1) {
    # Moves both comets $step cells clockwise and repaints the cells they cover.
    if ($step -lt 0) { $step = $b.Step }
    $b.P += $step
    $n = $b.N; $len = $Trail.Count; $pos = $b.Pos; $buf = $script:Buf
    foreach ($head in $b.P, ($b.P + [int][math]::Floor($n / 2))) {
        for ($d = $len + $step - 1; $d -ge 0; $d--) {
            $k = (($head - $d) % $n + $n) % $n
            $style = if ($d -lt $len) { $Trail[$d] } else { $CBase }
            [void]$buf.Append($pos[$k]).Append($style).Append('$')
        }
    }
}

# --- the snake and the glider -------------------------------------------------

function New-Snake([int]$w, [int]$h) {
    $w = [math]::Max($w, 6); $h = [math]::Max($h, 2)
    $s = @{ W = $w; H = $h; Max = [math]::Max(4, [math]::Min(26, [int][math]::Floor($w * $h / 4))); Score = 0; Dying = 0
        Body = New-Object System.Collections.Generic.List[int]; Food = -1; Drawn = @() }
    # Neighbours of every cell, worked out once: the path search runs often.
    $s.Nb = @(for ($cell = 0; $cell -lt $w * $h; $cell++) { , [int[]]@(Get-Around $s $cell) })
    Reset-Snake $s
    $s
}

function Reset-Snake($s) {
    $s.Body.Clear()
    $y = [int][math]::Floor($s.H / 2)
    foreach ($x in 3, 2, 1) { $s.Body.Add($y * $s.W + $x) }
    $s.Score = 0; $s.Dying = 0
    Set-Food $s
}

function Set-Food($s) {
    $taken = @{}; foreach ($cell in $s.Body) { $taken[$cell] = $true }
    $free = @(for ($i = 0; $i -lt $s.W * $s.H; $i++) { if (-not $taken.ContainsKey($i)) { $i } })
    $s.Food = if ($free.Count) { $free[$script:Random.Next($free.Count)] } else { -1 }
}

function Get-Around($s, [int]$cell) {
    $r = [int][math]::Floor($cell / $s.W); $c = $cell % $s.W
    if ($r -gt 0) { $cell - $s.W }
    if ($c -lt $s.W - 1) { $cell + 1 }
    if ($r -lt $s.H - 1) { $cell + $s.W }
    if ($c -gt 0) { $cell - 1 }
}

function Get-Room($s, [int]$start, $blocked, [int]$enough) {
    $seen = New-Object bool[] ($s.W * $s.H)
    $seen[$start] = $true
    $stack = New-Object System.Collections.Generic.Stack[int]
    $stack.Push($start); $count = 1
    while ($stack.Count -and $count -lt $enough) {
        foreach ($next in $s.Nb[$stack.Pop()]) {
            if (-not $seen[$next] -and -not $blocked[$next]) { $seen[$next] = $true; $count++; $stack.Push($next) }
        }
    }
    $count
}

function Step-Snake($s) {
    # Shortest path to the $$; when there is none, or it would trap the snake,
    # the move that leaves the most room.
    if ($s.Dying) { $s.Dying--; if (-not $s.Dying) { Reset-Snake $s }; return }
    $n = $s.W * $s.H
    $blocked = New-Object bool[] $n
    for ($i = 0; $i -lt $s.Body.Count - 1; $i++) { $blocked[$s.Body[$i]] = $true }
    $head = $s.Body[0]
    $next = -1
    if ($s.Food -ge 0) {
        $prev = New-Object int[] $n                       # 0: not reached; otherwise previous cell + 1
        $prev[$head] = $head + 1
        $queue = New-Object System.Collections.Generic.Queue[int]
        $queue.Enqueue($head)
        while ($queue.Count) {
            $cell = $queue.Dequeue()
            if ($cell -eq $s.Food) {
                while ($prev[$cell] - 1 -ne $head) { $cell = $prev[$cell] - 1 }
                $next = $cell; break
            }
            foreach ($step in $s.Nb[$cell]) {
                if (-not $prev[$step] -and -not $blocked[$step]) { $prev[$step] = $cell + 1; $queue.Enqueue($step) }
            }
        }
    }
    $blocked[$head] = $true
    $need = $s.Body.Count + 1
    if ($next -lt 0 -or (Get-Room $s $next $blocked $need) -lt $need) {
        $best = -1; $next = -1
        foreach ($cell in $s.Nb[$head]) {
            if ($blocked[$cell]) { continue }
            $room = Get-Room $s $cell $blocked (4 * $need)
            if ($room -gt $best) { $best = $room; $next = $cell }
        }
    }
    if ($next -lt 0) { $s.Dying = 14; return }
    $s.Body.Insert(0, $next)
    if ($next -eq $s.Food) {
        $s.Score++
        if ($s.Body.Count -gt $s.Max) { $s.Body.RemoveAt($s.Body.Count - 1) }
        Set-Food $s
    } else { $s.Body.RemoveAt($s.Body.Count - 1) }
}

function Show-Snake($s, [int]$top, [int]$left, [double]$t, [switch]$Floor) {
    if ($Floor) {
        $dots = ($Ch.Dot + ' ') * $s.W
        for ($r = 0; $r -lt $s.H; $r++) { Put ($top + $r) $left $CDark $dots }
        $s.Drawn = @()
    }
    $now = @{}
    foreach ($cell in $s.Body) { $now[$cell] = $true }
    foreach ($cell in $s.Drawn) {
        if (-not $now.ContainsKey($cell) -and $cell -ne $s.Food) {
            Put ($top + [int][math]::Floor($cell / $s.W)) ($left + 2 * ($cell % $s.W)) $CDark ($Ch.Dot + ' ')
        }
    }
    if ($s.Food -ge 0) {
        $style = if ([int][math]::Floor($t * 4) % 2) { $CGoldB } else { $CWhiteB }
        Put ($top + [int][math]::Floor($s.Food / $s.W)) ($left + 2 * ($s.Food % $s.W)) $style '$$'
    }
    $count = $s.Body.Count
    for ($i = 0; $i -lt $count; $i++) {
        $cell = $s.Body[$i]
        $style = if ($s.Dying) { if ($s.Dying % 4 -lt 2) { $CRedB } else { $CDark } }
                 else { $SnakeStyles[[math]::Min([int][math]::Floor($i * $SnakeStyles.Count / $count), $SnakeStyles.Count - 1)] }
        Put ($top + [int][math]::Floor($cell / $s.W)) ($left + 2 * ($cell % $s.W)) $style ($Ch.Block + $Ch.Block)
    }
    $s.Drawn = @($s.Body)
}

function New-Life {
    $cells = New-Object bool[] 100
    foreach ($cell in 1, 12, 20, 21, 22) { $cells[$cell] = $true }   # a glider
    @{ Cells = $cells; Dead = (New-Object bool[] 100) }
}

function Step-Life($life) {
    $old = $life.Cells
    $new = New-Object bool[] 100
    for ($r = 0; $r -lt 10; $r++) {
        for ($c = 0; $c -lt 10; $c++) {
            $k = 0
            foreach ($dr in -1, 0, 1) { foreach ($dc in -1, 0, 1) {
                if (($dr -or $dc) -and $old[((($r + $dr + 10) % 10) * 10) + (($c + $dc + 10) % 10)]) { $k++ }
            } }
            $i = $r * 10 + $c
            $new[$i] = $k -eq 3 -or ($k -eq 2 -and $old[$i])
        }
    }
    $dead = New-Object bool[] 100
    for ($i = 0; $i -lt 100; $i++) { $dead[$i] = $old[$i] -and -not $new[$i] }
    $life.Cells = $new; $life.Dead = $dead
}

function Show-Life($life, [int]$top, [int]$left) {
    for ($row = 0; $row -lt 5; $row++) {
        $sb = New-Object System.Text.StringBuilder
        for ($col = 0; $col -lt 10; $col++) {
            $colors = foreach ($i in ((2 * $row) * 10 + $col), ((2 * $row + 1) * 10 + $col)) {
                $Look.Life[$(if ($life.Cells[$i]) { 0 } elseif ($life.Dead[$i]) { 1 } else { 2 })]
            }
            [void]$sb.Append((Tc $colors[0] $colors[1])).Append($Ch.Upper)
        }
        Put ($top + $row) $left '' $sb.ToString()
    }
}

# --- preview ------------------------------------------------------------------

function Get-PreviewLines($theme, [int]$height) {
    $p = $theme.Palette; $bg = $theme.Bg
    $plain = Tc $theme.Fg $bg; $strong = Tc $theme.Fg $bg -Bold
    $s = { param($color, [switch]$Bold) Tc $color $bg -Bold:$Bold }
    $who = Get-Who
    $top = @(
        , @(, @("# $($theme.About)", (& $s $p[8])))
        , @(@("$($Ch.Corner)$($Ch.Line)$($Ch.Line)(", (& $s $p[2])), @($who, (& $s $p[12] -Bold)), @(')-[', (& $s $p[2])),
            @('~\ops', $strong), @(']', (& $s $p[2])))
        , @(@("$($Ch.Foot)$($Ch.Line)", (& $s $p[2])), @('$ ', (& $s $p[12] -Bold)), @('nmap -sV 10.10.14.7', $plain))
    )
    $middle = @(
        , @(, @('PORT     STATE  SERVICE VERSION', $strong))
        , @(@('22/tcp   ', $plain), @('open   ', (& $s $p[2])), @('ssh     ', (& $s $p[6])), @('OpenSSH 9.6', $plain))
        , @(@('80/tcp   ', $plain), @('open   ', (& $s $p[2])), @('http    ', (& $s $p[6])), @('nginx 1.24', $plain))
        , @(@('445/tcp  ', $plain), @('closed ', (& $s $p[1])), @('smb', (& $s $p[6])))
        , @(@("$($Ch.Foot)$($Ch.Line)", (& $s $p[2])), @('$ ', (& $s $p[12] -Bold)), @('dir loot\', $plain))
        , @(@('creds.txt  ', $plain), @('exploit.ps1', (& $s $p[10] -Bold)), @('  ', $plain), @('payloads\', (& $s $p[12] -Bold)), @('  notes.md', $plain))
        , @(@('[+] ', (& $s $p[2] -Bold)), @('shell  ', $plain), @('[!] ', (& $s $p[3] -Bold)), @('ids alert  ', $plain),
            @('[-] ', (& $s $p[1] -Bold)), @('denied', $plain))
    )
    $palette = @(foreach ($offset in 0, 8) {
        , @(@(, @(' ', $plain)) + @(for ($i = 0; $i -lt 8; $i++) { , @(($Ch.Block * 3 + ' '), (& $s $p[$i + $offset])) }))
    })
    if ($height -le 2) { return , @($palette | Select-Object -First $height) }
    if ($height -le 5) { return , @(@($top[1..2]) + $palette | Select-Object -Last $height) }
    $room = $height - $top.Count - $palette.Count
    $lines = $top + @($middle | Select-Object -First $room)
    $spare = $room - $middle.Count
    if ($spare -gt 0) {
        foreach ($extra in (Get-PreviewExtras $p $bg $plain)) {
            if ($extra.Count -le $spare) { $lines += $extra; $spare -= $extra.Count }   # whole samples only
        }
    }
    , @($lines + $palette)
}

function Get-PreviewExtras($p, [string]$bg, [string]$plain) {
    # More samples for tall windows, in the order they are added: code, a diff, a log.
    $key = Tc $p[5] $bg; $name = Tc $p[12] $bg; $string = Tc $p[3] $bg; $note = Tc $p[8] $bg
    $red = Tc $p[1] $bg; $green = Tc $p[2] $bg; $cyan = Tc $p[6] $bg
    $blank = , @(' ', $plain)
    $foot = @("$($Ch.Foot)$($Ch.Line)", $green), @('$ ', (Tc $p[12] $bg -Bold))
    $code = @(
        , $blank
        , ($foot + , @('type probe.ps1', $plain))
        , @(@('function ', $key), @('Test-Port', $name), @('($Target, $Port = ', $plain), @('443', $cyan), @(') {', $plain), @('  # is it open?', $note))
        , @(, @('    "checking ${Target}:$Port"', $string))
        , @(@('    Test-NetConnection', $name), @(' $Target -Port $Port }', $plain))
    )
    $diff = @(
        , $blank
        , ($foot + , @('git diff', $plain))
        , @(, @('@@ -1,2 +1,3 @@', $cyan))
        , @(, @('-timeout = 30', $red))
        , @(, @('+timeout = 2', $green))
        , @(, @('+retries = 3', $green))
    )
    $log = @(
        , $blank
        , ($foot + , @('type auth.log', $plain))
        , @(@('12:04:31 ', $note), @('INFO  ', $green), @('session opened for user admin', $plain))
        , @(@('12:04:34 ', $note), @('WARN  ', (Tc $p[3] $bg -Bold)), @('3 failed logins from 10.10.14.7', $plain))
    )
    $code, $diff, $log
}

function Get-Contrast([string]$a, [string]$b) {
    # The WCAG contrast ratio of two colors, from 1 to 21.
    $light = foreach ($color in $a, $b) {
        $v = @(foreach ($part in (Get-Rgb $color)) {
            $x = $part / 255
            if ($x -le 0.03928) { $x / 12.92 } else { [math]::Pow(($x + 0.055) / 1.055, 2.4) }
        })
        0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2]
    }
    ([math]::Max($light[0], $light[1]) + 0.05) / ([math]::Min($light[0], $light[1]) + 0.05)
}

function Get-OsName {
    $os = [Environment]::OSVersion
    if (-not $IsWindowsHost) { return $os.VersionString }
    "Windows $(if ($os.Version.Build -ge 22000) { 11 } else { 10 }) (build $($os.Version.Build))"
}

function Get-InfoLines([string]$name, $theme, $facts, [int]$height) {
    # The panel beside the preview in wide windows: this machine and the theme.
    $ratio = [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.0}:1', (Get-Contrast $theme.Fg $theme.Bg))
    $rows = $facts + @(, @('Theme', "$name$(if ($theme.User) { ' (yours)' })")) + @(, @('Contrast', $ratio))
    $square = $Ch.Block * 2 + ' '
    $lines = @(foreach ($row in $rows) { , @(@(('{0,-11}' -f $row[0]), $CSecond), @($row[1], $CText)) })
    $lines += @(foreach ($row in @('Background', $theme.Bg), @('Text', $theme.Fg), @('Cursor', $theme.Cursor)) {
        , @(@(('{0,-11}' -f $row[0]), $CSecond), @($square, (Tc $row[1] $theme.Bg)), @($row[1], $CSoft))
    })
    if ($height -ge $lines.Count + 9) {      # all 16 colors, or none of them
        $lines += , @(, @(' ', $CText))
        for ($i = 0; $i -lt 8; $i++) {
            $lines += , @(foreach ($n in $i, ($i + 8)) {
                , @(('{0,2} ' -f $n), $CDim); , @($square, (Tc $theme.Palette[$n] $theme.Bg)); , @("$($theme.Palette[$n])   ", $CSoft)
            })
        }
    }
    , @($lines | Select-Object -First $height)
}

function Show-Preview($theme, [int]$top, [int]$left, [int]$h, [int]$w) {
    $base = Tc $theme.Fg $theme.Bg
    for ($r = 0; $r -lt $h; $r++) { Clear-Row ($top + $r) $left $w $base }
    Show-Lines (Get-PreviewLines $theme $h) $top $left $w
}

function Show-Lines($lines, [int]$top, [int]$left, [int]$w) {
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $x = $left + 1; $room = $w - 2
        foreach ($seg in $lines[$i]) {
            if ($room -le 0) { break }
            Put-Clip ($top + $i) $x $seg[1] $seg[0] $room
            $x += $seg[0].Length; $room -= $seg[0].Length
        }
    }
}

# --- the install sequence -------------------------------------------------------
# A visual effect in the style of a package manager. Nothing is downloaded:
# the "packages" are the parts termi-theme really writes, and the real apply
# runs at the "Setting up" step, so its result is what is shown.

$Vault = 'termi://vault.termi-theme'

# A piece of text with the name of its color in $Look; none means the text color.
function Seg([string]$text, [string]$role = '', [switch]$Bold) { , @($text, $role, [bool]$Bold) }

function Get-PackageSize([string]$package) {
    $sum = 0; foreach ($char in $package.ToCharArray()) { $sum = ($sum * 31 + [int]$char) % 2600 }
    900 + $sum
}

function Get-PackageNames([string]$name) {
    $targets = @(Get-Targets | ForEach-Object { 'termi-target-' + (Get-Slug ($_ -replace '^the ', '')) })
    if (-not $targets.Count) { $targets = @('termi-target-window') }
    @("termi-palette-$name") + $targets
}

function Add-Step($steps, [string]$kind, $value = $null) { $steps.Add(@{ K = $kind; V = $value }) }

function Add-Typing($steps, [string]$command) {
    $who = Get-Who
    Add-Step $steps 'line' @((Seg "$($Ch.Corner)$($Ch.Line)$($Ch.Line)(" Accent), (Seg $who Second -Bold), (Seg ')-[' Accent), (Seg '~' White -Bold), (Seg ']' Accent))
    $base = @((Seg "$($Ch.Foot)$($Ch.Line)" Accent), (Seg '$ ' Second -Bold))
    Add-Step $steps 'line' $base
    for ($i = 1; $i -le $command.Length; $i++) {
        Add-Step $steps 'replace' ($base + @(, (Seg $command.Substring(0, $i))))
        Add-Step $steps 'sleep' (0.015 + 0.035 * $script:Random.NextDouble())
    }
    Add-Step $steps 'sleep' 0.25
}

function Add-Fetch($steps, $entries) {
    $total = 0; foreach ($entry in $entries) { $total += $entry[2] }
    $done = 0; $i = 1
    foreach ($entry in $entries) {
        $kind, $what, $size, $short = $entry
        if ($kind -eq 'Get') {
            foreach ($part in 0.35, 0.8) {
                $pct = [int][math]::Floor(($done + $size * $part) * 100 / [math]::Max($total, 1))
                Add-Step $steps 'status' @(, (Seg "$pct% [$i $short $(Human ([int]($size * $part)))/$(Human $size) $([int]($part * 100))%]"))
                Add-Step $steps 'sleep' (0.02 + 0.04 * $script:Random.NextDouble())
            }
            $done += $size
            Add-Step $steps 'line' @(, (Seg "Get:$i $Vault $what [$(Human $size)]"))
        } else {
            Add-Step $steps 'line' @(, (Seg "Hit:$i $Vault $what"))
            Add-Step $steps 'sleep' 0.05
        }
        $i++
    }
    Add-Step $steps 'status' $null
    $total
}

function Add-Reading($steps) {
    Add-Step $steps 'line' @(, (Seg 'Reading package lists... 0%'))
    Add-Step $steps 'sleep' 0.12
    Add-Step $steps 'replace' @(, (Seg 'Reading package lists... Done'))
    Add-Step $steps 'line' @(, (Seg 'Building dependency tree... Done'))
    Add-Step $steps 'sleep' 0.05
    Add-Step $steps 'line' @(, (Seg 'Reading state information... Done'))
    Add-Step $steps 'sleep' 0.08
}

function Add-Wrapped($steps, $words, [string]$role) {
    $line = '  '
    foreach ($word in $words) {
        if ($line.Length + $word.Length -gt 68 -and $line.Trim()) { Add-Step $steps 'line' @(, (Seg $line.TrimEnd() $role)); $line = '  ' }
        $line += "$word "
    }
    Add-Step $steps 'line' @(, (Seg $line.TrimEnd() $role))
}

function Get-InstallSteps([string]$name, $themes, [bool]$first = $true) {
    $steps = New-Object System.Collections.Generic.List[object]
    Add-Typing $steps 'termi-theme update'
    Add-Step $steps 'status' @(, (Seg '0% [Working]'))
    Add-Step $steps 'sleep' 0.3
    $kind = if ($first) { 'Get' } else { 'Hit' }
    $index = New-Object System.Collections.Generic.List[object]
    $index.Add(@('Hit', 'rolling InRelease', 0, 'InRelease'))
    foreach ($other in $themes.Keys) {
        $size = (Get-Export $other $themes[$other] 'konsole').Length
        $index.Add(@($kind, "rolling/$other amd64 Palettes", $size, 'Palettes'))
        $index.Add(@($kind, "rolling/$other amd64 Contents (deb)", [int][math]::Floor($size / 3), 'Contents'))
    }
    $index.Add(@($kind, 'rolling/fx all Glyphs', 1951, 'Glyphs'))
    $total = Add-Fetch $steps $index
    if (-not $first) { $total = 0 }
    Add-Step $steps 'line' @(, (Seg "Fetched $(Human $total) in 1s ($(Human ([int]($total / 1.6))))/s)"))
    Add-Reading $steps
    Add-Step $steps 'line' @(, (Seg "$($themes.Count) palettes available. Run 'termi-theme list' to see them."))
    Add-Step $steps 'line' @()
    Add-Step $steps 'sleep' 0.3

    Add-Typing $steps "termi-theme install $name"
    Add-Reading $steps
    $packages = @(Get-PackageNames $name)
    $sizes = @{}; $total = 0
    foreach ($package in $packages) { $sizes[$package] = Get-PackageSize $package; $total += $sizes[$package] }
    Add-Step $steps 'line' @(, (Seg 'The following NEW packages will be installed:'))
    Add-Wrapped $steps $packages Accent
    Add-Step $steps 'line' @(, (Seg "0 upgraded, $($packages.Count) newly installed, 0 to remove and 0 not upgraded."))
    Add-Step $steps 'line' @(, (Seg "Need to get $(Human $total) of archives."))
    Add-Step $steps 'line' @(, (Seg "After this operation, $(Human ($total * 3)) of additional disk space will be used."))
    Add-Step $steps 'sleep' 0.3
    [void](Add-Fetch $steps @(foreach ($package in $packages) { , @('Get', "rolling/$name amd64 $package all $Version", $sizes[$package], $package) }))
    Add-Step $steps 'line' @(, (Seg "Fetched $(Human $total) in 0s ($(Human ($total * 7))/s)"))
    $count = 2 * $packages.Count + 2; $done = 0
    Add-Step $steps 'progress' 0.0
    for ($i = 0; $i -lt $packages.Count; $i++) {
        $package = $packages[$i]
        Add-Step $steps 'line' @(, (Seg "Selecting previously unselected package $package."))
        if ($i -eq 0) {
            Add-Step $steps 'line' @(, (Seg '(Reading database ... '))
            for ($pct = 5; $pct -le 100; $pct += 5) {
                Add-Step $steps 'replace' @(, (Seg "(Reading database ... $pct%"))
                Add-Step $steps 'sleep' 0.012
            }
            Add-Step $steps 'replace' @(, (Seg "(Reading database ... $(300 + (Get-PackageSize $name) % 900) files and directories currently installed.)"))
        }
        Add-Step $steps 'line' @(, (Seg "Preparing to unpack .../$i-${package}_${Version}_all.deb ..."))
        Add-Step $steps 'sleep' (0.08 + 0.12 * $script:Random.NextDouble())
        Add-Step $steps 'line' @(, (Seg "Unpacking $package ($Version) ..."))
        $done++
        Add-Step $steps 'progress' ($done / $count)
        Add-Step $steps 'sleep' (0.08 + 0.12 * $script:Random.NextDouble())
    }
    Add-Step $steps 'line' @(, (Seg "Setting up $($packages[0]) ($Version) ..."))
    Add-Step $steps 'call' @{ Run = 'apply'; Name = $name; Themes = $themes; Packages = $packages; Done = $done; Count = $count }
    , $steps
}

function Get-InstallTail($v, $result) {
    # The steps after the real apply: what it did decides what is shown.
    $more = New-Object System.Collections.Generic.List[object]
    $failures = @($result.Lines | Where-Object { $_ -like 'Could not*' })
    $d = $v.Done + 1
    Add-Step $more 'progress' ($d / $v.Count)
    foreach ($package in @($v.Packages | Select-Object -Skip 1)) {
        Add-Step $more 'sleep' (0.08 + 0.1 * $script:Random.NextDouble())
        Add-Step $more 'line' @(, (Seg "Setting up $package ($Version) ..."))
        $d++
        Add-Step $more 'progress' ($d / $v.Count)
    }
    foreach ($line in $failures) { Add-Step $more 'line' @((Seg 'E: ' Red -Bold), (Seg $line)) }
    Add-Step $more 'line' @(, (Seg "Processing triggers for termi-theme ($Version) ..."))
    Add-Step $more 'progress' 1.0
    Add-Step $more 'sleep' 0.25
    Add-Step $more 'progress' $null
    if ($result.Lines -like '*applied*') { Add-Step $more 'osc' $v.Themes[$v.Name]; Add-Step $more 'line' @(); Add-Step $more 'granted' }
    Add-Step $more 'line' @()
    foreach ($line in $result.Lines) { if ($failures -notcontains $line) { Add-ResultLine $more $line } }
    , $more
}

function Get-ResetTail($v, $result) {
    $more = New-Object System.Collections.Generic.List[object]
    if ($v.Saved) {
        foreach ($package in $v.Packages) {
            Add-Step $more 'line' @(, (Seg "Purging configuration files for $package ($Version) ..."))
            Add-Step $more 'sleep' 0.06
        }
        Add-Step $more 'line' @(, (Seg "Processing triggers for termi-theme ($Version) ..."))
    }
    Add-Step $more 'oscreset'
    Add-Step $more 'line' @()
    foreach ($line in $result.Lines) { Add-ResultLine $more $line }
    , $more
}

function Invoke-CallStep($con, $v) {
    # Runs the real apply or reset, then queues the steps that report on it.
    if ($v.Run -eq 'apply') {
        $con.Result = Invoke-ApplyCore $v.Name $v.Themes
        $more = Get-InstallTail $v $con.Result
    } else {
        $con.Result = Invoke-ResetCore
        $more = Get-ResetTail $v $con.Result
    }
    $con.Steps.InsertRange($con.Index, $more)
}

function Add-ResultLine($steps, [string]$line) {
    $bad = $line -like 'Could not*' -or $line -like 'No supported*' -or $line -like 'Some colors*'
    if ($bad) { Add-Step $steps 'line' @(, (Seg "[-] $line" Red -Bold)) }
    else { Add-Step $steps 'line' @(, (Seg "[+] $line" Accent -Bold)) }
}

function Get-ResetSteps {
    $steps = New-Object System.Collections.Generic.List[object]
    $backup = Read-Backup
    $current = $backup.current
    $saved = (Test-Path -LiteralPath $BackupFile)
    $packages = @($(if ($current) { "termi-palette-$current" } else { 'termi-palette' }))
    if ($backup.terminal.Count) { $packages += 'termi-target-windows-terminal' }
    if ($backup.console.Count) { $packages += 'termi-target-classic-console' }
    Add-Typing $steps 'termi-theme purge'
    Add-Reading $steps
    if (-not $saved) {
        Add-Step $steps 'line' @(, (Seg "Package 'termi-palette' is not installed, so not removed"))
        Add-Step $steps 'line' @(, (Seg '0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.'))
    } else {
        Add-Step $steps 'line' @(, (Seg 'The following packages will be REMOVED:'))
        Add-Wrapped $steps @($packages | ForEach-Object { "$_*" }) Red
        Add-Step $steps 'line' @(, (Seg "0 upgraded, 0 newly installed, $($packages.Count) to remove and 0 not upgraded."))
        Add-Step $steps 'line' @(, (Seg '(Reading database ... 100%'))
        Add-Step $steps 'sleep' 0.2
        foreach ($package in $packages) {
            Add-Step $steps 'line' @(, (Seg "Removing $package ($Version) ..."))
            Add-Step $steps 'sleep' (0.08 + 0.1 * $script:Random.NextDouble())
        }
    }
    Add-Step $steps 'call' @{ Run = 'reset'; Saved = $saved; Packages = $packages }
    , $steps
}

function Start-Steps($steps) {
    @{ Steps = $steps; Index = 0; Wait = 0.0; Fast = $false; Done = $false; Result = @{ Lines = @(); Code = 0 }
        Lines = (New-Object System.Collections.Generic.List[object]); Status = $null; Progress = $null; Changed = $true }
}

function Step-Console($con, [double]$now) {
    # Plays steps until one asks to wait. Returns nothing; sets Changed.
    while (-not $con.Done -and $now -ge $con.Wait) {
        if ($con.Index -ge $con.Steps.Count) { $con.Done = $true; $con.Changed = $true; return }
        $step = $con.Steps[$con.Index]
        $con.Index++
        switch ($step.K) {
            'sleep' { $con.Wait = $now + $(if ($con.Fast) { 0 } else { $step.V }) }
            'line' { $con.Lines.Add(@{ K = 'text'; V = $step.V; T = $now }); $con.Changed = $true }
            'replace' { $con.Lines[$con.Lines.Count - 1] = @{ K = 'text'; V = $step.V; T = $now }; $con.Changed = $true }
            'status' { $con.Status = $step.V; $con.Changed = $true }
            'progress' { $con.Progress = $step.V; $con.Changed = $true }
            'granted' { $con.Lines.Add(@{ K = 'art'; V = 0; T = $now }); $con.Lines.Add(@{ K = 'art'; V = 1; T = $now }); $con.Changed = $true }
            'osc' { Set-WindowColors $step.V }
            'oscreset' { Reset-WindowColors }
            'call' {
                Invoke-CallStep $con $step.V
                $con.Wait = [double]::MinValue
                return
            }
        }
    }
}

function Get-GrantedRow([int]$row, [double]$age, [switch]$Plain) {
    # One row of ACCESS GRANTED: glitching for a moment, then a steady gradient.
    $paint = { param($color) if ($Plain) { Get-Ink $color -Bold } else { Tc $color $Look.Bg -Bold } }
    $art = $script:Art.granted[$row]
    if ($age -lt 0.45) {
        $shift = $script:Random.Next(-2, 3)
        return @{ Shift = $shift; Text = (& $paint $Look.Glitch[$script:Random.Next(5)]) + $art }
    }
    $sb = New-Object System.Text.StringBuilder
    $last = -1
    for ($i = 0; $i -lt $art.Length; $i++) {
        $k = 5 - [int][math]::Floor($i * 6 / $art.Length)
        if ($k -ne $last) { [void]$sb.Append((& $paint $Look.Logo[$k])); $last = $k }
        [void]$sb.Append($art[$i])
    }
    @{ Shift = 0; Text = $sb.ToString() }
}

function Get-SegText($segments, [switch]$Plain) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($seg in $segments) {
        $role = $seg[1]; $bold = $seg[2]
        $color = if ($role) { $Look[$role] } else { $Look.Fg }
        $style = if ($Plain) { if ($role) { Get-Ink $color -Bold:$bold } elseif ($bold) { "$E[0;1m" } else { "$E[0m" } }
                 elseif ($role -or $bold) { Tc $color $Look.Bg -Bold:$bold } else { $CSoft }
        [void]$sb.Append($style).Append($seg[0])
    }
    $sb.ToString()
}

function Get-PlainLength($segments) { $n = 0; foreach ($seg in $segments) { $n += $seg[0].Length }; $n }

function Invoke-StepsPlain($steps) {
    # Plays the steps on the normal screen, scrolling like the real thing,
    # with the progress bar pinned to the last line.
    $con = Start-Steps $steps
    $rows = [Console]::WindowHeight; $cols = [Console]::WindowWidth
    $region = $false; $statusShown = $false
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        try { [Console]::CursorVisible = $false } catch { }
        while ($con.Index -lt $con.Steps.Count) {
            $step = $con.Steps[$con.Index]; $con.Index++
            if ($step.K -in 'line', 'replace', 'granted' -and $statusShown) { [Console]::Write("`r$E[K"); $statusShown = $false }
            switch ($step.K) {
                'sleep' {
                    if (-not $con.Fast) {
                        $until = $clock.Elapsed.TotalSeconds + $step.V
                        while ($clock.Elapsed.TotalSeconds -lt $until) {
                            if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); $con.Fast = $true; break }
                            Start-Sleep -Milliseconds 5
                        }
                    }
                }
                'line' { [Console]::Write((Get-SegText $step.V -Plain) + "$E[0m`n") }
                'replace' { [Console]::Write("$E[1A`r$E[K" + (Get-SegText $step.V -Plain) + "$E[0m`n") }
                'status' {
                    if ($step.V) {
                        $text = ($step.V | ForEach-Object { $_[0] }) -join ''
                        [Console]::Write("`r" + $text.Substring(0, [math]::Min($text.Length, $cols - 1)) + "$E[K")
                        $statusShown = $true
                    }
                }
                'progress' {
                    if ($null -eq $step.V) {
                        if ($region) { [Console]::Write("${E}7$E[0;${rows}r${E}8${E}7$E[${rows};1H$E[0K${E}8"); $region = $false }
                    } else {
                        if (-not $region) { [Console]::Write("`n${E}7$E[0;$($rows - 1)r${E}8$E[1A"); $region = $true }
                        $label = 'Progress: [{0,3}%]' -f [int][math]::Floor($step.V * 100)
                        $size = [math]::Max($cols - $label.Length - 4, 10)
                        $filled = [int][math]::Floor($size * $step.V)
                        [Console]::Write("${E}7$E[${rows};1H$E[0;30;42m$label$E[0m [$('#' * $filled)$('.' * ($size - $filled))]$E[K${E}8")
                    }
                }
                'granted' {
                    foreach ($row in 0, 1) { [Console]::Write((Get-GrantedRow $row 1.0 -Plain).Text + "$E[0m`n") }
                }
                'osc' { Set-WindowColors $step.V }
                'oscreset' { Reset-WindowColors }
                'call' { Invoke-CallStep $con $step.V }
            }
        }
    } finally {
        if ($region) { [Console]::Write("${E}7$E[0;${rows}r${E}8${E}7$E[${rows};1H$E[0K${E}8") }
        if ($statusShown) { [Console]::Write("`r$E[K") }
        [Console]::Write("$E[0m")
        try { [Console]::CursorVisible = $true } catch { }
    }
    $con.Result.Code
}

# --- the boot screen --------------------------------------------------------------
# Rain, the logo, the $ loader, the boot log and the signature as one scene in
# the theme's colors. As an intro it stops when the loader is done, and the
# install sequence takes over.

function Get-BootInfo([switch]$Quick, [string]$Intro = '') {
    $themes = Get-Themes
    $current = (Read-Backup).current
    if (-not $themes.Contains([string]$current)) { $current = $null }
    $targets = @(Get-Targets)
    $mine = @($themes.Values | Where-Object { $_.User }).Count
    $k = if ($Intro) { 0.6 } elseif ($Quick) { 0.4 } else { 1.0 }
    $shown = if ($Intro) { $Intro } elseif ($current) { $current } else { $DefaultTheme }
    @{
        K = $k; End = $(if ($Intro) { 3.0 } else { 4.4 }) * $k; Intro = $Intro; Scene = $null
        Palette = $themes[$shown].Palette
        Log = @("Started termi-theme palette engine v$Version.",
            "Detected terminals: $(if ($targets.Count) { $targets -join ', ' } else { 'none (this window only)' }).",
            "Mounted theme vault: $($themes.Count) themes, $mine custom.",
            $(if ($Intro) { "Selected palette: $Intro." } else { "Linked active palette: $(if ($current) { $current } else { 'none yet' })." }),
            'Reached target Hacker Mode.')
        Signature = "$(Get-Who) $($Ch.Dot) theme $(if ($current) { $current } else { 'none' }) $($Ch.Dot) $((Get-Date).ToString('ddd dd MMM yyyy HH:mm', [Globalization.CultureInfo]::InvariantCulture))"
    }
}

function New-Rain([int]$top, [int]$left, [int]$h, [int]$w, $holes) {
    # Matrix rain that leaves the holes (row, column, height, width) alone.
    $drops = @{}
    for ($x = 0; $x -lt $w; $x += 2) { $drops[$x] = $script:Random.Next(-[int]($h / 2), $h + 20) }
    $mask = New-Object bool[] ($h * $w)
    foreach ($hole in $holes) {
        for ($r = [math]::Max(0, $hole[0] - $top); $r -lt [math]::Min($h, $hole[0] - $top + $hole[2]); $r++) {
            for ($c = [math]::Max(0, $hole[1] - $left); $c -lt [math]::Min($w, $hole[1] - $left + $hole[3]); $c++) { $mask[$r * $w + $c] = $true }
        }
    }
    @{ Top = $top; Left = $left; H = $h; W = $w; Drops = $drops; Mask = $mask }
}

function Step-Rain($rain) {
    # Bright head, a body that fades behind it, erased tail.
    $chars = '01ABCDEF$#@%&*+=<>?/'
    $at = @(0, 1, 3, 7, 11, 15, 19)
    $w = $rain.W; $mask = $rain.Mask
    foreach ($x in @($rain.Drops.Keys)) {
        $y = $rain.Drops[$x]
        for ($i = 0; $i -lt $at.Count; $i++) {
            $row = $y - $at[$i]
            if ($row -ge 0 -and $row -lt $rain.H -and -not $mask[$row * $w + $x]) {
                Put ($rain.Top + $row) ($rain.Left + $x) $RainStyles[$i] $chars[$script:Random.Next($chars.Length)]
            }
        }
        $tail = $y - 23
        if ($tail -ge 0 -and $tail -lt $rain.H -and -not $mask[$tail * $w + $x]) { Put ($rain.Top + $tail) ($rain.Left + $x) $CText ' ' }
        $rain.Drops[$x] = if ($tail -ge $rain.H) { - $script:Random.Next(0, [int]($rain.H / 2) + 1) } else { $y + 1 }
    }
}

function Get-SquareCells([int]$w, [int]$h) {
    $cells = New-Object System.Collections.Generic.List[object]
    for ($c = 0; $c -lt $w; $c++) { $cells.Add(@(0, $c)) }
    for ($r = 1; $r -lt $h; $r++) { $cells.Add(@($r, ($w - 1))) }
    for ($c = $w - 2; $c -ge 0; $c--) { $cells.Add(@(($h - 1), $c)) }
    for ($r = $h - 2; $r -gt 0; $r--) { $cells.Add(@($r, 0)) }
    , $cells.ToArray()
}

function Show-Loader([double]$fraction, [int]$top, [int]$left) {
    # A 20x10 square of $ signs: a bright trail three laps round, then lit up.
    if (-not $script:Square) { $script:Square = Get-SquareCells 20 10 }
    $cells = $script:Square; $n = $cells.Count
    $done = $fraction -ge 1
    foreach ($cell in $cells) { Put ($top + $cell[0]) ($left + $cell[1]) $(if ($done) { $CSecondB } else { $CBase }) '$' }
    if ($done) { Put ($top + 4) ($left + 3) $CWhiteB '   COMPLETE   '; return }
    $f = [int][math]::Floor($fraction * 3 * $n)
    for ($i = 0; $i -lt [math]::Min(10, $f + 1); $i++) {
        $cell = $cells[($f - $i) % $n]
        Put ($top + $cell[0]) ($left + $cell[1]) $(if ($i -eq 0) { $CWhiteB } else { $CAccentB }) '$'
    }
    Put ($top + 4) ($left + 4) $CGoldB ('LOADING {0,3}%' -f [int][math]::Floor($fraction * 100))
}

function Get-BootScene($info, [int]$top, [int]$left, [int]$h, [int]$w) {
    # Where everything goes, worked out once per window size.
    $big = $w -ge 64 -and $h -ge 19
    $gap = if ($h -ge 22 -or -not $big) { 1 } else { 0 }
    $art = if ($big) { $script:Art.logo } else { $script:Art.mini }
    $lw = 0; foreach ($row in $art) { $lw = [math]::Max($lw, $row.Length) }
    $rows = $art.Count + 1
    $mid = if ($big) { 10 } else { 1 }
    $s = @{ H = $h; W = $w; Big = $big; Logo = $art; Reveal = (New-Reveal ($art.Count * $lw) $info.K) }
    $s.Y = $top + [math]::Max(0, [int][math]::Floor(($h - ($rows + $mid + 3 + 3 * $gap)) / 2))
    $s.X = $left + [int][math]::Floor(($w - $lw) / 2)
    $s.MidY = $s.Y + $rows + $gap
    $s.EndY = $s.MidY + $mid + $gap
    $s.SignY = $s.EndY + 2 + $gap
    $s.EndX = $left + [int][math]::Floor(($w - $script:Art.granted[0].Length) / 2)
    $holes = @(, @($s.Y, ($s.X - 1), $rows, ($lw + 3)))
    if ($big) {
        $logW = 0; foreach ($line in $info.Log) { $logW = [math]::Max($logW, $line.Length + 9) }
        $s.LogW = [math]::Min($logW, $w - 25)
        $s.LoadX = $left + [int][math]::Floor(($w - 23 - $s.LogW) / 2)
        $holes += , @($s.MidY, ($s.LoadX - 1), $mid, ($s.LogW + 25))
    } else {
        $s.Bar = [math]::Min(30, $w - 16)
        $s.LoadX = $left + [int][math]::Floor(($w - $s.Bar - 14) / 2)
        $holes += , @($s.MidY, $s.LoadX, 1, ($s.Bar + 15))
    }
    if (-not $info.Intro) {
        $holes += , @($s.EndY, ($s.EndX - 2), 2, ($script:Art.granted[0].Length + 4))
        $holes += , @($s.SignY, ($left + [math]::Max(0, [int][math]::Floor(($w - $info.Signature.Length) / 2)) - 1), 1, ($info.Signature.Length + 2))
    }
    $s.Rain = New-Rain $top $left $h $w $holes
    $s
}

function Show-BootFrame($info, [int]$top, [int]$left, [int]$h, [int]$w, [double]$t) {
    $k = $info.K
    if (-not $info.Scene -or $info.Scene.H -ne $h -or $info.Scene.W -ne $w) { $info.Scene = Get-BootScene $info $top $left $h $w }
    $s = $info.Scene
    Step-Rain $s.Rain
    $sweep = if ($t -gt 1.2 * $k) { ($t % 5.0) * 45 - 12 } else { -99 }
    $logo = Get-LogoRows $s.Logo $t $sweep $true $s.Reveal
    for ($i = 0; $i -lt $logo.Count; $i++) { Put ($s.Y + $i) $s.X '' $logo[$i] }
    $fraction = [math]::Min(1.0, [math]::Max(0.0, ($t - 0.2 * $k) / (2.4 * $k)))
    if ($s.Big) {
        Show-Loader $fraction $s.MidY $s.LoadX
        $x = $s.LoadX + 23
        for ($i = 0; $i -lt $info.Log.Count; $i++) {
            $at = (0.4 + 0.4 * $i) * $k
            if ($t -lt $at) { break }
            $mark = if ($t -lt $at + 0.2 * $k) { "$CText[$CGoldB **** $CText] " } else { "$CText[$CAccentB  OK  $CText] " }
            Put ($s.MidY + 1 + $i) $x $mark ''
            Put-Clip ($s.MidY + 1 + $i) ($x + 9) $CSoft $info.Log[$i] ($s.LogW - 9)
        }
        if ($t -ge 2.0 * $k) {
            $offset = [int][math]::Floor($t * 12)
            for ($i = 0; $i -lt 8; $i++) {
                $color = $info.Palette[($i + $offset) % 16]
                Put ($s.MidY + 7 + [int][math]::Floor($i / 4)) ($x + 9 * ($i % 4)) (Tc $color $Look.Bg) "0x$($color.Substring(1).ToUpper()) "
            }
        }
    } else {
        $filled = [int][math]::Floor($s.Bar * $fraction)
        Put $s.MidY $s.LoadX $CSecondB ' LOADING '
        [void]$script:Buf.Append($CAccentB).Append($Ch.Block * $filled).Append($CDark).Append($Ch.Shade * ($s.Bar - $filled))
        [void]$script:Buf.Append($CGoldB).Append((' {0,3}%' -f [int][math]::Floor($fraction * 100)))
    }
    if ($info.Intro -or $t -lt 2.7 * $k) { return }
    foreach ($row in 0, 1) {
        $g = Get-GrantedRow $row ($t - 2.7 * $k)
        Clear-Row ($s.EndY + $row) ($s.EndX - 2) ($script:Art.granted[0].Length + 4)
        Put ($s.EndY + $row) ($s.EndX + $g.Shift) '' $g.Text
    }
    if ($t -ge 3.15 * $k) {
        Put-Clip $s.SignY ($left + [math]::Max(0, [int][math]::Floor(($w - $info.Signature.Length) / 2))) $CSoft $info.Signature $w
    }
}

function Get-SignatureLine($info) {
    # The one line the splash leaves behind on the normal screen.
    $name = 'TERMI-THEME'
    $title = ''
    for ($i = 0; $i -lt $name.Length; $i++) { $title += "$(Get-Ink $Look.Logo[[int][math]::Floor($i * 6 / $name.Length)] -Bold)$($name[$i])" }
    $edge = Get-Ink $Look.Accent
    "$edge[$title$edge] v$Version$E[0m $($Ch.Dot) $($info.Signature)"
}

function Test-BootFits { -not [Console]::IsOutputRedirected -and [Console]::WindowHeight -ge 12 -and [Console]::WindowWidth -ge 60 }

function Show-Boot($info) {
    # Plays a boot screen on its own screen; any key skips it.
    $script:Art = Get-Art
    $ctrlC = [Console]::TreatControlCAsInput
    [Console]::Write("$E[?1049h$E[?25l$CText$E[2J")
    try {
        [Console]::TreatControlCAsInput = $true
        $rows = [Console]::WindowHeight; $cols = [Console]::WindowWidth - 1
        $border = Get-BorderCells $rows $cols
        Show-Border $border
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            $t = $clock.Elapsed.TotalSeconds
            Step-Border $border
            Show-BootFrame $info 1 1 ($rows - 2) ($cols - 2) $t
            Send-Frame
            if ($t -gt $info.End) { break }
            if (-not [Console]::IsInputRedirected -and [Console]::KeyAvailable) { [void][Console]::ReadKey($true); break }
            Start-Sleep -Milliseconds 30
        }
    } finally {
        [Console]::Write("$E[0m$E[?1049l$E[?25h")
        [Console]::TreatControlCAsInput = $ctrlC
    }
}

function Start-Splash([switch]$Quick) {
    $info = Get-BootInfo -Quick:$Quick
    if ([Console]::IsOutputRedirected) { Say "TERMI-THEME v$Version $($Ch.Dot) $($info.Signature)"; return 0 }
    Enable-VT
    Set-CurrentLook (Get-Themes)
    if (Test-BootFits) { Show-Boot $info }
    Say (Get-SignatureLine $info)
    0
}

# --- the snake game -----------------------------------------------------------------
# The same snake with a player at the keys. It grows with every $$ and speeds
# up; a wall or its own body ends the game.

$Turns = @{ UpArrow = -1, 0; W = -1, 0; K = -1, 0; DownArrow = 1, 0; S = 1, 0; J = 1, 0
    LeftArrow = 0, -1; A = 0, -1; H = 0, -1; RightArrow = 0, 1; D = 0, 1; L = 0, 1 }

function New-Game([int]$w, [int]$h) {
    # State: ready, playing, paused, over or won.
    $g = @{ W = $w; H = $h; Score = 0; Dying = 0; Food = -1; Drawn = @(); State = 'ready'; Heading = @(0, 1)
        Body = New-Object System.Collections.Generic.List[int]; Turns = New-Object System.Collections.Generic.Queue[object] }
    Reset-Snake $g
    $g
}

function Get-GameDelay($g) { [math]::Max(0.06, 0.15 - 0.004 * $g.Score) }   # seconds between steps

function Set-Heading($g, $heading) {
    # Queues a turn. Two may wait, so a quick up-left is not lost.
    if ($g.State -notin 'ready', 'playing') { return }
    $last = if ($g.Turns.Count) { @($g.Turns.ToArray())[-1] } else { $g.Heading }
    if ($heading[0] -eq -$last[0] -and $heading[1] -eq -$last[1]) { return }   # it cannot turn back into itself
    $g.State = 'playing'
    if (($heading[0] -ne $last[0] -or $heading[1] -ne $last[1]) -and $g.Turns.Count -lt 2) { $g.Turns.Enqueue($heading) }
}

function Step-Game($g) {
    if ($g.State -ne 'playing') { return }
    if ($g.Turns.Count) { $g.Heading = $g.Turns.Dequeue() }
    $r = [int][math]::Floor($g.Body[0] / $g.W) + $g.Heading[0]
    $c = $g.Body[0] % $g.W + $g.Heading[1]
    $next = $r * $g.W + $c
    $tail = $g.Body[$g.Body.Count - 1]
    $g.Body.RemoveAt($g.Body.Count - 1)              # it moves on before the head arrives
    if ($r -lt 0 -or $r -ge $g.H -or $c -lt 0 -or $c -ge $g.W -or $g.Body.Contains($next)) {
        $g.Body.Add($tail)
        $g.State = 'over'; $g.Dying = 1
        return
    }
    $g.Body.Insert(0, $next)
    if ($next -eq $g.Food) {
        $g.Body.Add($tail)
        $g.Score++
        Set-Food $g
        if ($g.Food -lt 0) { $g.State = 'won' }
    }
}

function Show-Box([int]$rows, [int]$cols, $lines) {
    # A small framed notice in the middle of the screen: lines of (text, style).
    $w = 0; foreach ($line in $lines) { $w = [math]::Max($w, $line[0].Length + 6) }
    $top = [int][math]::Floor(($rows - $lines.Count - 2) / 2); $left = [int][math]::Floor(($cols - $w) / 2)
    $edge = '+' + '-' * ($w - 2) + '+'
    Put $top $left $CAccentB $edge
    for ($i = 0; $i -lt $lines.Count; $i++) {
        Put ($top + 1 + $i) $left $CAccentB ('|' + ' ' * ($w - 2) + '|')
        Put ($top + 1 + $i) ($left + [int][math]::Floor(($w - $lines[$i][0].Length) / 2)) $lines[$i][1] $lines[$i][0]
    }
    Put ($top + $lines.Count + 1) $left $CAccentB $edge
}

function Show-GameHud($g, [int]$best, [int]$cols) {
    $score = "  score $($g.Score)"; $top = "  best $([math]::Max($best, $g.Score))"
    Put 1 3 $CAccentB 'SNAKE'
    [void]$script:Buf.Append($CGoldB).Append($score).Append($CSoft).Append($top)
    $x = 8 + $score.Length + $top.Length
    Put-Clip 1 $x $CDim "  $($Ch.Dot)  arrows or WASD  $($Ch.Dot)  p pause  $($Ch.Dot)  q quit" ($cols - 2 - $x)
}

function Show-Game($g, $border, [int]$rows, [int]$cols, [int]$best, [bool]$record, [double]$t) {
    # The whole screen, drawn when the state or the window changes.
    [void]$script:Buf.Append("$CText$E[2J")
    Show-Border $border
    if ($cols -lt 2 * $g.W + 6 -or $rows -lt $g.H + 6) {
        Put-Clip ([int][math]::Floor($rows / 2)) 2 $CGoldB 'enlarge the window, or press q' ($cols - 4)
        return
    }
    Show-GameHud $g $best $cols
    $left = [int][math]::Floor(($cols - 2 * $g.W) / 2)
    $edge = if ($g.State -eq 'over') { $CRedB } else { $CSecond }
    foreach ($r in 2, (3 + $g.H)) { Put $r ($left - 1) $edge ('+' + '-' * (2 * $g.W) + '+') }
    for ($r = 3; $r -lt 3 + $g.H; $r++) { Put $r ($left - 1) $edge '|'; Put $r ($left + 2 * $g.W) $edge '|' }
    Show-Snake $g 3 $left $t -Floor
    switch ($g.State) {
        'ready' { Show-Box $rows $cols @(@('Press an arrow key to start', $CWhiteB), @('Eat the $$, miss the walls', $CSoft)) }
        'paused' { Show-Box $rows $cols @(@('PAUSED', $CGoldB), @('p to go on', $CSoft)) }
        { $_ -in 'over', 'won' } {
            $title = if ($g.State -eq 'over') { @('GAME OVER', $CRedB) } else { @('YOU FILLED THE BOARD', $CAccentB) }
            $score = "score $($g.Score)$(if ($record) { "  $($Ch.Dot)  new best!" })"
            Show-Box $rows $cols @($title, @($score, $CGoldB), @('Enter to play again, q to quit', $CSoft))
        }
    }
}

function Start-Play {
    # The snake game on the whole screen, until the player quits.
    $best = Get-SnakeBest
    $game = $null; $record = $false; $size = ''; $shown = ''; $due = 0.0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $t = $clock.Elapsed.TotalSeconds
        $now = "$([Console]::WindowWidth)x$([Console]::WindowHeight)"
        if ($now -ne $size) {
            $size = $now; $shown = ''
            $rows = [Console]::WindowHeight; $cols = [Console]::WindowWidth - 1
            $border = Get-BorderCells $rows $cols; $border.Step = 2
            $w = [math]::Max(19, [int][math]::Floor(($cols - 6) / 2)); $h = [math]::Max(6, $rows - 6)
            if (-not $game -or $game.State -eq 'ready') { $game = New-Game $w $h }
            elseif ($game.State -eq 'playing') { $game.State = 'paused' }   # the board keeps its size until the next game
        }
        $fits = $cols -ge 2 * $game.W + 6 -and $rows -ge $game.H + 6
        if ($game.State -eq 'playing' -and $t -ge $due) {
            Step-Game $game
            $due = [math]::Max($due + (Get-GameDelay $game), $t)
            if ($game.State -in 'over', 'won' -and $game.Score -gt $best) { $best = $game.Score; $record = $true; Save-SnakeBest $best }
        }
        if ($game.State -ne $shown) { $shown = $game.State; Show-Game $game $border $rows $cols $best $record $t }
        elseif ($game.State -eq 'playing') {
            Show-Snake $game 3 ([int][math]::Floor(($cols - 2 * $game.W) / 2)) $t
            Show-GameHud $game $best $cols
        }
        Step-Border $border
        Send-Frame
        $until = $t + 0.033
        do {
            while ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                $name = [string]$key.Key
                if ($name -in 'Q', 'Escape' -or $key.KeyChar -eq [char]3) {
                    if ($game.Score -gt $best) { Save-SnakeBest $game.Score }
                    return
                }
                if (-not $fits) { continue }
                if ($game.State -in 'over', 'won') {
                    if ($name -in 'Enter', 'Spacebar') { $game = New-Game $w $h; $record = $false; $until = 0; break }
                } elseif ($Turns.ContainsKey($name)) {
                    if ($game.State -eq 'ready') { $due = $clock.Elapsed.TotalSeconds }
                    Set-Heading $game $Turns[$name]
                } elseif ($name -in 'P', 'Spacebar') {
                    if ($game.State -eq 'playing') { $game.State = 'paused' }
                    elseif ($game.State -eq 'paused') { $game.State = 'playing'; $due = $clock.Elapsed.TotalSeconds + (Get-GameDelay $game) }
                }
            }
            if ($clock.Elapsed.TotalSeconds -lt $until) { Start-Sleep -Milliseconds 5 }
        } while ($clock.Elapsed.TotalSeconds -lt $until)
    }
}

function Start-Snake {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { Warn 'snake needs an interactive terminal'; return 1 }
    Enable-VT
    Set-CurrentLook (Get-Themes)
    $ctrlC = [Console]::TreatControlCAsInput
    [Console]::Write("$E[?1049h$E[?25l")
    try {
        [Console]::TreatControlCAsInput = $true
        Start-Play
    } finally {
        [Console]::Write("$E[0m$E[2J$E[?1049l$E[?25h")
        [Console]::TreatControlCAsInput = $ctrlC
    }
    0
}

function Show-PreviewCommand([string]$name, $theme) {
    Enable-VT
    # Windows has no window to measure when the output is piped or redirected.
    $cols = try { [Console]::WindowWidth } catch { 80 }
    $w = [math]::Min([math]::Max($cols, 40) - 2, 60)
    Set-Look $theme
    Say "$(Get-Ink $Look.Accent -Bold) PREVIEW $($Ch.Dot) $name$E[0m"
    $base = Tc $theme.Fg $theme.Bg
    foreach ($line in (Get-PreviewLines $theme 12)) {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append(" $base ")
        $n = 1
        foreach ($seg in $line) {
            $text = $seg[0].Substring(0, [math]::Min($seg[0].Length, [math]::Max(0, $w - 1 - $n)))
            [void]$sb.Append($seg[1]).Append($text); $n += $text.Length
        }
        [void]$sb.Append($base).Append(' ' * [math]::Max(0, $w - $n)).Append("$E[0m")
        Say $sb.ToString()
    }
    Say ''
    Say " Apply it with: termi-theme install $name"
    0
}

# --- the live menu ------------------------------------------------------------------

$MinRows = 16; $MinCols = 60     # the compact menu; the full one starts at 24 by 80
$PreviewRows = 12                # the preview without extras

function Test-LiveMenu {
    -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and
        [Console]::WindowWidth -gt $MinCols -and [Console]::WindowHeight -ge $MinRows
}

# The theme a number key stands for: 1 to 9, then 0 for the tenth; -1 for none.
function Get-NumberIndex([string]$key, [int]$count) {
    if ($key -cnotmatch '^[0-9]$') { return -1 }
    $index = ([int]$key + 9) % 10
    if ($index -lt $count) { $index } else { -1 }
}

# A theme name in exactly $width columns. Long ones lose their middle, not their
# end, so my-long-theme-1 and my-long-theme-2 still look different.
function Get-ShortName([string]$name, [int]$width) {
    if ($name.Length -gt $width) {
        $tail = [int][math]::Floor($width / 3)
        $name = $name.Substring(0, $width - 1 - $tail) + $Ch.Cut + $name.Substring($name.Length - $tail)
    }
    $name.PadRight($width)
}

function Get-Layout($m, [int]$rows = [Console]::WindowHeight, [int]$cols = [Console]::WindowWidth - 1) {
    $L = @{ Rows = $rows; Cols = $cols }
    $L.Small = $rows -lt $MinRows -or $cols -lt $MinCols
    $L.Compact = $rows -lt 24 -or $cols -lt 80      # a one-line title instead of the logo
    if ($L.Small) { return $L }
    $L.X0 = 2; $L.W = $cols - 4
    $L.LogoTop = if ($rows -ge 30) { 2 } else { 1 }
    $L.Shadow = $rows -ge 28
    $L.TagRow = if ($L.Compact) { 1 } else { $L.LogoTop + 5 + [int]$L.Shadow }
    $L.Status = $rows - 2; $L.Msg = $rows - 3; $L.Keys = $rows - 4
    $L.MidTop = $L.TagRow + 1; $L.MidBot = $L.Keys - 1
    $avail = $L.MidBot - $L.MidTop + 1
    $n = $m.Names.Count
    if ($L.Compact) {                # the demo snake only gets rows nothing else needs
        $spare = $avail - 1 - [math]::Max($n, $PreviewRows)
        $L.A = if ($spare -ge 3) { [math]::Min(8, $spare) } else { 0 }
    } else { $L.A = [math]::Min(8, [math]::Max(3, $avail - 1 - $n)) }
    $L.Sep = $L.MidTop + $L.A
    $L.L = $avail - 1 - $L.A
    $L.Cells = [int][math]::Floor($L.W / 2)
    $L.ArenaX = $L.X0 + [int][math]::Floor(($L.W - 2 * $L.Cells) / 2)
    $L.Swatches = $L.W -ge 70
    $L.LW = if ($L.W -ge 100) { 37 } elseif ($L.Swatches) { 30 } else { 20 }
    $L.Px = $L.X0 + $L.LW + 2
    $rest = $L.W - $L.LW - 2
    $L.PW = [math]::Min($rest, 76); $L.SW = 0
    if ($rest -ge 93) {              # room for the system panel too
        $L.PW = [math]::Min($rest - 36, 76)
        $L.SW = [math]::Min($rest - $L.PW - 2, 44)
    }
    $L.Sx = $L.Px + $L.PW + 2
    $L.LogoX = $L.X0 + [math]::Max(0, [int][math]::Floor(($L.W - 75) / 2))
    $L
}

function Show-Title($m, [double]$t) {
    # The compact menu's one line in place of the logo.
    $L = $m.L; $buf = $script:Buf
    $name = 'TERMI-THEME'
    $sweep = [int][math]::Floor($t * 14) % 45
    Put $L.TagRow ($L.X0 + 1) '' ''
    for ($i = 0; $i -lt $name.Length; $i++) {
        [void]$buf.Append($(if ($i -eq $sweep) { $CGlint } else { $LogoStyles[[int][math]::Floor($i * 6 / $name.Length)] })).Append($name[$i])
    }
    [void]$buf.Append($CGoldB).Append(" v$Version").Append($CDim).Append(" $($Ch.Dot) ").Append($CWhiteB).Append('hacker-grade terminal themes')
    $x = $L.X0 + 1 + $name.Length + 2 + $Version.Length + 3 + 28
    $end = $L.X0 + $L.W
    if ($x + $Url.Length + 3 -le $end) { Put $L.TagRow ($end - $Url.Length - 1) $CSecond $Url }
}

function Show-Logo($m, [double]$t) {
    $L = $m.L
    $art = $script:Art.logo
    if ($t -lt 0.9 -or -not $m.LogoDrawn) {
        # Decrypting, or after a redraw: every cell.
        $rows = Get-LogoRows $art $t (-99) $L.Shadow $m.Reveal
        for ($i = 0; $i -lt $rows.Count; $i++) { Put ($L.LogoTop + $i) $L.LogoX '' $rows[$i] }
        $m.LogoDrawn = $t -ge 0.9
        $m.Sweep = -99
        return
    }
    # Then only the cells the glint passes over: where it is and where it was.
    $sweep = ($t % 5.0) * 45 - 12
    $last = $m.Sweep
    $m.Sweep = $sweep
    if ($sweep -gt 80 -and $last -gt 80) { return }
    $buf = $script:Buf
    for ($r = 0; $r -lt $art.Count; $r++) {
        $line = $art[$r]
        foreach ($center in $last, $sweep) {
            $from = [math]::Max(0, [int][math]::Floor($center + $r - 4)); $to = [math]::Min($line.Length - 1, [int][math]::Ceiling($center + $r + 4))
            for ($c = $from; $c -le $to; $c++) {
                if ($line[$c] -eq ' ') { continue }
                $d = [math]::Abs(($c - $r) - $sweep)
                $style = if ($d -lt 1.5) { $CWhiteB } elseif ($d -lt 3.5) { $CGlint } else { $LogoStyles[[int][math]::Floor($c * 6 / $m.LogoWidth)] }
                [void]$buf.Append("$E[$($L.LogoTop + $r + 1);$($L.LogoX + $c + 1)H").Append($style).Append($line[$c])
            }
        }
    }
}

function Show-Tagline($m, [bool]$cursor) {
    $L = $m.L
    $dot = " $($Ch.Dot) "
    $total = 28 + 3 + 6 + 3 + $Url.Length
    $x = $L.X0 + [math]::Max(0, [int][math]::Floor(($L.W - $total) / 2))
    Put $L.TagRow $x $CWhiteB 'hacker-grade terminal themes'
    [void]$script:Buf.Append($CDim).Append($dot).Append($CGoldB).Append("v$Version").Append($CDim).Append($dot).Append($CSecond).Append($Url)
    [void]$script:Buf.Append($(if ($cursor) { $CAccent + $Ch.Block } else { "$CText " }))
}

function Show-List($m) {
    $L = $m.L
    $line = $Ch.Line * $L.W
    Put $L.Sep $L.X0 $CDark $line
    Put $L.Sep ($L.X0 + 1) $CAccentB ' THEMES '
    $name = $m.Names[$m.Sel]
    $label = " PREVIEW $($Ch.Dot) $name "
    Put $L.Sep $L.Px $CSecondB $label
    $top = $L.Sep + 1; $h = $L.L
    if ($m.Sel -lt $m.Scroll) { $m.Scroll = $m.Sel } elseif ($m.Sel -ge $m.Scroll + $h) { $m.Scroll = $m.Sel - $h + 1 }
    for ($i = 0; $i -lt $h; $i++) {
        $idx = $m.Scroll + $i
        $row = $top + $i
        if ($idx -ge $m.Names.Count) { Clear-Row $row $L.X0 $L.LW; continue }
        $theme = $m.Themes[$m.Names[$idx]]
        $chosen = $idx -eq $m.Sel
        $bg = if ($chosen) { $Look.Chosen } else { $Look.Bg }
        Clear-Row $row $L.X0 $L.LW (Tc $Look.Fg $bg)
        $arrow = if ($chosen) { " $($Ch.Arrow) " } else { '   ' }
        $num = if ($idx -lt 10) { "$(($idx + 1) % 10) " } else { '  ' }
        $label = Get-ShortName $m.Names[$idx] ($L.LW - $(if ($L.Swatches) { 17 } else { 7 }))
        Put $row $L.X0 (Tc $Look.Accent $bg -Bold) $arrow
        [void]$script:Buf.Append((Tc $Look.Second $bg)).Append($num).Append($(if ($chosen) { Tc $Look.White $bg -Bold } else { Tc $Look.Fg $bg })).Append($label)
        $gap = ''
        if ($L.Swatches) {
            [void]$script:Buf.Append(' ')
            foreach ($color in @($theme.Bg, $theme.Fg) + $theme.Palette[1..6]) {
                [void]$script:Buf.Append((Tc $color $bg)).Append($Ch.Block)
            }
            $gap = ' '
        }
        if ($m.Names[$idx] -eq $m.Current) { [void]$script:Buf.Append((Tc $Look.Accent $bg -Bold)).Append("$gap$($Ch.Bullet)") }
    }
    if ($m.Scroll) { Put $top ($L.X0 + $L.LW - 1) $CGoldB '^' }
    if ($m.Scroll + $h -lt $m.Names.Count) { Put ($top + $h - 1) ($L.X0 + $L.LW - 1) $CGoldB 'v' }
    Show-Preview $m.Themes[$name] $top $L.Px $h $L.PW
    if ($L.SW) {
        Put $L.Sep $L.Sx $CSecondB ' SYSTEM '
        $facts = $m.Facts + @(, @('Window', "$($L.Cols + 1)$($Ch.Times)$($L.Rows)"))
        Show-Lines (Get-InfoLines $name $m.Themes[$name] $facts $h) $top $L.Sx $L.SW
    }
}

function Show-GameHint($m) {
    $L = $m.L
    $hint = " n: play snake $($Ch.Dot) best $($m.Best) "
    $label = " PREVIEW $($Ch.Dot) $($m.Names[$m.Sel]) "
    $used = if ($L.SW) { $L.Sx + 8 } else { $L.Px + $label.Length }
    if ($used + $hint.Length + 2 -lt $L.X0 + $L.W) {
        Put $L.Sep ($L.X0 + $L.W - $hint.Length - 1) $CDim $hint
    }
}

function Show-Footer($m) {
    $L = $m.L
    Clear-Row $L.Keys 1 ($L.Cols - 2)
    if ($m.Mode -eq 'menu') {
        $items = @(@("$($Ch.Up)$($Ch.Down)", 'select'), @('Enter', 'install'), @('x', 'random'), @('n', 'play snake'),
            @('r', 'reset'), @('q', 'quit'))
        if ($L.W -lt 70) { $items = $items[1..5] }   # the message line names the arrow keys
        $x = $L.X0
        foreach ($item in $items) {
            Put $L.Keys $x $CGoldB $item[0]
            Put $L.Keys ($x + $item[0].Length + 1) $CText $item[1]
            $x += $item[0].Length + $item[1].Length + 3
        }
    } elseif ($m.Mode -eq 'install') {
        Put $L.Keys $L.X0 $CSecond $(if ($m.Con.Done) { 'press any key to return' } else { 'installing - any key to fast-forward' })
    }
    Clear-Row $L.Msg 1 ($L.Cols - 2)
    $style = switch ($m.MsgKind) { 'bad' { $CRedB } 'good' { $CAccentB } default { $CSecond } }
    Put-Clip $L.Msg $L.X0 $style $m.Msg $L.W
    $m.Clock = $null
    Show-Status $m 0
}

function Show-Status($m, [double]$t) {
    $L = $m.L
    $spinner = '|/-\'[[int][math]::Floor($t * 10) % 4]
    Put $L.Status $L.X0 $CAccentB $spinner
    $clock = (Get-Date).ToString($(if ($L.W -ge 76) { 'yyyy-MM-dd HH:mm:ss' } else { 'HH:mm:ss' }))
    if ($clock -eq $m.Clock) { return }
    $m.Clock = $clock
    $right = $L.X0 + $L.W - $clock.Length
    $active = if ($m.Current) { $m.Current } else { 'none' }
    $text = "$CAccentB$spinner ONLINE $CBlueB$($m.Who)$CDark  $($Ch.Bar)  ${CDim}active $CMagentaB$active$CDark  $($Ch.Bar)  "
    $plain = "$spinner ONLINE $($m.Who)  $($Ch.Bar)  active $active  $($Ch.Bar)  "
    Clear-Row $L.Status 1 ($L.Cols - 2)
    Put $L.Status $L.X0 '' $text
    Put-Clip $L.Status ($L.X0 + $plain.Length) $CDim $m.Targets ($right - 2 - $L.X0 - $plain.Length)
    Put $L.Status $right $CGold $clock
}

function Show-Console($m, [double]$t) {
    $L = $m.L; $con = $m.Con
    $top = $L.MidTop; $bottom = $L.MidBot
    $chrome = Tc $Look.Fg $Look.Chrome
    Clear-Row $top $L.X0 $L.W $chrome
    Put $top ($L.X0 + 1) (Tc $Look.Red $Look.Chrome) $Ch.Bullet
    Put $top ($L.X0 + 3) (Tc $Look.Second $Look.Chrome) $Ch.Bullet
    Put $top ($L.X0 + 5) (Tc $Look.Accent $Look.Chrome) $Ch.Bullet
    $title = "$(Get-Who): ~"
    Put $top ($L.X0 + [int][math]::Floor(($L.W - $title.Length) / 2)) $chrome $title
    $room = $bottom - $top - 1
    $start = [math]::Max(0, $con.Lines.Count - $room)
    for ($i = 0; $i -lt $room; $i++) {
        $row = $top + 1 + $i
        Clear-Row $row $L.X0 $L.W
        $k = $start + $i
        if ($k -ge $con.Lines.Count) { continue }
        $line = $con.Lines[$k]
        if ($line.K -eq 'art') {
            $g = Get-GrantedRow $line.V ($t - $line.T)
            Put $row ($L.X0 + [int][math]::Floor(($L.W - $script:Art.granted[0].Length) / 2) + $g.Shift) '' $g.Text
        } else {
            $text = Get-SegText $line.V
            if ((Get-PlainLength $line.V) -le $L.W - 1) { Put $row ($L.X0 + 1) '' $text }
            else {
                $plain = ($line.V | ForEach-Object { $_[0] }) -join ''
                Put-Clip $row ($L.X0 + 1) $CSoft $plain ($L.W - 1)
            }
        }
    }
    Clear-Row $bottom $L.X0 $L.W
    if ($null -ne $con.Progress) {
        $label = 'Progress: [{0,3}%]' -f [int][math]::Floor($con.Progress * 100)
        $size = $L.W - $label.Length - 4
        $filled = [int][math]::Floor($size * $con.Progress)
        Put $bottom ($L.X0 + 1) (Tc $Look.Bg $Look.Accent) $label
        [void]$script:Buf.Append($CSoft).Append(" [$('#' * $filled)$('.' * ($size - $filled))]")
    } elseif ($con.Status) {
        $plain = ($con.Status | ForEach-Object { $_[0] }) -join ''
        Put-Clip $bottom ($L.X0 + 1) $CSoft $plain ($L.W - 1)
    }
    $con.Changed = $false
}

function Show-Screen($m, [double]$t) {
    # Everything that only changes on events; the loop animates the rest.
    $L = $m.L
    [void]$script:Buf.Append("$CText$E[2J")
    if ($L.Small) {
        $lines = @(@($CGoldB, "termi-theme needs $($MinCols + 1)$($Ch.Times)$MinRows or more"), @($CText, "this window is $($L.Cols + 1)$($Ch.Times)$($L.Rows)"), @($CSecond, 'enlarge it, or press q'))
        for ($i = 0; $i -lt 3; $i++) {
            $text = $lines[$i][1]
            Put-Clip ([int][math]::Floor($L.Rows / 2) - 1 + $i) ([math]::Max(0, [int][math]::Floor(($L.Cols - $text.Length) / 2))) $lines[$i][0] $text $L.Cols
        }
        return
    }
    Show-Border $m.Border
    $m.LogoDrawn = $false
    if ($L.Compact) { Show-Title $m $t }
    else {
        Show-Logo $m $t
        Show-Life $m.Life $L.LogoTop ($L.LogoX + 65)
        Show-Tagline $m $true
    }
    switch ($m.Mode) {
        'menu' {
            if ($L.A) { Show-Snake $m.Snake $L.MidTop $L.ArenaX $t -Floor }
            Show-List $m
            Show-GameHint $m
        }
        'install' { Show-Console $m $t }
    }
    Show-Footer $m
}

function Set-Message($m, $result) {
    $bad = @($result.Lines | Where-Object { $_ -like 'Could not*' -or $_ -like 'No supported*' -or $_ -like 'Some colors*' })
    $good = @($result.Lines | Where-Object { $bad -notcontains $_ })
    foreach ($line in $result.Lines) { $m.Log.Add($line) }
    if ($result.Code -and $bad.Count) { $m.Msg = "[-] $($bad[0])"; $m.MsgKind = 'bad' }
    elseif ($good.Count) { $m.Msg = "[+] $($good[0])"; $m.MsgKind = 'good' }
}

function Start-Install($m, [int]$idx) {
    $m.Sel = $idx
    $name = $m.Names[$idx]
    if (-not $m.Fx) {
        $result = Invoke-ApplyCore $name $m.Themes
        if ($result.Lines -like '*applied*') { Set-WindowColors $m.Themes[$name] }
        Set-Message $m $result
        $m.Current = (Read-Backup).current
        return
    }
    $m.Mode = 'boot'
    $m.Boot = @{ Info = (Get-BootInfo -Intro $name); Start = -1.0 }
    $m.Con = Start-Steps (Get-InstallSteps $name $m.Themes (-not $m.Updated))
    $m.Updated = $true
}

function Invoke-LiveKey($m, $key) {
    # Returns $false to quit.
    $typed = [string]$key.KeyChar
    if ($typed -eq [string][char]3) { return $false }
    if ($m.L.Small) { return -not ($typed -eq 'q' -or $key.Key -eq 'Escape') }
    if ($m.Mode -eq 'install') {
        if ($m.Con.Done) { Set-Message $m $m.Con.Result; $m.Current = (Read-Backup).current; $m.Mode = 'menu'; $m.Redraw = $true }
        else { $m.Con.Fast = $true }
        return $true
    }
    if ($m.Mode -eq 'boot') { $m.Mode = 'install'; $m.Redraw = $true; return $true }
    $n = $m.Names.Count
    $old = $m.Sel
    switch ($key.Key) {
        'UpArrow' { $m.Sel = ($m.Sel - 1 + $n) % $n }
        'LeftArrow' { $m.Sel = ($m.Sel - 1 + $n) % $n }
        'DownArrow' { $m.Sel = ($m.Sel + 1) % $n }
        'RightArrow' { $m.Sel = ($m.Sel + 1) % $n }
        'Tab' { $m.Sel = ($m.Sel + 1) % $n }
        'PageUp' { $m.Sel = 0 }
        'Home' { $m.Sel = 0 }
        'PageDown' { $m.Sel = $n - 1 }
        'End' { $m.Sel = $n - 1 }
        'Escape' { return $false }
        'Enter' { Start-Install $m $m.Sel; $m.Redraw = $true; return $true }
        'Spacebar' { Start-Install $m $m.Sel; $m.Redraw = $true; return $true }
    }
    if ($m.Sel -ne $old) { $m.Redraw = $true; return $true }
    switch -CaseSensitive ($typed.ToLower()) {
        'q' { return $false }
        'k' { $m.Sel = ($m.Sel - 1 + $n) % $n; $m.Redraw = $true }
        'j' { $m.Sel = ($m.Sel + 1) % $n; $m.Redraw = $true }
        'x' {
            $choices = @($m.Names | Where-Object { $_ -ne $m.Current })
            Start-Install $m ([array]::IndexOf($m.Names, $choices[$script:Random.Next($choices.Count)])); $m.Redraw = $true
        }
        'r' {
            if ($m.Fx) { $m.Mode = 'install'; $m.Con = Start-Steps (Get-ResetSteps) }
            else { Set-Message $m (Invoke-ResetCore); Reset-WindowColors; $m.Current = (Read-Backup).current }
            $m.Redraw = $true
        }
        'n' { Start-Play; $m.Best = Get-SnakeBest; $m.Size = '' }   # then lay the menu out afresh
        default {
            $pick = Get-NumberIndex $typed $n
            if ($pick -ge 0) { Start-Install $m $pick; $m.Redraw = $true }
        }
    }
    $true
}

function Start-LiveMenu([bool]$fx) {
    Enable-VT
    $script:Art = Get-Art
    $themes = Get-Themes
    $settings = Read-Settings
    $m = @{ Themes = $themes; Names = @($themes.Keys); Current = (Read-Backup).current; Scroll = 0; Mode = 'menu'
        Fx = $fx -and $settings.fx; Updated = $false; Redraw = $true; Size = ''; Best = (Get-SnakeBest); Con = $null; Boot = $null
        Msg = "Pick a theme: $($Ch.Up)$($Ch.Down) and Enter, or a number."; MsgKind = ''
        Log = (New-Object System.Collections.Generic.List[string]); Life = (New-Life); Snake = $null; Reveal = $null }
    $m.Sel = [math]::Max(0, [array]::IndexOf($m.Names, [string]$m.Current))
    $logoWidth = 0; foreach ($row in $script:Art.logo) { $logoWidth = [math]::Max($logoWidth, $row.Length) }
    $m.Reveal = New-Reveal ($script:Art.logo.Count * $logoWidth)
    $m.LogoWidth = $logoWidth
    $m.Who = Get-Who
    $m.Facts = @(@('System', (Get-OsName)), @('Shell', "PowerShell $($PSVersionTable.PSVersion)"))
    $m.Targets = @(Get-Targets) -join ', '
    if (-not $m.Targets) { $m.Targets = 'this window' }
    $ctrlC = [Console]::TreatControlCAsInput
    [Console]::Write("$E[?1049h$E[?25l")
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $tick = 0
    try {
        [Console]::TreatControlCAsInput = $true   # Ctrl+C closes it like q
        while ($true) {
            $t = $clock.Elapsed.TotalSeconds
            $size = "$([Console]::WindowWidth)x$([Console]::WindowHeight)"
            if ($size -ne $m.Size) {
                $m.Size = $size
                $m.L = Get-Layout $m
                if (-not $m.L.Small) {
                    $m.Border = Get-BorderCells $m.L.Rows $m.L.Cols
                    if ($m.L.A -and (-not $m.Snake -or $m.Snake.W -ne $m.L.Cells -or $m.Snake.H -ne $m.L.A)) { $m.Snake = New-Snake $m.L.Cells $m.L.A }
                }
                $m.Redraw = $true
            }
            $L = $m.L
            if ($m.Redraw) {
                $m.Redraw = $false
                Set-Look $m.Themes[$m.Names[$m.Sel]]     # the menu wears the theme you look at
                if (-not $L.Small -and $m.Mode -eq 'boot') {
                    [void]$script:Buf.Append("$CText$E[2J")
                    Show-Border $m.Border
                    $m.Boot.Info.Scene = $null
                } else { Show-Screen $m $t }
            }
            if (-not $L.Small) {
                $tick++
                Step-Border $m.Border
                switch ($m.Mode) {
                    'menu' {
                        if ($L.A -and $tick % 2 -eq 0) { Step-Snake $m.Snake; Show-Snake $m.Snake $L.MidTop $L.ArenaX $t }
                    }
                    'install' {
                        Step-Console $m.Con $t
                        if ($m.Con.Changed -or ($m.Con.Lines.Count -and $t - $m.Con.Lines[$m.Con.Lines.Count - 1].T -lt 0.6)) { Show-Console $m $t }
                        if ($m.Con.Done -and -not $m.Con.Shown) { $m.Con.Shown = $true; Show-Footer $m }
                    }
                    'boot' {
                        if ($m.Boot.Start -lt 0) { $m.Boot.Start = $t }
                        $age = $t - $m.Boot.Start
                        Show-BootFrame $m.Boot.Info 1 1 ($L.Rows - 2) ($L.Cols - 2) $age
                        if ($age -gt $m.Boot.Info.End) { $m.Mode = 'install'; $m.Redraw = $true }
                    }
                }
                if ($m.Mode -ne 'boot') {
                    if ($L.Compact) { Show-Title $m $t }
                    else {
                        if ($tick % 4 -eq 0) { Step-Life $m.Life; Show-Life $m.Life $L.LogoTop ($L.LogoX + 65) }
                        Show-Logo $m $t
                        if ($tick % 10 -eq 0) { Show-Tagline $m ([int][math]::Floor($t * 2) % 2 -eq 0) }
                    }
                    if ($tick % 2 -eq 0) { Show-Status $m $t }
                }
            }
            Send-Frame
            $until = $clock.Elapsed.TotalSeconds + 0.05 - (($clock.Elapsed.TotalSeconds - $t) % 0.05)
            while (-not [Console]::KeyAvailable -and $clock.Elapsed.TotalSeconds -lt $until) { Start-Sleep -Milliseconds 5 }
            while ([Console]::KeyAvailable) {
                if (-not (Invoke-LiveKey $m ([Console]::ReadKey($true)))) { return 0 }
            }
        }
    } finally {
        [Console]::Write("$E[0m$E[?1049l$E[?25h")
        [Console]::TreatControlCAsInput = $ctrlC
        foreach ($line in $m.Log) { Say $line }
    }
}

function Show-Banner {
    foreach ($row in (Get-Art).mini) {
        $line = ''
        for ($i = 0; $i -lt $row.Length; $i++) { $line += "$(Get-Ink $Look.Logo[[int][math]::Floor($i * 6 / $row.Length)] -Bold)$($row[$i])" }
        Say "$line$E[0m"
    }
    Say "hacker-grade terminal themes $($Ch.Dot) v$Version`n"
}

function Show-Themes($themes) {
    Enable-VT
    $current = (Read-Backup).current
    $color = -not [Console]::IsOutputRedirected
    foreach ($name in $themes.Keys) {
        $theme = $themes[$name]
        $swatch = ''
        if ($color) {
            foreach ($c in @($theme.Bg, $theme.Fg) + $theme.Palette[1..6]) {
                $r, $g, $b = Get-Rgb $c
                $swatch += "$E[48;2;$r;$g;${b}m  "
            }
            $swatch += "$E[0m  "
        }
        $mark = if ($current -eq $name) { '*' } else { ' ' }
        $tag = if ($theme.User) { ' (yours)' } else { '' }
        Say ("{0} {1,-12} {2}{3}{4}" -f $mark, $name, $swatch, $theme.About, $tag)
    }
}

function Show-Menu($themes) {
    Enable-VT
    Set-CurrentLook $themes
    Show-Banner
    Show-Themes $themes
    Say ''
    $names = @($themes.Keys)
    for ($i = 0; $i -lt [math]::Min(10, $names.Count); $i++) { Say ('  [{0}] {1}' -f (($i + 1) % 10), $names[$i]) }
    Say "  [x] random theme`n  [n] play snake`n  [r] reset to original`n  [q] quit`n"
    if (-not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and -not (Test-LiveMenu)) {
        $size = "$([Console]::WindowWidth)$($Ch.Times)$([Console]::WindowHeight)"
        Say "This window is $size; the live menu needs $($MinCols + 1)$($Ch.Times)$MinRows or more.`n"
    }
    [Console]::Out.Write('termi-theme > ')
    $choice = [Console]::In.ReadLine()
    if ($null -eq $choice) { return 0 }
    $choice = $choice.Trim()
    switch ($choice) {
        'n' { return Start-Snake }
        'r' { return Invoke-Reset }
        'x' { $pick = @($names | Where-Object { $_ -ne (Read-Backup).current }); return Invoke-Apply $pick[$script:Random.Next($pick.Count)] $themes }
        'q' { return 0 }
        '' { return 0 }
    }
    $index = Get-NumberIndex $choice $names.Count
    if ($index -ge 0) { return Invoke-Apply $names[$index] $themes }
    Warn "Unknown choice: $choice"
    1
}

# --- setup, doctor, help ------------------------------------------------------------

# The entries of the user's PATH. Call it as @(Get-UserPath): PowerShell turns a
# list of one into plain text, and adding to that glues two folders together.
# Setup in 1.1.0 did so, hence the check for an entry with ours stuck to its end.
function Get-UserPath {
    foreach ($part in (Get-Item -LiteralPath $EnvKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames') -split ';') {
        if ($part.Length -gt $InstallDir.Length -and $part.EndsWith($InstallDir, 'OrdinalIgnoreCase')) {
            $part.Substring(0, $part.Length - $InstallDir.Length)
            $InstallDir
        } elseif ($part) { $part }
    }
}

function Set-UserPath([string[]]$parts) {
    Set-ItemProperty -LiteralPath $EnvKey -Name Path -Value ($parts -join ';') -Type ExpandString
    Send-EnvChange
}

function Install-Self {
    if (-not $IsWindowsHost) { Warn 'setup is for Windows only.'; return 1 }
    if ($Here -ne $InstallDir) {
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        foreach ($file in 'termi_theme.ps1', 'termi-theme.cmd', 'themes.json', 'art.json') {
            Copy-Item -LiteralPath (Join-Path $Here $file) -Destination $InstallDir -Force
        }
        # Files downloaded from the internet are marked, and PowerShell may refuse them.
        Get-ChildItem -LiteralPath $InstallDir | Unblock-File -ErrorAction SilentlyContinue
    }
    $parts = @(Get-UserPath)
    if ($parts -notcontains $InstallDir) { $parts += $InstallDir }
    Set-UserPath $parts
    Say "Installed to $InstallDir"
    Say 'Open a new cmd or PowerShell window, then run: termi-theme'
    0
}

function Uninstall-Self {
    if (-not $IsWindowsHost) { Warn 'uninstall is for Windows only.'; return 1 }
    if (Test-Path -LiteralPath $BackupFile) { [void](Invoke-Reset) }
    $settings = Read-Settings
    if ($settings.splash -or $settings.prompt -or $settings.auto) {
        $settings.splash = $false; $settings.prompt = $false; $settings.auto = $null
        [void](Sync-Shell $settings)
        Save-Settings $settings
    }
    $parts = @(Get-UserPath)
    if ($parts -contains $InstallDir) { Set-UserPath @($parts | Where-Object { $_ -ne $InstallDir }) }
    if (Test-Path -LiteralPath $InstallDir) { Remove-Item -LiteralPath $InstallDir -Recurse -Force }
    if ((Test-Path -LiteralPath $StateDir) -and -not (Get-ChildItem -LiteralPath $StateDir)) { Remove-Item -LiteralPath $StateDir }
    Say "TermiTheme removed. Your own themes stay in $UserThemes"
    0
}

function Show-Doctor($themes) {
    $settings = Read-Settings
    Say "termi-theme $Version  (PowerShell $($PSVersionTable.PSVersion), files in $Here)"
    Say ("themes:          {0}, {1} of them yours (in {2})" -f $themes.Count, @($themes.Values | Where-Object { $_.User }).Count, $UserThemes)
    Say "current theme:   $(if ((Read-Backup).current) { (Read-Backup).current } else { 'none applied' })"
    $wt = @(Get-WtTargets)
    Say "Windows Terminal: $(if ($wt.Count) { ($wt | ForEach-Object { $_.Path }) -join ', ' } else { 'not found' })"
    Say "classic console: $(if ($IsWindowsHost) { $ConsoleRoot } else { 'not on Windows' })"
    Say "inside WT:       $(if ($env:WT_SESSION) { 'yes' } else { 'no' })"
    Say "backup:          $(if (Test-Path -LiteralPath $BackupFile) { $BackupFile } else { 'none (nothing to reset)' })"
    Say "splash:          $(if ($settings.splash) { 'on' } else { 'off' })"
    Say "prompt:          $(if ($settings.prompt) { 'on' } else { 'off' })"
    $auto = $settings.auto
    Say "auto:            $(if ($auto) { "$($auto.day) from $($auto.day_start), $($auto.night) from $($auto.night_start)" } else { 'off' })"
    Say "exec policy:     $(Get-ExecutionPolicy)$(if (-not (Test-ProfilesRun)) { ' (profile scripts cannot run: splash and prompt need RemoteSigned)' })"
    Say "installed:       $(if (Test-Path -LiteralPath $InstallDir) { $InstallDir } else { "no (run 'termi-theme setup')" })"
    0
}

function Show-Help {
    Say @"
termi-theme $Version`: hacker-grade terminal themes
Usage: termi-theme [command]

  (no command)              live menu, drawn in the theme you highlight
  list                      show all themes
  apply <theme>             apply a theme (quiet, for scripts)
  install <theme>           apply it with its boot screen and install sequence
  preview <theme>           show how a theme looks, without applying it
  random                    apply a random theme
  reset                     restore your original colors
  export <theme> <format>   print a theme for another terminal: kitty, alacritty,
                            konsole, xfce4, windows-terminal, wezterm, iterm2,
                            vscode, xresources, termux
  create <name> [--from <theme>]   start your own theme
  import <file>             add a theme file or a Windows Terminal scheme
  splash [--quick]          play your theme's boot screen
  splash on|off             play it whenever PowerShell opens
  prompt on|off             hacker prompt for PowerShell and cmd
  auto <day> <night> [--day-start 07:00] [--night-start 19:00]
  auto off                  switch themes with the time of day
  snake                     play snake in your theme's colors
  doctor                    show what termi-theme found and changed
  completion powershell     print a tab completion script
  setup                     copy termi-theme to your user folder and add it to PATH
  uninstall                 reset everything and remove termi-theme
  help, --version

Themes Windows Terminal and the classic console. No admin rights, no network:
'termi-theme reset' undoes every change.  https://$Url
"@
}

function Get-Option([string[]]$argv, [string]$name, [string]$default) {
    $i = [array]::IndexOf($argv, $name)
    if ($i -ge 0 -and $i + 1 -lt $argv.Count) { $argv[$i + 1] } else { $default }
}

# --- main ---------------------------------------------------------------------------

$IsWindowsHost = [Environment]::OSVersion.Platform -eq 'Win32NT'
$Random = New-Object System.Random
$Art = $null
$Square = $null
if ($PSVersionTable.PSVersion.Major -lt 6) {
    # Stops PowerShell 5.1 from writing arrays as {"value": [...], "Count": n}.
    Remove-TypeData -TypeName System.Array -ErrorAction SilentlyContinue
}
if ($MyInvocation.InvocationName -eq '.') { return }   # dot-sourced by tests: functions only

$argv = @($args | ForEach-Object { [string]$_ })
$fx = $argv -notcontains '--no-fx'
$argv = @($argv | Where-Object { $_ -ne '--no-fx' })
$command = if ($argv.Count) { $argv[0] } else { 'menu' }
$arg1 = if ($argv.Count -gt 1) { $argv[1] } else { '' }
try {
    if ($command -in 'help', '-h', '--help', '/?') { Show-Help; exit 0 }
    if ($command -in '--version', '-V', 'version') { Say "termi-theme $Version"; exit 0 }
    $themes = Get-Themes
    $needTheme = {
        param([string]$name)
        $name = $name.ToLower()
        if (-not $themes.Contains($name)) { throw "unknown theme '$name'; choose from: $(@($themes.Keys) -join ', ')" }
        $name
    }
    $code = switch ($command) {
        'menu' { if (Test-LiveMenu) { Start-LiveMenu $fx } else { Show-Menu $themes } }
        'list' { Show-Themes $themes; 0 }
        'names' { foreach ($name in $themes.Keys) { Say $name }; 0 }
        'apply' { Invoke-Apply (& $needTheme $arg1) $themes }
        'install' {
            if (-not $arg1) { Install-Self }
            else {
                $name = & $needTheme $arg1
                if ($fx -and (Read-Settings).fx -and -not [Console]::IsOutputRedirected -and -not [Console]::IsInputRedirected `
                        -and [Console]::WindowWidth -ge 60 -and [Console]::WindowHeight -ge 10) {
                    Enable-VT
                    $script:Art = Get-Art
                    Set-Look $themes[$name]
                    if (Test-BootFits) { Show-Boot (Get-BootInfo -Intro $name) }
                    Invoke-StepsPlain (Get-InstallSteps $name $themes)
                } else { Invoke-Apply $name $themes }
            }
        }
        'setup' { Install-Self }
        'uninstall' { Uninstall-Self }
        'preview' { Show-PreviewCommand (& $needTheme $arg1) $themes[(& $needTheme $arg1)] }
        'random' {
            $pick = @($themes.Keys | Where-Object { $_ -ne (Read-Backup).current })
            Invoke-Apply $pick[$Random.Next($pick.Count)] $themes
        }
        'reset' { Invoke-Reset }
        'export' {
            $name = & $needTheme $arg1
            $format = if ($argv.Count -gt 2) { $argv[2] } else { '' }
            if ($Formats -notcontains $format) { throw "choose a format: $($Formats -join ', ')" }
            [Console]::Out.Write((Get-Export $name $themes[$name] $format)); 0
        }
        'create' {
            $name = $arg1
            if ($name -cnotmatch '^[a-z0-9][a-z0-9-]{0,19}$') { throw 'use 1-20 lowercase letters, digits and dashes for the name' }
            if ((Get-Themes -BuiltinOnly).Contains($name)) { throw "'$name' is a built-in theme; pick another name" }
            if (Test-Path -LiteralPath (Join-Path $UserThemes "$name.json")) { throw "you already have a theme called '$name'" }
            $base = & $needTheme (Get-Option $argv '--from' $DefaultTheme)
            $theme = $themes[$base].Clone(); $theme.About = "My take on $base"
            $path = Save-UserTheme $name $theme
            Say "Created $path"; Say "Edit its colors, then try it: termi-theme preview $name"; 0
        }
        'import' {
            if (-not $arg1 -or -not (Test-Path -LiteralPath $arg1)) { throw 'give the path of a theme file or a Windows Terminal scheme' }
            $data = Read-Json (Resolve-Path -LiteralPath $arg1).Path
            if (-not $data.palette -and $data.background -and $data.black) {
                $palette = @(foreach ($key in $WtNames) { $data.$key }) + @(foreach ($key in $WtNames) { $data.('bright' + $key.Substring(0, 1).ToUpper() + $key.Substring(1)) })
                $data = [pscustomobject]@{ name = $data.name; about = "Imported from $($data.name)"; bg = $data.background
                    fg = $data.foreground; cursor = $data.cursorColor; palette = $palette }
            }
            $name = Get-Slug $(if ($data.name) { $data.name } else { [IO.Path]::GetFileNameWithoutExtension($arg1) })
            $theme = ConvertTo-Theme $name $data $true
            if ((Get-Themes -BuiltinOnly).Contains($name)) { throw "'$name' is a built-in theme name; rename the theme in the file" }
            $path = Save-UserTheme $name $theme
            Say "Imported '$name' to $path"; Say "Try it: termi-theme preview $name"; 0
        }
        'splash' {
            if ($arg1 -in 'on', 'off') {
                $changed = Set-Feature 'splash' ($arg1 -eq 'on')
                Say "Splash $arg1.$(if ($changed.Count) { " Updated $($changed -join ', ')." })"; 0
            } else { Start-Splash -Quick:($argv -contains '--quick') }
        }
        'prompt' {
            if ($arg1 -notin 'on', 'off') { throw 'use: termi-theme prompt on|off' }
            $changed = Set-Feature 'prompt' ($arg1 -eq 'on')
            Say "Hacker prompt $arg1.$(if ($changed.Count) { " Updated $($changed -join ', '); open a new window to see it." })"; 0
        }
        'auto' {
            if ($arg1 -eq 'off') { [void](Set-Feature 'auto' $null); Say 'Day/night switching off.'; 0 }
            else {
                $day = & $needTheme $arg1
                $night = & $needTheme $(if ($argv.Count -gt 2) { $argv[2] } else { '' })
                $auto = [ordered]@{ day = $day; night = $night; day_start = (Get-Option $argv '--day-start' '07:00'); night_start = (Get-Option $argv '--night-start' '19:00') }
                [void](ConvertTo-Clock $auto.day_start); [void](ConvertTo-Clock $auto.night_start)
                [void](Set-Feature 'auto' $auto)
                Say "$day from $($auto.day_start), $night from $($auto.night_start); checked whenever PowerShell opens."
                Invoke-Apply (Get-AutoChoice $auto) $themes
            }
        }
        'hook' { Invoke-Hook }
        'snake' { Start-Snake }
        'doctor' { Show-Doctor $themes }
        'completion' { [Console]::Out.Write((Get-Completion)); 0 }
        default { Show-Help; 2 }
    }
    exit [int]($code | Select-Object -Last 1)
} catch {
    Warn "termi-theme: $($_.Exception.Message)"
    if ($env:TERMI_THEME_DEBUG) { Warn $_.ScriptStackTrace }
    exit 1
}
