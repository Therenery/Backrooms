# 批量把工作区里的 *.blend.zip 转成 Godot 可用的 .glb
#   - 解压到临时目录
#   - 用 Blender 把贴图重映射、降到 1K、导出内嵌 JPEG 的 glb
#   - 结果放进 assets/models/imported/<name>/<name>.glb
# 用法：pwsh -File tools/import_blend_packs.ps1

param(
    [string]$SrcDir = "F:\Projectsz\THE BACKROOMS",
    [string]$ProjectDir = "F:\Projectsz\THE BACKROOMS\Backrooms-main\Backrooms-main\game-godot",
    [string]$Blender = "E:\Programz\blender\blender.exe",
    [int]$MaxTex = 1024
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression.FileSystem

$script = Join-Path $ProjectDir "tools\convert_blend_to_glb.py"
$outRoot = Join-Path $ProjectDir "assets\models\imported"
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null

$zips = Get-ChildItem $SrcDir -Filter "*.blend.zip" -File | Sort-Object Name
Write-Output "找到 $($zips.Count) 个 .blend.zip"

$ok = 0
$fail = @()
foreach ($zip in $zips) {
    $stem = $zip.Name -replace "\.blend\.zip$", ""
    $stage = Join-Path $env:TEMP "blendstage\$stem"
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $stage | Out-Null

    # 解压
    try {
        $z = [System.IO.Compression.ZipFile]::OpenRead($zip.FullName)
        foreach ($e in $z.Entries) {
            if ($e.Name -eq "") { continue }
            $dest = Join-Path $stage $e.FullName
            New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
        }
        $z.Dispose()
    } catch {
        Write-Output "  [解压失败] $stem : $($_.Exception.Message)"
        $fail += $stem
        continue
    }

    $blend = Get-ChildItem $stage -Filter "*.blend" -File | Select-Object -First 1
    if ($null -eq $blend) {
        Write-Output "  [没有 .blend] $stem"
        $fail += $stem
        continue
    }
    $texDir = Join-Path $stage "textures"
    $outDir = Join-Path $outRoot $stem
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $glb = Join-Path $outDir "$stem.glb"

    & $Blender --background --factory-startup --python $script -- `
        $blend.FullName $glb $texDir $MaxTex *> (Join-Path $stage "blender.log")

    if ((Test-Path $glb) -and ((Get-Item $glb).Length -gt 1024)) {
        $mb = [math]::Round((Get-Item $glb).Length / 1MB, 2)
        Write-Output "  [OK] $stem  $mb MB"
        $ok++
    } else {
        Write-Output "  [失败] $stem （见 $stage\blender.log）"
        $fail += $stem
    }
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output ""
Write-Output "== 完成：成功 $ok / $($zips.Count) =="
if ($fail.Count -gt 0) { Write-Output "失败: $($fail -join ', ')" }
$total = (Get-ChildItem $outRoot -Recurse -File | Measure-Object Length -Sum).Sum
Write-Output ("输出总体积: {0:N1} MB -> {1}" -f ($total / 1MB), $outRoot)
