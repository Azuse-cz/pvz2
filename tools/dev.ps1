[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Command = "doctor",

    [Parameter(Position = 1)]
    [string]$Arg = ""
)

# PVZ2同人 · 工程命令入口
# 用法：.\tools\dev.ps1 <command>
#   doctor    环境自检（不是验收）
#   status    git status
#   diff      改动摘要
#   check     A2 无头编辑器加载 / 导入
#   validate  A4 数据目录回归（断言数量以本次实际输出为准）
#   test_music A4 音乐分层骨架（13 项：状态解析 / BGM 优先链 / 回退）
#   test      A3 战斗冒烟（断言数量以本次实际输出为准）
#   sun       A3 阳光流程回归（断言数量以本次实际输出为准）
#   stage     A3 僵尸部件阶段回归（64 项：出生点 / 重叠遮挡排名 / 跨格不跳 / 完全重叠稳定 / 小推车层次与皮肤挂载 / 断臂容器 / 掉头 / 掉落（含整组尺寸）/ 防具三档）
#   con       A3 调试指令栏回归（77 项：give sun|food / 叶绿素大招 / cd / spawn（僵尸/叶绿素/阳光）/ summon / planting / kill / slow / mower on|off / 补全 / 历史）
#   flow      A3 关卡流程回归（选卡裁剪/飞入/运镜后拉 UI/观察场景/开场字幕/波次条（含最后一面旗升起）/整卡缩放/选卡面板下沉/小推车节流/胜负；断言数随运行条件浮动）
#   world     A3 世界/关卡 MVP 回归（38 项：世界表一致性 / 解锁规则 / 进度存档往返）
#   armor     A3 防具标志位回归（26 项：位值对齐 P01 / 槽位过滤越过手持盾 / 材质 / 行为位）
#   giant     A3 巨人僵尸回归（59 项：能被 spawn / 两段动作由动画结束驱动 / 砸击 / 投掷 / 0.5 隐藏手臂+头、整条手臂按组掉落、不流血 / imp 扔出后隐藏 / 轨道接口在组件上）
#   nut       A3 坚果回归（38 项：3000 血 / 待机 idle+idle2 轮流 / 4 个损伤点 / 开大装 3000 铁甲三档 / 卡片）
#   choy      A3 菜问回归（24 项：0.3 秒一拳 / 判定读 HitBox / 5 种招式 / 击退 / 开大范围连打）
#   all       import + test_data + test_smoke + test_sun + test_stage + test_console + test_flow + test_events + test_cabbage + test_armor + test_gargantuar + test_newspaper + test_wallnut + test_bonkchoy + test_flag（不含 world）
#   guard     场景/清单哈希守卫（当前 NOT CONFIGURED）
#   report    生成交付报告骨架到 .agent-reports/
#
# 所有命令的真实参数来自 config/dev-workflow.json，本脚本不硬编码引擎路径。

$ErrorActionPreference = "Stop"

# Godot 的日志是 UTF-8；不设这两项，中文在 GBK 控制台会被解码成乱码。
try {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $OutputEncoding = [Text.Encoding]::UTF8
} catch { }

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ConfigPath = Join-Path $RepoRoot "config/dev-workflow.json"
$ReportDir = Join-Path $RepoRoot ".agent-reports"
$script:LastExitCode = 0

function Write-Status($State, $Message) {
    Write-Output ("[{0}] {1}" -f $State, $Message)
}

function Get-Config {
    if (!(Test-Path $ConfigPath)) { throw "缺少配置文件：$ConfigPath" }
    return (Get-Content -Raw -Encoding UTF8 $ConfigPath | ConvertFrom-Json)
}

function Get-Godot($Cfg) {
    if ($Cfg.environment -ne $null) {
        $configured = [string]$Cfg.environment.godot_executable
        if ($configured -ne "" -and (Test-Path $configured)) { return $configured }
    }
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if (!$cmd) { $cmd = Get-Command godot4 -ErrorAction SilentlyContinue }
    if ($cmd) { return $cmd.Source }
    return $null
}

function Expand-Token([string]$Text, [string]$GodotPath) {
    $out = $Text.Replace("{PROJECT}", $RepoRoot)
    if ($GodotPath -ne $null -and $GodotPath -ne "") {
        $out = $out.Replace("{GODOT}", $GodotPath)
    }
    return $out
}

function Get-CommandDef($Cfg, [string]$Name) {
    $names = $Cfg.commands.PSObject.Properties.Name
    if ($names -contains $Name) { return $Cfg.commands.$Name }
    return $null
}

# 执行配置里的一条命令。输出原样打到控制台，退出码写入 $script:LastExitCode。
function Invoke-DefinedCommand($Cfg, [string]$Name, [string]$GodotPath) {
    $def = Get-CommandDef $Cfg $Name
    if ($def -eq $null) {
        Write-Status "NOT CONFIGURED" "config.commands 中没有 $Name"
        $script:LastExitCode = 3
        return
    }

    $argv = @()
    foreach ($a in $def.argv) { $argv += (Expand-Token ([string]$a) $GodotPath) }
    if ($argv.Count -eq 0) {
        Write-Status "NOT CONFIGURED" "$Name 的 argv 为空"
        $script:LastExitCode = 3
        return
    }

    $exe = $argv[0]
    $rest = @()
    if ($argv.Count -gt 1) { $rest = @($argv | Select-Object -Skip 1) }

    if ($exe -eq "") {
        Write-Status "BLOCKED" "$Name 需要 Godot 可执行文件，但未配置也未在 PATH 找到"
        $script:LastExitCode = 2
        return
    }
    if (!(Get-Command $exe -ErrorAction SilentlyContinue) -and !(Test-Path $exe)) {
        Write-Status "BLOCKED" "可执行文件不存在：$exe"
        $script:LastExitCode = 2
        return
    }

    Write-Output ("COMMAND: {0} {1}" -f $exe, ($rest -join " "))
    Push-Location $RepoRoot
    $code = 1
    # 严格模式：命令定义里出现 timeout_sec / fail_on / expect 任一字段时启用。
    # 目的：把"进程挂死"和"脚本报错但退出码 0"这两种假通过变成确定的 FAIL。
    $strict = ($null -ne $def.timeout_sec) -or ($null -ne $def.fail_on) -or ($null -ne $def.expect)
    # 用 .NET 进程对象跑外部命令，而不是 `& exe`：
    # Godot 的 console 版在输出被重定向时会派生进程并让调用方立刻返回，
    # $LASTEXITCODE 会停留在上一个命令的值（表现为"测试失败却 PASS"）。
    # 进程对象 + WaitForExit 能拿到真实退出码；stderr 不接管，直接显示在控制台。
    $argLine = ($rest | ForEach-Object {
        $a = [string]$_
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }) -join ' '
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = $argLine
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $strict
        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($strict) {
            $soTask = $proc.StandardOutput.ReadToEndAsync()
            $seTask = $proc.StandardError.ReadToEndAsync()
            $ms = 0
            if ($null -ne $def.timeout_sec) { $ms = [int]$def.timeout_sec * 1000 }
            $exited = $true
            if ($ms -gt 0) { $exited = $proc.WaitForExit($ms) } else { $proc.WaitForExit() }
            if (-not $exited) {
                try { $proc.Kill() } catch { }
                $code = 124
            } else {
                $code = $proc.ExitCode
            }
            $outText = ""
            $errText = ""
            try { $outText = $soTask.Result } catch { }
            try { $errText = $seTask.Result } catch { }
            if ($outText -ne "") { Write-Output $outText.TrimEnd() }
            if ($errText -ne "") { Write-Output $errText.TrimEnd() }
            $joined = "$outText`n$errText"
            $why = @()
            if ($code -eq 124) { $why += ("进程超时 {0}s 未退出（多半是脚本报错后卡住）" -f $def.timeout_sec) }
            foreach ($pat in @($def.fail_on)) {
                if ($pat -and ($joined -match [string]$pat)) { $why += ("输出命中禁止模式 /" + $pat + "/") }
            }
            if ($null -ne $def.expect) {
                if (-not ($outText -match [string]$def.expect)) { $why += ("缺少通过标记 /" + $def.expect + "/") }
            }
            if ($why.Count -gt 0) {
                if ($code -eq 0) { $code = 1 }
                Write-Status "DETAIL" ($why -join "；")
            }
        } else {
            $outText = $proc.StandardOutput.ReadToEnd()
            $proc.WaitForExit()
            if ($outText -ne $null -and $outText -ne "") { Write-Output $outText.TrimEnd() }
            $code = $proc.ExitCode
        }
    } finally {
        Pop-Location
    }

    if ($code -eq 0) {
        Write-Status "PASS" ("{0}（exit 0）" -f $Name)
    } else {
        Write-Status "FAIL" ("{0}（exit {1}）" -f $Name, $code)
    }
    Write-Status "INFO" ([string]$def.purpose)
    $script:LastExitCode = $code
}

function Git-Available {
    return [bool](Get-Command git -ErrorAction SilentlyContinue)
}

function Invoke-GitStatus {
    if (!(Git-Available)) { Write-Status "BLOCKED" "未找到 git"; $script:LastExitCode = 2; return }
    Push-Location $RepoRoot
    try {
        git status --short
        if ($LASTEXITCODE -ne 0) {
            Write-Status "FAIL" "git status 失败"
            $script:LastExitCode = 1
            return
        }
    } finally { Pop-Location }
    $script:LastExitCode = 0
}

function Invoke-GitDiff {
    if (!(Git-Available)) { Write-Status "BLOCKED" "未找到 git"; $script:LastExitCode = 2; return }
    Push-Location $RepoRoot
    try {
        git diff --stat
        git status --short
    } finally { Pop-Location }
    $script:LastExitCode = 0
}

function Invoke-Doctor($Cfg, [string]$GodotPath) {
    Write-Output ("PROJECT : {0}" -f $RepoRoot)
    Write-Status "INFO" ("project.godot: {0}" -f (Test-Path (Join-Path $RepoRoot "project.godot")))
    Write-Status "INFO" ("config   : {0} (schema {1})" -f $ConfigPath, $Cfg.schema_version)
    Write-Status "INFO" ("git      : {0}" -f (Git-Available))

    if ($GodotPath -ne $null -and $GodotPath -ne "") {
        Write-Status "INFO" ("godot    : {0}" -f $GodotPath)
        & $GodotPath --version
        if ($LASTEXITCODE -ne 0) { Write-Status "FAIL" "Godot 版本查询失败" }
    } else {
        Write-Status "BLOCKED" "未配置 godot_executable，且 PATH 中没有 godot / godot4"
    }

    if (Get-Command python -ErrorAction SilentlyContinue) {
        Write-Status "INFO" "python   : 可用（守卫脚本需要）"
    } else {
        Write-Status "INFO" "python   : 不可用（守卫脚本会跳过）"
    }

    $guardScript = Join-Path $RepoRoot "tools/restamp_scene_hash.py"
    if (Test-Path $guardScript) {
        Write-Status "INFO" "guard    : 脚本存在"
    } else {
        Write-Status "NOT CONFIGURED" "guard    : tools/restamp_scene_hash.py 不存在，提交守卫为空转（TD-001）"
    }

    Write-Status "INFO" "本命令只做环境诊断，不代表项目通过验收。"
    $script:LastExitCode = 0
}

function Invoke-Report($Cfg, [string]$GodotPath) {
    New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $path = Join-Path $ReportDir ("report-{0}.md" -f $stamp)

    $status = "(git 不可用)"
    if (Git-Available) {
        Push-Location $RepoRoot
        try { $status = (git status --short | Out-String) } finally { Pop-Location }
    }

    $head = "(unknown)"
    if (Git-Available) {
        Push-Location $RepoRoot
        try { $head = (git rev-parse --short HEAD | Out-String).Trim() } finally { Pop-Location }
    }

    # 用 [char]96 拼代码围栏，避免在 here-string 里写反引号被当成转义符
    $fence = ([string][char]96) * 3

    $template = @"
# Agent Run Report

- Time: $(Get-Date -Format o)
- Project: $RepoRoot
- HEAD: $head

## Git status
$fence
$status
$fence

## Checks

逐条填写，状态只能是 PASS / FAIL / BLOCKED / NOT RUN / NOT CONFIGURED。
不要因为本文件生成就推断任何检查通过。

- [ ] check（A2 无头编辑器）：
- [ ] validate（A4 数据）：
- [ ] test（A3 冒烟）：
- [ ] 人工视觉（A5）：

## Changes
列出修改文件，并说明架构影响（数据 / 框架 / 战斗 / 美术 / UI 哪一层）。

## Unverified
明确列出未执行的检查与未验证的行为（视觉、手感、其它平台）。

## Risks
剩余风险与新增/更新的 TD 编号。
"@

    Set-Content -Path $path -Value $template -Encoding UTF8
    Write-Status "PASS" ("报告骨架已生成：{0}" -f $path)
    $script:LastExitCode = 0
}

# ------------------------------------------------------------------
# 主分发
# ------------------------------------------------------------------

try {
    $cfg = Get-Config
    $godot = Get-Godot $cfg
    $rc = 0

    switch ($Command.ToLower()) {
        "doctor"   { Invoke-Doctor $cfg $godot; $rc = $script:LastExitCode }
        "status"   { Invoke-GitStatus; $rc = $script:LastExitCode }
        "diff"     { Invoke-GitDiff; $rc = $script:LastExitCode }
        "report"   { Invoke-Report $cfg $godot; $rc = $script:LastExitCode }
        "check"    { Invoke-DefinedCommand $cfg "import" $godot; $rc = $script:LastExitCode }
        "import"   { Invoke-DefinedCommand $cfg "import" $godot; $rc = $script:LastExitCode }
        "validate" { Invoke-DefinedCommand $cfg "test_data" $godot; $rc = $script:LastExitCode }
        "test"     { Invoke-DefinedCommand $cfg "test_smoke" $godot; $rc = $script:LastExitCode }
        "sun"      { Invoke-DefinedCommand $cfg "test_sun" $godot; $rc = $script:LastExitCode }
        "flow"     { Invoke-DefinedCommand $cfg "test_flow" $godot; $rc = $script:LastExitCode }
        "events"   { Invoke-DefinedCommand $cfg "test_events" $godot; $rc = $script:LastExitCode }
        "stage"    { Invoke-DefinedCommand $cfg "test_stage" $godot; $rc = $script:LastExitCode }
        "con"      { Invoke-DefinedCommand $cfg "test_console" $godot; $rc = $script:LastExitCode }
        "cabbage"  { Invoke-DefinedCommand $cfg "test_cabbage" $godot; $rc = $script:LastExitCode }
        "armor"    { Invoke-DefinedCommand $cfg "test_armor" $godot; $rc = $script:LastExitCode }
        "giant"    { Invoke-DefinedCommand $cfg "test_gargantuar" $godot; $rc = $script:LastExitCode }
        "newspaper" { Invoke-DefinedCommand $cfg "test_newspaper" $godot; $rc = $script:LastExitCode }
        "nut"      { Invoke-DefinedCommand $cfg "test_wallnut" $godot; $rc = $script:LastExitCode }
        "choy"     { Invoke-DefinedCommand $cfg "test_bonkchoy" $godot; $rc = $script:LastExitCode }
        "flag"     { Invoke-DefinedCommand $cfg "test_flag" $godot; $rc = $script:LastExitCode }
        "world"    { Invoke-DefinedCommand $cfg "test_world" $godot; $rc = $script:LastExitCode }
        "guard"    {
            $guardScript = Join-Path $RepoRoot "tools/restamp_scene_hash.py"
            if (!(Test-Path $guardScript)) {
                Write-Status "NOT CONFIGURED" "guard 已跳过：tools/restamp_scene_hash.py 不存在（TD-001）"
                $rc = 3
            } else {
                Invoke-DefinedCommand $cfg "guard" $godot
                $rc = $script:LastExitCode
            }
        }
        "all"      {
            Invoke-DefinedCommand $cfg "import" $godot
            $rc = $script:LastExitCode
            Invoke-DefinedCommand $cfg "test_data" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_smoke" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_sun" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_stage" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_console" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_flow" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_events" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_cabbage" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_armor" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_gargantuar" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_newspaper" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_wallnut" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_bonkchoy" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            Invoke-DefinedCommand $cfg "test_flag" $godot
            if ($script:LastExitCode -ne 0) { $rc = $script:LastExitCode }
            if ($rc -eq 0) { Write-Status "PASS" "A2 + A4 + A3 全部通过（仅限命令覆盖的范围）" }
        }
        "help"     {
            Write-Output "用法：.\tools\dev.ps1 <doctor|status|diff|check|validate|test|sun|stage|con|flow|events|cabbage|armor|giant|newspaper|nut|choy|flag|world|all|guard|report>"
            Write-Output "也可直接传 config.commands 中的命令名（例如 test_music、test_world）；完整测试入口见 docs/TEST_MATRIX.md。"
            Write-Output "注意：world / test_music 不属于 all；all = 1 个 import 检查 + 14 个场景测试。"
            $rc = 0
        }
        default {
            if ((Get-CommandDef $cfg $Command) -ne $null) {
                Invoke-DefinedCommand $cfg $Command $godot
                $rc = $script:LastExitCode
            } else {
                Write-Status "NOT CONFIGURED" ("未知命令：{0}；用 help 查看可用命令" -f $Command)
                $rc = 3
            }
        }
    }

    exit $rc
} catch {
    Write-Status "FAIL" $_.Exception.Message
    exit 1
}
