param(
    [Parameter(Mandatory)] [string] $VersionName,
    [Parameter(Mandatory)] [ValidateRange(1,2147483647)] [int] $VersionCode,
    [ValidateSet('stable','beta')] [string] $Channel = 'beta',
    [ValidateRange(0,100)] [int] $RolloutPercent = 100,
    [ValidateRange(0,2147483647)] [int] $MinSupportedCode = 0,
    [string] $ReleaseNotes = '',
    [switch] $Mandatory,
    [switch] $Publish
)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Push-Location $project
try {
    if ($MinSupportedCode -gt $VersionCode) { throw 'Código mínimo inválido.' }
    $gradle = Get-Content 'android/app/build.gradle.kts' -Raw
    if ($env:AGRO_DISTRIBUCION_ACADEMICA -eq 'true') { throw 'La distribución académica tiene otra identidad y no se publica como actualización remota.' }
    if ($gradle -match 'signingConfig\s*=\s*signingConfigs.getByName\("debug"\)' -or $gradle -match 'else\s+"debug"') {
        throw 'Configura y verifica la firma de release antes de publicar.'
    }
    if (-not (Test-Path 'env/prod.json')) { throw 'Falta configuración local de producción.' }
    $config = Get-Content 'env/prod.json' -Raw | ConvertFrom-Json
    $base = [uri]$config.SUPABASE_URL
    if ($base.Scheme -ne 'https' -or $base.UserInfo) { throw 'Configuración de producción inválida.' }
    if ($config.PSObject.Properties.Name -match 'SERVICE_ROLE|PASSWORD|SECRET|PRIVATE_KEY') { throw 'No incluyas secretos en el archivo de compilación.' }
    flutter build apk --release --obfuscate --split-debug-info=build/symbols --dart-define-from-file=env/prod.json --build-name=$VersionName --build-number=$VersionCode
    if ($LASTEXITCODE -ne 0) { throw 'Compilación fallida.' }
    $apk = Get-Item 'build/app/outputs/flutter-apk/app-release.apk'
    $hash = (Get-FileHash -LiteralPath $apk.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $path = "$Channel/$VersionCode-$hash.apk"
    if (-not $Publish) {
        Write-Host "Artefacto preparado. Código $VersionCode, SHA256 $hash, bytes $($apk.Length)."
        return
    }
    if (-not $env:SUPABASE_SERVICE_ROLE_KEY) { throw 'Falta clave privilegiada local.' }
    $headers = @{
        apikey = $env:SUPABASE_SERVICE_ROLE_KEY
        Authorization = "Bearer $env:SUPABASE_SERVICE_ROLE_KEY"
    }
    $origin = $base.GetLeftPart([System.UriPartial]::Authority)
    try {
        Invoke-WebRequest -Uri "$origin/storage/v1/object/app-releases/$path" -Method Post -Headers $headers -ContentType 'application/vnd.android.package-archive' -InFile $apk.FullName | Out-Null
        $release = @{
            channel=$Channel;version_name=$VersionName;version_code=$VersionCode
            min_supported_code=$MinSupportedCode;apk_path=$path;apk_sha256=$hash
            apk_size=$apk.Length;release_notes=$ReleaseNotes;mandatory=[bool]$Mandatory
            rollout_percent=$RolloutPercent;revoked=$false
        } | ConvertTo-Json -Compress
        Invoke-RestMethod -Uri "$origin/rest/v1/app_releases" -Method Post -Headers $headers -ContentType 'application/json' -Body $release | Out-Null
        Write-Host "Publicación completada para código $VersionCode."
    } catch { throw 'No se completó la publicación. Revisa el almacenamiento y el registro de la versión.' }
} finally { Pop-Location }
