$BaseUrl = "http://bitbucket.xifin.com:7990"  # HTTP only: server has no HTTPS listener, so the token is sent unencrypted
$OutFile = ".\bitbucket_yacc_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"

# --- Prompt for token (kept in $global:Token for this PowerShell session, masked, not saved in file) ---
if (-not $global:Token -or $global:Token -like "paste*") {
    $secure = Read-Host "Bitbucket token" -AsSecureString
    $global:Token = [System.Net.NetworkCredential]::new("", $secure).Password
}
$Headers = @{ Authorization = "Bearer $global:Token" }

# --- Prompt for projects (quotes are stripped if typed) ---
$projInput = Read-Host "Projects (comma separated, names or keys)"
$Projects  = $projInput -split "," | ForEach-Object { $_.Trim().Trim('"', "'").Trim() } | Where-Object { $_ }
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

function Get-Settings($url) {
    try { Invoke-RestMethod -Uri $url -Headers $Headers } catch { $null }
}

# --- Auth check ---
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
        if (-not $proj) { Write-Warning "Project '$p' not found."; continue }
    }

    $key = $proj.key
    Write-Host "Project: $($proj.name) [$key]" -ForegroundColor Cyan

    foreach ($repo in Get-Paged "$BaseUrl/rest/api/1.0/projects/$key/repos") {
        Write-Host "   - $($repo.name)"
        $repoUrl = "$BaseUrl/rest/api/1.0/projects/$key/repos/$($repo.slug)"

        $status = "Not installed"; $emailCheck = ""; $regex = ""

        try {
            $yacc = Get-Paged "$repoUrl/settings/hooks" |
                    Where-Object { $_.details.name -eq "Yet Another Commit Checker" } |
                    Select-Object -First 1
        } catch {
            $rows.Add([pscustomobject]@{ Project=$proj.name; Repo=$repo.name; 'YACC Status'="ERROR: $($_.Exception.Message)";
                'Require Matching Committer Email'=""; 'Commit Message Regex'="" })
            continue
        }

        if ($yacc) {
            $status = if ($yacc.enabled) { "Enabled" } else { "Disabled" }

            if ($yacc.enabled) {
                $hk = [uri]::EscapeDataString($yacc.details.key)
                $s = if ($yacc.scope.type -eq "PROJECT") {
                         Get-Settings "$BaseUrl/rest/api/1.0/projects/$key/settings/hooks/$hk/settings"
                     } else {
                         Get-Settings "$repoUrl/settings/hooks/$hk/settings"
                     }

                if ($s) {
                    $emailVal   = if ($null -ne $s.requireMatchingCommitterEmail) { $s.requireMatchingCommitterEmail } else { $s.requireMatchingAuthorEmail }
                    $emailCheck = if ($emailVal -eq $true -or $emailVal -eq "true") { "Checked" } else { "Unchecked" }
                    $regex      = $s.commitMessageRegex
                }
            }
        }

        $rows.Add([pscustomobject]@{
            Project                            = $proj.name
            Repo                               = $repo.name
            'YACC Status'                      = $status
            'Require Matching Committer Email' = $emailCheck
            'Commit Message Regex'             = $regex
        })
    }
}

$rows | Export-Csv $OutFile -NoTypeInformation -Encoding UTF8
$rows | Format-Table -AutoSize
Write-Host "`nDone. $($rows.Count) repos -> $OutFile" -ForegroundColor Green