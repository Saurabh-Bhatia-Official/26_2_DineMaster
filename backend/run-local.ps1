$ErrorActionPreference = "Stop"

$envFile = Join-Path $PSScriptRoot ".env"
if (-not (Test-Path $envFile)) {
    throw ".env file not found in backend folder."
}

Get-Content $envFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
        $parts = $line -split "=", 2
        $name = $parts[0].Trim()
        $value = $parts[1].Trim()

        if ($value.Length -ge 2 -and
            (($value.StartsWith('"') -and $value.EndsWith('"')) -or
             ($value.StartsWith("'") -and $value.EndsWith("'")))) {
            $value = $value.Substring(1, $value.Length - 2)
        }

        [Environment]::SetEnvironmentVariable($name, $value, "Process")
    }
}

# Load the ignored local Edge signing key files into this process only. Keep the
# private key out of .env, source control, and command output.
$privateKeyFile = Join-Path $PSScriptRoot "edge-private.pem"
$publicKeyFile = Join-Path $PSScriptRoot "edge-public.pem"
if (-not $env:EDGE_JWT_PRIVATE_KEY_PEM -and (Test-Path $privateKeyFile)) {
    $env:EDGE_JWT_PRIVATE_KEY_PEM = Get-Content -Raw -LiteralPath $privateKeyFile
}
if (-not $env:EDGE_JWT_PUBLIC_KEY_PEM -and (Test-Path $publicKeyFile)) {
    $env:EDGE_JWT_PUBLIC_KEY_PEM = Get-Content -Raw -LiteralPath $publicKeyFile
}

if (-not $env:DB_USERNAME -or -not $env:DB_PASSWORD) {
    throw "DB_USERNAME or DB_PASSWORD is missing from .env."
}
if (-not $env:JWT_SECRET) {
    throw "JWT_SECRET is missing from .env."
}
if (-not $env:EDGE_JWT_PRIVATE_KEY_PEM -or -not $env:EDGE_JWT_PUBLIC_KEY_PEM) {
    throw "Edge sync signing keys are unavailable. Add backend/edge-private.pem and backend/edge-public.pem, or set EDGE_JWT_PRIVATE_KEY_PEM and EDGE_JWT_PUBLIC_KEY_PEM."
}

$maven = Get-Command mvn -ErrorAction SilentlyContinue
if ($maven) {
    $mavenRepository = Join-Path $env:USERPROFILE ".m2\repository"
    & $maven.Source "-Dmaven.repo.local=$mavenRepository" spring-boot:run
} else {
    & (Join-Path $PSScriptRoot "mvnw.cmd") spring-boot:run
}
exit $LASTEXITCODE
