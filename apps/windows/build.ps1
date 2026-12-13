# Build PlaneChat.exe (Windows). Needs .NET 8 SDK.
#   .\build.ps1              framework-dependent publish to .\publish\
#   .\build.ps1 -SingleFile  self-contained single PlaneChat.exe (win-x64)
#   .\build.ps1 -SelfTest    build, then run protocol + private-mode vectors
param([switch]$SingleFile, [switch]$SelfTest)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if ($SingleFile) {
    dotnet publish PlaneChat.csproj -c Release -r win-x64 `
        --self-contained true -p:PublishSingleFile=true -o publish
} else {
    dotnet publish PlaneChat.csproj -c Release -o publish
}
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed" }
Write-Host "Built: $PSScriptRoot\publish\PlaneChat.exe"

if ($SelfTest) {
    & "$PSScriptRoot\publish\PlaneChat.exe" --selftest
    if ($LASTEXITCODE -ne 0) { throw "self-test failed" }
}
