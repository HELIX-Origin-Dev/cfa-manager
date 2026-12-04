<#
.SYNOPSIS
    Pure domain logic for CFA Exclusion Manager.
.DESCRIPTION
    Multi-drive executable discovery, Authenticode verification, Controlled Folder
    Access allowlist mutations, JSON backup/restore, and read-only diagnostics.
    Every mutating function returns a structured result object so the TUI and CLI
    can render a consistent status toast.
#>

function New-CfaActionResult {
    param(
        [string]$Action,
        [int]$Discovered = 0,
        [int]$Added = 0,
        [int]$AlreadyAllowed = 0,
        [int]$SkippedUnsigned = 0,
        [int]$Failed = 0,
        [int]$Removed = 0,
        [bool]$DryRun = $false,
        [string]$Message = '',
        [string]$Kind = 'ok',
        [double]$DurationSeconds = 0
    )

    return [PSCustomObject]@{
        Action          = $Action
        Discovered      = $Discovered
        Added           = $Added
        AlreadyAllowed  = $AlreadyAllowed
        SkippedUnsigned = $SkippedUnsigned
        Failed          = $Failed
        Removed         = $Removed
        DryRun          = $DryRun
        Toast           = $Message
        Kind            = $Kind
        DurationSeconds = $DurationSeconds
    }
}

function Get-CfaModeText {
    param([int]$Mode)
    switch ($Mode) {
        0 { return 'DISABLED' }
        1 { return 'ENABLED (Block)' }
        2 { return 'AUDIT MODE' }
        default { return "UNKNOWN ($Mode)" }
    }
}

function Get-CfaModeColor {
    param([int]$Mode)
    switch ($Mode) {
        1 { return 'Green' }
        2 { return 'Yellow' }
        default { return 'Red' }
    }
}

function Get-CfaStatus {
    $pref = Get-MpPreference -ErrorAction Stop
    $mode = [int]$pref.EnableControlledFolderAccess
    $allowedRaw = @($pref.ControlledFolderAccessAllowedApplications | Where-Object { $_ })
    $folderRaw  = @($pref.ControlledFolderAccessProtectedFolders | Where-Object { $_ })

    # Defender returns N/A placeholders instead of throwing when a standard
    # user cannot read exclusion lists. Never treat those strings as paths.
    $allowedUnreadable = @($allowedRaw | Where-Object { $_ -match '^N/A:' }).Count -gt 0
    $folderUnreadable  = @($folderRaw  | Where-Object { $_ -match '^N/A:' }).Count -gt 0

    return [PSCustomObject]@{
        Mode                    = $mode
        ModeText                = Get-CfaModeText -Mode $mode
        AllowedApps             = @($allowedRaw | Where-Object { $_ -notmatch '^N/A:' })
        ProtectedFolders        = @($folderRaw  | Where-Object { $_ -notmatch '^N/A:' })
        AllowlistReadable       = -not $allowedUnreadable
        ProtectedFoldersReadable = -not $folderUnreadable
    }
}

function Get-CfaStatusSafe {
    try {
        return Get-CfaStatus
    }
    catch {
        return $null
    }
}

function ConvertTo-CfaRegex {
    param([string]$Pattern)
    if ([string]::IsNullOrWhiteSpace($Pattern)) { return $null }
    try {
        return [regex]::new($Pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    catch {
        return $null
    }
}

function Get-CfaCandidateFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string[]]$Roots,
        [switch]$IncludeUserLocalPrograms
    )

    $candidates = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    $seen       = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $skipRegex   = ConvertTo-CfaRegex -Pattern $Config.SkipFolderPattern
    $ignoreRegex = ConvertTo-CfaRegex -Pattern $Config.IgnoreBinaryPattern

    $addFile = {
        param([System.IO.FileInfo]$File)
        if ($ignoreRegex -and $ignoreRegex.IsMatch($File.Name)) { return }
        if ($skipRegex -and $skipRegex.IsMatch($File.FullName)) { return }
        if ($seen.Add($File.FullName)) { $candidates.Add($File) }
    }

    foreach ($root in $Roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }

        foreach ($relPath in $Config.RelativePaths) {
            $searchPath = Join-Path -Path $root -ChildPath $relPath
            if (-not (Test-Path -LiteralPath $searchPath)) { continue }

            Get-ChildItem -LiteralPath $searchPath -Filter '*.exe' -Recurse -Depth $Config.ScanDepth -File -ErrorAction SilentlyContinue |
                ForEach-Object { & $addFile $_ }
        }

        if ($IncludeUserLocalPrograms -and $Config.ScanUserLocalPrograms) {
            $usersPath = Join-Path -Path $root -ChildPath 'Users'
            if (Test-Path -LiteralPath $usersPath) {
                Get-ChildItem -LiteralPath $usersPath -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $localPrograms = Join-Path -Path $_.FullName -ChildPath 'AppData\Local\Programs'
                    if (-not (Test-Path -LiteralPath $localPrograms)) { return }

                    Get-ChildItem -LiteralPath $localPrograms -Filter '*.exe' -Recurse -Depth $Config.ScanDepth -File -ErrorAction SilentlyContinue |
                        ForEach-Object { & $addFile $_ }
                }
            }
        }
    }

    return @($candidates)
}

function Get-CfaFilesInPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Config
    )

    if (-not (Test-Path -LiteralPath $Path)) { return @() }

    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $item) { return @() }

    $skipRegex   = ConvertTo-CfaRegex -Pattern $Config.SkipFolderPattern
    $ignoreRegex = ConvertTo-CfaRegex -Pattern $Config.IgnoreBinaryPattern

    if (-not $item.PSIsContainer) {
        if ($item.Extension -ine '.exe') { return @() }
        if ($ignoreRegex -and $ignoreRegex.IsMatch($item.Name)) { return @() }
        return @($item)
    }

    return @(
        Get-ChildItem -LiteralPath $item.FullName -Filter '*.exe' -Recurse -Depth $Config.ScanDepth -File -ErrorAction SilentlyContinue |
            Where-Object {
                (-not $ignoreRegex -or -not $ignoreRegex.IsMatch($_.Name)) -and
                (-not $skipRegex -or -not $skipRegex.IsMatch($_.FullName))
            }
    )
}

function Get-CfaPublisher {
    param(
        [string]$FileName,
        [bool]$IsSigned,
        $Signature,
        [bool]$IsCustomNamed
    )

    if ($IsCustomNamed) { return "Custom allowlist ($FileName)" }

    if ($IsSigned -and $Signature -and $Signature.SignerCertificate -and
        $Signature.SignerCertificate.Subject -match 'CN=([^,]+)') {
        return $Matches[1].Trim('"')
    }

    if ($IsSigned) { return 'Verified publisher' }
    return 'Unsigned'
}

function Write-CfaScanProgress {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Label,
        [System.Diagnostics.Stopwatch]$Stopwatch,
        [switch]$Force
    )

    if (Get-Command Write-CfaProgress -ErrorAction SilentlyContinue) {
        Write-CfaProgress -Current $Current -Total $Total -Label $Label -Stopwatch $Stopwatch -Force:$Force
    }
}

function Complete-CfaScanProgress {
    if (Get-Command Complete-CfaProgress -ErrorAction SilentlyContinue) {
        Complete-CfaProgress
    }
}

function Invoke-CfaAllowFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][object[]]$Files,
        [switch]$DryRun,
        [switch]$Yes,
        [string]$Action = 'scan'
    )

    $fileList = @($Files)
    $total    = $fileList.Count
    $status   = Get-CfaStatusSafe

    $currentAllowed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($status) {
        foreach ($app in $status.AllowedApps) { [void]$currentAllowed.Add($app) }
    }

    $customNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $Config.CustomAllowNames) { [void]$customNames.Add($name) }

    $addedCount      = 0
    $alreadyAllowed  = 0
    $skippedUnsigned = 0
    $failed          = 0
    $addedItems      = [System.Collections.Generic.List[PSCustomObject]]::new()

    $sw    = [System.Diagnostics.Stopwatch]::StartNew()
    $index = 0

    foreach ($file in $fileList) {
        $index++
        Write-CfaScanProgress -Current $index -Total $total -Label $file.Name -Stopwatch $sw

        $appPath = $file.FullName
        if ($currentAllowed.Contains($appPath)) {
            $alreadyAllowed++
            continue
        }

        $isCustomNamed = $customNames.Contains($file.Name)
        $isSigned      = $false
        $signature     = $null

        # Optimization: custom allowlist names skip the expensive Authenticode call.
        if (-not $isCustomNamed) {
            $signature = Get-AuthenticodeSignature -FilePath $appPath -ErrorAction SilentlyContinue
            $isSigned  = ($null -ne $signature -and $signature.Status -eq 'Valid')

            if (-not $isSigned) {
                $skippedUnsigned++
                Write-CfaLog -Level 'SKIP' -Message "Unsigned/unverified: $appPath"
                continue
            }
        }

        $publisher = Get-CfaPublisher -FileName $file.Name -IsSigned $isSigned -Signature $signature -IsCustomNamed $isCustomNamed

        if ($DryRun) {
            $addedCount++
            $addedItems.Add([PSCustomObject]@{ Path = $appPath; Publisher = $publisher })
            Write-CfaLog -Level 'INFO' -Message "[DRY-RUN] Would add: $appPath ($publisher)"
            continue
        }

        try {
            Add-MpPreference -ControlledFolderAccessAllowedApplications $appPath -ErrorAction Stop
            $addedCount++
            [void]$currentAllowed.Add($appPath)
            $addedItems.Add([PSCustomObject]@{ Path = $appPath; Publisher = $publisher })
            Write-CfaLog -Level 'ADD' -Message "Added: $appPath ($publisher)"
        }
        catch {
            $failed++
            Write-CfaLog -Level 'ERROR' -Message "Failed to add $appPath -> $($_.Exception.Message)"
        }
    }

    $sw.Stop()
    Write-CfaScanProgress -Current $total -Total $total -Label 'complete' -Stopwatch $sw -Force
    Complete-CfaScanProgress

    $modeLabel = if ($DryRun) { 'DRY-RUN' } else { 'APPLIED' }
    Write-Host ''
    Write-Host ("  --- Scan Results ({0}) ---" -f $modeLabel) -ForegroundColor Cyan
    Write-Host ("  Discovered       : {0}" -f $total) -ForegroundColor Gray
    Write-Host ("  Newly Added      : {0}" -f $addedCount) -ForegroundColor Green
    Write-Host ("  Already Allowed  : {0}" -f $alreadyAllowed) -ForegroundColor Gray
    Write-Host ("  Skipped Unsigned : {0}" -f $skippedUnsigned) -ForegroundColor Yellow
    if ($failed -gt 0) {
        Write-Host ("  Failed           : {0} (check Tamper Protection / elevation)" -f $failed) -ForegroundColor Red
        $blockHint = Get-CfaBlockHint
        if (-not [string]::IsNullOrWhiteSpace($blockHint)) {
            Write-Host ("  [HINT] {0}" -f $blockHint) -ForegroundColor Yellow
        }
    }
    Write-Host ("  Elapsed          : {0:N1}s" -f $sw.Elapsed.TotalSeconds) -ForegroundColor DarkGray

    if ($addedItems.Count -gt 0) {
        Write-Host ''
        Write-Host '  Added Applications:' -ForegroundColor White
        foreach ($item in $addedItems) {
            Write-Host ("   + {0}" -f $item.Path) -ForegroundColor Green
            Write-Host ("     Signer: {0}" -f $item.Publisher) -ForegroundColor DarkGray
        }
    }

    $verb = if ($DryRun) { 'Would add' } else { 'Added' }
    $toast = "{0} {1} app(s); {2} already allowed; {3} unsigned skipped" -f $verb, $addedCount, $alreadyAllowed, $skippedUnsigned
    $kind  = if ($failed -gt 0) { 'warn' } elseif ($addedCount -gt 0) { 'ok' } else { 'info' }

    return New-CfaActionResult -Action $Action -Discovered $total -Added $addedCount -AlreadyAllowed $alreadyAllowed `
        -SkippedUnsigned $skippedUnsigned -Failed $failed -DryRun ([bool]$DryRun) -Message $toast -Kind $kind `
        -DurationSeconds ([Math]::Round($sw.Elapsed.TotalSeconds, 1))
}

function Invoke-CfaSmartScan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [switch]$DryRun,
        [switch]$Yes
    )

    Write-CfaActionBanner -Title 'Smart Scan & Allow Signed Applications' -Subtitle 'multi-drive Authenticode discovery'

    Write-Host '  Discovering candidate executables across local drives...' -ForegroundColor Cyan
    Write-CfaLog -Level 'INFO' -Message 'Starting multi-drive executable discovery.'

    $driveRoots = @(
        Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
            Where-Object { $_.Used -gt 0 -and $_.Name.Length -eq 1 } |
            ForEach-Object { $_.Root }
    )
    if ($driveRoots.Count -eq 0) {
        $driveRoots = @("$env:SystemDrive\")
    }

    foreach ($root in $driveRoots) {
        Write-Host ("  -> {0}" -f $root) -ForegroundColor DarkGray
    }

    $candidates = @(Get-CfaCandidateFiles -Config $Config -Roots $driveRoots -IncludeUserLocalPrograms)
    $total = $candidates.Count

    Write-Host ''
    Write-Host ("  Found {0} candidate executable(s). Verifying signatures..." -f $total) -ForegroundColor Cyan
    Write-CfaLog -Level 'INFO' -Message "Discovered $total candidate executables."

    if ($total -eq 0) {
        Write-Host '  No candidate executables found.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'smart-scan' -Discovered 0 -DryRun ([bool]$DryRun) `
            -Message 'Scan complete: no candidate executables found' -Kind 'warn'
    }

    return Invoke-CfaAllowFiles -Config $Config -Files $candidates -DryRun:$DryRun -Yes:$Yes -Action 'smart-scan'
}

function Invoke-CfaScanPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Path = '',
        [switch]$DryRun,
        [switch]$Yes
    )

    Write-CfaActionBanner -Title 'Scan a Specific Folder' -Subtitle 'targeted discovery'

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = Read-Host '  Enter folder or .exe path to scan'
    }
    $Path = $Path.Trim().Trim('"')

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        Write-Host ("  [ERROR] Path not found: {0}" -f $Path) -ForegroundColor Red
        return New-CfaActionResult -Action 'scan-path' -DryRun ([bool]$DryRun) `
            -Message ("Path not found: {0}" -f $Path) -Kind 'err'
    }

    Write-Host ("  Scanning: {0}" -f $Path) -ForegroundColor Gray
    Write-CfaLog -Level 'INFO' -Message "Scanning path: $Path"

    $files = @(Get-CfaFilesInPath -Path $Path -Config $Config)
    if ($files.Count -eq 0) {
        Write-Host '  No candidate executables found in that path.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'scan-path' -Discovered 0 -DryRun ([bool]$DryRun) `
            -Message 'Scan complete: no candidates in that path' -Kind 'warn'
    }

    return Invoke-CfaAllowFiles -Config $Config -Files $files -DryRun:$DryRun -Yes:$Yes -Action 'scan-path'
}

function Invoke-CfaAddApp {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Path = '',
        [switch]$DryRun,
        [switch]$Yes
    )

    Write-CfaActionBanner -Title 'Add Single Executable' -Subtitle 'manual allowlist entry'

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = Read-Host '  Enter full path to .exe (quotes allowed)'
    }
    $cleanPath = $Path.Trim().Trim('"')

    if ([string]::IsNullOrWhiteSpace($cleanPath) -or -not (Test-Path -LiteralPath $cleanPath -PathType Leaf)) {
        Write-Host ("  [ERROR] File does not exist: {0}" -f $cleanPath) -ForegroundColor Red
        return New-CfaActionResult -Action 'add-app' -DryRun ([bool]$DryRun) `
            -Message ("File does not exist: {0}" -f $cleanPath) -Kind 'err'
    }

    if ([System.IO.Path]::GetExtension($cleanPath) -ine '.exe') {
        Write-Host '  [ERROR] Only .exe files can be added to the CFA allowlist.' -ForegroundColor Red
        return New-CfaActionResult -Action 'add-app' -DryRun ([bool]$DryRun) `
            -Message 'Only .exe files can be added' -Kind 'err'
    }

    $status = Get-CfaStatusSafe
    if ($status -and @($status.AllowedApps | Where-Object { $_ -ieq $cleanPath }).Count -gt 0) {
        Write-Host ("  [ALREADY ALLOWED] {0}" -f $cleanPath) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'add-app' -AlreadyAllowed 1 -DryRun ([bool]$DryRun) `
            -Message 'App is already allowed' -Kind 'info'
    }

    if ($DryRun) {
        Write-Host ("  [DRY-RUN] Would allow: {0}" -f $cleanPath) -ForegroundColor Yellow
        Write-CfaLog -Level 'INFO' -Message "[DRY-RUN] Manual add: $cleanPath"
        return New-CfaActionResult -Action 'add-app' -Added 1 -DryRun $true `
            -Message ("Would add {0}" -f (Split-Path -Leaf $cleanPath)) -Kind 'warn'
    }

    try {
        Add-MpPreference -ControlledFolderAccessAllowedApplications $cleanPath -ErrorAction Stop
        Write-Host ("  [ADDED] {0}" -f $cleanPath) -ForegroundColor Green
        Write-CfaLog -Level 'ADD' -Message "Manual add: $cleanPath"
        return New-CfaActionResult -Action 'add-app' -Added 1 `
            -Message ("Added {0}" -f (Split-Path -Leaf $cleanPath)) -Kind 'ok'
    }
    catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        Write-CfaLog -Level 'ERROR' -Message "Manual add failed ($cleanPath): $($_.Exception.Message)"
        return New-CfaActionResult -Action 'add-app' -Failed 1 `
            -Message ("Add failed: {0}" -f $_.Exception.Message) -Kind 'err'
    }
}

function Invoke-CfaListApps {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Filter = '',
        [switch]$NoPrompt
    )

    Write-CfaActionBanner -Title 'Current CFA Allowed Applications' -Subtitle 'allowlist inventory'

    $status = Get-CfaStatusSafe
    if (-not $status -or -not $status.AllowlistReadable) {
        Write-Host '  [ERROR] Unable to read the CFA allowlist. Run elevated or use --elevate.' -ForegroundColor Red
        return New-CfaActionResult -Action 'list-apps' -Message 'CFA allowlist unavailable (elevation required)' -Kind 'err'
    }

    $apps = @($status.AllowedApps | Sort-Object)
    if ($apps.Count -eq 0) {
        Write-Host '  No allowed applications configured.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'list-apps' -Message 'Allowlist is empty' -Kind 'info'
    }

    if (-not $NoPrompt -and [string]::IsNullOrWhiteSpace($Filter)) {
        $Filter = Read-Host '  Filter keyword (press Enter to show all)'
    }

    $filtered = if ([string]::IsNullOrWhiteSpace($Filter)) {
        $apps
    }
    else {
        @($apps | Where-Object { $_ -like "*$Filter*" })
    }

    if ($filtered.Count -eq 0) {
        Write-Host ("  No entries matched '{0}'." -f $Filter) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'list-apps' -Message ("No entries matched '{0}'" -f $Filter) -Kind 'warn'
    }

    $index = 0
    foreach ($app in $filtered) {
        $index++
        $exists = Test-Path -LiteralPath $app
        $tag    = if ($exists) { '[OK]     ' } else { '[MISSING]' }
        $color  = if ($exists) { 'Green' } else { 'Yellow' }
        Write-Host ("  {0,3}. " -f $index) -NoNewline -ForegroundColor DarkGray
        Write-Host $tag -NoNewline -ForegroundColor $color
        Write-Host (" {0}" -f $app) -ForegroundColor White
    }

    Write-Host ''
    Write-Host ("  Showing {0} of {1} entries." -f $filtered.Count, $apps.Count) -ForegroundColor Gray
    return New-CfaActionResult -Action 'list-apps' -Message ("Listed {0} of {1} allowed app(s)" -f $filtered.Count, $apps.Count) -Kind 'ok'
}

function Invoke-CfaRemoveApp {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Path = '',
        [switch]$DryRun,
        [switch]$Yes,
        [switch]$NoPrompt
    )

    Write-CfaActionBanner -Title 'Remove an Allowed Application' -Subtitle 'targeted allowlist removal'

    $status = Get-CfaStatusSafe
    if (-not $status -or -not $status.AllowlistReadable) {
        Write-Host '  [ERROR] Unable to read the CFA allowlist. Run elevated or use --elevate.' -ForegroundColor Red
        return New-CfaActionResult -Action 'remove-app' -Message 'CFA allowlist unavailable (elevation required)' -Kind 'err'
    }

    $apps = @($status.AllowedApps | Sort-Object)
    if ($apps.Count -eq 0) {
        Write-Host '  No allowed applications to remove.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'remove-app' -Message 'Allowlist is already empty' -Kind 'info'
    }

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $index = 0
        foreach ($app in $apps) {
            $index++
            Write-Host ("  {0,3}. {1}" -f $index, $app) -ForegroundColor White
        }
        $pick = (Read-Host '  Select entry number to remove (or press Enter to cancel)').Trim()
        if ([string]::IsNullOrWhiteSpace($pick)) {
            return New-CfaActionResult -Action 'remove-app' -Message 'Cancelled' -Kind 'info'
        }
        $number = 0
        if (-not [int]::TryParse($pick, [ref]$number) -or $number -lt 1 -or $number -gt $apps.Count) {
            Write-Host '  [ERROR] Invalid selection.' -ForegroundColor Red
            return New-CfaActionResult -Action 'remove-app' -Message 'Invalid selection' -Kind 'err'
        }
        $Path = $apps[$number - 1]
    }
    else {
        $candidate = $Path.Trim().Trim('"')
        $match = $apps | Where-Object { $_ -ieq $candidate } | Select-Object -First 1
        if (-not $match) {
            $leafMatches = @($apps | Where-Object { (Split-Path -Leaf $_) -ieq (Split-Path -Leaf $candidate) })
            if ($leafMatches.Count -eq 1) { $match = $leafMatches[0] }
        }
        if (-not $match) {
            Write-Host ("  [ERROR] Not in the CFA allowlist: {0}" -f $candidate) -ForegroundColor Red
            return New-CfaActionResult -Action 'remove-app' -Message 'Entry not in allowlist' -Kind 'err'
        }
        $Path = $match
    }

    if ($DryRun) {
        Write-Host ("  [DRY-RUN] Would remove: {0}" -f $Path) -ForegroundColor Yellow
        Write-CfaLog -Level 'INFO' -Message "[DRY-RUN] Would remove: $Path"
        return New-CfaActionResult -Action 'remove-app' -Removed 1 -DryRun $true `
            -Message ("Would remove {0}" -f (Split-Path -Leaf $Path)) -Kind 'warn'
    }

    if (-not $Yes) {
        $confirm = (Read-Host ("  Remove '{0}' from the CFA allowlist? [y/N]" -f (Split-Path -Leaf $Path))).Trim()
        if ($confirm -notmatch '^[yY](es)?$') {
            Write-Host '  Cancelled.' -ForegroundColor Gray
            return New-CfaActionResult -Action 'remove-app' -Message 'Cancelled' -Kind 'info'
        }
    }

    try {
        Remove-MpPreference -ControlledFolderAccessAllowedApplications $Path -ErrorAction Stop
        Write-Host ("  [REMOVED] {0}" -f $Path) -ForegroundColor Green
        Write-CfaLog -Level 'REMOVE' -Message "Removed: $Path"
        return New-CfaActionResult -Action 'remove-app' -Removed 1 `
            -Message ("Removed {0}" -f (Split-Path -Leaf $Path)) -Kind 'ok'
    }
    catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        Write-CfaLog -Level 'ERROR' -Message "Failed to remove $Path -> $($_.Exception.Message)"
        return New-CfaActionResult -Action 'remove-app' -Failed 1 `
            -Message ("Remove failed: {0}" -f $_.Exception.Message) -Kind 'err'
    }
}

function Invoke-CfaClearApps {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [switch]$DryRun,
        [switch]$Yes
    )

    Write-CfaActionBanner -Title 'Clear All Allowed Applications' -Subtitle 'wipe the CFA allowlist'

    $status = Get-CfaStatusSafe
    if (-not $status -or -not $status.AllowlistReadable) {
        if ($DryRun) {
            Write-Host '  [DRY-RUN] Would clear all CFA allowed applications (count unavailable without elevation).' -ForegroundColor Yellow
            return New-CfaActionResult -Action 'clear-apps' -DryRun $true `
                -Message 'Would clear all allowed applications (count unavailable without elevation)' -Kind 'warn'
        }
        Write-Host '  [ERROR] Unable to read the CFA allowlist. Run elevated or use --elevate.' -ForegroundColor Red
        return New-CfaActionResult -Action 'clear-apps' -Message 'CFA allowlist unavailable (elevation required)' -Kind 'err'
    }

    $apps  = @($status.AllowedApps)
    $total = $apps.Count
    if ($total -eq 0) {
        Write-Host '  No CFA exclusions to clear.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'clear-apps' -DryRun:$DryRun -Message 'Allowlist is already empty' -Kind 'info'
    }

    if ($DryRun) {
        Write-Host ("  [DRY-RUN] Would remove {0} exclusion(s)." -f $total) -ForegroundColor Yellow
        Write-CfaLog -Level 'INFO' -Message "[DRY-RUN] Would clear $total exclusions."
        return New-CfaActionResult -Action 'clear-apps' -Removed $total -DryRun $true `
            -Message ("Would remove {0} exclusion(s)" -f $total) -Kind 'warn'
    }

    if (-not $Yes) {
        $confirm = (Read-Host ("  Type YES to remove all {0} CFA exclusion(s)" -f $total)).Trim()
        if ($confirm -ne 'YES') {
            Write-Host '  Cancelled.' -ForegroundColor Gray
            return New-CfaActionResult -Action 'clear-apps' -Message 'Cancelled' -Kind 'info'
        }
    }

    $sw      = [System.Diagnostics.Stopwatch]::StartNew()
    $index   = 0
    $removed = 0
    $failed  = 0

    foreach ($app in $apps) {
        $index++
        Write-CfaScanProgress -Current $index -Total $total -Label (Split-Path -Leaf $app) -Stopwatch $sw
        try {
            Remove-MpPreference -ControlledFolderAccessAllowedApplications $app -ErrorAction Stop
            $removed++
            Write-CfaLog -Level 'REMOVE' -Message "Removed: $app"
        }
        catch {
            $failed++
            Write-CfaLog -Level 'ERROR' -Message "Failed to remove $app -> $($_.Exception.Message)"
        }
    }

    $sw.Stop()
    Write-CfaScanProgress -Current $total -Total $total -Label 'complete' -Stopwatch $sw -Force
    Complete-CfaScanProgress

    Write-Host ''
    Write-Host ("  Cleared {0} of {1} exclusion(s)." -f $removed, $total) -ForegroundColor Green
    if ($failed -gt 0) {
        Write-Host ("  Failed: {0}" -f $failed) -ForegroundColor Red
    }

    return New-CfaActionResult -Action 'clear-apps' -Removed $removed -Failed $failed `
        -Message ("Cleared {0} of {1} exclusion(s)" -f $removed, $total) -Kind $(if ($failed -gt 0) { 'warn' } else { 'ok' }) `
        -DurationSeconds ([Math]::Round($sw.Elapsed.TotalSeconds, 1))
}

function Get-CfaBackupDir {
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir
    )

    $dir = Join-Path -Path $BaseDir -ChildPath 'backups'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    return $dir
}

function Remove-OldCfaBackups {
    param(
        [Parameter(Mandatory)][string]$BackupDir,
        [int]$RetentionDays = 30
    )

    if ($RetentionDays -le 0) { return }
    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    $expired = @(
        Get-ChildItem -LiteralPath $BackupDir -Filter 'cfa_backup_*.json' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff }
    )
    foreach ($file in $expired) {
        $manifest = "$($file.FullName).sha256"
        Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $manifest) {
            Remove-Item -LiteralPath $manifest -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-CfaFileSha256 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
}

function Get-CfaManifestPath {
    param(
        [Parameter(Mandatory)][string]$BackupPath
    )
    return "$BackupPath.sha256"
}

function Write-CfaBackupManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BackupPath
    )

    $hash = Get-CfaFileSha256 -Path $BackupPath
    if ([string]::IsNullOrWhiteSpace($hash)) {
        throw "Cannot compute SHA-256 for backup: $BackupPath"
    }

    $manifestPath = Get-CfaManifestPath -BackupPath $BackupPath
    $line = '{0}  {1}' -f $hash, (Split-Path -Leaf $BackupPath)
    Set-Content -LiteralPath $manifestPath -Value $line -Encoding ASCII
    return $manifestPath
}

function Test-CfaBackupManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BackupPath
    )

    $manifestPath = Get-CfaManifestPath -BackupPath $BackupPath
    $actual = Get-CfaFileSha256 -Path $BackupPath

    $result = [PSCustomObject]@{
        Status       = 'missing'
        ManifestPath = $manifestPath
        Expected     = ''
        Actual       = $actual
        Message      = 'No SHA-256 manifest found for this snapshot.'
    }

    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        return $result
    }

    try {
        $raw = (Get-Content -LiteralPath $manifestPath -Raw -Encoding ASCII).Trim()
        $expected = ($raw -split '\s+')[0]
        $result.Expected = $expected

        if ([string]::IsNullOrWhiteSpace($expected)) {
            $result.Status  = 'unreadable'
            $result.Message = 'The SHA-256 manifest is empty.'
            return $result
        }

        if ($expected -ieq $actual) {
            $result.Status  = 'valid'
            $result.Message = 'SHA-256 manifest verified.'
        }
        else {
            $result.Status  = 'mismatch'
            $result.Message = 'SHA-256 mismatch: the snapshot may be corrupted or modified.'
        }
    }
    catch {
        $result.Status  = 'unreadable'
        $result.Message = "Could not read the SHA-256 manifest: $($_.Exception.Message)"
    }

    return $result
}

function Get-CfaImportDiff {
    [CmdletBinding()]
    param(
        [string[]]$Current = @(),
        [string[]]$Incoming = @()
    )

    $currentSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($app in @($Current)) {
        if (-not [string]::IsNullOrWhiteSpace($app)) { [void]$currentSet.Add($app) }
    }

    $incomingSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $toAdd       = [System.Collections.Generic.List[string]]::new()
    $unchanged   = [System.Collections.Generic.List[string]]::new()

    foreach ($app in @($Incoming)) {
        if ([string]::IsNullOrWhiteSpace($app)) { continue }
        if (-not $incomingSet.Add($app)) { continue }
        if ($currentSet.Contains($app)) {
            $unchanged.Add($app)
        }
        else {
            $toAdd.Add($app)
        }
    }

    $retainedSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $retained    = [System.Collections.Generic.List[string]]::new()
    foreach ($app in @($Current)) {
        if ([string]::IsNullOrWhiteSpace($app)) { continue }
        if (-not $incomingSet.Contains($app) -and $retainedSet.Add($app)) {
            $retained.Add($app)
        }
    }

    return [PSCustomObject]@{
        CurrentCount  = $currentSet.Count
        IncomingCount = $incomingSet.Count
        Add           = @($toAdd)
        Unchanged     = @($unchanged)
        Retained      = @($retained)
    }
}

function Write-CfaImportDiff {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Diff,
        [int]$MaxLines = 20
    )

    if ($MaxLines -lt 0) { $MaxLines = 0 }

    Write-Host ''
    Write-Host '  --- Import Diff ---' -ForegroundColor Cyan
    Write-Host ("  Incoming snapshot : {0}" -f $Diff.IncomingCount) -ForegroundColor Gray
    Write-Host ("  Current allowlist : {0}" -f $Diff.CurrentCount) -ForegroundColor Gray
    Write-Host ("  + To add          : {0}" -f $Diff.Add.Count) -ForegroundColor Green
    Write-Host ("  = Already allowed : {0}" -f $Diff.Unchanged.Count) -ForegroundColor Gray
    Write-Host ("  - Kept (current)  : {0}" -f $Diff.Retained.Count) -ForegroundColor Yellow

    $totalEntries = $Diff.Add.Count + $Diff.Retained.Count + $Diff.Unchanged.Count
    if ($MaxLines -eq 0 -or $totalEntries -eq 0) {
        if ($totalEntries -gt 0) {
            Write-Host ("  ({0} entr(ies) hidden by DiffPreviewLimit=0)" -f $totalEntries) -ForegroundColor DarkGray
        }
        return
    }

    $remaining = $MaxLines
    foreach ($app in $Diff.Add) {
        if ($remaining -le 0) { break }
        Write-Host ("   + {0}" -f $app) -ForegroundColor Green
        $remaining--
    }
    foreach ($app in $Diff.Retained) {
        if ($remaining -le 0) { break }
        Write-Host ("   - {0}" -f $app) -ForegroundColor Yellow
        $remaining--
    }
    foreach ($app in $Diff.Unchanged) {
        if ($remaining -le 0) { break }
        Write-Host ("   = {0}" -f $app) -ForegroundColor DarkGray
        $remaining--
    }

    $hidden = $totalEntries - ($MaxLines - $remaining)
    if ($hidden -gt 0) {
        Write-Host ("   ... {0} more entr(ies) not shown" -f $hidden) -ForegroundColor DarkGray
    }
}

function Invoke-CfaExportBackup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [string]$Path = '',
        [switch]$DryRun
    )

    Write-CfaActionBanner -Title 'Export CFA Exclusions' -Subtitle 'JSON snapshot'

    $backupDir = Get-CfaBackupDir -Config $Config -BaseDir $BaseDir
    $stamp     = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $outFile   = if ([string]::IsNullOrWhiteSpace($Path)) {
        Join-Path -Path $backupDir -ChildPath "cfa_backup_$stamp.json"
    }
    else {
        $Path.Trim().Trim('"')
    }

    $status = Get-CfaStatusSafe
    if (-not $status -or -not $status.AllowlistReadable) {
        if ($DryRun) {
            Write-Host ("  [DRY-RUN] Would export CFA exclusions to: {0}" -f $outFile) -ForegroundColor Yellow
            Write-Host '            Entry count is unavailable without elevation; use --elevate for a live preview.' -ForegroundColor DarkGray
            return New-CfaActionResult -Action 'export-backup' -DryRun $true `
                -Message 'Would export CFA exclusions (count unavailable without elevation)' -Kind 'warn'
        }

        Write-Host '  [ERROR] Unable to read the CFA allowlist. Run elevated or use --elevate.' -ForegroundColor Red
        return New-CfaActionResult -Action 'export-backup' -Message 'CFA allowlist unavailable (elevation required)' -Kind 'err'
    }

    $payload = [PSCustomObject]@{
        ExportedAt       = (Get-Date).ToString('o')
        ComputerName     = $env:COMPUTERNAME
        AllowedApps      = @($status.AllowedApps)
        ProtectedFolders = @($status.ProtectedFolders)
    }

    if ($DryRun) {
        Write-Host ("  [DRY-RUN] Would export {0} app(s) to: {1}" -f $status.AllowedApps.Count, $outFile) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'export-backup' -DryRun $true `
            -Message ("Would export {0} app(s)" -f $status.AllowedApps.Count) -Kind 'warn'
    }

    try {
        $parent = Split-Path -Path $outFile -Parent
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        $payload | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $outFile -Encoding UTF8
        $manifestPath = Write-CfaBackupManifest -BackupPath $outFile
        Write-Host ("  Exported {0} app(s) to: {1}" -f $status.AllowedApps.Count, $outFile) -ForegroundColor Green
        Write-Host ("  SHA-256 manifest: {0}" -f $manifestPath) -ForegroundColor DarkGray
        Write-CfaLog -Level 'INFO' -Message "Exported backup to $outFile with SHA-256 manifest $manifestPath"

        if ([string]::IsNullOrWhiteSpace($Path)) {
            Remove-OldCfaBackups -BackupDir $backupDir -RetentionDays $Config.BackupRetentionDays
        }

        return New-CfaActionResult -Action 'export-backup' -Added $status.AllowedApps.Count `
            -Message ("Exported {0} app(s) to {1} (SHA-256 manifest written)" -f $status.AllowedApps.Count, (Split-Path -Leaf $outFile)) -Kind 'ok'
    }
    catch {
        Write-Host ("  [ERROR] Export failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
        Write-CfaLog -Level 'ERROR' -Message "Export failed: $($_.Exception.Message)"
        return New-CfaActionResult -Action 'export-backup' -Failed 1 -Message ("Export failed: {0}" -f $_.Exception.Message) -Kind 'err'
    }
}

function Invoke-CfaImportBackup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [string]$Path = '',
        [switch]$DryRun,
        [switch]$Yes
    )

    Write-CfaActionBanner -Title 'Import CFA Exclusions' -Subtitle 'restore from JSON snapshot'

    $backupDir = Get-CfaBackupDir -Config $Config -BaseDir $BaseDir

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $files = @(Get-ChildItem -LiteralPath $backupDir -Filter 'cfa_backup_*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        if ($files.Count -eq 0) {
            Write-Host '  No backup files found in backups\.' -ForegroundColor Yellow
            return New-CfaActionResult -Action 'import-backup' -Message 'No backup files found' -Kind 'warn'
        }

        for ($i = 0; $i -lt $files.Count; $i++) {
            Write-Host ("  [{0}] {1}" -f ($i + 1), $files[$i].Name) -ForegroundColor White
        }

        $pick = (Read-Host '  Select backup number (or press Enter to cancel)').Trim()
        if ([string]::IsNullOrWhiteSpace($pick)) {
            return New-CfaActionResult -Action 'import-backup' -Message 'Cancelled' -Kind 'info'
        }
        $number = 0
        if (-not [int]::TryParse($pick, [ref]$number) -or $number -lt 1 -or $number -gt $files.Count) {
            Write-Host '  [ERROR] Invalid selection.' -ForegroundColor Red
            return New-CfaActionResult -Action 'import-backup' -Message 'Invalid selection' -Kind 'err'
        }
        $Path = $files[$number - 1].FullName
    }
    else {
        $Path = $Path.Trim().Trim('"')
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Host ("  [ERROR] Backup not found: {0}" -f $Path) -ForegroundColor Red
        return New-CfaActionResult -Action 'import-backup' -Message ("Backup not found: {0}" -f $Path) -Kind 'err'
    }

    try {
        $raw  = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
        $data = $raw | ConvertFrom-Json
    }
    catch {
        Write-Host ("  [ERROR] Invalid JSON: {0}" -f $_.Exception.Message) -ForegroundColor Red
        return New-CfaActionResult -Action 'import-backup' -Message ("Invalid JSON: {0}" -f $_.Exception.Message) -Kind 'err'
    }

    $appsToRestore = if ($data -is [array]) {
        @($data)
    }
    elseif ($data.PSObject.Properties['AllowedApps']) {
        @($data.AllowedApps)
    }
    else {
        @()
    }
    $appsToRestore = @($appsToRestore | Where-Object { $_ } | Select-Object -Unique)

    if ($appsToRestore.Count -eq 0) {
        Write-Host '  Backup contains 0 applications.' -ForegroundColor Yellow
        return New-CfaActionResult -Action 'import-backup' -Message 'Backup contains 0 applications' -Kind 'warn'
    }

    $integrityWarn = $false
    if ($Config.VerifyBackupChecksums) {
        $manifest = Test-CfaBackupManifest -BackupPath $Path
        switch ($manifest.Status) {
            'valid' {
                $preview = $manifest.Actual.Substring(0, [Math]::Min(12, $manifest.Actual.Length))
                Write-Host ("  [VERIFIED] SHA-256 {0}..." -f $preview) -ForegroundColor Green
            }
            'missing' {
                Write-Host '  [WARN] No SHA-256 manifest found; proceeding without integrity verification.' -ForegroundColor Yellow
                Write-CfaLog -Level 'WARN' -Message "Backup manifest missing for $Path"
                $integrityWarn = $true
            }
            default {
                Write-Host ("  [ERROR] {0}" -f $manifest.Message) -ForegroundColor Red
                if (-not [string]::IsNullOrWhiteSpace($manifest.Expected)) {
                    Write-Host ("  Expected: {0}" -f $manifest.Expected) -ForegroundColor DarkGray
                }
                if (-not [string]::IsNullOrWhiteSpace($manifest.Actual)) {
                    Write-Host ("  Actual  : {0}" -f $manifest.Actual) -ForegroundColor DarkGray
                }
                Write-CfaLog -Level 'ERROR' -Message "Backup integrity check failed for $Path ($($manifest.Status))"
                return New-CfaActionResult -Action 'import-backup' -Failed 1 `
                    -Message ("Integrity check failed: {0}" -f $manifest.Message) -Kind 'err'
            }
        }
    }
    else {
        Write-Host '  [INFO] Checksum verification is disabled in config.ini.' -ForegroundColor DarkGray
    }

    $status = Get-CfaStatusSafe
    $current = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($status -and $status.AllowlistReadable) {
        foreach ($app in $status.AllowedApps) { [void]$current.Add($app) }
    }
    else {
        Write-Host '  [WARN] Live allowlist is unavailable without elevation; diff assumes an empty current allowlist.' -ForegroundColor Yellow
        Write-Host '         Use --elevate for an accurate add/unchanged/retained preview.' -ForegroundColor DarkGray
    }

    $diff = Get-CfaImportDiff -Current @($current) -Incoming $appsToRestore
    Write-CfaImportDiff -Diff $diff -MaxLines $Config.DiffPreviewLimit

    if ($DryRun) {
        Write-Host ''
        Write-Host ("  [DRY-RUN] Would restore {0} app(s) from {1}; {2} already allowed." -f $diff.Add.Count, (Split-Path -Leaf $Path), $diff.Unchanged.Count) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'import-backup' -Discovered $appsToRestore.Count -Added $diff.Add.Count `
            -AlreadyAllowed $diff.Unchanged.Count -DryRun $true `
            -Message ("Would restore {0} app(s); {1} already allowed" -f $diff.Add.Count, $diff.Unchanged.Count) -Kind 'warn'
    }

    if (-not $Yes) {
        $suffix = if ($integrityWarn) { ' (UNVERIFIED)' } else { '' }
        $confirm = (Read-Host ("  Restore {0} app(s) from '{1}'{2}? [y/N]" -f $diff.Add.Count, (Split-Path -Leaf $Path), $suffix)).Trim()
        if ($confirm -notmatch '^[yY](es)?$') {
            Write-Host '  Cancelled.' -ForegroundColor Gray
            return New-CfaActionResult -Action 'import-backup' -Message 'Cancelled' -Kind 'info'
        }
    }

    $sw       = [System.Diagnostics.Stopwatch]::StartNew()
    $index    = 0
    $restored = 0
    $failed   = 0

    foreach ($app in $appsToRestore) {
        $index++
        Write-CfaScanProgress -Current $index -Total $appsToRestore.Count -Label (Split-Path -Leaf $app) -Stopwatch $sw

        if ($current.Contains($app)) { continue }

        try {
            Add-MpPreference -ControlledFolderAccessAllowedApplications $app -ErrorAction Stop
            $restored++
            [void]$current.Add($app)
            Write-CfaLog -Level 'ADD' -Message "Restored from backup: $app"
        }
        catch {
            $failed++
            Write-CfaLog -Level 'ERROR' -Message "Restore failed ($app): $($_.Exception.Message)"
        }
    }

    $sw.Stop()
    Write-CfaScanProgress -Current $appsToRestore.Count -Total $appsToRestore.Count -Label 'complete' -Stopwatch $sw -Force
    Complete-CfaScanProgress

    Write-Host ''
    Write-Host ("  Restored {0} of {1} application(s)." -f $restored, $appsToRestore.Count) -ForegroundColor Green
    if ($failed -gt 0) {
        Write-Host ("  Failed: {0}" -f $failed) -ForegroundColor Red
    }

    $resultKind = if ($failed -gt 0 -or $integrityWarn) { 'warn' } else { 'ok' }
    $integrityNote = if ($integrityWarn) { ' (unverified)' } else { '' }
    return New-CfaActionResult -Action 'import-backup' -Discovered $appsToRestore.Count -Added $restored -Failed $failed `
        -AlreadyAllowed $diff.Unchanged.Count `
        -Message ("Restored {0} of {1} app(s){2}" -f $restored, $appsToRestore.Count, $integrityNote) -Kind $resultKind `
        -DurationSeconds ([Math]::Round($sw.Elapsed.TotalSeconds, 1))
}

function Show-CfaStatusReport {
    [CmdletBinding()]
    param()

    Write-CfaActionBanner -Title 'Controlled Folder Access Status' -Subtitle 'Defender CFA overview'

    $status = Get-CfaStatusSafe
    if (-not $status) {
        Write-Host '  [ERROR] Unable to read CFA preferences. Run elevated or use --elevate.' -ForegroundColor Red
        return New-CfaActionResult -Action 'cfa-status' -Message 'CFA preferences unavailable (elevation required)' -Kind 'err'
    }

    $modeColor = Get-CfaModeColor -Mode $status.Mode
    $allowedText = if ($status.AllowlistReadable) { [string]$status.AllowedApps.Count } else { 'unavailable (elevation required)' }
    $folderText = if ($status.ProtectedFoldersReadable) { [string]$status.ProtectedFolders.Count } else { 'unavailable (elevation required)' }
    Write-Host ("  CFA Mode          : {0}" -f $status.ModeText) -ForegroundColor $modeColor
    Write-Host ("  Allowed Apps      : {0}" -f $allowedText) -ForegroundColor Gray
    Write-Host ("  Protected Folders : {0}" -f $folderText) -ForegroundColor Gray

    if ($status.ProtectedFoldersReadable -and $status.ProtectedFolders.Count -gt 0) {
        Write-Host ''
        Write-Host '  Protected Folders:' -ForegroundColor White
        foreach ($folder in ($status.ProtectedFolders | Sort-Object)) {
            Write-Host ("   - {0}" -f $folder) -ForegroundColor DarkGray
        }
    }

    $allowedCount = if ($status.AllowlistReadable) { $status.AllowedApps.Count } else { 'unavailable' }
    $folderCount = if ($status.ProtectedFoldersReadable) { $status.ProtectedFolders.Count } else { 'unavailable' }
    return New-CfaActionResult -Action 'cfa-status' `
        -Message ("CFA {0}; {1} allowed; {2} protected folder(s)" -f $status.ModeText, $allowedCount, $folderCount) `
        -Kind $(if ($status.Mode -eq 1) { 'ok' } elseif ($status.Mode -eq 2) { 'warn' } else { 'err' })
}

function Show-CfaConfigInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir
    )

    Write-CfaActionBanner -Title 'Effective Configuration' -Subtitle 'config.ini resolution'

    Write-Host ("  Config Path          : {0}" -f $Config.ConfigPath) -ForegroundColor Gray
    Write-Host ("  Dry Run              : {0}" -f $Config.DryRun) -ForegroundColor Gray
    Write-Host ("  Logging Enabled      : {0}" -f $Config.EnableLogging) -ForegroundColor Gray
    Write-Host ("  Log Retention (days) : {0}" -f $Config.LogRetentionDays) -ForegroundColor Gray
    Write-Host ("  Scan Depth           : {0}" -f $Config.ScanDepth) -ForegroundColor Gray
    Write-Host ("  Scan User Programs   : {0}" -f $Config.ScanUserLocalPrograms) -ForegroundColor Gray
    Write-Host ("  Backup Retention     : {0}" -f $Config.BackupRetentionDays) -ForegroundColor Gray
    Write-Host ("  Verify Checksums     : {0}" -f $Config.VerifyBackupChecksums) -ForegroundColor Gray
    Write-Host ("  Diff Preview Limit   : {0}" -f $Config.DiffPreviewLimit) -ForegroundColor Gray
    $scheduleText = if ([string]::IsNullOrWhiteSpace($Config.ScheduleTaskName)) { '(unset; prompt/fallback)' } else { $Config.ScheduleTaskName }
    $freqText = if ([string]::IsNullOrWhiteSpace($Config.ScheduleFrequency)) { '(unset; prompt/fallback)' } else { $Config.ScheduleFrequency }
    $timeText = if ([string]::IsNullOrWhiteSpace($Config.ScheduleTime)) { '(unset; prompt/fallback)' } else { $Config.ScheduleTime }
    $daysText = if (@($Config.ScheduleDaysOfWeek).Count -eq 0) { '(unset; prompt/fallback)' } else { $Config.ScheduleDaysOfWeek -join ', ' }
    Write-Host ("  Schedule Task        : {0}" -f $scheduleText) -ForegroundColor Gray
    Write-Host ("  Schedule Frequency   : {0}" -f $freqText) -ForegroundColor Gray
    Write-Host ("  Schedule Time        : {0}" -f $timeText) -ForegroundColor Gray
    Write-Host ("  Schedule Days        : {0}" -f $daysText) -ForegroundColor Gray
    Write-Host ''
    Write-Host ("  Relative Paths       : {0}" -f ($Config.RelativePaths -join ', ')) -ForegroundColor White
    Write-Host ("  Custom Allow Names   : {0}" -f ($Config.CustomAllowNames -join ', ')) -ForegroundColor White
    Write-Host ("  Skip Folder Pattern  : {0}" -f $Config.SkipFolderPattern) -ForegroundColor DarkGray
    Write-Host ("  Ignore Binary Regex  : {0}" -f $Config.IgnoreBinaryPattern) -ForegroundColor DarkGray
    Write-Host ''
    Write-Host ("  Base Directory       : {0}" -f $BaseDir) -ForegroundColor DarkGray

    if ($Config.Warnings.Count -gt 0) {
        Write-Host ''
        Write-Host '  Configuration Warnings:' -ForegroundColor Yellow
        foreach ($warning in $Config.Warnings) {
            Write-Host ("   ! {0}" -f $warning) -ForegroundColor Yellow
        }
    }

    return New-CfaActionResult -Action 'config-info' `
        -Message ("Config loaded from {0} ({1} warning(s))" -f (Split-Path -Leaf $Config.ConfigPath), $Config.Warnings.Count) `
        -Kind $(if ($Config.Warnings.Count -gt 0) { 'warn' } else { 'ok' })
}

function Show-CfaLogInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [string]$LogPath = ''
    )

    Write-CfaActionBanner -Title 'Diagnostic Log' -Subtitle 'session log location & tail'

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = Get-CfaLogPath
    }

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $logsDir = Join-Path -Path $BaseDir -ChildPath 'logs'
        $latest = @(Get-ChildItem -LiteralPath $logsDir -Filter 'cfa-manager-*.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
        if ($latest.Count -eq 0) {
            Write-Host '  Logging is currently OFF and no historical logs were found.' -ForegroundColor Yellow
            return New-CfaActionResult -Action 'log-info' -Message 'Logging is OFF; no logs found' -Kind 'warn'
        }
        $LogPath = $latest[0].FullName
    }

    if (-not (Test-Path -LiteralPath $LogPath)) {
        Write-Host ("  [INFO] Log file has not been created yet: {0}" -f $LogPath) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'log-info' -Message 'Log file not created yet' -Kind 'warn'
    }

    $info = Get-Item -LiteralPath $LogPath
    Write-Host ("  Log Path : {0}" -f $info.FullName) -ForegroundColor White
    Write-Host ("  Size     : {0:N1} KB" -f ($info.Length / 1KB)) -ForegroundColor Gray
    Write-Host ("  Updated  : {0}" -f $info.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')) -ForegroundColor Gray
    Write-Host ''
    Write-Host '  Recent Entries:' -ForegroundColor Cyan

    $tail = @(Get-Content -LiteralPath $LogPath -Tail 15 -Encoding UTF8 -ErrorAction SilentlyContinue)
    if ($tail.Count -eq 0) {
        Write-Host '  (empty)' -ForegroundColor DarkGray
    }
    else {
        foreach ($line in $tail) {
            Write-Host ("  {0}" -f $line) -ForegroundColor DarkGray
        }
    }

    return New-CfaActionResult -Action 'log-info' -Message ("Log: {0}" -f (Split-Path -Leaf $LogPath)) -Kind 'ok'
}

function Get-CfaBlockHint {
    [CmdletBinding()]
    param()

    $hints = [System.Collections.Generic.List[string]]::new()

    try {
        if ([bool](Get-MpComputerStatus -ErrorAction Stop).IsTamperProtected) {
            $hints.Add('Tamper Protection is ON; allow the app through Windows Security or your management console.')
        }
    }
    catch {
        # Defender status is not always readable without elevation.
    }

    $policyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Windows Defender Exploit Guard\Controlled Folder Access'
    if (Test-Path -LiteralPath $policyKey) {
        $hints.Add('Group Policy manages CFA; run gpupdate /force or update the GPO if local changes are ignored.')
    }

    return ($hints -join ' ')
}

function Get-CfaRegistryValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name
    )

    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $null }
        return (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop).$Name
    }
    catch {
        return $null
    }
}

function Get-CfaPolicyState {
    [CmdletBinding()]
    param()

    $policyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Windows Defender Exploit Guard\Controlled Folder Access'

    $policyMode    = Get-CfaRegistryValue -Path $policyKey -Name 'EnableControlledFolderAccess'
    $policyApps    = Get-CfaRegistryValue -Path $policyKey -Name 'AllowedApplications'
    $policyFolders = Get-CfaRegistryValue -Path $policyKey -Name 'ProtectedFolders'

    $tamper = $null
    try {
        $tamper = [bool](Get-MpComputerStatus -ErrorAction Stop).IsTamperProtected
    }
    catch {
        $tamper = $null
    }

    $defenderService = 'Unknown'
    try {
        $defenderService = [string](Get-Service -Name WinDefend -ErrorAction Stop).Status
    }
    catch {
        $defenderService = 'Unavailable'
    }

    return [PSCustomObject]@{
        PolicyKey              = $policyKey
        PolicyPresent          = (Test-Path -LiteralPath $policyKey)
        PolicyMode             = $policyMode
        PolicyAllowedApps      = @($policyApps | Where-Object { $_ })
        PolicyProtectedFolders = @($policyFolders | Where-Object { $_ })
        TamperProtected        = $tamper
        DefenderService        = $defenderService
        Status                 = (Get-CfaStatusSafe)
    }
}

function Show-CfaPolicyReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config
    )

    Write-CfaActionBanner -Title 'Policy & Tamper Protection Report' -Subtitle 'why a CFA change may be blocked'

    $state    = Get-CfaPolicyState
    $findings = [System.Collections.Generic.List[string]]::new()

    $policyModeText = if ($null -ne $state.PolicyMode) {
        Get-CfaModeText -Mode ([int]$state.PolicyMode)
    }
    else {
        'Not configured'
    }

    Write-Host ("  Policy key        : {0}" -f $(if ($state.PolicyPresent) { 'present' } else { 'absent' })) -ForegroundColor Gray
    Write-Host ("  Policy CFA mode   : {0}" -f $policyModeText) -ForegroundColor Gray
    Write-Host ("  Policy allowlist  : {0} entr(ies)" -f $state.PolicyAllowedApps.Count) -ForegroundColor Gray
    Write-Host ("  Policy folders    : {0} folder(s)" -f $state.PolicyProtectedFolders.Count) -ForegroundColor Gray

    $tamperText = if ($null -eq $state.TamperProtected) {
        'Unknown'
    }
    elseif ($state.TamperProtected) {
        'ON'
    }
    else {
        'OFF'
    }
    Write-Host ("  Tamper Protection : {0}" -f $tamperText) -ForegroundColor $(if ($state.TamperProtected -eq $true) { 'Yellow' } else { 'Gray' })
    Write-Host ("  Defender service   : {0}" -f $state.DefenderService) -ForegroundColor Gray

    if ($state.Status) {
        Write-Host ("  Effective CFA mode : {0}" -f $state.Status.ModeText) -ForegroundColor (Get-CfaModeColor -Mode $state.Status.Mode)
        $effectiveAllowed = if ($state.Status.AllowlistReadable) { [string]$state.Status.AllowedApps.Count } else { 'unavailable (elevation required)' }
        Write-Host ("  Effective allowlist: {0}" -f $effectiveAllowed) -ForegroundColor Gray

        if ($null -ne $state.PolicyMode -and [int]$state.PolicyMode -ne $state.Status.Mode) {
            $findings.Add('The Group Policy CFA mode differs from the effective mode. Run gpupdate /force or re-open Windows Security.')
        }
    }
    else {
        Write-Host '  Effective CFA mode : unavailable (run elevated for live CFA state)' -ForegroundColor Yellow
        $findings.Add('Live CFA preferences are unreadable without elevation; rerun elevated or use --elevate.')
    }

    if ($state.PolicyPresent) {
        $findings.Add('CFA is configured by Group Policy. Local Add-MpPreference changes may be ignored; update the GPO under Computer Configuration > Administrative Templates > Windows Components > Microsoft Defender Antivirus > Windows Defender Exploit Guard > Controlled Folder Access.')
    }

    if ($state.TamperProtected -eq $true) {
        $findings.Add('Tamper Protection is ON. If writes fail, allow the app through Windows Security or your management console instead of changing Defender settings directly.')
    }

    if ($state.PolicyAllowedApps.Count -gt 0) {
        $findings.Add("Group Policy contributes {0} allowlist entr(ies) that cannot be removed locally." -f $state.PolicyAllowedApps.Count)
    }

    if ($state.DefenderService -eq 'Stopped') {
        $findings.Add('The WinDefend service is stopped; start it or check your antivirus configuration before relying on CFA.')
    }

    if ($findings.Count -gt 0) {
        Write-Host ''
        Write-Host '  Remediation Hints:' -ForegroundColor Yellow
        foreach ($finding in $findings) {
            Write-Host ("   ! {0}" -f $finding) -ForegroundColor Yellow
        }
    }
    else {
        Write-Host ''
        Write-Host '  No policy or Tamper Protection blockers detected.' -ForegroundColor Green
    }

    $toast = 'Policy report: {0}; tamper protection {1}; {2} hint(s)' -f $policyModeText, $tamperText, $findings.Count
    return New-CfaActionResult -Action 'policy-report' -Message $toast `
        -Kind $(if ($findings.Count -gt 0) { 'warn' } else { 'ok' })
}

function Get-CfaDefaultScheduleTaskName {
    return 'CFA Exclusion Manager Auto-Allow'
}

function Get-CfaScheduledTaskName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Override = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        return $Override.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($Config.ScheduleTaskName)) {
        return $Config.ScheduleTaskName
    }
    return (Get-CfaDefaultScheduleTaskName)
}

function ConvertTo-CfaScheduleDays {
    [CmdletBinding()]
    param(
        [string[]]$Value = @()
    )

    $days = [System.Collections.Generic.List[string]]::new()
    $bad  = [System.Collections.Generic.List[string]]::new()

    foreach ($entry in @($Value)) {
        foreach ($part in ($entry -split ',')) {
            $day = $part.Trim()
            if ([string]::IsNullOrWhiteSpace($day)) { continue }
            try {
                $parsed = [System.DayOfWeek]$day
                if (-not $days.Contains($parsed.ToString())) { $days.Add($parsed.ToString()) }
            }
            catch {
                $bad.Add($day)
            }
        }
    }

    if ($bad.Count -gt 0) {
        throw ("Invalid day(s): {0}. Use Sunday through Saturday." -f ($bad -join ', '))
    }

    return @($days)
}

function Get-CfaSchedulePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [string]$TaskName = '',
        [string]$Frequency = '',
        [string]$Time = '',
        [string[]]$DaysOfWeek = @(),
        [switch]$Interactive
    )

    $sources = @{
        TaskName   = 'default'
        Frequency  = 'default'
        Time       = 'default'
        DaysOfWeek = 'default'
    }

    if (-not [string]::IsNullOrWhiteSpace($TaskName)) {
        $taskNameValue = $TaskName.Trim()
        $sources.TaskName = 'argument'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Config.ScheduleTaskName)) {
        $taskNameValue = $Config.ScheduleTaskName
        $sources.TaskName = 'config'
    }
    else {
        $taskNameValue = Get-CfaDefaultScheduleTaskName
    }

    if (-not [string]::IsNullOrWhiteSpace($Frequency)) {
        $freqValue = $Frequency.Trim().ToLowerInvariant()
        $sources.Frequency = 'argument'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Config.ScheduleFrequency)) {
        $freqValue = $Config.ScheduleFrequency.ToLowerInvariant()
        $sources.Frequency = 'config'
    }
    else {
        $freqValue = 'daily'
    }

    if (-not [string]::IsNullOrWhiteSpace($Time)) {
        $timeValue = $Time.Trim()
        $sources.Time = 'argument'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Config.ScheduleTime)) {
        $timeValue = $Config.ScheduleTime
        $sources.Time = 'config'
    }
    else {
        $timeValue = '03:00'
    }

    $dayOverride = @($DaysOfWeek | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($dayOverride.Count -gt 0) {
        $dayValue = @(ConvertTo-CfaScheduleDays -Value $dayOverride)
        $sources.DaysOfWeek = 'argument'
    }
    elseif (@($Config.ScheduleDaysOfWeek).Count -gt 0) {
        $dayValue = @($Config.ScheduleDaysOfWeek | ForEach-Object { [string]$_ })
        $sources.DaysOfWeek = 'config'
    }
    else {
        $dayValue = @('Sunday')
    }

    if ($taskNameValue.Length -gt 200) {
        throw 'Schedule task name must be 1-200 characters.'
    }
    if ($freqValue -notin @('daily', 'weekly')) {
        throw "Invalid schedule frequency '$Frequency'. Use Daily or Weekly."
    }
    if ($timeValue -notmatch '^([01]\d|2[0-3]):[0-5]\d$') {
        throw "Invalid schedule time '$Time'. Use 24-hour HH:mm (for example 03:00)."
    }

    if ($Interactive) {
        if ($sources.TaskName -eq 'default') {
            $answer = (Read-Host ("  Task name [{0}]" -f $taskNameValue)).Trim()
            if (-not [string]::IsNullOrWhiteSpace($answer)) {
                if ($answer.Length -gt 200) { throw 'Schedule task name must be 1-200 characters.' }
                $taskNameValue = $answer
            }
        }

        if ($sources.Frequency -eq 'default') {
            while ($true) {
                Write-Host '  Frequency: [1] Daily  [2] Weekly' -ForegroundColor Gray
                $answer = (Read-Host '  Select [1]').Trim()
                if ([string]::IsNullOrWhiteSpace($answer) -or $answer -eq '1' -or $answer -ieq 'daily') {
                    $freqValue = 'daily'
                    break
                }
                if ($answer -eq '2' -or $answer -ieq 'weekly') {
                    $freqValue = 'weekly'
                    break
                }
                Write-Host '  Please choose 1 (Daily) or 2 (Weekly).' -ForegroundColor Yellow
            }
        }

        if ($sources.Time -eq 'default') {
            while ($true) {
                $answer = (Read-Host ("  Start time (HH:mm) [{0}]" -f $timeValue)).Trim()
                if ([string]::IsNullOrWhiteSpace($answer)) { break }
                if ($answer -match '^([01]\d|2[0-3]):[0-5]\d$') {
                    $timeValue = $answer
                    break
                }
                Write-Host '  Please use 24-hour HH:mm (for example 03:00).' -ForegroundColor Yellow
            }
        }

        if ($freqValue -eq 'weekly' -and $sources.DaysOfWeek -eq 'default') {
            while ($true) {
                $answer = (Read-Host ("  Days (comma-separated) [{0}]" -f ($dayValue -join ', '))).Trim()
                if ([string]::IsNullOrWhiteSpace($answer)) { break }
                try {
                    $parsedDays = @(ConvertTo-CfaScheduleDays -Value @($answer))
                    if ($parsedDays.Count -gt 0) {
                        $dayValue = $parsedDays
                        break
                    }
                }
                catch {
                    Write-Host ("  {0}" -f $_.Exception.Message) -ForegroundColor Yellow
                }
            }
        }
    }

    $menu = Join-Path -Path $BaseDir -ChildPath 'scripts\menu.ps1'
    $pwsh = Join-Path -Path $PSHOME -ChildPath 'pwsh.exe'
    if (-not (Test-Path -LiteralPath $pwsh)) { $pwsh = 'pwsh.exe' }

    $argument = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -BaseDir "{1}" --run smart-scan --yes --no-pause' -f $menu, $BaseDir

    return [PSCustomObject]@{
        TaskName   = $taskNameValue
        Frequency  = (Get-Culture).TextInfo.ToTitleCase($freqValue)
        Time       = $timeValue
        DaysOfWeek = @($dayValue)
        Sources    = $sources
        Execute    = $pwsh
        Arguments  = $argument
        WorkingDir = $BaseDir
        MenuPath   = $menu
    }
}

function Invoke-CfaScheduleInstall {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [switch]$DryRun,
        [switch]$Yes,
        [string]$TaskName = '',
        [string]$Frequency = '',
        [string]$Time = '',
        [string[]]$DaysOfWeek = @(),
        [switch]$Interactive
    )

    Write-CfaActionBanner -Title 'Install Auto-Allow Schedule' -Subtitle 'Windows Task Scheduler'

    if (-not (Get-Command Register-ScheduledTask -ErrorAction SilentlyContinue)) {
        Write-Host '  [ERROR] The ScheduledTasks module is unavailable on this system.' -ForegroundColor Red
        return New-CfaActionResult -Action 'schedule-install' -Message 'ScheduledTasks module unavailable' -Kind 'err'
    }

    $plan = Get-CfaSchedulePlan -Config $Config -BaseDir $BaseDir -TaskName $TaskName -Frequency $Frequency `
        -Time $Time -DaysOfWeek $DaysOfWeek -Interactive:$Interactive
    $dayText = if ($plan.Frequency -eq 'Weekly') { $plan.DaysOfWeek -join ', ' } else { 'every day' }
    $unset = @($plan.Sources.Keys | Where-Object { $plan.Sources[$_] -eq 'default' } | Sort-Object)
    $unsetText = if ($unset.Count -gt 0) { $unset -join ', ' } else { 'none' }

    Write-Host ("  Task name   : {0}" -f $plan.TaskName) -ForegroundColor White
    Write-Host ("  Schedule    : {0} at {1} ({2})" -f $plan.Frequency, $plan.Time, $dayText) -ForegroundColor Gray
    Write-Host ("  Runs as     : SYSTEM (highest privileges)" ) -ForegroundColor Gray
    Write-Host ("  Command     : {0}" -f $plan.Execute) -ForegroundColor DarkGray
    Write-Host ("  Arguments   : {0}" -f $plan.Arguments) -ForegroundColor DarkGray
    Write-Host ("  Unset keys  : {0}" -f $unsetText) -ForegroundColor DarkGray

    if ($DryRun) {
        Write-Host ''
        Write-Host ("  [DRY-RUN] Would register scheduled task '{0}'." -f $plan.TaskName) -ForegroundColor Yellow
        Write-CfaLog -Level 'INFO' -Message "[DRY-RUN] Would register scheduled task '$($plan.TaskName)'"
        return New-CfaActionResult -Action 'schedule-install' -DryRun $true `
            -Message ("Would register task '{0}'" -f $plan.TaskName) -Kind 'warn'
    }

    if (-not $Yes) {
        $confirm = (Read-Host ("  Register scheduled task '{0}'? [y/N]" -f $plan.TaskName)).Trim()
        if ($confirm -notmatch '^[yY](es)?$') {
            Write-Host '  Cancelled.' -ForegroundColor Gray
            return New-CfaActionResult -Action 'schedule-install' -Message 'Cancelled' -Kind 'info'
        }
    }

    try {
        $at = [datetime]::Today.Add([TimeSpan]::Parse($plan.Time))
        $trigger = if ($plan.Frequency -eq 'Weekly') {
            New-ScheduledTaskTrigger -Weekly -DaysOfWeek @($plan.DaysOfWeek) -At $at
        }
        else {
            New-ScheduledTaskTrigger -Daily -At $at
        }

        $action = New-ScheduledTaskAction -Execute $plan.Execute -Argument $plan.Arguments -WorkingDirectory $plan.WorkingDir
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries `
            -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
        $task = New-ScheduledTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
            -Description 'CFA Exclusion Manager periodic smart scan and allowlist refresh.'

        Register-ScheduledTask -TaskName $plan.TaskName -InputObject $task -Force -ErrorAction Stop | Out-Null
        Write-Host ''
        Write-Host ("  [REGISTERED] {0}" -f $plan.TaskName) -ForegroundColor Green
        Write-CfaLog -Level 'ADD' -Message "Registered scheduled task '$($plan.TaskName)' ($($plan.Frequency) at $($plan.Time))"
        return New-CfaActionResult -Action 'schedule-install' `
            -Message ("Registered task '{0}'" -f $plan.TaskName) -Kind 'ok'
    }
    catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        Write-CfaLog -Level 'ERROR' -Message "Failed to register scheduled task '$($plan.TaskName)': $($_.Exception.Message)"
        return New-CfaActionResult -Action 'schedule-install' -Failed 1 `
            -Message ("Schedule install failed: {0}" -f $_.Exception.Message) -Kind 'err'
    }
}

function Invoke-CfaScheduleRemove {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [switch]$DryRun,
        [switch]$Yes,
        [string]$TaskName = '',
        [switch]$Interactive
    )

    Write-CfaActionBanner -Title 'Remove Auto-Allow Schedule' -Subtitle 'Windows Task Scheduler'

    if (-not (Get-Command Unregister-ScheduledTask -ErrorAction SilentlyContinue)) {
        Write-Host '  [ERROR] The ScheduledTasks module is unavailable on this system.' -ForegroundColor Red
        return New-CfaActionResult -Action 'schedule-remove' -Message 'ScheduledTasks module unavailable' -Kind 'err'
    }

    $taskName = Get-CfaScheduledTaskName -Config $Config -Override $TaskName
    if ($Interactive -and [string]::IsNullOrWhiteSpace($TaskName) -and [string]::IsNullOrWhiteSpace($Config.ScheduleTaskName)) {
        $answer = (Read-Host ("  Task name [{0}]" -f $taskName)).Trim()
        if (-not [string]::IsNullOrWhiteSpace($answer)) { $taskName = $answer }
    }

    $task = $null
    try {
        $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    }
    catch {
        $task = $null
    }

    if (-not $task) {
        Write-Host ("  No scheduled task named '{0}' is registered." -f $taskName) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'schedule-remove' -Message 'Scheduled task not found' -Kind 'info'
    }

    Write-Host ("  Task name : {0}" -f $taskName) -ForegroundColor White
    Write-Host ("  State     : {0}" -f $task.State) -ForegroundColor Gray

    if ($DryRun) {
        Write-Host ''
        Write-Host ("  [DRY-RUN] Would remove scheduled task '{0}'." -f $taskName) -ForegroundColor Yellow
        return New-CfaActionResult -Action 'schedule-remove' -DryRun $true `
            -Message ("Would remove task '{0}'" -f $taskName) -Kind 'warn'
    }

    if (-not $Yes) {
        $confirm = (Read-Host ("  Remove scheduled task '{0}'? [y/N]" -f $taskName)).Trim()
        if ($confirm -notmatch '^[yY](es)?$') {
            Write-Host '  Cancelled.' -ForegroundColor Gray
            return New-CfaActionResult -Action 'schedule-remove' -Message 'Cancelled' -Kind 'info'
        }
    }

    try {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
        Write-Host ("  [REMOVED] {0}" -f $taskName) -ForegroundColor Green
        Write-CfaLog -Level 'REMOVE' -Message "Removed scheduled task '$taskName'"
        return New-CfaActionResult -Action 'schedule-remove' -Removed 1 `
            -Message ("Removed task '{0}'" -f $taskName) -Kind 'ok'
    }
    catch {
        Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
        Write-CfaLog -Level 'ERROR' -Message "Failed to remove scheduled task '$taskName': $($_.Exception.Message)"
        return New-CfaActionResult -Action 'schedule-remove' -Failed 1 `
            -Message ("Schedule remove failed: {0}" -f $_.Exception.Message) -Kind 'err'
    }
}

function Show-CfaScheduleStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$BaseDir,
        [string]$TaskName = '',
        [string]$Frequency = '',
        [string]$Time = '',
        [string[]]$DaysOfWeek = @()
    )

    Write-CfaActionBanner -Title 'Auto-Allow Schedule Status' -Subtitle 'Windows Task Scheduler'

    $plan = Get-CfaSchedulePlan -Config $Config -BaseDir $BaseDir -TaskName $TaskName -Frequency $Frequency `
        -Time $Time -DaysOfWeek $DaysOfWeek
    $dayText = if ($plan.Frequency -eq 'Weekly') { $plan.DaysOfWeek -join ', ' } else { 'every day' }
    $unset = @($plan.Sources.Keys | Where-Object { $plan.Sources[$_] -eq 'default' } | Sort-Object)
    $unsetText = if ($unset.Count -gt 0) { $unset -join ', ' } else { 'none' }

    Write-Host ("  Task name   : {0}" -f $plan.TaskName) -ForegroundColor White
    Write-Host ("  Configured  : {0} at {1} ({2})" -f $plan.Frequency, $plan.Time, $dayText) -ForegroundColor Gray
    Write-Host ("  Unset keys  : {0} (using fallback defaults)" -f $unsetText) -ForegroundColor DarkGray

    if (-not (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        Write-Host '  [ERROR] The ScheduledTasks module is unavailable on this system.' -ForegroundColor Red
        return New-CfaActionResult -Action 'schedule-status' -Message 'ScheduledTasks module unavailable' -Kind 'err'
    }

    $task = $null
    try {
        $task = Get-ScheduledTask -TaskName $plan.TaskName -ErrorAction SilentlyContinue
    }
    catch {
        $task = $null
    }

    if (-not $task) {
        Write-Host ("  Registered  : no (task '{0}' not found)" -f $plan.TaskName) -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  Run schedule-install to create it.' -ForegroundColor DarkGray
        return New-CfaActionResult -Action 'schedule-status' `
            -Message ("Task '{0}' is not registered" -f $plan.TaskName) -Kind 'warn'
    }

    Write-Host ("  Task name   : {0}" -f $plan.TaskName) -ForegroundColor White
    Write-Host ("  State       : {0}" -f $task.State) -ForegroundColor Gray

    try {
        $info = Get-ScheduledTaskInfo -TaskName $plan.TaskName -ErrorAction Stop
        $lastRun = if ($info.LastRunTime -and $info.LastRunTime.Year -gt 1900) {
            $info.LastRunTime.ToString('yyyy-MM-dd HH:mm:ss')
        }
        else {
            'never'
        }
        $nextRun = if ($info.NextRunTime -and $info.NextRunTime.Year -gt 1900) {
            $info.NextRunTime.ToString('yyyy-MM-dd HH:mm:ss')
        }
        else {
            'not scheduled'
        }
        $codeText = switch ([int]$info.LastTaskResult) {
            0      { 'success' }
            267009 { 'running' }
            267011 { 'never run' }
            default { "0x{0:X}" -f $info.LastTaskResult }
        }
        Write-Host ("  Last run    : {0}" -f $lastRun) -ForegroundColor Gray
        Write-Host ("  Last result : {0}" -f $codeText) -ForegroundColor Gray
        Write-Host ("  Next run    : {0}" -f $nextRun) -ForegroundColor Gray
    }
    catch {
        Write-Host ("  Task info   : unavailable ({0})" -f $_.Exception.Message) -ForegroundColor Yellow
    }

    return New-CfaActionResult -Action 'schedule-status' `
        -Message ("Task '{0}' is {1}" -f $plan.TaskName, $task.State) -Kind 'ok'
}
