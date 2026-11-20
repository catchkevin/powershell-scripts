# ==============================================================================
# SCRIPT: Get-AzureVnetSubnetInventory.ps1
# Inventories every Virtual Network (VNet) and Subnet across all (or selected)
# subscriptions in an Azure tenant: address spaces, prefixes, DNS, peerings,
# NSG / route table / NAT gateway, delegations, service endpoints, IPs in use,
# and tags (Azure VNets have no Description field - tags such as
# "Description" are surfaced instead). Screen or screen + file export output.
#
# Requires : PowerShell 5.1+ / 7.x
#            Az.Accounts and Az.Network modules
# RBAC     : Reader (or Network Reader) on each subscription to be inventoried
# ==============================================================================

# 1. SET CONTEXT AND VERSION
$VariableContext = "AZURE_VNET_SUBNET_INVENTORY"
$Version         = "V2"
$LastUpdated     = "2026-11-20 13:00:00.000" # Format: yyyy-MM-dd HH:mm:ss.fff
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
Write-Host " Connects to Azure and inventories every Virtual Network (VNet) and Subnet"
Write-Host " across all (or selected) subscriptions in the tenant. VNet fields include"
Write-Host " address space, DNS servers, peerings, DDoS protection, and tags (incl. any"
Write-Host " Description-style tag). Subnet fields include prefix, total/usable IPs,"
Write-Host " IP configurations in use, private endpoints, NSG, route table, NAT gateway,"
Write-Host " service endpoints, delegations, and network policies. Every tag key found"
Write-Host " on any VNet becomes its own 'Tag: <key>' column in both exports."
Write-Host " Results always display on screen and can also be exported."
Write-Host ""
Write-Host " Input/Steps Required:" -ForegroundColor Yellow
Write-Host " 1. Confirm you want to run the script and whether to clear the terminal."
Write-Host " 2. Sign in to Azure (optional Tenant ID) with Reader / Network Reader."
Write-Host " 3. Select scope: All Subscriptions or Select Subscriptions."
Write-Host " 4. Select output mode: Screen Only, or Export (Screen + File)."
Write-Host " 5. If exporting: select path, timestamp, file name, and format."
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

# ==============================================================================
# EXPORT PATH CONFIGURATION
# Update $Path_1 through $Path_N to match the target environment.
# The last option is always [C]ustom.
# ==============================================================================
$Path_1 = "$env:USERPROFILE\OneDrive\Documents\projects\exports"        # Personal
$Path_2 = "$env:USERPROFILE\OneDrive\Documents\dev_and_scripts\exports" # Work

# Tag keys treated as a "description" (first match wins, case-insensitive)
$DescriptionTagKeys = @('Description', 'Desc', 'Purpose', 'Notes', 'Comment')

# ==============================================================================
# AUDIT SETUP (Summary Report)
# ==============================================================================
$SuccessList = @()  # Subscriptions inventoried
$SkippedList = @()  # Subscriptions skipped (disabled / not selected / no VNets)
$ErrorList   = @()  # Subscriptions that hit an explicit error
$DefaultList = @()  # All subscriptions expected

$LabelSuccess = "Inventoried"
$LabelSkipped = "Skipped"
$LabelMissed  = "Missed"
$LabelError   = "Error"

function Show-ScriptSummary {
    param(
        [string]$Title = "PROCESSING SUMMARY",
        [bool]$ShowSuccessItems = $true
    )

    Write-Host "`n--- $Title ---" -ForegroundColor Blue
    Write-Host " Script:            $ScriptName" -ForegroundColor Cyan
    Write-Host "Total Expected:     $($DefaultList.Count)" -ForegroundColor White
    Write-Host "Total $($LabelSuccess):  $($SuccessList.Count)" -ForegroundColor Green
    Write-Host "Total $($LabelSkipped):      $($SkippedList.Count)" -ForegroundColor Yellow
    Write-Host "Total $($LabelError):        $($ErrorList.Count)" -ForegroundColor Red

    if ($ShowSuccessItems -and $SuccessList.Count -gt 0) {
        foreach ($item in $SuccessList) { Write-Host " [+] $($LabelSuccess): $item" -ForegroundColor Green }
    }
    if ($SkippedList.Count -gt 0) {
        foreach ($item in $SkippedList) { Write-Host " [!] $($LabelSkipped): $item" -ForegroundColor Yellow }
    }
    if ($ErrorList.Count -gt 0) {
        foreach ($item in $ErrorList) { Write-Host " [E] $($LabelError): $item" -ForegroundColor Red }
    }

    # Subscription names can contain spaces, so match on "<name> (" / "<name> -" prefixes
    $allProcessed = @($SuccessList + $SkippedList + $ErrorList)
    $missedItems  = @($DefaultList | Where-Object {
        $n = $_
        -not ($allProcessed | Where-Object { $_.StartsWith("$n (") -or $_.StartsWith("$n -") })
    })

    if ($missedItems.Count -gt 0) {
        Write-Host "Total $($LabelMissed):       $($missedItems.Count)" -ForegroundColor Red
        foreach ($m in $missedItems) { Write-Host " [X] $($LabelMissed): $m" -ForegroundColor Red }
    } else {
        Write-Host "Total $($LabelMissed):       0" -ForegroundColor Gray
    }

    $StatusColor = if ($missedItems.Count -gt 0 -or $ErrorList.Count -gt 0) { "Red" } else { "Blue" }
    Write-Host "--------------------------" -ForegroundColor $StatusColor
    Write-Host "Done.`n" -ForegroundColor $StatusColor
}

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================
function Get-NameFromId {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return $null }
    return ($Id.TrimEnd('/') -split '/')[-1]
}

function Get-TagString {
    param($Tags)
    if (-not $Tags -or $Tags.Count -eq 0) { return $null }
    return (($Tags.GetEnumerator() | Sort-Object Key | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join '; ')
}

function Get-DescriptionTag {
    param($Tags)
    if (-not $Tags -or $Tags.Count -eq 0) { return $null }
    foreach ($k in $DescriptionTagKeys) {
        foreach ($entry in $Tags.GetEnumerator()) {
            if ($entry.Key -ieq $k) { return $entry.Value }
        }
    }
    return $null
}

function Get-PrefixIpCount {
    # Returns @{ Total; Usable } for an IPv4 CIDR. Azure reserves 5 IPs per subnet.
    param([string]$Prefix)
    if ($Prefix -notmatch '^\d{1,3}(\.\d{1,3}){3}/(\d{1,2})$') { return @{ Total = $null; Usable = $null } }
    $bits  = [int]$Matches[2]
    $total = [math]::Pow(2, 32 - $bits)
    return @{ Total = [int64]$total; Usable = [int64][math]::Max($total - 5, 0) }
}

# ==============================================================================
# MODULE CHECK & AZURE CONNECTION
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Connecting to Azure..." -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

foreach ($mod in @('Az.Accounts', 'Az.Network')) {
    if (-not (Get-Module -ListAvailable -Name $mod)) {
        Write-Host " [!] $mod module is not installed." -ForegroundColor Yellow
        $validInstall = $false
        while (-not $validInstall) {
            $installInput = (Read-Host " Install $mod for the current user? [Y]es | [E]xit").Trim().ToLower()
            switch ($installInput) {
                'y' {
                    try {
                        Install-Module $mod -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
                        Write-Host " [+] $mod installed." -ForegroundColor Green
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
        Import-Module $mod -ErrorAction Stop
    } catch {
        Write-Host " [E] Failed to import $($mod): $($_.Exception.Message)" -ForegroundColor Red
        exit
    }
}

# Suppress the Az login subscription picker / breaking change warnings
Update-AzConfig -LoginExperienceV2 Off -DisplayBreakingChangeWarning $false -Scope Process -ErrorAction SilentlyContinue | Out-Null

$azContext = Get-AzContext
$reuse     = $false
if ($azContext) {
    Write-Host " Existing session found:" -ForegroundColor Gray
    Write-Host "  Account : $($azContext.Account.Id)" -ForegroundColor Gray
    Write-Host "  Tenant  : $($azContext.Tenant.Id)" -ForegroundColor Gray
    $validReuse = $false
    while (-not $validReuse) {
        $reuseInput = (Read-Host " Use existing session? [Y]es | [N]o (sign in again)").Trim().ToLower()
        switch ($reuseInput) {
            'y' { $reuse = $true;  $validReuse = $true }
            'n' { $reuse = $false; $validReuse = $true }
            default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
        }
    }
}

if (-not $reuse) {
    $tenantInput = (Read-Host " >> Tenant ID or domain (press Enter for your home tenant)").Trim()
    try {
        if ([string]::IsNullOrWhiteSpace($tenantInput)) {
            Connect-AzAccount -ErrorAction Stop | Out-Null
        } else {
            Connect-AzAccount -Tenant $tenantInput -ErrorAction Stop | Out-Null
        }
        $azContext = Get-AzContext
    } catch {
        Write-Host " [E] Failed to connect to Azure: $($_.Exception.Message)" -ForegroundColor Red
        exit
    }
}

$TenantId = $azContext.Tenant.Id
Write-Host " [+] Connected as : $($azContext.Account.Id)" -ForegroundColor Green
Write-Host " [+] Tenant ID    : $TenantId" -ForegroundColor Green

try {
    $allSubs = @(Get-AzSubscription -TenantId $TenantId -ErrorAction Stop | Sort-Object Name)
} catch {
    Write-Host " [E] Failed to list subscriptions: $($_.Exception.Message)" -ForegroundColor Red
    exit
}

if ($allSubs.Count -eq 0) {
    Write-Host " [E] No subscriptions visible to this account in tenant $TenantId." -ForegroundColor Red
    exit
}
Write-Host " [+] Subscriptions visible: $($allSubs.Count)" -ForegroundColor Green

# ==============================================================================
# SCOPE SELECTION: ALL SUBSCRIPTIONS | SELECT SUBSCRIPTIONS
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Subscription Scope" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

for ($i = 0; $i -lt $allSubs.Count; $i++) {
    $s     = $allSubs[$i]
    $color = if ($s.State -eq 'Enabled') { 'White' } else { 'DarkGray' }
    Write-Host ("  [{0,2}] {1,-45} {2}  ({3})" -f ($i + 1), $s.Name, $s.Id, $s.State) -ForegroundColor $color
}

$TargetSubs  = @()
$scope       = $null
$validScope  = $false
while (-not $validScope) {
    $scopeInput = (Read-Host " Scope: [A]ll Subscriptions | [S]elect Subscriptions").Trim().ToLower()
    switch ($scopeInput) {
        'a' {
            $scope      = 'all'
            $TargetSubs = $allSubs
            $validScope = $true
        }
        's' {
            $listInput = (Read-Host " >> Enter subscription numbers, comma-separated (e.g. 1,3,5)").Trim()
            $picked    = @()
            $bad       = $false
            foreach ($n in ($listInput -split '[,; ]+' | Where-Object { $_ })) {
                if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $allSubs.Count) {
                    $picked += $allSubs[[int]$n - 1]
                } else {
                    Write-Host " Invalid number: $n" -ForegroundColor Yellow
                    $bad = $true
                }
            }
            if (-not $bad -and $picked.Count -gt 0) {
                $scope      = 'select'
                $TargetSubs = @($picked | Sort-Object Id -Unique)
                $validScope = $true
            } else {
                Write-Host " Please try again." -ForegroundColor Yellow
            }
        }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}

# ==============================================================================
# OUTPUT MODE SELECTION: SCREEN ONLY | EXPORT (SCREEN + FILE)
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Output Mode" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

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
    # Two files are written per format: <name>_vnets and <name>_subnets
    $defaultBaseName    = "azure_vnet_subnet_inventory"
    $defaultFilePreview = "${dateTimeStamp}_${defaultBaseName}_${tzAbbrev}_[vnets|subnets]".ToLower()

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
    Write-Host "  Files     : ${fileName}_vnets / ${fileName}_subnets" -ForegroundColor White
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
# DATA PULL (per subscription)
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " Retrieving VNets and Subnets (large tenants may take a few minutes)..." -ForegroundColor Cyan
Write-Host "****************************************************" -ForegroundColor White

$originalContext = Get-AzContext
$VnetResults     = New-Object System.Collections.Generic.List[object]
$SubnetResults   = New-Object System.Collections.Generic.List[object]
$VnetTagMap      = @{}  # VNet ID -> tag hashtable (used to build per-tag columns)

# Subscriptions not chosen in [S]elect mode are not part of the expected list
$DefaultList = @($TargetSubs | ForEach-Object { $_.Name })

$subCounter = 0
foreach ($sub in $TargetSubs) {
    $subCounter++
    Write-Progress -Activity "Scanning subscriptions" -Status "$subCounter of $($TargetSubs.Count): $($sub.Name)" `
                   -PercentComplete (($subCounter / [Math]::Max($TargetSubs.Count, 1)) * 100)

    if ($sub.State -ne 'Enabled') {
        $SkippedList += "$($sub.Name) (State: $($sub.State))"
        continue
    }

    try {
        Set-AzContext -SubscriptionId $sub.Id -TenantId $TenantId -ErrorAction Stop | Out-Null
        $vnets = @(Get-AzVirtualNetwork -ErrorAction Stop)
    } catch {
        $ErrorList += "$($sub.Name) - $($_.Exception.Message)"
        continue
    }

    if ($vnets.Count -eq 0) {
        $SkippedList += "$($sub.Name) (No VNets)"
        continue
    }

    foreach ($vnet in $vnets) {
        $vnetTags  = $vnet.Tag
        $peerings  = @($vnet.VirtualNetworkPeerings | ForEach-Object {
                        "$($_.Name) -> $(Get-NameFromId $_.RemoteVirtualNetwork.Id) [$($_.PeeringState)]"
                     })
        $subnets   = @($vnet.Subnets)
        $vnetIpUse = 0

        foreach ($snet in $subnets) {
            # AddressPrefix is a list in newer Az.Network versions
            $prefixes   = @($snet.AddressPrefix) + @($snet.AddressPrefixes) | Where-Object { $_ } | Select-Object -Unique
            $totalIps   = $null
            $usableIps  = $null
            foreach ($p in $prefixes) {
                $c = Get-PrefixIpCount -Prefix $p
                if ($null -ne $c.Total) { $totalIps += $c.Total; $usableIps += $c.Usable }
            }

            $ipConfigCount = @($snet.IpConfigurations).Where({ $_ }).Count
            $peCount       = @($snet.PrivateEndpoints).Where({ $_ }).Count
            $vnetIpUse    += $ipConfigCount

            $inUse = ($ipConfigCount -gt 0) -or ($peCount -gt 0) -or
                     (@($snet.ServiceAssociationLinks).Where({ $_ }).Count -gt 0) -or
                     (@($snet.ResourceNavigationLinks).Where({ $_ }).Count -gt 0)

            $SubnetResults.Add([PSCustomObject]@{
                'Subscription'              = $sub.Name
                'Subscription ID'           = $sub.Id
                'Resource Group'            = $vnet.ResourceGroupName
                'Location'                  = $vnet.Location
                'VNet Name'                 = $vnet.Name
                'VNet Address Space'        = (@($vnet.AddressSpace.AddressPrefixes) -join ', ')
                'VNet Description (Tag)'    = Get-DescriptionTag $vnetTags
                'Subnet Name'               = $snet.Name
                'Subnet Prefix'             = ($prefixes -join ', ')
                'Total IPs'                 = $totalIps
                'Usable IPs'                = $usableIps
                'IP Configs In Use'         = $ipConfigCount
                'Available IPs (Approx)'    = if ($null -ne $usableIps) { [Math]::Max($usableIps - $ipConfigCount, 0) } else { $null }
                'Private Endpoints'         = $peCount
                'In Use'                    = $inUse
                'NSG'                       = Get-NameFromId $snet.NetworkSecurityGroup.Id
                'Route Table'               = Get-NameFromId $snet.RouteTable.Id
                'NAT Gateway'               = Get-NameFromId $snet.NatGateway.Id
                'Service Endpoints'         = (@($snet.ServiceEndpoints | ForEach-Object { $_.Service }) -join ', ')
                'Delegations'               = (@($snet.Delegations | ForEach-Object { $_.ServiceName }) -join ', ')
                'Service Association Links' = (@($snet.ServiceAssociationLinks | ForEach-Object { $_.LinkedResourceType }) -join ', ')
                'PE Network Policies'       = $snet.PrivateEndpointNetworkPolicies
                'PLS Network Policies'      = $snet.PrivateLinkServiceNetworkPolicies
                'Default Outbound Access'   = $snet.DefaultOutboundAccess
                'Provisioning State'        = $snet.ProvisioningState
                'VNet Tags'                 = Get-TagString $vnetTags
                'Subnet ID'                 = $snet.Id
                'VNet ID'                   = $vnet.Id
            })
        }

        $VnetResults.Add([PSCustomObject]@{
            'Subscription'           = $sub.Name
            'Subscription ID'        = $sub.Id
            'Resource Group'         = $vnet.ResourceGroupName
            'Location'               = $vnet.Location
            'VNet Name'              = $vnet.Name
            'Address Space'          = (@($vnet.AddressSpace.AddressPrefixes) -join ', ')
            'Description (Tag)'      = Get-DescriptionTag $vnetTags
            'Subnet Count'           = $subnets.Count
            'Subnets'                = (@($subnets | ForEach-Object { "$($_.Name) ($(@($_.AddressPrefix) -join ','))" }) -join '; ')
            'IP Configs In Use'      = $vnetIpUse
            'DNS Servers'            = if (@($vnet.DhcpOptions.DnsServers).Count -gt 0) { @($vnet.DhcpOptions.DnsServers) -join ', ' } else { 'Azure-provided' }
            'Peering Count'          = $peerings.Count
            'Peerings'               = ($peerings -join '; ')
            'DDoS Protection'        = $vnet.EnableDdosProtection
            'DDoS Plan'              = Get-NameFromId $vnet.DdosProtectionPlan.Id
            'Encryption'             = if ($vnet.Encryption) { $vnet.Encryption.Enabled } else { $null }
            'Flow Timeout (Min)'     = $vnet.FlowTimeoutInMinutes
            'Tags'                   = Get-TagString $vnetTags
            'Provisioning State'     = $vnet.ProvisioningState
            'Resource GUID'          = $vnet.ResourceGuid
            'VNet ID'                = $vnet.Id
        })
        $VnetTagMap[$vnet.Id] = $vnetTags
    }

    $SuccessList += "$($sub.Name) ($($vnets.Count) VNets)"
}
Write-Progress -Activity "Scanning subscriptions" -Completed

# Restore the context the user started with
if ($originalContext) { Set-AzContext -Context $originalContext -ErrorAction SilentlyContinue | Out-Null }

# ==============================================================================
# TAG COLUMNS
# Every distinct tag key found on any VNet becomes a "Tag: <key>" column on both
# the VNet and Subnet rows (subnets inherit their parent VNet's tags, since
# Azure subnets cannot be tagged). Rows without that tag get a blank value so
# every row has the same columns for CSV export. Keys are case-insensitive.
# ==============================================================================
$AllTagKeys = @($VnetTagMap.Values | Where-Object { $_ } |
                ForEach-Object { $_.Keys } | Sort-Object -Unique)

function Get-TagValue {
    param($Tags, [string]$Key)
    if (-not $Tags) { return $null }
    foreach ($entry in $Tags.GetEnumerator()) {
        if ($entry.Key -ieq $Key) { return $entry.Value }
    }
    return $null
}

foreach ($row in @($VnetResults) + @($SubnetResults)) {
    $tags = $VnetTagMap[$row.'VNet ID']
    foreach ($key in $AllTagKeys) {
        $row | Add-Member -NotePropertyName "Tag: $key" -NotePropertyValue (Get-TagValue $tags $key) -Force
    }
}

if ($AllTagKeys.Count -gt 0) {
    Write-Host " [+] Tag columns   : $($AllTagKeys.Count) ($($AllTagKeys -join ', '))" -ForegroundColor Green
} else {
    Write-Host " [!] No tags found on any VNet in scope." -ForegroundColor Yellow
}

$VnetData   = @($VnetResults   | Sort-Object 'Subscription', 'VNet Name')
$SubnetData = @($SubnetResults | Sort-Object 'Subscription', 'VNet Name', 'Subnet Name')

Write-Host " [+] VNets found   : $($VnetData.Count)" -ForegroundColor Green
Write-Host " [+] Subnets found : $($SubnetData.Count)" -ForegroundColor Green

# ==============================================================================
# EXECUTE EXPORTS
# ==============================================================================
if ($doExport) {
    Write-Host "`n****************************************************" -ForegroundColor White
    Write-Host " Exporting Files..." -ForegroundColor Cyan
    Write-Host "****************************************************" -ForegroundColor White

    foreach ($set in @(@{ Suffix = 'vnets'; Data = $VnetData }, @{ Suffix = 'subnets'; Data = $SubnetData })) {
        $base = "${fullPathBase}_$($set.Suffix)"
        try {
            if ($exportType -eq 'csv' -or $exportType -eq 'all') {
                $csvPath = ("$base.csv").ToLower()
                $set.Data | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
                Write-Host " [+] Exported CSV  : $csvPath" -ForegroundColor Green
            }
            if ($exportType -eq 'txt' -or $exportType -eq 'all') {
                $txtPath = ("$base.txt").ToLower()
                $set.Data | Format-List | Out-File -FilePath $txtPath -Width 4096 -Encoding UTF8
                Write-Host " [+] Exported TXT  : $txtPath" -ForegroundColor Green
            }
            if ($exportType -eq 'json' -or $exportType -eq 'all') {
                $jsonPath = ("$base.json").ToLower()
                $set.Data | ConvertTo-Json -Depth 10 | Out-File -FilePath $jsonPath -Encoding UTF8
                Write-Host " [+] Exported JSON : $jsonPath" -ForegroundColor Green
            }
        } catch {
            Write-Host " [!] Error during $($set.Suffix) export: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
    Write-Host "****************************************************" -ForegroundColor White
} else {
    Write-Host "`n Skipping file export..." -ForegroundColor Gray
}

# ==============================================================================
# TERMINAL OUTPUT (Mandatory - always runs regardless of export choice)
# ==============================================================================
Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " VIRTUAL NETWORKS" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

if ($VnetData.Count -eq 0) {
    Write-Host " No VNets found in the selected scope." -ForegroundColor Yellow
} else {
    switch ($screenView) {
        'table' {
            $VnetData | Format-Table 'Subscription', 'VNet Name', 'Resource Group', 'Location', 'Address Space',
                                     'Subnet Count', 'IP Configs In Use', 'Peering Count', 'Description (Tag)' -AutoSize -Wrap | Out-Host
        }
        'list'  { $VnetData | Format-List | Out-Host }
        'grid'  { $VnetData | Out-GridView -Title "Azure VNets - $TenantId" }
    }
}

Write-Host "`n****************************************************" -ForegroundColor White
Write-Host " SUBNETS" -ForegroundColor Yellow
Write-Host "****************************************************" -ForegroundColor White

if ($SubnetData.Count -eq 0) {
    Write-Host " No Subnets found in the selected scope." -ForegroundColor Yellow
} else {
    switch ($screenView) {
        'table' {
            $SubnetData | Format-Table 'Subscription', 'VNet Name', 'Subnet Name', 'Subnet Prefix', 'Usable IPs',
                                       'IP Configs In Use', 'Private Endpoints', 'In Use', 'NSG', 'Route Table', 'Delegations' -AutoSize -Wrap | Out-Host
        }
        'list'  { $SubnetData | Format-List | Out-Host }
        'grid'  { $SubnetData | Out-GridView -Title "Azure Subnets - $TenantId" }
    }
}

# ==============================================================================
# SUMMARY
# ==============================================================================
$scopeLabel = switch ($scope) {
    'all'    { 'All Subscriptions' }
    'select' { 'Selected Subscriptions' }
}

$unusedSubnets = @($SubnetData | Where-Object { -not $_.'In Use' })

Write-Host "`n--- INVENTORY SETTINGS ---" -ForegroundColor Blue
Write-Host "Tenant ID:          $TenantId" -ForegroundColor Gray
Write-Host "Scope:              $scopeLabel" -ForegroundColor Gray
Write-Host "VNets:              $($VnetData.Count)" -ForegroundColor Green
Write-Host "Subnets:            $($SubnetData.Count)" -ForegroundColor Green
Write-Host "Subnets In Use:     $($SubnetData.Count - $unusedSubnets.Count)" -ForegroundColor Green
Write-Host "Subnets Empty:      $($unusedSubnets.Count)" -ForegroundColor Yellow

Show-ScriptSummary -Title "AZURE VNET / SUBNET INVENTORY SUMMARY"

# ==============================================================================
# DISCONNECT
# ==============================================================================
$validDisconnect = $false
while (-not $validDisconnect) {
    $discInput = (Read-Host " Disconnect from Azure? [Y]es | [N]o").Trim().ToLower()
    switch ($discInput) {
        'y' {
            Disconnect-AzAccount | Out-Null
            Write-Host " [+] Disconnected from Azure." -ForegroundColor Green
            $validDisconnect = $true
        }
        'n' {
            Write-Host " Azure session left connected." -ForegroundColor Gray
            $validDisconnect = $true
        }
        default { Write-Host " Invalid entry. Please select a valid option." -ForegroundColor Yellow }
    }
}
