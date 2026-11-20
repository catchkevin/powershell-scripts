# ==============================================================================
# SCRIPT: Get-O365UserDirectoryReport.ps1
# Pulls directory/profile properties for users in Microsoft 365 (Entra ID)
# via Microsoft Graph PowerShell, with scope selection, vendor/domain
# include-exclude filters, and screen or screen + file export output.
#
# Requires : PowerShell 5.1+ / 7.x
#            Microsoft.Graph.Users module
# Graph    : User.Read.All (delegated) - admin consent may be required
# ==============================================================================

# 1. SET CONTEXT AND VERSION
$VariableContext = "O365_USER_DIRECTORY_REPORT"
$Version         = "V6"
$LastUpdated     = "2026-10-07 15:53:30.244" # Format: yyyy-MM-dd HH:mm:ss.fff
$ScriptName      = $MyInvocation.MyCommand.Name

# --- DESIGN: CONTEXT HEADER ---
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " SCRIPT:  $ScriptName" -ForegroundColor Cyan
Write-Host " CONTEXT: $VariableContext" -ForegroundColor Cyan
Write-Host " VERSION: $Version" -ForegroundColor Cyan
Write-Host " UPDATED: $LastUpdated" -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

# --- DESIGN: PURPOSE AND PROMPTS HEADER ---
Write-Host " Script Purpose:" -ForegroundColor Yellow
Write-Host " Connects to Microsoft Graph and pulls directory properties for users in"
Write-Host " the Microsoft 365 tenant: names, UPN, SAM account, user type, job title,"
Write-Host " company, department, employee ID/type/hire date, office, manager (name,"
Write-Host " UPN, email), address, email, mail nickname, account enabled, and ADP fields"
Write-Host " (Business Unit #/Name, Acquisition Source, Home Department Name from"
Write-Host " ExtensionAttribute10-13). Supports vendor/domain include-exclude"
Write-Host " filters. Results always display on screen and can also be exported."
Write-Host ""
Write-Host " Input/Steps Required:" -ForegroundColor Yellow
Write-Host " 1. Confirm you want to run the script and whether to clear the terminal."
Write-Host " 2. Select scope: Single User, Multiple Users, All Users, or Input File."
Write-Host " 3. Select account status filter: Enabled Only or All."
Write-Host " 4. Vendor / External Filters: pick numbers to exclude from the list."
Write-Host " 5. Domain Filters: pick numbers to exclude; optional manual domain(s)."
Write-Host " 6. Select output mode: Screen Only, or Export (Screen + File)."
Write-Host " 7. If exporting: select path, timestamp, file name, and format."
Write-Host " 8. Sign in to Microsoft Graph with an account that has User.Read.All."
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

# ==============================================================================
# START MAIN SCRIPT LOGIC BELOW
# ==============================================================================
Write-Host "`n--- Execution Started ---" -ForegroundColor Green

# ==============================================================================
# SCRIPT CONFIGURATION
# ==============================================================================
$GraphScopes     = @('User.Read.All')
$GraphProperties = @(
    'id', 'displayName', 'givenName', 'surname', 'userPrincipalName', 'userType',
    'jobTitle', 'companyName', 'department', 'employeeId', 'employeeType',
    'employeeHireDate', 'officeLocation', 'streetAddress', 'city', 'state',
    'postalCode', 'mail', 'mailNickname', 'accountEnabled',
    'onPremisesSamAccountName', 'onPremisesExtensionAttributes'
)
$ManagerExpand = 'manager($select=displayName,userPrincipalName,mail)'

# --- VENDOR / EXTERNAL AND DOMAIN FILTER RULES ---
# Add, remove, or edit rows here. Rows are numbered automatically per section.
#   Section : 'Vendor' (Vendor / External Filters) or 'Domain' (Domain Filters)
#   Field   : user property the pattern is matched against
#   Pattern : -like wildcard pattern
$FilterRules = @(
    [PSCustomObject]@{ Section = 'Vendor'; Label = "Vendor 'Optimize'";  Field = 'Department';        Pattern = '*Optimize*';              Include = $true }
    [PSCustomObject]@{ Section = 'Vendor'; Label = "Vendor 'Valor'";     Field = 'Department';        Pattern = '*Valor*';                 Include = $true }
    [PSCustomObject]@{ Section = 'Vendor'; Label = "Vendor 'OnQ'";       Field = 'Department';        Pattern = '*OnQ*';                   Include = $true }
    [PSCustomObject]@{ Section = 'Vendor'; Label = "Vendor 'Naico'";     Field = 'Department';        Pattern = '*Naico*';                 Include = $true }
    [PSCustomObject]@{ Section = 'Vendor'; Label = "Vendor 'Gebbs'";     Field = 'Department';        Pattern = '*Gebbs*';                 Include = $true }
    [PSCustomObject]@{ Section = 'Vendor'; Label = "External (#EXT#)";   Field = 'UserPrincipalName'; Pattern = '*#EXT#*';                 Include = $true }
    [PSCustomObject]@{ Section = 'Domain'; Label = "xifin.onmicrosoft";  Field = 'UserPrincipalName'; Pattern = '*xifin.onmicrosoft.com*'; Include = $true }
    [PSCustomObject]@{ Section = 'Domain'; Label = "service.xifin.com";  Field = 'UserPrincipalName'; Pattern = '*service.xifin.com*';     Include = $true }
)

# --- FILTER SELECTION FUNCTION ---
# Lists the rules for a section with numbers, then prompts for the numbers to
# exclude. Shows the result and asks to [C]ontinue or [R]edo. Re-prompts on
# invalid entry.
function Select-FilterExclusions {
    param([string]$Section, [string]$Title)

    $rules = @($FilterRules | Where-Object { $_.Section -eq $Section })
    if ($rules.Count -eq 0) { return }

    $done = $false
    while (-not $done) {
        foreach ($r in $rules) { $r.Include = $true }

        Write-Host "`n****************************************************" -ForegroundColor White
        Write-Host " $Title" -ForegroundColor Yellow
        Write-Host "****************************************************" -ForegroundColor White
        for ($n = 0; $n -lt $rules.Count; $n++) {
            Write-Host ("  [{0}] {1,-20} ({2} like {3})" -f ($n + 1), $rules[$n].Label, $rules[$n].Field, $rules[$n].Pattern) -ForegroundColor White
        }
        Write-Host "****************************************************" -ForegroundColor White

        $validList = $false
        while (-not $validList) {
            $listInput = (Read-Host " Exclude: [N]one (include all) | [#] List numbers to exclude, comma-separated (e.g. 1,3)").Trim().ToLower()
            if ($listInput -eq 'n') { $validList = $true; continue }

            $parts   = @($listInput -split '[,;\s]+' | Where-Object { $_ -ne '' })
            $numbers = @()
            $badPart = $null
            foreach ($p in $parts) {
                $num = 0
                if ([int]::TryParse($p, [ref]$num) -and $num -ge 1 -and $num -le $rules.Count) { $numbers += $num }
                else { $badPart = $p; break }
            }

            if ($parts.Count -eq 0 -or $badPart) {
                Write-Host " Invalid entry$(if ($badPart) { " '$badPart'" }). Enter N, or numbers between 1 and $($rules.Count) separated by commas." -ForegroundColor Yellow
            } else {
                foreach ($num in ($numbers | Select-Object -Unique)) { $rules[$num - 1].Include = $false }
                $validList = $true
            }
        }

        # --- Show result and confirm ---
        Write-Host ""
        for ($n = 0; $n -lt $rules.Count; $n++) {
            if ($rules[$n].Include) { Write-Host ("  [{0}] {1,-20} Included" -f ($n + 1), $rules[$n].Label) -ForegroundColor Gray }
            else                    { Write-Host ("  [{0}] {1,-20} Excluded" -f ($n + 1), $rules[$n].Label) -ForegroundColor Yellow }
        }

        $validConfirm = $false
        while (-not $validConfirm) {
            $confirmInput = (Read-Host " Confirm: [C]ontinue | [R]edo").Trim().ToLower()
            switch ($confirmInput) {
                'c' { $validConfirm = $true; $done = $true }
                'r' { $validConfirm = $true }
                default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
            }
        }
    }
}

# ==============================================================================
# IMPORT PATH CONFIGURATION (Input File scope)
# Update $ImportPath_1 through $ImportPath_N. The last option is always [C]ustom.
# ==============================================================================
$ImportPath_1 = "$env:USERPROFILE\OneDrive\Documents\projects\toolbox\git commit push\scripts"        # Personal
$ImportPath_2 = "$env:USERPROFILE\OneDrive\Documents\dev_and_scripts\toolbox\git commit push\scripts" # Work

# ==============================================================================
# EXPORT PATH CONFIGURATION
# Update $Path_1 through $Path_N to match the target environment.
# The last option is always [C]ustom.
# ==============================================================================
$Path_1 = "$env:USERPROFILE\OneDrive\Documents\projects\exports"        # Personal
$Path_2 = "$env:USERPROFILE\OneDrive\Documents\dev_and_scripts\exports" # Work

# ==============================================================================
# AUDIT SETUP (Summary Report)
# ==============================================================================
$SuccessList = @()  # Users retrieved and included in the report
$SkippedList = @()  # Users excluded by status, vendor, or domain filters
$ErrorList   = @()  # Users not found or that hit an explicit error
$DefaultList = @()  # All users expected (Graph results or targeted list)

$LabelSuccess = "Retrieved"
$LabelSkipped = "Filtered"
$LabelMissed  = "Missed"
$LabelError   = "Error"

$EnabledCount  = 0
$DisabledCount = 0

function Show-ScriptSummary {
    param(
        [string]$Title = "PROCESSING SUMMARY",
        [bool]$ShowSuccessItems = $true  # Set $false for large report-style lists
    )

    Write-Host "`n--- $Title ---" -ForegroundColor Blue
    Write-Host " Script:            $ScriptName" -ForegroundColor Cyan
    Write-Host "Total Expected:     $($DefaultList.Count)" -ForegroundColor White
    Write-Host "Total $($LabelSuccess):     $($SuccessList.Count)" -ForegroundColor Green
    Write-Host "Total $($LabelSkipped):     $($SkippedList.Count)" -ForegroundColor Yellow
    Write-Host "Total $($LabelError):       $($ErrorList.Count)" -ForegroundColor Red

    if ($ShowSuccessItems -and $SuccessList.Count -gt 0) {
        foreach ($item in $SuccessList) { Write-Host " [+] $($LabelSuccess): $item" -ForegroundColor Green }
    }
    if ($SkippedList.Count -gt 0) {
        foreach ($item in $SkippedList) { Write-Host " [!] $($LabelSkipped): $item" -ForegroundColor Yellow }
    }
    if ($ErrorList.Count -gt 0) {
        foreach ($item in $ErrorList) { Write-Host " [E] $($LabelError): $item" -ForegroundColor Red }
    }

    $allProcessed = @($SuccessList + $SkippedList + $ErrorList | ForEach-Object { ($_ -split ' ')[0] })
    $missedItems  = @($DefaultList | Where-Object { $_ -notin $allProcessed })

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

# ==============================================================================
# SCOPE SELECTION: SINGLE | MULTIPLE | ALL | INPUT FILE
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " User Scope" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

$scope          = $null
$TargetUsers    = @()
$validSelection = $false
while (-not $validSelection) {
    $scopeInput = (Read-Host " Scope: [S]ingle User | [M]ultiple Users | [A]ll Users | [I]nput File").Trim().ToLower()
    switch ($scopeInput) {
        's' {
            $validSingle = $false
            while (-not $validSingle) {
                $email = (Read-Host " >> Enter User Email Address or UPN").Trim()
                if (-not [string]::IsNullOrWhiteSpace($email)) {
                    $TargetUsers = @($email)
                    $validSingle = $true
                } else {
                    Write-Host " Invalid entry. Please enter an email address or UPN." -ForegroundColor Yellow
                }
            }
            $scope = 'single'; $validSelection = $true
        }
        'm' {
            $validMulti = $false
            while (-not $validMulti) {
                $emails      = Read-Host " >> Enter User Emails/UPNs (separated by comma or semi-colon)"
                $TargetUsers = @($emails -split '[,;]' | ForEach-Object { $_.Trim() } |
                                 Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                if ($TargetUsers.Count -gt 0) {
                    Write-Host " [+] $($TargetUsers.Count) user(s) entered." -ForegroundColor Green
                    $validMulti = $true
                } else {
                    Write-Host " Invalid entry. Please enter at least one email address or UPN." -ForegroundColor Yellow
                }
            }
            $scope = 'multiple'; $validSelection = $true
        }
        'a' { $scope = 'all'; $validSelection = $true }
        'i' { $scope = 'file'; $validSelection = $true }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

# --- FORK: INPUT FILE (Dynamic Import) ---
if ($scope -eq 'file') {

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " CONTEXT: $VariableContext" -ForegroundColor Cyan
    Write-Host " VERSION: $Version" -ForegroundColor Cyan
    Write-Host " UPDATED: $LastUpdated" -ForegroundColor Cyan
    Write-Host " SCRIPT:  $ScriptName" -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White
    Write-Host " Import File Setup" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White

    # --- 1. DIRECTORY SELECTION ---
    Write-Host "`n Select Import Directory:" -ForegroundColor Yellow
    Write-Host "  [1] Personal : $ImportPath_1" -ForegroundColor White
    Write-Host "  [2] Work     : $ImportPath_2" -ForegroundColor White
    Write-Host "  [C] Custom   : Provide a path for this run" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $importDir      = $null
    $validDirChoice = $false
    while (-not $validDirChoice) {
        $dirChoice = (Read-Host " Selection [1] | [2] | [C]ustom").Trim().ToLower()
        switch ($dirChoice) {
            '1' { $importDir = $ImportPath_1; $validDirChoice = $true }
            '2' { $importDir = $ImportPath_2; $validDirChoice = $true }
            'c' {
                $customPath = (Read-Host " >> Provide Import Directory Path").Trim().Trim('"')
                if (-not [string]::IsNullOrWhiteSpace($customPath)) {
                    $importDir      = $customPath
                    $validDirChoice = $true
                } else {
                    Write-Host " Invalid path. Please try again." -ForegroundColor Yellow
                }
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    if (-not (Test-Path $importDir)) {
        Write-Host " Error: Path not found: $importDir" -ForegroundColor Red
        exit
    }

    # --- 2. FILE TYPE FILTER ---
    $filterType  = $null
    $validFilter = $false
    while (-not $validFilter) {
        $filterInput = (Read-Host " Filter files by type: [C]SV | [T]XT | [J]SON | [A]ll | [E]xit").Trim().ToLower()
        switch ($filterInput) {
            'c' { $filterType = 'csv';  $validFilter = $true }
            't' { $filterType = 'txt';  $validFilter = $true }
            'j' { $filterType = 'json'; $validFilter = $true }
            'a' { $filterType = 'all';  $validFilter = $true }
            'e' {
                Write-Host "`n Exiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
                exit
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    $fileList = switch ($filterType) {
        'csv'  { Get-ChildItem -Path $importDir -File | Where-Object { $_.Extension -eq '.csv' } }
        'txt'  { Get-ChildItem -Path $importDir -File | Where-Object { $_.Extension -eq '.txt' } }
        'json' { Get-ChildItem -Path $importDir -File | Where-Object { $_.Extension -eq '.json' } }
        'all'  { Get-ChildItem -Path $importDir -File | Where-Object { $_.Extension -in '.csv', '.txt', '.json' } }
    }

    $fileList = @($fileList | Sort-Object LastWriteTime -Descending)

    if (-not $fileList -or $fileList.Count -eq 0) {
        Write-Host " No compatible files found in: $importDir" -ForegroundColor Yellow
        exit
    }

    # --- 3. FILE SELECTION ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Available Files (Newest First):" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White
    for ($i = 0; $i -lt $fileList.Count; $i++) {
        $fileDate = $fileList[$i].LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
        Write-Host ("  [{0}] {1,-40} {2}" -f ($i + 1), $fileList[$i].Name, $fileDate) -ForegroundColor White
    }
    Write-Host "****************************************************" -ForegroundColor White

    $selectedFile    = $null
    $validFileChoice = $false
    while (-not $validFileChoice) {
        $fileSelection = (Read-Host " Enter file number [1-$($fileList.Count)] | [E]xit").Trim().ToLower()

        if ($fileSelection -eq 'e') {
            Write-Host "`n Exiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
            exit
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

    # --- 4. DATA PARSING ---
    # CSV/JSON: uses the first column found of Email, UserPrincipalName, UPN, or Mail.
    # TXT     : one email/UPN per line.
    Write-Host "`n Parsing file: $($selectedFile.Name)..." -ForegroundColor Gray

    $RawData = $null
    try {
        $RawData = switch ($selectedFile.Extension.ToLower()) {
            '.csv'  {
                Import-Csv -Path $selectedFile.FullName
            }
            '.txt'  {
                Get-Content -Path $selectedFile.FullName |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    ForEach-Object { [PSCustomObject]@{ UserPrincipalName = $_.Trim() } }
            }
            '.json' {
                Get-Content -Path $selectedFile.FullName -Raw | ConvertFrom-Json
            }
        }
    } catch {
        Write-Host " [!] Error parsing file: $($_.Exception.Message)" -ForegroundColor Red
        exit
    }

    if (-not $RawData) {
        Write-Host " [!] No data found in file: $($selectedFile.Name)" -ForegroundColor Yellow
        exit
    }

    $idColumn = @('Email', 'UserPrincipalName', 'UPN', 'Mail') |
                Where-Object { @($RawData)[0].PSObject.Properties.Name -contains $_ } | Select-Object -First 1
    if (-not $idColumn) {
        Write-Host " [!] File must contain a column named Email, UserPrincipalName, UPN, or Mail." -ForegroundColor Red
        exit
    }

    Write-Host " [+] Parsed $(@($RawData).Count) records from $($selectedFile.Name) (column: $idColumn)" -ForegroundColor Green

    # --- 5. PROCESSING METHOD (ALL VS PICK) ---
    $ItemsToProcess = @()
    $validMethod    = $false
    while (-not $validMethod) {
        $methodInput = (Read-Host " Import Method: [A]ll | [P]ick specific items | [E]xit").Trim().ToLower()
        switch ($methodInput) {
            'a' {
                $ItemsToProcess = @($RawData)
                $validMethod    = $true
            }
            'p' {
                Write-Host " Launching Selection Window..." -ForegroundColor Yellow
                $ItemsToProcess = @($RawData | Out-GridView -Title "Select items to process from $($selectedFile.Name)" -OutputMode Multiple)
                if (-not $ItemsToProcess -or $ItemsToProcess.Count -eq 0) {
                    Write-Host " No items selected. Please try again or select [A]ll." -ForegroundColor Yellow
                } else {
                    $validMethod = $true
                }
            }
            'e' {
                Write-Host "`n Exiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
                exit
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    $TargetUsers = @($ItemsToProcess | ForEach-Object { "$($_.$idColumn)".Trim() } |
                     Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)

    # --- 6. PRE-PROCESS CONFIRMATION ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " IMPORT SUMMARY:" -ForegroundColor Yellow
    Write-Host "  Script        : $ScriptName" -ForegroundColor White
    Write-Host "  Directory     : $importDir" -ForegroundColor White
    Write-Host "  File          : $($selectedFile.Name)" -ForegroundColor White
    Write-Host "  File Type     : $($selectedFile.Extension.ToUpper())" -ForegroundColor White
    Write-Host "  Total Records : $(@($RawData).Count)" -ForegroundColor White
    Write-Host "  To Process    : $($TargetUsers.Count)" -ForegroundColor White
    Write-Host "  Method        : $(if ($methodInput -eq 'p') { 'Pick Specific' } else { 'All' })" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $validConfirm = $false
    while (-not $validConfirm) {
        $confirm = (Read-Host " Confirm: [C]ontinue | [E]xit").Trim().ToLower()
        switch ($confirm) {
            'c' { $validConfirm = $true }
            'e' {
                Write-Host "`n Import cancelled. No action has been taken. Have a great day!" -ForegroundColor Yellow
                exit
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    Write-Host "`n [+] Ready to process $($TargetUsers.Count) items." -ForegroundColor Green
    Write-Host "****************************************************`n" -ForegroundColor White
}

# ==============================================================================
# ACCOUNT STATUS FILTER
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Account Status Filter" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

$FilterEnabledOnly = $false
$validStatus       = $false
while (-not $validStatus) {
    $statusInput = (Read-Host " Filter: [E]nabled Users Only | [A]ll Users").Trim().ToLower()
    switch ($statusInput) {
        'e' { $FilterEnabledOnly = $true;  $validStatus = $true }
        'a' { $FilterEnabledOnly = $false; $validStatus = $true }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

# ==============================================================================
# SECTION 1: VENDOR / EXTERNAL FILTERS
# ==============================================================================
Select-FilterExclusions -Section 'Vendor' -Title 'Vendor / External Filters'

# ==============================================================================
# SECTION 2: DOMAIN FILTERS
# ==============================================================================
Select-FilterExclusions -Section 'Domain' -Title 'Domain Filters'

# --- MANUAL DOMAIN EXCLUSION ---
$ExcludeDomains = @()
$validManual    = $false
while (-not $validManual) {
    $manualInput = (Read-Host " Exclude a manual email domain? [Y]es | [N]o").Trim().ToLower()
    switch ($manualInput) {
        'y' {
            $validDomain = $false
            while (-not $validDomain) {
                $domainInput    = Read-Host " >> Enter domain(s) (e.g. gmail.com; separate multiple with comma)"
                $ExcludeDomains = @($domainInput -split '[,;]' | ForEach-Object { $_.Trim().TrimStart('@').ToLower() } |
                                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                if ($ExcludeDomains.Count -gt 0) { $validDomain = $true }
                else { Write-Host " Invalid entry. Please enter at least one domain." -ForegroundColor Yellow }
            }
            $validManual = $true
        }
        'n' { $validManual = $true }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

# ==============================================================================
# OUTPUT MODE SELECTION: SCREEN ONLY | EXPORT (SCREEN + FILE)
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Output Mode" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

# Terminal display is ALWAYS shown. [E]xport = screen + file.
$showScreen     = $true
$doExport       = $false
$screenView     = $null
$validSelection = $false
while (-not $validSelection) {
    $modeInput = (Read-Host " Options: [S]creen Only | [E]xport (Screen + File)").Trim().ToLower()
    switch ($modeInput) {
        's' { $doExport = $false; $validSelection = $true }
        'e' { $doExport = $true;  $validSelection = $true }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

# --- FORK: Screen display style ---
if ($showScreen) {
    $gridAvailable = [bool](Get-Command Out-GridView -ErrorAction SilentlyContinue)
    $viewPrompt    = if ($gridAvailable) { " Screen Display: [T]able (key columns) | [L]ist (all properties) | [G]rid View" }
                     else                { " Screen Display: [T]able (key columns) | [L]ist (all properties)" }
    $validView = $false
    while (-not $validView) {
        $viewInput = (Read-Host $viewPrompt).Trim().ToLower()
        switch ($viewInput) {
            't' { $screenView = 'table'; $validView = $true }
            'l' { $screenView = 'list';  $validView = $true }
            'g' {
                if ($gridAvailable) { $screenView = 'grid'; $validView = $true }
                else { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
}

# ==============================================================================
# EXPORT SETTINGS (Collected up front so the data pull runs unattended)
# ==============================================================================
if ($doExport) {

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " CONTEXT: $VariableContext" -ForegroundColor Cyan
    Write-Host " VERSION: $Version" -ForegroundColor Cyan
    Write-Host " UPDATED: $LastUpdated" -ForegroundColor Cyan
    Write-Host " SCRIPT:  $ScriptName" -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White
    Write-Host " Export Results" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White

    # --- EXPORT PATH SELECTION ---
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Select Export Location:" -ForegroundColor Yellow
    Write-Host "  [1] Personal : $Path_1" -ForegroundColor White
    Write-Host "  [2] Work     : $Path_2" -ForegroundColor White
    Write-Host "  [C] Custom   : Provide a path for this run" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $exportDir       = $null
    $validPathChoice = $false
    while (-not $validPathChoice) {
        $pathChoice = (Read-Host " Selection [1] | [2] | [C]ustom").Trim().ToLower()
        switch ($pathChoice) {
            '1' { $exportDir = $Path_1; $validPathChoice = $true }
            '2' { $exportDir = $Path_2; $validPathChoice = $true }
            'c' {
                $customPath = (Read-Host " >> Provide Export File Path").Trim().Trim('"')
                if (-not [string]::IsNullOrWhiteSpace($customPath)) {
                    $exportDir       = $customPath
                    $validPathChoice = $true
                } else {
                    Write-Host " Invalid path. Please try again." -ForegroundColor Yellow
                }
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    if (-not (Test-Path $exportDir)) {
        New-Item -ItemType Directory -Path $exportDir -Force | Out-Null
        Write-Host " [+] Created export directory: $exportDir" -ForegroundColor Gray
    }

    # --- TIMESTAMP & TIMEZONE ---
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

    # --- NAMING LOGIC ---
    $defaultBaseName    = "o365_user_directory_report"
    $defaultFilePreview = "${dateTimeStamp}_${defaultBaseName}_${tzAbbrev}".ToLower()

    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Proposed Default File Name:" -ForegroundColor Yellow
    Write-Host "  $defaultFilePreview" -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White

    $validNameChoice = $false
    $baseName        = $defaultBaseName
    while (-not $validNameChoice) {
        $nameToggle = (Read-Host " File Name: [D]efault | [C]ustom").Trim().ToLower()
        switch ($nameToggle) {
            'd' {
                $baseName        = $defaultBaseName
                $validNameChoice = $true
            }
            'c' {
                $customName = (Read-Host " >> Enter File Name").Trim().ToLower() -replace '\s+', '_'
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

    $fileName = "${dateTimeStamp}_${baseName}_${tzAbbrev}".ToLower()

    # --- FORMAT SELECTION ---
    $validFormat = $false
    $exportType  = $null
    while (-not $validFormat) {
        $typeInput = (Read-Host " Export Format: [C]SV | [T]XT | [J]SON | [A]ll").Trim().ToLower()
        switch ($typeInput) {
            'c' { $exportType = 'csv';  $validFormat = $true }
            't' { $exportType = 'txt';  $validFormat = $true }
            'j' { $exportType = 'json'; $validFormat = $true }
            'a' { $exportType = 'all';  $validFormat = $true }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }

    # --- FINAL CONFIRMATION ---
    $fullPathBase = Join-Path $exportDir $fileName
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " PROPOSED EXPORT:" -ForegroundColor Yellow
    Write-Host "  Script    : $ScriptName" -ForegroundColor White
    Write-Host "  Path      : $exportDir" -ForegroundColor White
    Write-Host "  File      : $fileName" -ForegroundColor White
    Write-Host "  Format    : $exportType" -ForegroundColor White
    Write-Host "  Timestamp : $(if ($useUtc) { 'UTC' } else { "Local ($tzAbbrev)" })" -ForegroundColor White
    Write-Host "****************************************************" -ForegroundColor White

    $validConfirm = $false
    while (-not $validConfirm) {
        $confirm = (Read-Host " Confirm: [C]ontinue | [E]xit").Trim().ToLower()
        switch ($confirm) {
            'c' { $validConfirm = $true }
            'e' {
                Write-Host "`n Exiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
                exit
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
}

# ==============================================================================
# MODULE CHECK & MICROSOFT GRAPH CONNECTION
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Connecting to Microsoft Graph..." -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Users)) {
    Write-Host " [!] Microsoft.Graph.Users module is not installed." -ForegroundColor Yellow
    $validInstall = $false
    while (-not $validInstall) {
        $installInput = (Read-Host " Install Microsoft.Graph.Users for the current user? [Y]es | [E]xit").Trim().ToLower()
        switch ($installInput) {
            'y' {
                try {
                    Install-Module Microsoft.Graph.Users -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
                    Write-Host " [+] Microsoft.Graph.Users installed." -ForegroundColor Green
                } catch {
                    Write-Host " [E] Module install failed: $($_.Exception.Message)" -ForegroundColor Red
                    exit
                }
                $validInstall = $true
            }
            'e' {
                Write-Host "`n Exiting script. No action has been taken. Have a great day!" -ForegroundColor Yellow
                exit
            }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
}

try {
    Import-Module Microsoft.Graph.Users -ErrorAction Stop
} catch {
    Write-Host " [E] Failed to import Microsoft.Graph.Users: $($_.Exception.Message)" -ForegroundColor Red
    exit
}

$mgContext     = Get-MgContext
$missingScopes = if ($mgContext) { @($GraphScopes | Where-Object { $_ -notin $mgContext.Scopes }) } else { $GraphScopes }

if (-not $mgContext -or $missingScopes.Count -gt 0) {
    try {
        Connect-MgGraph -Scopes $GraphScopes -NoWelcome -ErrorAction Stop
        $mgContext = Get-MgContext
    } catch {
        Write-Host " [E] Failed to connect to Microsoft Graph: $($_.Exception.Message)" -ForegroundColor Red
        exit
    }
}
Write-Host " [+] Connected as : $($mgContext.Account)" -ForegroundColor Green
Write-Host " [+] Tenant ID    : $($mgContext.TenantId)" -ForegroundColor Green

# ==============================================================================
# DATA PULL
# Each entry: Key (tracking id for summary) + User (Graph object or $null)
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Retrieving users (large tenants may take a few minutes)..." -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

$pulled = New-Object System.Collections.Generic.List[object]

if ($scope -eq 'all') {
    try {
        $mgParams = @{
            All            = $true
            Property       = $GraphProperties
            ExpandProperty = $ManagerExpand
            ErrorAction    = 'Stop'
        }
        if ($FilterEnabledOnly) { $mgParams['Filter'] = 'accountEnabled eq true' }
        $rawUsers = @(Get-MgUser @mgParams)
    } catch {
        Write-Host " [E] Failed to retrieve users: $($_.Exception.Message)" -ForegroundColor Red
        exit
    }
    foreach ($u in $rawUsers) { $pulled.Add([PSCustomObject]@{ Key = $u.UserPrincipalName; User = $u }) }
    $DefaultList = @($rawUsers | ForEach-Object { $_.UserPrincipalName })
} else {
    $DefaultList = @($TargetUsers)
    $i = 0
    foreach ($t in $TargetUsers) {
        $i++
        Write-Progress -Activity "Looking up users" -Status "$i of $($TargetUsers.Count): $t" -PercentComplete (($i / [Math]::Max($TargetUsers.Count, 1)) * 100)
        try {
            $u = Get-MgUser -UserId $t -Property $GraphProperties -ExpandProperty $ManagerExpand -ErrorAction Stop
            $pulled.Add([PSCustomObject]@{ Key = $t; User = $u })
        } catch {
            # Fallback: entry may be a mail address that differs from the UPN
            try {
                $safe = $t.Replace("'", "''")
                $u = Get-MgUser -Filter "mail eq '$safe'" -Property $GraphProperties -ExpandProperty $ManagerExpand -ErrorAction Stop |
                     Select-Object -First 1
                if ($u) { $pulled.Add([PSCustomObject]@{ Key = $t; User = $u }) }
                else    { $ErrorList += "$t - User not found" }
            } catch {
                $ErrorList += "$t - $($_.Exception.Message)"
            }
        }
    }
    Write-Progress -Activity "Looking up users" -Completed
}

# ==============================================================================
# FILTER + BUILD RESULTS
# ==============================================================================
$results = New-Object System.Collections.Generic.List[object]
$total   = $pulled.Count
$counter = 0

foreach ($entry in $pulled) {
    $counter++
    if ($counter % 50 -eq 0 -or $counter -eq $total) {
        Write-Progress -Activity "Processing users" -Status "$counter of $total" -PercentComplete (($counter / [Math]::Max($total, 1)) * 100)
    }

    $u   = $entry.User
    $key = $entry.Key

    try {
        # --- Status filter (client-side for targeted scopes) ---
        if ($FilterEnabledOnly -and $u.AccountEnabled -ne $true) {
            $SkippedList += "$key (Disabled account)"
            continue
        }

        # --- Vendor / External / Domain rules ---
        $excludedBy = $null
        foreach ($rule in ($FilterRules | Where-Object { -not $_.Include })) {
            if ("$($u.($rule.Field))" -like $rule.Pattern) { $excludedBy = $rule.Label; break }
        }
        if (-not $excludedBy -and $ExcludeDomains.Count -gt 0) {
            foreach ($d in $ExcludeDomains) {
                if ("$($u.Mail)" -like "*@$d" -or "$($u.UserPrincipalName)" -like "*@$d") { $excludedBy = "Manual domain '$d'"; break }
            }
        }
        if ($excludedBy) {
            $SkippedList += "$key (Excluded: $excludedBy)"
            continue
        }

        # --- Build record ---
        $mgrName = $null; $mgrUpn = $null; $mgrMail = $null
        if ($u.Manager -and $u.Manager.AdditionalProperties) {
            $mgrName = $u.Manager.AdditionalProperties['displayName']
            $mgrUpn  = $u.Manager.AdditionalProperties['userPrincipalName']
            $mgrMail = $u.Manager.AdditionalProperties['mail']
            if ([string]::IsNullOrWhiteSpace($mgrMail)) { $mgrMail = $mgrUpn }
        }

        $ext = $u.OnPremisesExtensionAttributes

        $hireDate = $null
        if ($u.EmployeeHireDate) { $hireDate = ([DateTime]$u.EmployeeHireDate).ToString('yyyy-MM-dd') }

        if ($u.AccountEnabled) { $EnabledCount++ } else { $DisabledCount++ }

        $results.Add([PSCustomObject]@{
            'Display Name'         = $u.DisplayName
            'First Name'           = $u.GivenName
            'Last Name'            = $u.Surname
            'User Principal Name'  = $u.UserPrincipalName
            'SAM Account Name'     = $u.OnPremisesSamAccountName
            'User Type'            = $u.UserType
            'Job Title'            = $u.JobTitle
            'Company Name'         = $u.CompanyName
            'Department'           = $u.Department
            'Employee ID'          = $u.EmployeeId
            'Employee Type'        = $u.EmployeeType
            'Employee Hire Date'   = $hireDate
            'Office Location'      = $u.OfficeLocation
            'Manager'              = $mgrName
            'Manager UPN'          = $mgrUpn
            'Manager Email'        = $mgrMail
            'Street Address'       = $u.StreetAddress
            'City'                 = $u.City
            'State or Province'    = $u.State
            'Zip or Postal Code'   = $u.PostalCode
            'Email'                = $u.Mail
            'Mail Nickname'        = $u.MailNickname
            'Account Enabled'      = $u.AccountEnabled
            # ADP-sourced on-prem extension attributes (friendly name = ADP GUI label)
            'Business Unit #'      = if ($ext) { $ext.ExtensionAttribute10 } else { $null }  # ExtensionAttribute10
            'Business Unit Name'   = if ($ext) { $ext.ExtensionAttribute11 } else { $null }  # ExtensionAttribute11
            'Acquisition Source'   = if ($ext) { $ext.ExtensionAttribute12 } else { $null }  # ExtensionAttribute12
            'Home Department Name' = if ($ext) { $ext.ExtensionAttribute13 } else { $null }  # ExtensionAttribute13
        })
        $SuccessList += $key
    } catch {
        $ErrorList += "$key - $($_.Exception.Message)"
    }
}
Write-Progress -Activity "Processing users" -Completed

$DataToExport = @($results | Sort-Object 'Display Name')
Write-Host " [+] Users in report: $($DataToExport.Count)" -ForegroundColor Green

# ==============================================================================
# EXECUTE EXPORTS
# ==============================================================================
if ($doExport) {
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Exporting Files..." -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White
    try {
        if ($exportType -eq 'csv' -or $exportType -eq 'all') {
            $csvPath = ("$fullPathBase.csv").ToLower()
            $DataToExport | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
            Write-Host " [+] Exported CSV  : $csvPath" -ForegroundColor Green
        }
        if ($exportType -eq 'txt' -or $exportType -eq 'all') {
            $txtPath = ("$fullPathBase.txt").ToLower()
            $DataToExport | Out-File -FilePath $txtPath -Width 4096 -Encoding UTF8
            Write-Host " [+] Exported TXT  : $txtPath" -ForegroundColor Green
        }
        if ($exportType -eq 'json' -or $exportType -eq 'all') {
            $jsonPath = ("$fullPathBase.json").ToLower()
            $DataToExport | ConvertTo-Json -Depth 10 | Out-File -FilePath $jsonPath -Encoding UTF8
            Write-Host " [+] Exported JSON : $jsonPath" -ForegroundColor Green
        }
    } catch {
        Write-Host " [!] Error during export: $($_.Exception.Message)" -ForegroundColor Red
    }
    Write-Host "****************************************************" -ForegroundColor White
} else {
    Write-Host "`n Skipping file export..." -ForegroundColor Gray
}

# ==============================================================================
# TERMINAL OUTPUT (Mandatory — always runs regardless of export choice)
# ==============================================================================
if ($showScreen) {
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " TERMINAL RESULTS DISPLAY" -ForegroundColor Yellow
    Write-Host "****************************************************" -ForegroundColor White

    if ($null -ne $DataToExport -and $DataToExport.Count -gt 0) {
        switch ($screenView) {
            'table' {
                $DataToExport | Format-Table 'Display Name', 'User Principal Name', 'User Type', 'Job Title',
                                             'Department', 'Manager', 'Account Enabled' -AutoSize | Out-Host
            }
            'list'  { $DataToExport | Format-List | Out-Host }
            'grid'  {
                $DataToExport | Out-GridView -Title "$VariableContext - $($DataToExport.Count) users"
                Write-Host " [+] Results opened in Grid View window." -ForegroundColor Green
            }
        }
    } else {
        Write-Host " [!] No data available to display." -ForegroundColor Red
    }

    Write-Host "****************************************************" -ForegroundColor White
    Write-Host " End of Results" -ForegroundColor Yellow
    Write-Host "****************************************************`n" -ForegroundColor White
}

# ==============================================================================
# SUMMARY
# ==============================================================================
$scopeLabel = switch ($scope) {
    'single'   { 'Single User' }
    'multiple' { 'Multiple Users' }
    'all'      { 'All Users' }
    'file'     { "Input File ($($selectedFile.Name))" }
}

Write-Host "`n--- FILTER SETTINGS ---" -ForegroundColor Blue
Write-Host "Scope:              $scopeLabel" -ForegroundColor Gray
Write-Host "Account Status:     $(if ($FilterEnabledOnly) { 'Enabled Only' } else { 'All' })" -ForegroundColor Gray
foreach ($sec in @(@{ Key = 'Vendor'; Name = 'Vendor / External Filters' }, @{ Key = 'Domain'; Name = 'Domain Filters' })) {
    Write-Host "$($sec.Name):" -ForegroundColor Cyan
    foreach ($rule in ($FilterRules | Where-Object { $_.Section -eq $sec.Key })) {
        $state = if ($rule.Include) { 'Included' } else { 'Excluded' }
        $color = if ($rule.Include) { 'Gray' } else { 'Yellow' }
        Write-Host ("  {0,-20}{1}" -f "$($rule.Label):", $state) -ForegroundColor $color
    }
}
Write-Host ("  {0,-20}{1}" -f 'Manual domains:', $(if ($ExcludeDomains.Count -gt 0) { "Excluded ($($ExcludeDomains -join ', '))" } else { 'None' })) -ForegroundColor $(if ($ExcludeDomains.Count -gt 0) { 'Yellow' } else { 'Gray' })
Write-Host "Enabled Accounts:   $EnabledCount" -ForegroundColor Green
Write-Host "Disabled Accounts:  $DisabledCount" -ForegroundColor Yellow

Show-ScriptSummary -Title "O365 USER DIRECTORY SUMMARY"

# ==============================================================================
# DISCONNECT
# ==============================================================================
$validDisconnect = $false
while (-not $validDisconnect) {
    $discInput = (Read-Host " Disconnect from Microsoft Graph? [Y]es | [N]o").Trim().ToLower()
    switch ($discInput) {
        'y' {
            Disconnect-MgGraph | Out-Null
            Write-Host " [+] Disconnected from Microsoft Graph." -ForegroundColor Green
            $validDisconnect = $true
        }
        'n' {
            Write-Host " Graph session left connected." -ForegroundColor Gray
            $validDisconnect = $true
        }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

Write-Host "`n--- Execution Complete ---" -ForegroundColor Green