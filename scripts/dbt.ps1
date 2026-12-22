<#
.SYNOPSIS
    Run dbt for this project with credentials loaded from the repo's .env file.
.EXAMPLE
    .\scripts\dbt.ps1 debug
    .\scripts\dbt.ps1 build --select staging
#>
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $repo '.env'

if (Test-Path $envFile) {
    foreach ($line in Get-Content $envFile) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$' -and -not $line.TrimStart().StartsWith('#')) {
            # Variables already set in the session take precedence over .env
            if (-not [Environment]::GetEnvironmentVariable($Matches[1], 'Process')) {
                [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
            }
        }
    }
}

$env:DBT_PROJECT_DIR  = Join-Path $repo 'dbt\retail_analytics'
$env:DBT_PROFILES_DIR = $env:DBT_PROJECT_DIR

& (Join-Path $repo '.venv\Scripts\dbt.exe') @args
exit $LASTEXITCODE
