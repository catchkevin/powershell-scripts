$BaseUrl  = "http://bitbucket.xifin.com:7990"
$Token    = "keeper_record_name_bitbucket on prim - token"
$Headers  = @{ Authorization = "Bearer $Token" }
$OutFile  = ".\bitbucket_repo_permissions.csv"

# Project names OR keys - either works
$Projects = @(
    "SSO",
    "Business Intelligence",
    "Platform-API",
    "Platform-Portals",
    "Platform-Webservices"
)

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

# Connectivity check
try {
    $info = Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/application-properties" -Headers $Headers
    Write-Host "Connected to Bitbucket $($info.version)" -ForegroundColor Green
} catch {
    Write-Error "Can't reach $BaseUrl : $($_.Exception.Message)"; return
}

# Resolve names/keys -> project objects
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