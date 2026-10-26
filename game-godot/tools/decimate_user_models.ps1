# 把用户提供的大模型（素材\*.glb）减面后接进工程 assets\models\imported\user\。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\decimate_user_models.ps1

param(
    [string]$SrcDir = "F:\Projectsz\THE BACKROOMS\素材",
    [string]$ProjectDir = "F:\Projectsz\THE BACKROOMS\项目\Backrooms-main\Backrooms-main\game-godot",
    [string]$Blender = "E:\Programz\blender\blender.exe",
    [int]$MaxTex = 1024
)

$ErrorActionPreference = "Stop"
$script = Join-Path $ProjectDir "tools\decimate_glb.py"
$outRoot = Join-Path $ProjectDir "assets\models\imported\user"
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null

# 源文件名 -> @(输出名, 减面比例)
# 比例是按"目标大约 15~25 万三角面"估的
$jobs = @(
    @{ src = "hazmat_guy_-_backrooms_explorer.glb";      out = "user_player.glb";  ratio = 0.12 },
    @{ src = "hotel_hall.glb";                            out = "user_hotelhall.glb"; ratio = 0.08 },
    @{ src = "2022_ford_kuga_phev_st-line.glb";           out = "user_car.glb";     ratio = 0.25 },
    @{ src = "true_level_94_house.glb";                   out = "user_house94.glb"; ratio = 0.6 },
    # 剥皮者：7.9 万三角面 -> 约 2.8 万
    @{ src = "escape_the_backrooms_skinstealer (1).glb";  out = "user_skinstealer.glb"; ratio = 0.35 },
    # Level 4 录音室：174 MB，面数极高，压得很狠
    @{ src = "rec_room_-_backrooms_level_4.glb";           out = "user_recroom.glb"; ratio = 0.03 }
)

$ok = 0; $fail = @()
foreach ($j in $jobs) {
    $s = Join-Path $SrcDir $j.src
    if (-not (Test-Path $s)) { Write-Output "  [缺文件] $($j.src)"; $fail += $j.src; continue }
    $o = Join-Path $outRoot $j.out
    $log = Join-Path $env:TEMP ("decimate_" + $j.out + ".log")
    Write-Output "[处理] $($j.src)  ratio=$($j.ratio)"
    & $Blender --background --factory-startup --python $script -- `
        $s $o $j.ratio "" $MaxTex *> $log
    if ((Test-Path $o) -and ((Get-Item $o).Length -gt 0)) {
        $ok++
        Write-Output ("  [OK] {0,-22} {1,8:N0} KB" -f $j.out, ((Get-Item $o).Length / 1KB))
    } else {
        $fail += $j.src
        Write-Output "  [失败] 见 $log"
    }
}
Write-Output ""
Write-Output "成功 $ok / 失败 $($fail.Count)"
if ($fail.Count -gt 0) { Write-Output ("失败: " + ($fail -join ", ")) }
