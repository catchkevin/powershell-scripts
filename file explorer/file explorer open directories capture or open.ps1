# ==============================================================================
# SCRIPT: file explorer open directories capture or open.ps1
# ------------------------------------------------------------------------------
# Exports the folder paths of all currently open File Explorer windows to a
# CSV and TXT file, and can re-open a previously exported list — each folder
# opened as its own File Explorer window.
#
# Run modes:
#   Interactive (default)  - full menu-driven Export / Open experience
#   Scheduled Task         - pass -RunMode Export or -RunMode Open along
#                            with -ExportPath (and optionally -TimeZoneMode
#                            / -FileName) to run unattended, e.g. from
#                            Windows Task Scheduler. See the bottom of this
#                            script for the dispatch logic.
# ==============================================================================

param(
    [ValidateSet('Menu', 'Export', 'Open')]
    [string]$RunMode = 'Menu',

    [string]$ExportPath,

    [ValidateSet('Local', 'UTC')]
    [string]$TimeZoneMode = 'Local',

    [string]$FileName
)

# 1. SET CONTEXT AND VERSION
$VariableContext = "EXPLORER_WINDOW_EXPORT_REOPEN"
$Version         = "V4"
$LastUpdated     = "2026-07-03 00:00:00" # Format: YYYY-MM-DD HH:MM:SS
$ScriptName      = $MyInvocation.MyCommand.Name

# --- DESIGN: CONTEXT HEADER ---
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " SCRIPT:  $ScriptName" -ForegroundColor Cyan
Write-Host " CONTEXT: $VariableContext" -ForegroundColor Cyan
Write-Host " VERSION: $Version" -ForegroundColor Cyan
Write-Host " UPDATED: $LastUpdated" -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

if ($RunMode -eq 'Menu') {

    # --- DESIGN: PURPOSE AND PROMPTS HEADER ---
    Write-Host " Script Purpose:" -ForegroundColor Yellow
    Write-Host " Exports the folder paths of every open File Explorer window to"
    Write-Host " both a CSV and TXT file, and can re-open a saved list later —"
    Write-Host " each folder opened as its own File Explorer window."
    Write-Host ""
    Write-Host " Input/Steps Required:" -ForegroundColor Yellow
    Write-Host " 1. Choose [E]xport to save currently open Explorer windows."
    Write-Host " 2. Choose [O]pen to re-open a previously saved export file."
    Write-Host " 3. Both actions prompt for a location to save/read the export files."
    Write-Host "****************************************************" -ForegroundColor White

    # --- INTERACTION: RUN OR EXIT (Wait for Enter) ---
    Write-Host "`nDo you want to run this script?" -ForegroundColor White

    $runChoice = ""
    while ($runChoice -notin @('y', 'e')) {
        $runChoice = (Read-Host " [Y]es | [E]xit").ToLower()
        if ($runChoice -notin @('y', 'e')) {
            Write-Host " Invalid selection. Please enter Y or E." -ForegroundColor Red
        }
    }

    if ($runChoice -eq 'e') {
        Write-Host "`nExiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
        exit
    }

    # --- INTERACTION: CLEAR TERMINAL BEFORE CONTINUING ---
    Write-Host "`nDo you want to clear the terminal before continuing?" -ForegroundColor White

    $clearChoice = ""
    while ($clearChoice -notin @('y', 'n')) {
        $clearChoice = (Read-Host " [Y]es | [N]o").ToLower()
        if ($clearChoice -notin @('y', 'n')) {
            Write-Host " Invalid selection. Please enter Y or N." -ForegroundColor Red
        }
    }

    if ($clearChoice -eq 'y') {
        Clear-Host
    }

    Write-Host "Proceeding..." -ForegroundColor Gray
}

# ==============================================================================
# CONFIGURATION
# AI: Update $Path_1 / $Path_2 to match the target environment. [C]ustom is
# always available at runtime as a third option.
# ==============================================================================
$Path_1 = "$env:USERPROFILE\OneDrive\Documents\projects\exports"        # e.g. Personal
$Path_2 = "$env:USERPROFILE\OneDrive\Documents\dev_and_scripts\exports" # e.g. Work
$DefaultBaseName = "explorer_export"

# --- Window-open pacing (milliseconds) ---
# AI: Small pause between launching each Explorer window so Windows doesn't
# choke if many are opened at once. Raise this if windows open sluggishly
# or out of order on slower machines.
$WindowOpenDelayMs = 400

# ==============================================================================
# START MAIN SCRIPT LOGIC
# ==============================================================================
Write-Host "`n--- Execution Started ---" -ForegroundColor Green

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================

function Select-TargetDirectory {
    # Reused by both the Export flow (where to save) and the Open flow
    # (where to read from) — same [1] | [2] | [C]ustom pattern.
    param(
        [Parameter(Mandatory)]
        [string]$PurposeLabel
    )

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " $PurposeLabel Location:" -ForegroundColor Yellow
    Write-Host "  [1] Personal : $Path_1" -ForegroundColor White
    Write-Host "  [2] Work     : $Path_2" -ForegroundColor White
    Write-Host "  [C] Custom   : Provide a path for this run" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $targetDir   = $null
    $validChoice = $false
    while (-not $validChoice) {
        $choice = (Read-Host " Selection [1] | [2] | [C]ustom").Trim().ToLower()
        switch ($choice) {
            '1' { $targetDir = $Path_1; $validChoice = $true }
            '2' { $targetDir = $Path_2; $validChoice = $true }
            'c' {
                $customPath = (Read-Host " >> Provide $PurposeLabel Path").Trim()
                if (-not [string]::IsNullOrWhiteSpace($customPath)) {
                    $targetDir   = $customPath
                    $validChoice = $true
                } else {
                    Write-Host " Invalid path. Please try again." -ForegroundColor Yellow
                }
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
    return $targetDir
}

function Show-ScriptSummary {
    # Adapted from the Summary Report Template — parametrized so it can be
    # reused for both the Export discovery pass and the Open results pass.
    param(
        [string]$Title       = "PROCESSING SUMMARY",
        [array]$SuccessList  = @(),
        [array]$SkippedList  = @(),
        [array]$ErrorList    = @(),
        [array]$DefaultList  = @(),
        [string]$LabelSuccess = "Success",
        [string]$LabelSkipped = "Skipped",
        [string]$LabelMissed  = "Missed",
        [string]$LabelError   = "Failed"
    )

    Write-Host "`n--- $Title ---" -ForegroundColor Blue
    Write-Host " Script:            $ScriptName" -ForegroundColor Cyan
    Write-Host "Total Expected:     $($DefaultList.Count)" -ForegroundColor White
    Write-Host "Total $($LabelSuccess):     $($SuccessList.Count)" -ForegroundColor Green
    Write-Host "Total $($LabelSkipped):     $($SkippedList.Count)" -ForegroundColor Yellow
    Write-Host "Total $($LabelError):       $($ErrorList.Count)" -ForegroundColor Red

    if ($SuccessList.Count -gt 0) {
        foreach ($item in $SuccessList) { Write-Host " [+] $($LabelSuccess): $item" -ForegroundColor Green }
    }
    if ($SkippedList.Count -gt 0) {
        foreach ($item in $SkippedList) { Write-Host " [!] $($LabelSkipped): $item" -ForegroundColor Yellow }
    }
    if ($ErrorList.Count -gt 0) {
        foreach ($item in $ErrorList) { Write-Host " [E] $($LabelError): $item" -ForegroundColor Red }
    }

    $allProcessed = $SuccessList + $SkippedList + $ErrorList
    $missedItems  = $DefaultList | Where-Object { $_ -notin $allProcessed }

    if ($missedItems.Count -gt 0) {
        Write-Host "Total $($LabelMissed):      $($missedItems.Count)" -ForegroundColor Red
        foreach ($m in $missedItems) { Write-Host " [X] $($LabelMissed): $m" -ForegroundColor Red }
    } else {
        Write-Host "Total $($LabelMissed):      0" -ForegroundColor Gray
    }

    $StatusColor = if ($missedItems.Count -gt 0 -or $ErrorList.Count -gt 0) { "Red" } else { "Blue" }
    Write-Host "--------------------------" -ForegroundColor $StatusColor
    Write-Host "Done.`n" -ForegroundColor $StatusColor
}

function Resolve-NumberSelection {
    # Parses selections like: "1,2,4,7,8"  |  "1-5"  |  "1-4,6,8"  |  "9" (All)
    # Returns $null on any invalid token so the caller can re-prompt.
    param(
        [Parameter(Mandatory)][string]$InputString,
        [Parameter(Mandatory)][int]$MaxNumber,
        [Parameter(Mandatory)][int]$AllNumber
    )

    $InputString = $InputString.Trim()
    if ([string]::IsNullOrWhiteSpace($InputString)) { return $null }

    if ($InputString -eq "$AllNumber") {
        return @(1..$MaxNumber)
    }

    $selected = New-Object System.Collections.Generic.List[int]
    $tokens   = $InputString -split ','

    foreach ($token in $tokens) {
        $t = $token.Trim()
        if ($t -eq '') { continue }

        if ($t -match '^\d+$') {
            $num = [int]$t
            if ($num -eq $AllNumber) { return @(1..$MaxNumber) }
            if ($num -ge 1 -and $num -le $MaxNumber) {
                $selected.Add($num)
            } else {
                return $null
            }
        }
        elseif ($t -match '^(\d+)-(\d+)$') {
            $start = [int]$Matches[1]
            $end   = [int]$Matches[2]
            if ($start -gt $end) { $tmp = $start; $start = $end; $end = $tmp }
            if ($start -lt 1 -or $end -gt $MaxNumber) { return $null }
            foreach ($n in $start..$end) { $selected.Add($n) }
        }
        else {
            return $null
        }
    }

    if ($selected.Count -eq 0) { return $null }
    return ($selected | Sort-Object -Unique)
}

function Get-OpenExplorerPaths {
    # Enumerates every open File Explorer window via the Shell.Application
    # COM object and returns the folder path each one is pointed at.
    [CmdletBinding()]
    param()

    $results = @()
    try {
        $shellApp = New-Object -ComObject Shell.Application
        $windows  = $shellApp.Windows()

        foreach ($win in $windows) {
            try {
                if ($null -eq $win) { continue }
                $procName = [System.IO.Path]::GetFileNameWithoutExtension($win.FullName)
                if ($procName -ieq 'explorer') {
                    $folderPath = $null
                    try {
                        $folderPath = $win.Document.Folder.Self.Path
                    } catch {
                        if ($win.LocationURL) {
                            try {
                                $folderPath = [System.Uri]::UnescapeDataString(([uri]$win.LocationURL).LocalPath)
                            } catch { $folderPath = $null }
                        }
                    }
                    if (-not [string]::IsNullOrWhiteSpace($folderPath) -and (Test-Path -LiteralPath $folderPath)) {
                        $results += [PSCustomObject]@{ Path = $folderPath }
                    }
                }
            } catch {
                continue
            }
        }
    } catch {
        Write-Host " [!] Error accessing open Explorer windows: $($_.Exception.Message)" -ForegroundColor Red
    }

    # De-duplicate while preserving discovery order
    $seen   = @{}
    $unique = @()
    foreach ($item in $results) {
        if (-not $seen.ContainsKey($item.Path)) {
            $seen[$item.Path] = $true
            $unique += $item
        }
    }
    return $unique
}

function Open-ExplorerPaths {
    # Opens each selected path as its own File Explorer window. Simpler and
    # far more reliable than driving tabs via SendKeys, which is timing-
    # dependent and can race ahead of the UI (landing on "Home" instead of
    # the target path). Each window opens independently and in parallel.
    param(
        [Parameter(Mandatory)][array]$Paths,
        [Parameter(Mandatory)][ref]$SuccessList,
        [Parameter(Mandatory)][ref]$ErrorList
    )

    foreach ($path in $Paths) {
        if (Test-Path -LiteralPath $path) {
            try {
                Start-Process explorer.exe -ArgumentList "`"$path`""
                $SuccessList.Value += $path
            } catch {
                Write-Host " [!] Failed to open: $path" -ForegroundColor Red
                $ErrorList.Value += $path
            }
            Start-Sleep -Milliseconds $WindowOpenDelayMs
        } else {
            Write-Host " [!] Path not found, skipping: $path" -ForegroundColor Yellow
            $ErrorList.Value += $path
        }
    }
}

# ==============================================================================
# UNATTENDED (SCHEDULED TASK) FUNCTIONS
# ==============================================================================

function Invoke-UnattendedExport {
    # Non-interactive version of the Export flow. Skips every prompt and
    # writes CSV + TXT straight to $ExportPath using the given timezone and
    # filename. Intended for Windows Task Scheduler.
    param(
        [Parameter(Mandatory)][string]$ExportPath,
        [ValidateSet('Local', 'UTC')][string]$TimeZoneMode = 'Local',
        [string]$FileNameOverride
    )

    $openPaths   = Get-OpenExplorerPaths
    $DefaultList = @($openPaths | ForEach-Object { $_.Path })

    if ($DefaultList.Count -eq 0) {
        Write-Host " No open File Explorer windows were found. Nothing to export." -ForegroundColor Yellow
        return
    }

    if (-not (Test-Path $ExportPath)) {
        New-Item -ItemType Directory -Path $ExportPath -Force | Out-Null
    }

    if ($TimeZoneMode -eq 'UTC') {
        $tzAbbrev      = 'utc'
        $dateTimeStamp = [DateTime]::UtcNow.ToString('yyyyMMdd_HHmmss').ToLower()
    } else {
        $tzInfo   = [System.TimeZoneInfo]::Local
        $tzAbbrev = switch -Regex ($tzInfo.Id) {
            'Pacific'  { 'pt' }
            'Mountain' { 'mt' }
            'Central'  { 'ct' }
            'Eastern'  { 'et' }
            default    {
                ($tzInfo.StandardName -replace '[^A-Z]', '').Substring(
                    0, [Math]::Min(4, ($tzInfo.StandardName -replace '[^A-Z]', '').Length)
                ).ToLower()
            }
        }
        $dateTimeStamp = (Get-Date).ToString('yyyyMMdd_HHmmss').ToLower()
    }

    $baseName     = if ([string]::IsNullOrWhiteSpace($FileNameOverride)) { $DefaultBaseName } else { $FileNameOverride }
    $fileName     = "${dateTimeStamp}_${baseName}_${tzAbbrev}".ToLower()
    $fullPathBase = Join-Path $ExportPath $fileName

    try {
        $exportObjects = $DefaultList | ForEach-Object { [PSCustomObject]@{ Path = $_ } }

        $csvPath = ("$fullPathBase.csv").ToLower()
        $exportObjects | Export-Csv -Path $csvPath -NoTypeInformation
        Write-Host " [+] Exported CSV  : $csvPath" -ForegroundColor Green

        $txtPath = ("$fullPathBase.txt").ToLower()
        $DefaultList | Out-File -FilePath $txtPath
        Write-Host " [+] Exported TXT  : $txtPath" -ForegroundColor Green
    } catch {
        Write-Host " [!] Error during unattended export: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Invoke-UnattendedOpen {
    # Non-interactive version of the Open flow. Opens EVERY path found in
    # the most recent export file in $ExportPath. Useful with an "At log on"
    # scheduled task trigger to auto-restore windows after a restart.
    param(
        [Parameter(Mandatory)][string]$ExportPath
    )

    if (-not (Test-Path $ExportPath)) {
        Write-Host " Error: Path not found: $ExportPath" -ForegroundColor Red
        return
    }

    $fileList = Get-ChildItem -Path $ExportPath -File | Where-Object { $_.Extension -in '.csv', '.txt' }
    $fileList = @($fileList | Sort-Object Name -Descending)

    if (-not $fileList -or $fileList.Count -eq 0) {
        Write-Host " No export files (.csv / .txt) found in: $ExportPath" -ForegroundColor Yellow
        return
    }

    # Prefer the newest CSV; fall back to the newest TXT
    $selectedFile = $fileList | Where-Object { $_.Extension -eq '.csv' } | Select-Object -First 1
    if (-not $selectedFile) { $selectedFile = $fileList[0] }

    $pathList = @()
    try {
        switch ($selectedFile.Extension.ToLower()) {
            '.csv' {
                $rows     = Import-Csv -Path $selectedFile.FullName
                $pathList = @($rows | ForEach-Object { $_.Path } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            '.txt' {
                $pathList = @(Get-Content -Path $selectedFile.FullName |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    ForEach-Object { $_.Trim() })
            }
        }
    } catch {
        Write-Host " [!] Error parsing file: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    if (-not $pathList -or $pathList.Count -eq 0) {
        Write-Host " [!] No folder paths found in file: $($selectedFile.Name)" -ForegroundColor Yellow
        return
    }

    $SuccessList = @()
    $ErrorList   = @()
    Open-ExplorerPaths -Paths $pathList -SuccessList ([ref]$SuccessList) -ErrorList ([ref]$ErrorList)

    Write-Host " [+] Opened $($SuccessList.Count) of $($pathList.Count) locations from: $($selectedFile.Name)" -ForegroundColor Green
}

# ==============================================================================
# EXPORT FLOW
# ==============================================================================

function Invoke-ExportExplorerList {

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Export Explorer List" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White

    $openPaths   = Get-OpenExplorerPaths
    $DefaultList = @($openPaths | ForEach-Object { $_.Path })
    $SuccessList = @($DefaultList)
    $SkippedList = @()
    $ErrorList   = @()

    Show-ScriptSummary -Title "OPEN EXPLORER WINDOWS FOUND" `
        -SuccessList $SuccessList -SkippedList $SkippedList -ErrorList $ErrorList -DefaultList $DefaultList `
        -LabelSuccess "Found" -LabelSkipped "Skipped" -LabelMissed "Missed" -LabelError "Failed"

    if ($DefaultList.Count -eq 0) {
        Write-Host " No open File Explorer windows were found. Nothing to export." -ForegroundColor Yellow
        return
    }

    # --- 1. Export Location ---
    $exportDir = Select-TargetDirectory -PurposeLabel "Export"

    if (-not (Test-Path $exportDir)) {
        New-Item -ItemType Directory -Path $exportDir -Force | Out-Null
        Write-Host " [+] Created export directory: $exportDir" -ForegroundColor Gray
    }

    # --- 2. Timestamp / Timezone (resolved first so the filename can be previewed) ---
    $validTimeZone = $false
    $useUtc        = $false
    $tzAbbrev      = $null
    while (-not $validTimeZone) {
        $tzInput = (Read-Host " Timestamp: [U]TC | [L]ocal System Time").Trim().ToLower()
        switch ($tzInput) {
            'u' { $useUtc = $true;  $validTimeZone = $true }
            'l' { $useUtc = $false; $validTimeZone = $true }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    if ($useUtc) {
        $tzAbbrev      = 'utc'
        $dateTimeStamp = [DateTime]::UtcNow.ToString('yyyyMMdd_HHmmss').ToLower()
    } else {
        $localTime = Get-Date
        $tzInfo    = [System.TimeZoneInfo]::Local
        $tzAbbrev  = switch -Regex ($tzInfo.Id) {
            'Pacific'  { 'pt' }
            'Mountain' { 'mt' }
            'Central'  { 'ct' }
            'Eastern'  { 'et' }
            default    {
                ($tzInfo.StandardName -replace '[^A-Z]', '').Substring(
                    0, [Math]::Min(4, ($tzInfo.StandardName -replace '[^A-Z]', '').Length)
                ).ToLower()
            }
        }
        $dateTimeStamp = $localTime.ToString('yyyyMMdd_HHmmss').ToLower()
    }

    # --- 3. Naming (format is always CSV + TXT together — no format prompt needed) ---
    $defaultFilePreview = "${dateTimeStamp}_${DefaultBaseName}_${tzAbbrev}".ToLower()

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Proposed Default File Name:" -ForegroundColor Yellow
    Write-Host "  $defaultFilePreview.csv" -ForegroundColor Cyan
    Write-Host "  $defaultFilePreview.txt" -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White

    $validNameChoice = $false
    $baseName        = $DefaultBaseName
    while (-not $validNameChoice) {
        $nameToggle = (Read-Host " File Name: [D]efault | [C]ustom").Trim().ToLower()
        switch ($nameToggle) {
            'd' { $baseName = $DefaultBaseName; $validNameChoice = $true }
            'c' {
                $customName = (Read-Host " >> Enter File Name").Trim().ToLower()
                if (-not [string]::IsNullOrWhiteSpace($customName)) {
                    $baseName        = $customName
                    $validNameChoice = $true
                } else {
                    Write-Host " Invalid name. Please try again." -ForegroundColor Yellow
                }
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    $fileName     = "${dateTimeStamp}_${baseName}_${tzAbbrev}".ToLower()
    $fullPathBase = Join-Path $exportDir $fileName

    # --- 4. Final Confirmation ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " PROPOSED EXPORT:" -ForegroundColor Yellow
    Write-Host "  Script    : $ScriptName" -ForegroundColor White
    Write-Host "  Path      : $exportDir" -ForegroundColor White
    Write-Host "  Files     : $fileName.csv / $fileName.txt" -ForegroundColor White
    Write-Host "  Format    : CSV and TXT (both always created)" -ForegroundColor White
    Write-Host "  Timestamp : $(if ($useUtc) { 'UTC' } else { "Local ($tzAbbrev)" })" -ForegroundColor White
    Write-Host "  Locations : $($DefaultList.Count)" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $validConfirm = $false
    $doExport     = $true
    while (-not $validConfirm) {
        $confirm = (Read-Host " Confirm: [C]ontinue | [E]xit").Trim().ToLower()
        switch ($confirm) {
            'c' { $validConfirm = $true }
            'e' {
                Write-Host "`n Export cancelled. No file was written." -ForegroundColor Yellow
                $doExport     = $false
                $validConfirm = $true
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    if ($doExport) {
        try {
            $exportObjects = $DefaultList | ForEach-Object { [PSCustomObject]@{ Path = $_ } }

            $csvPath = ("$fullPathBase.csv").ToLower()
            $exportObjects | Export-Csv -Path $csvPath -NoTypeInformation
            Write-Host " [+] Exported CSV  : $csvPath" -ForegroundColor Green

            $txtPath = ("$fullPathBase.txt").ToLower()
            $DefaultList | Out-File -FilePath $txtPath
            Write-Host " [+] Exported TXT  : $txtPath" -ForegroundColor Green
        } catch {
            Write-Host " [!] Error during export: $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    # --- 5. Mandatory Terminal Display (always runs regardless of export choice) ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " TERMINAL RESULTS DISPLAY" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White
    ($DefaultList | ForEach-Object { [PSCustomObject]@{ Path = $_ } }) | Format-Table -AutoSize
    Write-Host "****************************************************" -ForegroundColor White
    Write-Host " End of Results" -ForegroundColor Yellow
    Write-Host "****************************************************`n" -ForegroundColor White
}

# ==============================================================================
# OPEN FLOW
# ==============================================================================

function Invoke-OpenExplorerList {

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Open Explorer List" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White

    # --- 1. Export Location (where the export files were saved) ---
    $importDir = Select-TargetDirectory -PurposeLabel "Export"

    if (-not (Test-Path $importDir)) {
        Write-Host " Error: Path not found: $importDir" -ForegroundColor Red
        return
    }

    # --- 2. List export files, alpha/numeric descending ---
    $fileList = Get-ChildItem -Path $importDir -File | Where-Object { $_.Extension -in '.csv', '.txt' }
    $fileList = @($fileList | Sort-Object Name -Descending)

    if (-not $fileList -or $fileList.Count -eq 0) {
        Write-Host " No export files (.csv / .txt) found in: $importDir" -ForegroundColor Yellow
        return
    }

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Available Export Files (Alpha/Numeric Descending):" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White
    for ($i = 0; $i -lt $fileList.Count; $i++) {
        Write-Host ("  [{0}] {1}" -f ($i + 1), $fileList[$i].Name) -ForegroundColor White
    }
    Write-Host "****************************************************" -ForegroundColor White

    $selectedFile    = $null
    $validFileChoice = $false
    while (-not $validFileChoice) {
        $fileSelection = (Read-Host " Enter file number [1-$($fileList.Count)] | [E]xit").Trim().ToLower()

        if ($fileSelection -eq 'e') {
            Write-Host " Returning to main menu." -ForegroundColor Gray
            return
        }

        $selectedIndex = 0
        if ([int]::TryParse($fileSelection, [ref]$selectedIndex)) {
            if ($selectedIndex -ge 1 -and $selectedIndex -le $fileList.Count) {
                $selectedFile    = $fileList[$selectedIndex - 1]
                $validFileChoice = $true
            } else {
                Write-Host " Invalid selection. Please enter a number between 1 and $($fileList.Count)." -ForegroundColor Yellow
            }
        } else {
            Write-Host " Invalid entry. Please enter a number or [E]xit." -ForegroundColor Yellow
        }
    }

    # --- 3. Parse the selected file into a path list ---
    $pathList = @()
    try {
        switch ($selectedFile.Extension.ToLower()) {
            '.csv' {
                $rows     = Import-Csv -Path $selectedFile.FullName
                $pathList = @($rows | ForEach-Object { $_.Path } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            '.txt' {
                $pathList = @(Get-Content -Path $selectedFile.FullName |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    ForEach-Object { $_.Trim() })
            }
        }
    } catch {
        Write-Host " [!] Error parsing file: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    if (-not $pathList -or $pathList.Count -eq 0) {
        Write-Host " [!] No folder paths found in file: $($selectedFile.Name)" -ForegroundColor Yellow
        return
    }

    # --- 4. Display paths with numbers + an "All" option ---
    $allNumber = $pathList.Count + 1

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Folder Locations in $($selectedFile.Name):" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White
    for ($i = 0; $i -lt $pathList.Count; $i++) {
        Write-Host ("  [{0}] {1}" -f ($i + 1), $pathList[$i]) -ForegroundColor White
    }
    Write-Host ("  [{0}] All" -f $allNumber) -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    # --- 5. Selection prompt: single, comma list, range, or All number ---
    $chosenIndexes = $null
    $validPick     = $false
    while (-not $validPick) {
        $pickInput = (Read-Host " Select locations to open (e.g. 1,3,5 | 1-5 | 1-4,6,8 | $allNumber for All) | [E]xit").Trim()

        if ($pickInput.ToLower() -eq 'e') {
            Write-Host " Returning to main menu." -ForegroundColor Gray
            return
        }

        $chosenIndexes = Resolve-NumberSelection -InputString $pickInput -MaxNumber $pathList.Count -AllNumber $allNumber
        if ($null -eq $chosenIndexes) {
            Write-Host " Invalid entry. Please enter a valid number, list, or range." -ForegroundColor Yellow
        } else {
            $validPick = $true
        }
    }

    $selectedPaths = @($chosenIndexes | ForEach-Object { $pathList[$_ - 1] })

    # --- 6. Confirmation ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " READY TO OPEN:" -ForegroundColor Yellow
    foreach ($p in $selectedPaths) { Write-Host "  - $p" -ForegroundColor White }
    Write-Host "****************************************************" -ForegroundColor White

    $validConfirm = $false
    while (-not $validConfirm) {
        $confirm = (Read-Host " Confirm: [C]ontinue | [E]xit").Trim().ToLower()
        switch ($confirm) {
            'c' { $validConfirm = $true }
            'e' {
                Write-Host " Open cancelled. No windows were opened." -ForegroundColor Yellow
                return
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    # --- 7. Open each selected location as its own Explorer window ---
    $DefaultList = @($selectedPaths)
    $SuccessList = @()
    $SkippedList = @()
    $ErrorList   = @()

    Open-ExplorerPaths -Paths $selectedPaths -SuccessList ([ref]$SuccessList) -ErrorList ([ref]$ErrorList)

    Show-ScriptSummary -Title "OPEN EXPLORER LOCATIONS SUMMARY" `
        -SuccessList $SuccessList -SkippedList $SkippedList -ErrorList $ErrorList -DefaultList $DefaultList `
        -LabelSuccess "Opened" -LabelSkipped "Skipped" -LabelMissed "Missed" -LabelError "Failed"
}

# ==============================================================================
# MAIN MENU LOOP / SCHEDULED TASK ENTRY POINT
# ==============================================================================

if ($RunMode -eq 'Menu') {
    $stayInMenu = $true
    while ($stayInMenu) {
        Write-Host "`n****************************************************" -ForegroundColor White
        $mainInput = (Read-Host " Options: [E]xport Explorer List | [O]pen Explorer List | [Q]uit").Trim().ToLower()

        switch ($mainInput) {
            'e' { Invoke-ExportExplorerList }
            'o' { Invoke-OpenExplorerList }
            'q' {
                Write-Host "`nExiting script. Have a great day!" -ForegroundColor Yellow
                $stayInMenu = $false
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
} else {
    # Scheduled Task path — no prompts, no menu. Requires -ExportPath.
    if ([string]::IsNullOrWhiteSpace($ExportPath)) {
        Write-Host " [!] -RunMode $RunMode requires -ExportPath to be specified." -ForegroundColor Red
        exit 1
    }

    switch ($RunMode) {
        'Export' { Invoke-UnattendedExport -ExportPath $ExportPath -TimeZoneMode $TimeZoneMode -FileNameOverride $FileName }
        'Open'   { Invoke-UnattendedOpen   -ExportPath $ExportPath }
    }
}