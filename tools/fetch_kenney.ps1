# 从 kenney.nl 抓取并下载 CC0 资源包。
#
# kenney.nl 的下载按钮是 JS 生成的，但真实 zip 直链就写在页面的
# `#inline-download` 区块里，形如：
#   https://kenney.nl/media/pages/assets/<slug>/<hash-timestamp>/kenney_<slug>.zip
# 所以可以直接正则抠出来下载。
#
# 用法：
#   pwsh -File tools/fetch_kenney.ps1 -Slugs furniture-kit,blocky-characters
#   pwsh -File tools/fetch_kenney.ps1 -List3D          # 只列出 3D 分类里有哪些包

param(
    [string[]]$Slugs = @(),
    [switch]$List3D,
    [string]$OutDir = "F:\Projectsz\THE BACKROOMS\临时\下载\kenney"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Get-KenneyAssetSlugs3D {
    $r = Invoke-WebRequest -Uri "https://kenney.nl/assets/category:3D" -UserAgent $UA -TimeoutSec 90 -UseBasicParsing
    $m = [regex]::Matches($r.Content, 'href="/assets/([a-z0-9\-]+)"')
    return ($m | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
}

if ($List3D) {
    Write-Output "=== kenney.nl 3D 分类下的资源包 ==="
    Get-KenneyAssetSlugs3D | ForEach-Object { Write-Output "  $_" }
    exit 0
}

if ($Slugs.Count -eq 0) {
    Write-Error "没给 -Slugs，也没给 -List3D"
    exit 1
}

$ok = 0; $fail = @()
foreach ($slug in $Slugs) {
    $page = "https://kenney.nl/assets/$slug"
    try {
        $r = Invoke-WebRequest -Uri $page -UserAgent $UA -TimeoutSec 90 -UseBasicParsing
    } catch {
        Write-Output "  [页面失败] $slug : $($_.Exception.Message)"
        $fail += $slug; continue
    }
    # 抠出 kenney_<slug>.zip 的直链
    $m = [regex]::Match($r.Content, "https://kenney\.nl/media/pages/assets/[^'\`"]*/kenney_[^'\`"]*\.zip")
    if (-not $m.Success) {
        Write-Output "  [没有直链] $slug"
        $fail += $slug; continue
    }
    $url = $m.Value
    $dst = Join-Path $OutDir ("kenney_" + $slug + ".zip")
    try {
        Invoke-WebRequest -Uri $url -OutFile $dst -UserAgent $UA -TimeoutSec 300
        $kb = [math]::Round((Get-Item $dst).Length / 1KB)
        Write-Output ("  [OK] {0,-28} {1,8} KB" -f $slug, $kb)
        $ok++
    } catch {
        Write-Output "  [下载失败] $slug : $($_.Exception.Message)"
        $fail += $slug
    }
}
Write-Output ""
Write-Output "成功 $ok / 失败 $($fail.Count)"
if ($fail.Count -gt 0) { Write-Output ("失败: " + ($fail -join ", ")) }
Write-Output "输出目录: $OutDir"
