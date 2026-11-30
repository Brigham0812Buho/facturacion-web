# Genera las carpetas nativas (android/, ios/) con `flutter create` y aplica
# los ajustes de red que necesita la app para hablar con el backend local.
#
# Uso (desde cualquier carpeta):
#   powershell -ExecutionPolicy Bypass -File tool\setup_platforms.ps1
#
# `flutter create` NO sobrescribe archivos existentes, así que lib/, test/,
# README y los manifests de debug/profile se mantienen.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    flutter create --org pe.facturacion --project-name facturacion_movil --platforms android,ios .
    if ($LASTEXITCODE -ne 0) { throw 'flutter create falló' }

    # Android release: permiso de INTERNET (debug/profile ya lo declaran).
    $manifest = Join-Path $root 'android\app\src\main\AndroidManifest.xml'
    $xml = [System.IO.File]::ReadAllText($manifest)
    if ($xml -notmatch 'android\.permission\.INTERNET') {
        $xml = $xml -replace '(<manifest[^>]*>)', "`$1`n    <uses-permission android:name=`"android.permission.INTERNET`"/>"
        [System.IO.File]::WriteAllText($manifest, $xml)
        Write-Host 'AndroidManifest.xml: agregado permiso INTERNET'
    }

    # iOS: permitir HTTP hacia localhost / red local (ATS) para desarrollo.
    $plist = Join-Path $root 'ios\Runner\Info.plist'
    $p = [System.IO.File]::ReadAllText($plist)
    if ($p -notmatch 'NSAppTransportSecurity') {
        $ats = "`t<key>NSAppTransportSecurity</key>`n`t<dict>`n`t`t<key>NSAllowsLocalNetworking</key>`n`t`t<true/>`n`t</dict>`n</dict>`n</plist>`n"
        $p = $p -replace '</dict>\s*</plist>\s*$', $ats
        [System.IO.File]::WriteAllText($plist, $p)
        Write-Host 'Info.plist: agregado NSAllowsLocalNetworking'
    }

    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get falló' }
}
finally {
    Pop-Location
}
