#Requires -Version 5.1
# Smoke tests for termi_theme.ps1. Run: pwsh -File tests/smoke.ps1
# The first part runs anywhere PowerShell does (CI runs it on Linux too);
# the second needs Windows, and changes and then restores HKCU\Console and
# the PROMPT and Path user variables, so run it on a test machine or a CI runner.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$temp = Join-Path ([IO.Path]::GetTempPath()) ("termi-smoke-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $temp | Out-Null
$env:LOCALAPPDATA = Join-Path $temp 'local'
$env:APPDATA = Join-Path $temp 'roaming'
. (Join-Path $root 'termi_theme.ps1')

$failed = 0
function Check([string]$what, [bool]$ok) {
    if ($ok) { Write-Host "ok   $what" } else { Write-Host "FAIL $what"; $script:failed++ }
}

try {
    # --- anywhere ---------------------------------------------------------
    $themes = Get-Themes
    Check 'thirteen built-in themes, prism among them' ($themes.Count -eq 13 -and $themes.Contains('prism'))
    Check 'themes have 16 colors' (@($themes.Values | Where-Object { $_.Palette.Count -ne 16 }).Count -eq 0)

    foreach ($format in $Formats) {
        $text = Get-Export 'prism' $themes['prism'] $format
        Check "export $format" ($text.Length -gt 100 -and $text -match '(?i)ff3366|255,51,102|0\.200000')
    }
    $wt = ConvertFrom-Json (Get-Export 'prism' $themes['prism'] 'windows-terminal')
    Check 'windows-terminal export is a scheme' ($wt.name -eq 'TermiTheme prism' -and $wt.brightWhite -eq '#ffffff')

    $jsonc = "{`n // comment with a `"quote`n `"a`": `"http://x//y`", /* block */`n `"b`": [1, 2,],`n}"
    $parsed = ConvertFrom-Json (Remove-JsonExtras (Remove-JsonExtras $jsonc $false) $true)
    Check 'JSONC comments and trailing commas' ($parsed.a -eq 'http://x//y' -and $parsed.b.Count -eq 2)

    $settingsPath = Join-Path $temp 'settings.json'
    $original = "{`n    // my settings`n    `"profiles`": { `"defaults`": { `"colorScheme`": `"Campbell`" }, `"list`": [ { `"name`": `"cmd`" }, ], },`n    `"schemes`": [ { `"name`": `"Mine`", `"background`": `"#000000`" } ]`n}"
    [IO.File]::WriteAllText($settingsPath, $original)
    $backup = @{ current = $null; terminal = @(); console = @() }
    [void](Set-WtTheme @{ Label = 'Windows Terminal'; Path = $settingsPath } 'prism' $themes['prism'] $backup)
    [void](Set-WtTheme @{ Label = 'Windows Terminal'; Path = $settingsPath } 'matrix' $themes['matrix'] $backup)
    $after = Read-Jsonc $settingsPath
    Check 'WT: scheme added, default set' ($after.profiles.defaults.colorScheme -eq 'TermiTheme matrix' -and
        @($after.schemes | Where-Object { $_.name -like 'TermiTheme *' }).Count -eq 1 -and
        @($after.schemes | Where-Object { $_.name -eq 'Mine' }).Count -eq 1)
    Check 'WT: original remembered once' (@($backup.terminal).Count -eq 1 -and $backup.terminal[0].scheme -eq 'Campbell')
    Reset-WtTheme $backup.terminal[0]
    $reset = Read-Jsonc $settingsPath
    Check 'WT: reset restores the default scheme' ($reset.profiles.defaults.colorScheme -eq 'Campbell' -and
        @($reset.schemes | Where-Object { $_.name -like 'TermiTheme *' }).Count -eq 0)
    Check 'WT: a copy of the original was kept' ([IO.File]::ReadAllText("$settingsPath.termi-theme-backup") -eq $original)

    $auto = @{ day = 'amber'; night = 'ghost'; day_start = '07:00'; night_start = '19:00' }
    Check 'auto: day' ((Get-AutoChoice $auto ([datetime]'2026-01-01 12:00')) -eq 'amber')
    Check 'auto: night' ((Get-AutoChoice $auto ([datetime]'2026-01-01 23:30')) -eq 'ghost')
    $late = @{ day = 'amber'; night = 'ghost'; day_start = '22:00'; night_start = '06:00' }
    Check 'auto: wraps past midnight' ((Get-AutoChoice $late ([datetime]'2026-01-01 01:00')) -eq 'amber')

    $script:Art = Get-Art
    $accents = @{}
    $drawn = $true
    foreach ($name in $themes.Keys) {
        Set-Look $themes[$name]
        $accents[$Look.Accent] = $true
        $info = Get-BootInfo -Intro $name
        foreach ($size in @(10, 57), @(22, 77), @(28, 97)) {
            Show-BootFrame $info 1 1 $size[0] $size[1] 0.5
            [void]$Buf.Clear()
            Show-BootFrame $info 1 1 $size[0] $size[1] $info.End
            $r, $g, $b = Get-Rgb $themes[$name].Bg
            $text = $Buf.ToString(); [void]$Buf.Clear()
            if ($text -notmatch 'COMPLETE|100%' -or -not $text.Contains("48;2;$r;$g;${b}m")) { $drawn = $false }
        }
    }
    Check 'boot screen: drawn in every theme at every size' $drawn
    Check 'every theme has its own accent' ($accents.Count -eq 13)

    $m = @{ Themes = $themes; Names = @($themes.Keys); Current = 'prism'; Sel = 6; Scroll = 0; Mode = 'menu'; Who = 'me@pc'
        Targets = 'this window'; Facts = @(, @('System', (Get-OsName))); Best = 0; Msg = ''; MsgKind = ''; Life = (New-Life); LogoWidth = 62 }
    $m.Reveal = New-Reveal ($Art.logo.Count * 62)
    $wrong = @(foreach ($rows in 16, 20, 23, 24, 30, 44) { foreach ($cols in 60, 73, 80, 112, 135, 136, 156) {
        $m.L = Get-Layout $m $rows $cols
        $m.Border = Get-BorderCells $rows $cols
        if ($m.L.A) { $m.Snake = New-Snake $m.L.Cells $m.L.A }
        Set-Look $themes['prism']
        Show-Screen $m 2.0
        $text = $Buf.ToString(); [void]$Buf.Clear()
        $places = [regex]::Matches($text, "$E\[(\d+);(\d+)H")
        $outside = @($places | Where-Object { [int]$_.Groups[1].Value -gt $rows -or [int]$_.Groups[2].Value -gt $cols }).Count
        if ($outside -or $text -notmatch 'PREVIEW' -or ($text -match ' SYSTEM ') -ne ($cols -ge 136)) { "${cols}x$rows" }
    } })
    Check "menu: drawn at every size $wrong" (-not $wrong)
    Check 'menu: too small below 60x16' ((Get-Layout $m 15 100).Small -and (Get-Layout $m 40 59).Small -and -not (Get-Layout $m 16 60).Small)
    $lines = Get-PreviewLines $themes['prism'] 40
    $tall = @(foreach ($line in $lines) { @(foreach ($seg in $line) { $seg[0] }) -join '' }) -join "`n"
    Check 'menu: tall windows preview more' ($tall -match 'probe.ps1' -and $tall -match 'git diff' -and $tall -match 'auth.log')
    $long = 1..9 | ForEach-Object { "my-very-long-theme-$_" }
    $short = foreach ($width in 13, 14, 20) { $long | ForEach-Object { Get-ShortName $_ $width } }
    Check 'menu: long theme names stay apart' (@($short | Select-Object -Unique).Count -eq 27 -and
        (Get-ShortName 'prism' 13) -eq 'prism        ' -and $short[0].Length -eq 13)
    Check 'menu: number keys, 0 for the tenth theme' ((('1', '9', '0', 'a', '', '10' | ForEach-Object { Get-NumberIndex $_ 10 }) -join ' ') -eq '0 8 9 -1 -1 -1' -and
        (Get-NumberIndex '0' 9) -eq -1)
    Check 'contrast: black on white is 21' ([math]::Abs((Get-Contrast '#000000' '#ffffff') - 21) -lt 0.001)

    $game = New-Game 10 8
    $game.Food = 0
    Step-Game $game
    Check 'snake: waits for the player' ($game.State -eq 'ready' -and $game.Body[0] -eq 43)
    Set-Heading $game @(0, -1)
    Check 'snake: cannot start backwards' ($game.State -eq 'ready')
    Set-Heading $game @(0, 1)
    $game.Food = 44
    Step-Game $game
    Check 'snake: eats and grows' ($game.Score -eq 1 -and $game.Body.Count -eq 4 -and $game.Body[0] -eq 44)
    $game.Food = 0
    Set-Heading $game @(-1, 0); Set-Heading $game @(0, -1); Set-Heading $game @(1, 0)
    Step-Game $game; $first = $game.Body[0]; Step-Game $game
    Check 'snake: keeps two quick turns, in order' ($first -eq 34 -and $game.Body[0] -eq 33)
    1..4 | ForEach-Object { Step-Game $game }
    Check 'snake: a wall ends the game' ($game.State -eq 'over' -and $game.Body.Count -eq 4)
    $settings = Read-Settings; $settings.fx = $false; Save-Settings $settings
    Save-SnakeBest 12
    Check 'snake: best score saved, other settings kept' ((Get-SnakeBest) -eq 12 -and -not (Read-Settings).fx)

    $steps = Get-InstallSteps 'prism' $themes
    $text = ($steps | ForEach-Object { if ($_.V -is [array]) { ($_.V | ForEach-Object { $_[0] }) -join '' } }) -join "`n"
    Check 'install effect: termi:// sources, no http' ($text -match 'termi://vault' -and $text -notmatch 'http')
    Check 'install effect: one real apply' (@($steps | Where-Object { $_.K -eq 'call' }).Count -eq 1)

    $profileFile = Join-Path $temp 'profile.ps1'
    $before = "Set-Alias ll Get-ChildItem`r`n"
    [IO.File]::WriteAllText($profileFile, $before)
    function Get-ProfilePaths { $profileFile }
    $settings = Read-Settings
    $settings.prompt = $true; $settings.splash = $true
    [void](Sync-Shell $settings)
    $with = [IO.File]::ReadAllText($profileFile)
    Check 'profile: block added' ($with.Contains($RcStart) -and $with.Contains('prompt.ps1') -and $with.Contains(' hook '))
    $settings.prompt = $false; $settings.splash = $false
    [void](Sync-Shell $settings)
    Check 'profile: back to the original byte for byte' ([IO.File]::ReadAllText($profileFile) -eq $before)
    Check 'prompt script is ASCII-safe PowerShell' ($null -ne [scriptblock]::Create((Get-PromptScript)))
    Check 'completion script parses' ($null -ne [scriptblock]::Create((Get-Completion)))

    # --- Windows only: the real apply and reset through the launcher -------
    if ($IsWindowsHost) {
        $cmd = Join-Path $root 'termi-theme.cmd'
        $key = 'Registry::HKEY_CURRENT_USER\Console'
        if (-not (Test-Path $key)) { New-Item -Path $key | Out-Null }
        $old = (Get-Item $key).GetValue('ColorTable00')
        $wtDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal'
        New-Item -ItemType Directory -Force -Path $wtDir | Out-Null
        [IO.File]::WriteAllText((Join-Path $wtDir 'settings.json'), $original)

        & $cmd apply prism
        Check 'cmd launcher: apply exits 0' ($LASTEXITCODE -eq 0)
        $r, $g, $b = Get-Rgb $themes['prism'].Bg
        Check 'console: background color set' ((Get-Item $key).GetValue('ColorTable00') -eq ($r + ($g -shl 8) + ($b -shl 16)))
        Check 'WT: themed through the launcher' ((Read-Jsonc (Join-Path $wtDir 'settings.json')).profiles.defaults.colorScheme -eq 'TermiTheme prism')

        & $cmd reset
        Check 'cmd launcher: reset exits 0' ($LASTEXITCODE -eq 0)
        Check 'console: original color back' ((Get-Item $key).GetValue('ColorTable00') -eq $old)
        Check 'WT: original default back' ((Read-Jsonc (Join-Path $wtDir 'settings.json')).profiles.defaults.colorScheme -eq 'Campbell')

        $envKey = 'Registry::HKEY_CURRENT_USER\Environment'
        $promptBefore = (Get-Item $envKey).GetValue('PROMPT', $null, 'DoNotExpandEnvironmentNames')
        Set-ExecutionPolicy -Scope Process Bypass -Force
        $settings = Read-Settings
        $settings.prompt = $true
        [void](Sync-Shell $settings); Save-Settings $settings
        Check 'cmd prompt set' ((Get-Item $envKey).GetValue('PROMPT', $null, 'DoNotExpandEnvironmentNames') -eq (Get-CmdPrompt))
        $settings.prompt = $false
        [void](Sync-Shell $settings); Save-Settings $settings
        Check 'cmd prompt restored' ((Get-Item $envKey).GetValue('PROMPT', $null, 'DoNotExpandEnvironmentNames') -eq $promptBefore)

        foreach ($command in 'list', 'doctor', 'names', '--version', 'export prism kitty', 'preview prism') {
            $out = & $cmd @($command -split ' ')
            Check "cmd launcher: $command" ($LASTEXITCODE -eq 0 -and $out)
        }

        # setup and uninstall, starting from: the PATH of a new Windows account (one
        # entry), a longer one, none, and one that setup in 1.1.0 damaged.
        $rawPath = { (Get-Item $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames') }
        $hadPath = (Get-Item $envKey).GetValueNames() -contains 'Path'
        $pathBefore = & $rawPath
        $kindBefore = if ($hadPath) { (Get-Item $envKey).GetValueKind('Path') }
        $apps = '%USERPROFILE%\AppData\Local\Microsoft\WindowsApps'
        try {
            foreach ($case in @('one entry', "$apps;", $apps), @('several entries', "$apps;C:\tools", "$apps;C:\tools"),
                @('no entries', '', ''), @('damaged by 1.1.0', "$apps$InstallDir", $apps)) {
                $what, $start, $clean = $case
                Set-ItemProperty -LiteralPath $envKey -Name Path -Value $start -Type ExpandString
                & $cmd setup; $code = $LASTEXITCODE
                & $cmd setup; $code += $LASTEXITCODE
                $expected = (@($clean, $InstallDir) | Where-Object { $_ }) -join ';'
                Check "setup: PATH with $what" ($code -eq 0 -and (& $rawPath) -eq $expected)
                $installed = Join-Path $InstallDir 'termi-theme.cmd'
                $out = & $installed --version
                Check 'setup: the installed copy runs' ($LASTEXITCODE -eq 0 -and "$out" -match [regex]::Escape($Version))
                $out = & $installed uninstall
                Check 'uninstall: exits 0 and says where your themes are' ($LASTEXITCODE -eq 0 -and "$out".Contains($UserThemes))
                Check 'uninstall: folder gone, PATH clean' (
                    -not (Test-Path -LiteralPath $InstallDir) -and (& $rawPath) -eq $clean)
            }
        } finally {
            if ($hadPath) { Set-ItemProperty -LiteralPath $envKey -Name Path -Value $pathBefore -Type $kindBefore }
            else { Remove-ItemProperty -LiteralPath $envKey -Name Path }
        }
    } else {
        Write-Host 'skip Windows-only checks (not on Windows)'
    }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failed) { Write-Host "$failed check(s) failed"; exit 1 }
Write-Host 'all checks passed'
exit 0
