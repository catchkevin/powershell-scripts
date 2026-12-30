successful connection should have output similar to

$Headers = @{ Authorization = "Bearer $Token" }
Invoke-RestMethod -Uri "$BaseUrl/rest/api/1.0/projects/SSO" -Headers $Headers
key    : SSO
id     : 384
name   : SSO
public : False
type   : NORMAL
links  : @{self=System.Object[]}