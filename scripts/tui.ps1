<#
.SYNOPSIS
    ANSI palette, compact box-drawn rendering, and inline progress helpers for
    CFA Exclusion Manager. Shared by scripts\menu.ps1 and scripts\ps\cfa.ps1.
#>

$script:CfaUseAnsi = $true
try {
    if ([Console]::IsOutputRedirected -or $env:NO_COLOR) {
        $script:CfaUseAnsi = $false
    }
}
catch {
    $script:CfaUseAnsi = $false
}

$script:CfaLastFrameWidth  = 0
$script:CfaLastFrameHeight = 0

$E = [char]27
$script:Theme = if ($script:CfaUseAnsi) {
    @{
        Reset   = $E + '[0m'
        Bold    = $E + '[1m'
        Norm    = $E + '[22m'
        Border  = $E + '[38;5;240m'
        Muted   = $E + '[38;5;245m'
        Dim     = $E + '[38;5;242m'
        Text    = $E + '[38;5;252m'
        Bright  = $E + '[1;97m'
        Accent  = $E + '[38;5;81m'
        AccentB = $E + '[1;38;5;81m'
        Amber   = $E + '[38;5;214m'
        AmberB  = $E + '[1;38;5;214m'
        Green   = $E + '[38;5;78m'
        Red     = $E + '[38;5;203m'
        SelBg   = $E + '[48;5;236m'
        ClearLn = $E + '[K'
        ClearDn = $E + '[J'
        Home    = $E + '[H'
        ClrAll  = $E + '[2J' + $E + '[H'
    }
}
else {
    @{
        Reset = ''; Bold = ''; Norm = ''; Border = ''; Muted = ''; Dim = ''; Text = ''
        Bright = ''; Accent = ''; AccentB = ''; Amber = ''; AmberB = ''
        Green = ''; Red = ''; SelBg = ''; ClearLn = ''; ClearDn = ''; Home = ''; ClrAll = ''
    }
}

function Format-Truncate {
    param(
        [string]$Text,
        [int]$MaxLen
    )
    if ($null -eq $Text) { $Text = '' }
    if ($MaxLen -le 0) { return '' }
    if ($Text.Length -le $MaxLen) { return $Text }
    if ($MaxLen -eq 1) { return $Text.Substring(0, 1) }
    return ($Text.Substring(0, $MaxLen - 1) + [char]0x2026)
}

function Get-CfaUiWidth {
    try {
        $w = [Console]::WindowWidth
        if ($w -gt 0) {
            return [Math]::Max(68, [Math]::Min(84, $w - 2))
        }
    }
    catch {
        # Fallback when WindowWidth is unavailable.
    }
    return 78
}

function Get-CfaThemeColor {
    param([string]$Style = 'Text')
    if ($script:Theme.ContainsKey($Style)) { return $script:Theme[$Style] }
    return $script:Theme['Text']
}

function Build-CfaHeaderBlock {
    param(
        [System.Text.StringBuilder]$Sb,
        [string]$Subtitle,
        [int]$Width,
        [array]$Pills = @()
    )

    $c = $script:Theme
    $inner = $Width - 2
    $hbar  = ([string][char]0x2500) * $inner

    $pillsPlain  = [System.Collections.Generic.List[string]]::new()
    $pillsStyled = [System.Collections.Generic.List[string]]::new()
    $pillsStyle  = [System.Collections.Generic.List[string]]::new()

    foreach ($pill in $Pills) {
        $text  = [string]$pill.Text
        $style = if ($pill.ContainsKey('Style')) { [string]$pill.Style } else { 'Muted' }
        $pillsPlain.Add($text)
        $pillsStyled.Add("$(Get-CfaThemeColor -Style $style)$text$($c.Reset)")
        $pillsStyle.Add($style)
    }

    $dotPlain    = ' ' + [char]0x00B7 + ' '
    $dotStyled   = "$($c.Border)$dotPlain$($c.Reset)"

    $brandPlain  = ([char]0x25C6) + ' CFA Manager'
    $sepPlain    = ' ' + ([char]0x203A) + ' '
    $brandWidth  = $brandPlain.Length + $sepPlain.Length
    $contentW    = $inner - 2
    $minGap      = 1

    # Drop trailing pills (then truncate the last one) so the header never wraps.
    while ($pillsPlain.Count -gt 0) {
        $rightLen = ($pillsPlain -join $dotPlain).Length
        if (($brandWidth + $minGap + $rightLen) -le $contentW) { break }
        if ($pillsPlain.Count -eq 1) {
            $maxPill = [Math]::Max(0, $contentW - $brandWidth - $minGap)
            $clip    = Format-Truncate -Text $pillsPlain[0] -MaxLen $maxPill
            if ($clip -ne $pillsPlain[0]) {
                $pillsPlain[0]  = $clip
                $pillsStyled[0] = "$(Get-CfaThemeColor -Style $pillsStyle[0])$clip$($c.Reset)"
            }
            break
        }
        $pillsPlain.RemoveAt($pillsPlain.Count - 1)
        $pillsStyled.RemoveAt($pillsStyled.Count - 1)
        $pillsStyle.RemoveAt($pillsStyle.Count - 1)
    }

    $rightPlain  = $pillsPlain -join $dotPlain
    $rightStyled = $pillsStyled -join $dotStyled

    $maxSub     = [Math]::Max(0, $contentW - $brandWidth - $rightPlain.Length - $minGap)
    $subClip    = Format-Truncate -Text $Subtitle -MaxLen $maxSub
    if ([string]::IsNullOrEmpty($subClip)) {
        $leftPlain  = $brandPlain
        $leftStyled = "$($c.AccentB)$([char]0x25C6) CFA Manager$($c.Reset)"
    }
    else {
        $leftPlain  = $brandPlain + $sepPlain + $subClip
        $leftStyled = "$($c.AccentB)$([char]0x25C6) CFA Manager$($c.Reset)$($c.Border)$sepPlain$($c.Reset)$($c.Bright)$subClip$($c.Reset)"
    }
    $gap        = [Math]::Max($minGap, $contentW - $leftPlain.Length - $rightPlain.Length)

    [void]$Sb.AppendLine((" {0}{1}{2}{3}{4}{5}" -f $c.Border, [char]0x256D, $hbar, [char]0x256E, $c.Reset, $c.ClearLn))
    [void]$Sb.AppendLine((" {0}{1}{2} {3}{4}{5} {0}{1}{2}{6}" -f $c.Border, [char]0x2502, $c.Reset, $leftStyled, (' ' * $gap), $rightStyled, $c.ClearLn))
    [void]$Sb.AppendLine((" {0}{1}{2}{3}{4}{5}" -f $c.Border, [char]0x2570, $hbar, [char]0x256F, $c.Reset, $c.ClearLn))
    [void]$Sb.AppendLine($c.ClearLn)
}

function Build-CfaFooterBlock {
    param(
        [System.Text.StringBuilder]$Sb,
        [string]$HintPlain,
        [int]$Width,
        [string]$Toast = '',
        [ValidateSet('info', 'ok', 'warn', 'err')]
        [string]$ToastKind = 'info',
        [string]$IdleStatus = ''
    )

    $c = $script:Theme
    $rule = ([string][char]0x2500) * $Width

    [void]$Sb.AppendLine($c.ClearLn)

    if (-not [string]::IsNullOrWhiteSpace($Toast)) {
        $badge = switch ($ToastKind) {
            'ok'    { "$($c.Green)$([char]0x2713)$($c.Reset)" }
            'warn'  { "$($c.Amber)$([char]0x25CF)$($c.Reset)" }
            'err'   { "$($c.Red)$([char]0x2717)$($c.Reset)" }
            default { "$($c.Accent)$([char]0x2022)$($c.Reset)" }
        }
        $msg = Format-Truncate -Text $Toast -MaxLen ($Width - 4)
        [void]$Sb.AppendLine(("  {0} {1}{2}{3}{4}" -f $badge, $c.Text, $msg, $c.Reset, $c.ClearLn))
    }
    elseif (-not [string]::IsNullOrWhiteSpace($IdleStatus)) {
        $msg = Format-Truncate -Text $IdleStatus -MaxLen ($Width - 4)
        [void]$Sb.AppendLine(("  {0}{1}{2}{3}" -f $c.Muted, $msg, $c.Reset, $c.ClearLn))
    }

    [void]$Sb.AppendLine((" {0}{1}{2}{3}" -f $c.Border, $rule, $c.Reset, $c.ClearLn))

    $hintClip = Format-Truncate -Text $HintPlain -MaxLen ($Width - 2)
    [void]$Sb.AppendLine(("  {0}{1}{2}{3}" -f $c.Muted, $hintClip, $c.Reset, $c.ClearLn))
}

function Clear-CfaUiScreen {
    try {
        if (-not [Console]::IsOutputRedirected) {
            # Clear() blanks the viewport *and* homes the cursor, unlike a raw
            # ANSI clear which can leave the next frame's first line indented.
            [Console]::Clear()
            return
        }
    }
    catch {
        # Fall through to Clear-Host.
    }
    try { Clear-Host } catch { }
}

function Write-CfaFrame {
    param(
        [System.Text.StringBuilder]$Sb,
        [switch]$FullClear
    )

    $canPosition = $true
    try {
        if ([Console]::IsOutputRedirected -or [Console]::IsInputRedirected) { $canPosition = $false }
    }
    catch {
        $canPosition = $false
    }

    # Force a full repaint when the terminal is resized so old pills and borders
    # cannot linger at the previous width.
    $consoleW = 0
    $consoleH = 0
    try {
        $consoleW = [Console]::WindowWidth
        $consoleH = [Console]::WindowHeight
    }
    catch { }
    if ($consoleW -gt 0 -and $script:CfaLastFrameWidth -gt 0 -and
        ($consoleW -ne $script:CfaLastFrameWidth -or $consoleH -ne $script:CfaLastFrameHeight)) {
        $FullClear = $true
    }

    # Anchor every frame at the top-left corner with the Win32 console API. A raw
    # ANSI clear is not reliable across hosts and can leave the first line of the
    # frame indented when the window is resized, which pushed the header aside.
    if ($canPosition) {
        if ($FullClear) {
            try { [Console]::Clear() } catch { }
        }
        try { [Console]::SetCursorPosition(0, 0) } catch { }
    }
    else {
        if ($FullClear) { Clear-CfaUiScreen }
    }

    try {
        # The leading CR guarantees column zero even if the cursor API was ignored.
        [Console]::Write("`r" + $Sb.ToString())
        if ($script:CfaUseAnsi) {
            [Console]::Write($script:Theme.ClearDn)
        }
        if ($consoleW -gt 0) {
            $script:CfaLastFrameWidth  = $consoleW
            $script:CfaLastFrameHeight = $consoleH
        }
    }
    catch {
        # Leave the recorded size unchanged so the next resize poll retries a
        # clean repaint instead of assuming the frame landed.
    }
}

function Read-CfaUiKey {
    param(
        # Invoked when the window size changes while waiting for a key so the
        # caller can repaint a clean frame instead of leaving reflowed output.
        [scriptblock]$OnResize
    )

    while ($true) {
        try {
            if ([Console]::KeyAvailable) {
                return [Console]::ReadKey($true)
            }
        }
        catch {
            return [Console]::ReadKey($true)
        }

        $w = 0
        $h = 0
        try {
            $w = [Console]::WindowWidth
            $h = [Console]::WindowHeight
        }
        catch { }

        if ($w -gt 0 -and
            ($w -ne $script:CfaLastFrameWidth -or $h -ne $script:CfaLastFrameHeight)) {
            if ($null -ne $OnResize) {
                & $OnResize
            }
        }

        Start-Sleep -Milliseconds 50
    }
}

function Write-CfaActionBanner {
    param(
        [Parameter(Mandatory)][string]$Title,
        [string]$Subtitle = ''
    )

    $c = $script:Theme
    $width = [Math]::Min(72, (Get-CfaUiWidth))
    Write-Host ''
    if ($Subtitle) {
        Write-Host ("  {0}{1}{2}  {3}{4}{2}" -f $c.AccentB, $Title, $c.Reset, $c.Muted, $Subtitle)
    }
    else {
        Write-Host ("  {0}{1}{2}" -f $c.AccentB, $Title, $c.Reset)
    }
    Write-Host ("  {0}{1}{2}" -f $c.Border, (([string][char]0x2500) * $width), $c.Reset)
}

$script:CfaProgressLastMs = 0

function Write-CfaProgress {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Label,
        [System.Diagnostics.Stopwatch]$Stopwatch,
        [switch]$Force
    )

    if ($Total -le 0) { return }

    $now = [Environment]::TickCount64
    if (-not $Force -and $Current -lt $Total -and ($now - $script:CfaProgressLastMs) -lt 75) {
        return
    }
    $script:CfaProgressLastMs = $now

    $pct     = [Math]::Min(100, [Math]::Floor(($Current / $Total) * 100))
    $barW    = 26
    $filled  = [Math]::Floor(($pct / 100) * $barW)
    $empty   = $barW - $filled
    $bar     = ([string][char]0x2588) * $filled + ([string][char]0x2591) * $empty

    $elapsed = if ($Stopwatch) { $Stopwatch.Elapsed.ToString('mm\:ss') } else { '00:00' }
    $rate    = if ($Stopwatch -and $Stopwatch.Elapsed.TotalSeconds -gt 0.2) {
        '{0:N0}/s' -f ($Current / $Stopwatch.Elapsed.TotalSeconds)
    }
    else {
        '--/s'
    }

    $maxLabel  = 24
    if ($null -eq $Label) { $Label = '' }
    $shortLabel = if ($Label.Length -gt $maxLabel) {
        '...' + $Label.Substring($Label.Length - ($maxLabel - 3))
    }
    else {
        $Label.PadRight($maxLabel)
    }

    $line = "`r  [{0}] {1,3}% ({2}/{3}) | {4} | {5} | {6}" -f $bar, $pct, $Current, $Total, $rate, $elapsed, $shortLabel
    Write-Host $line -NoNewline -ForegroundColor Cyan
}

function Complete-CfaProgress {
    Write-Host ''
    $script:CfaProgressLastMs = 0
}
