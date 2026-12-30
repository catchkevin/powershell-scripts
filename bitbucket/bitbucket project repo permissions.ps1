$BaseUrl  = "http://bitbucket.xifin.com:7990"  # HTTP only: server has no HTTPS listener, so the token is sent unencrypted
$OutFile  = ".\bitbucket_repo_permissions.csv"

# Prompt for token once per session (masked, not saved in file)
if (-not $global:Token -or $global:Token -like "paste*") {
    $secure = Read-Host "Bitbucket token" -AsSecureString
    $global:Token = [System.Net.NetworkCredential]::new("", $secure).Password
}
$Headers = @{ Authorization = "Bearer $global:Token" }

# Prompt for projects (names or keys, comma separated)
$projInput = Read-Host "Projects (comma separated, names or keys)"
$Projects = $projInput -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ }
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

# Auth check
try {
    Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/projects?limit=1" -Headers $Headers | Out-Null
} catch {
    Write-Error "Auth failed: $($_.Exception.Message)"
    Write-Host "Clear the token and re-run:  Remove-Variable Token -Scope Global" -ForegroundColor Yellow
    return
}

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

    # Project-level (inherited by every repo in the project)
    Add-Perms $rows "$BaseUrl/rest/api/1.0/projects/$key" $proj.name $key "(PROJECT-LEVEL)"

    # Every repo in the project
    foreach ($repo in Get-Paged "$BaseUrl/rest/api/1.0/projects/$key/repos") {
        Write-Host "   - $($repo.name)"
        Add-Perms $rows "$BaseUrl/rest/api/1.0/projects/$key/repos/$($repo.slug)" $proj.name $key $repo.name
    }
}

$rows | Export-Csv $OutFile -NoTypeInformation -Encoding UTF8
Write-Host "`nDone. $($rows.Count) rows written to $OutFile" -ForegroundColor Green