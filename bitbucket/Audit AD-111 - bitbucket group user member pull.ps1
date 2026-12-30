$BaseUrl  = "http://bitbucket.xifin.com:7990"  # HTTP only: server has no HTTPS listener, so the token is sent unencrypted
$OutFile  = ".\bitbucket_group_members.csv"

# Optional: only pull groups that showed up in the repo permissions CSV
# Set to $null to pull ALL groups in Bitbucket
$PermsCsv = $null   # e.g. ".\bitbucket_repo_permissions.csv"

# Prompt for token once per session (masked input, not saved in file)
if (-not $global:Token) {
    $secure = Read-Host "Bitbucket token" -AsSecureString
    $global:Token = [System.Net.NetworkCredential]::new("", $secure).Password
}
$Headers = @{ Authorization = "Bearer $global:Token" }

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

# Get group list
try {
    if ($PermsCsv) {
        $groups = Import-Csv $PermsCsv | Where-Object Type -eq "Group" | Select-Object -Expand Name -Unique
        Write-Host "Using $($groups.Count) groups from $PermsCsv" -ForegroundColor Cyan
    } else {
        $groups = Get-Paged "$BaseUrl/rest/api/1.0/admin/groups" | Select-Object -Expand name
        Write-Host "Found $($groups.Count) groups" -ForegroundColor Cyan
    }
} catch {
    Write-Error "Couldn't list groups: $($_.Exception.Message)"
    Write-Host "If 401, clear the token and re-run:  Remove-Variable Token -Scope Global" -ForegroundColor Yellow
    return
}

# Get members of each group
$rows = [System.Collections.Generic.List[object]]::new()

foreach ($g in $groups) {
    Write-Host "Group: $g"
    try {
        $members = Get-Paged "$BaseUrl/rest/api/1.0/admin/groups/more-members?context=$([uri]::EscapeDataString($g))"
        if (-not $members) {
            $rows.Add([pscustomobject]@{ Group=$g; Username=""; DisplayName="(no members)"; Email=""; Active="" })
        }
        foreach ($m in $members) {
            $rows.Add([pscustomobject]@{
                Group       = $g
                Username    = $m.name
                DisplayName = $m.displayName
                Email       = $m.emailAddress
                Active      = $m.active
            })
        }
    } catch {
        Write-Warning "Failed on group '$g': $($_.Exception.Message)"
        $rows.Add([pscustomobject]@{ Group=$g; Username=""; DisplayName="ERROR"; Email=""; Active=$_.Exception.Message })
    }
}

$rows | Export-Csv $OutFile -NoTypeInformation -Encoding UTF8
Write-Host "`nDone. $($rows.Count) rows written to $OutFile" -ForegroundColor Green