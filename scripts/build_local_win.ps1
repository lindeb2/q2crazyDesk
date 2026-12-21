$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$vcvars = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$output = Join-Path $repoRoot 'flutter\build\windows\x64\runner\Release\rustdesk.exe'
$pubspecLock = Join-Path $repoRoot 'flutter\pubspec.lock'
$pubspecLockBackup = $null
$timer = [System.Diagnostics.Stopwatch]::StartNew()

Push-Location $repoRoot
try {
    foreach ($tool in @('cargo', 'python', 'flutter', 'flutter_rust_bridge_codegen')) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "Required build command is missing: $tool"
        }
    }

    if (-not (Test-Path -LiteralPath $vcvars)) {
        throw "Visual Studio 2022 developer environment is missing: $vcvars"
    }

    if ([string]::IsNullOrWhiteSpace($env:VCPKG_ROOT)) {
        $env:VCPKG_ROOT = 'C:\dev\vcpkg'
    }
    if ([string]::IsNullOrWhiteSpace($env:LIBCLANG_PATH)) {
        $env:LIBCLANG_PATH = 'C:\dev\llvm\bin'
    }

    if (-not (Test-Path -LiteralPath (Join-Path $env:VCPKG_ROOT 'installed\x64-windows-static'))) {
        throw "The pinned vcpkg x64-windows-static tree is missing under $env:VCPKG_ROOT"
    }

    if (Test-Path -LiteralPath $pubspecLock) {
        $pubspecLockBackup = [System.IO.Path]::GetTempFileName()
        Copy-Item -LiteralPath $pubspecLock -Destination $pubspecLockBackup -Force
    }

    $generatedFiles = @(
        (Join-Path $repoRoot 'src\bridge_generated.rs'),
        (Join-Path $repoRoot 'src\bridge_generated.io.rs'),
        (Join-Path $repoRoot 'flutter\lib\generated_bridge.dart')
    )
    $generatedBefore = @{}
    foreach ($path in $generatedFiles) {
        if (Test-Path -LiteralPath $path) {
            $generatedBefore[$path] = @{
                Hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
                LastWriteTimeUtc = (Get-Item -LiteralPath $path).LastWriteTimeUtc
            }
        }
    }

    Write-Host 'Generating the Flutter Rust bridge for this checkout...'
    $llvmRoot = Split-Path -Parent $env:LIBCLANG_PATH
    & flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart --llvm-path $llvmRoot --no-build-runner
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Rust bridge generation failed with exit code $LASTEXITCODE"
    }

    $bridgePath = Join-Path $repoRoot 'src\bridge_generated.rs'
    $bridge = [System.IO.File]::ReadAllText($bridgePath)
    if ($bridge -match '#\[no_mangle\]\s*pub\s+unsafe\s+extern "C"\s+fn (store_dart_post_cobject|get_dart_object|drop_dart_object|new_dart_opaque|init_frb_dart_api_dl)') {
        throw 'Generated bridge still contains bindgen-only Flutter ABI stubs.'
    }
    foreach ($path in $generatedFiles) {
        if ($generatedBefore.ContainsKey($path) -and (Test-Path -LiteralPath $path)) {
            $state = $generatedBefore[$path]
            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $state.Hash) {
                [System.IO.File]::SetLastWriteTimeUtc($path, $state.LastWriteTimeUtc)
            }
        }
    }

    Write-Host 'Building the Windows Flutter release bundle...'
    $buildCommand = 'call "{0}" && python build.py --flutter --hwcodec --vram --skip-portable-pack' -f $vcvars
    & $env:ComSpec /d /s /c $buildCommand
    if ($LASTEXITCODE -ne 0) {
        throw "Windows release build failed with exit code $LASTEXITCODE"
    }

    if (-not (Test-Path -LiteralPath $output)) {
        throw "Build completed without the expected executable: $output"
    }

    Write-Host "Built $output"
}
catch {
    Write-Error "Local Windows build failed: $_"
    exit 1
}
finally {
    if ($pubspecLockBackup) {
        try {
            Copy-Item -LiteralPath $pubspecLockBackup -Destination $pubspecLock -Force
        }
        finally {
            Remove-Item -LiteralPath $pubspecLockBackup -Force -ErrorAction SilentlyContinue
        }
    }
    $timer.Stop()
    Write-Host "Elapsed time: $([Math]::Round($timer.Elapsed.TotalSeconds, 1)) seconds"
    Pop-Location
}
