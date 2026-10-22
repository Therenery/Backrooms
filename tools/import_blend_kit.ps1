# 把模块化 .blend 套件（裸 .blend 文件、带共享 textures/ 目录）转成 Godot 可用的 .glb
#
# 与 import_blend_packs.ps1 的区别：那个处理 *.blend.zip（每包一个 zip），
# 这个处理**已经解压好的**套件目录（39 个 .blend + 一个共享的 textures/）。
#
# 用法：
#   pwsh -File tools/import_blend_kit.ps1 -SrcDir "<套件根目录>" -Name backrooms_kit

param(
    [Parameter(Mandatory=$true)][string]$SrcDir,
    [Parameter(Mandatory=$true)][string]$Name,
    [string]$ProjectDir = "F:\Projectsz\THE BACKROOMS\项目\Backrooms-main\Backrooms-main\game-godot",
    [string]$Blender = "E:\Programz\blender\blender.exe",
    [int]$MaxTex = 1024
)

$ErrorActionPreference = "Stop"

$script  = Join-Path $ProjectDir "tools\convert_blend_to_glb.py"
$outRoot = Join-Path $ProjectDir "assets\models\imported\$Name"
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null

if (-not (Test-Path $SrcDir)) { Write-Error "找不到源目录: $SrcDir"; exit 1 }

# 套件里贴图通常在一个共享的 textures/ 目录（可能在上一层）
$texDir = Join-Path $SrcDir "textures"
if (-not (Test-Path $texDir)) {
    $parent = Split-Path $SrcDir -Parent
    if (Test-Path (Join-Path $parent "textures")) { $texDir = Join-Path $parent "textures" }
}

$blends = Get-ChildItem $SrcDir -Recurse -Filter "*.blend" -File | Sort-Object FullName
Write-Output "找到 $($blends.Count) 个 .blend（贴图目录: $texDir）"

$ok = 0; $fail = @()
foreach ($blend in $blends) {
    # 用相对路径当名字，避免不同子目录里的同名部件互相覆盖
    $rel = $blend.FullName.Substring($SrcDir.Length).TrimStart('\','/')
    $stem = ($rel -replace "\.blend$", "") -replace '[\\/]', '__'
    $glb = Join-Path $outRoot "$stem.glb"
    $log = Join-Path $env:TEMP "kitblend_$stem.log"

    & $Blender --background --factory-startup --python $script -- `
        $blend.FullName $glb $texDir $MaxTex *> $log

    if ((Test-Path $glb) -and ((Get-Item $glb).Length -gt 0)) {
        $ok++
        Write-Output ("  [OK]   {0,-46} {1,7:N0} KB" -f $stem, ((Get-Item $glb).Length/1KB))
    } else {
        $fail += $stem
        Write-Output "  [失败] $stem  （见 $log）"
    }
}

Write-Output ""
Write-Output "成功 $ok / 失败 $($fail.Count)"
if ($fail.Count -gt 0) { Write-Output ("失败列表: " + ($fail -join ", ")) }
Write-Output "输出目录: $outRoot"
