$BaseUrl = "http://bitbucket.xifin.com:7990"
$Token   = "keeper_record_name_bitbucket on prim - token"
$Headers = @{ Authorization = "Bearer $Token" }
Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/projects/SSO" -Headers $Headers