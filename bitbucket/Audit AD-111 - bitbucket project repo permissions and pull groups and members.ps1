$BaseUrl     = "http://bitbucket.xifin.com:7990"  # HTTP only: server has no HTTPS listener, so the token is sent unencrypted
$Stamp       = Get-Date -Format "yyyyMMdd_HHmm"
$PermsFile   = ".\bitbucket_repo_permissions_$Stamp.csv"
$MembersFile = ".\bitbucket_group_members_$Stamp.csv"

# --- Prompt for token (kept in $global:Token for this PowerShell session, masked, not saved in file) ---
if (-not $global:Token -or $global:Token -like "paste*") {
    $secure = Read-Host "Bitbucket token" -AsSecureString
    $global:Token = [System.Net.NetworkCredential]::new("", $secure).Password
}
$Headers = @{ Authorization = "Bearer $global:Token" }

# --- Prompt for projects ---
$projInput = Read-Host "Projects (comma separated, names or keys)"
$Projects  = $projInput -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ }
if (-not $Projects) { Write-Error "No projects entered."; return }

function Get-Paged($url) {
    $start = 0; $all = @()
    do {
        $sep = if ($url -match '\?') { '&' } else { '?' }
        $r = Invoke-RestMethod -Uri "$url${sep}limit=500&start=$start" -Headers $Headers
        $all += $r.values
        $start = $r.nextPageStart
    } while (-not $r.isLastPage)
    $all
}

function Add-Perms($rows, $url, $projName, $projKey, $repoName) {
    try {
        foreach ($u in Get-Paged "$url/permissions/users") {
            $rows.Add([pscustomobject]@{ Project=$projName; ProjectKey=$projKey; Repo=$repoName; Type="User";
                Name=$u.user.name; DisplayName=$u.user.displayName; Email=$u.user.emailAddress; Permission=$u.permission })
        }
        foreach ($g in Get-Paged "$url/permissions/groups") {
            $rows.Add([pscustomobject]@{ Project=$projName; ProjectKey=$projKey; Repo=$repoName; Type="Group";
                Name=$g.group.name; DisplayName=""; Email=""; Permission=$g.permission })
        }
    } catch {
        Write-Warning "Failed on $projKey / $repoName : $($_.Exception.Message)"
        $rows.Add([pscustomobject]@{ Project=$projName; ProjectKey=$projKey; Repo=$repoName; Type="ERROR";
            Name=""; DisplayName=""; Email=""; Permission=$_.Exception.Message })
    }
}

# --- Auth check ---
try {
    Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/projects?limit=1" -Headers $Headers | Out-Null
} catch {
    Write-Error "Auth failed: $($_.Exception.Message)"
    Write-Host "Clear the token and re-run:  Remove-Variable Token -Scope Global" -ForegroundColor Yellow
    return
}

# =====================================================================
# STEP 1: Repo permissions
# =====================================================================
Write-Host "`n=== STEP 1: Repo permissions ===" -ForegroundColor Magenta
$rows = [System.Collections.Generic.List[object]]::new()
$allProjects = $null

foreach ($p in $Projects) {
    $proj = $null
    try {
        $proj = Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/projects/$([uri]::EscapeDataString($p))" -Headers $Headers
    } catch {
        if (-not $allProjects) { $allProjects = Get-Paged "$BaseUrl/rest/api/1.0/projects" }
        $proj = $allProjects | Where-Object { $_.name -eq $p } | Select-Object -First 1
        if (-not $proj) {
            Write-Warning "Project '$p' not found. API said: $($_.Exception.Message)"
            continue
        }
    }

    $key = $proj.key
    Write-Host "Project: $($proj.name) [$key]" -ForegroundColor Cyan

    Add-Perms $rows "$BaseUrl/rest/api/1.0/projects/$key" $proj.name $key "(PROJECT-LEVEL)"

    foreach ($repo in Get-Paged "$BaseUrl/rest/api/1.0/projects/$key/repos") {
        Write-Host "   - $($repo.name)"
        Add-Perms $rows "$BaseUrl/rest/api/1.0/projects/$key/repos/$($repo.slug)" $proj.name $key $repo.name
    }
}

$rows | Export-Csv $PermsFile -NoTypeInformation -Encoding UTF8
Write-Host "Repo permissions: $($rows.Count) rows -> $PermsFile" -ForegroundColor Green

# =====================================================================
# STEP 2: Members of groups found in Step 1
# =====================================================================
Write-Host "`n=== STEP 2: Group members ===" -ForegroundColor Magenta
$groups = $rows | Where-Object Type -eq "Group" | Select-Object -Expand Name -Unique | Sort-Object

if (-not $groups) {
    Write-Host "No groups found in repo permissions. Skipping group members." -ForegroundColor Yellow
    return
}
Write-Host "Found $($groups.Count) unique groups"

$members = [System.Collections.Generic.List[object]]::new()

foreach ($g in $groups) {
    Write-Host "Group: $g"
    try {
        $list = Get-Paged "$BaseUrl/rest/api/1.0/admin/groups/more-members?context=$([uri]::EscapeDataString($g))"
        if (-not $list) {
            $members.Add([pscustomobject]@{ Group=$g; Username=""; DisplayName="(no members)"; Email=""; Active="" })
        }
        foreach ($m in $list) {
            $members.Add([pscustomobject]@{
                Group       = $g
                Username    = $m.name
                DisplayName = $m.displayName
                Email       = $m.emailAddress
                Active      = $m.active
            })
        }
    } catch {
        Write-Warning "Failed on group '$g': $($_.Exception.Message)"
        $members.Add([pscustomobject]@{ Group=$g; Username=""; DisplayName="ERROR"; Email=""; Active=$_.Exception.Message })
    }
}

$members | Export-Csv $MembersFile -NoTypeInformation -Encoding UTF8
Write-Host "Group members: $($members.Count) rows -> $MembersFile" -ForegroundColor Green

Write-Host "`nDone." -ForegroundColor Green