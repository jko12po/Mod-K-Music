<#
.SYNOPSIS
  把上游原作者（kgka_Music_hl）的新改动融合进本地魔改版。

.DESCRIPTION
  流程：
   1. 读取 tool/upstream_sync.json 里记录的「上次已融合的上游提交」作为基线 BaseRef；
   2. 下载上游 BaseRef 与 TargetRef（默认 master）的 zip 到缓存目录并解压；
   3. 逐文件比对并三方融合：
        - 上游新增且本地没有        -> 直接采用上游版本
        - 本地 == 基线（本地没改过） -> 直接用上游版本覆盖 / 删除
        - 本地 == 上游（已经一致）   -> 跳过
        - 两边都改过                -> git merge-file 三方合并，冲突标记写入本地文件
        - player_controller.dart    -> 本地魔改重灾区，不自动覆盖；
                                       合并尝试写到缓存目录，按 tool/merge_upstream_notes.md 重贴本地特性
   4. 无冲突时跑 dart analyze + flutter test --no-pub，通过后把 upstream_sync.json
      的 baseRef 更新成本次目标提交；下次直接再跑本脚本即可。
   5. 运行前要求 git 工作区干净，并自动在当前 HEAD 打 backup-pre-merge-<时间> 标签。

.PARAMETER TargetRef
  上游目标引用，默认 master；也可以是 tag（如 v3.5.0）或 commit sha。

.PARAMETER BaseRef
  上游基线引用；默认取 tool/upstream_sync.json 的 baseRef。

.PARAMETER Repo
  上游 GitHub 仓库，默认 umr-xiaomai/kgka_Music_hl。

.PARAMETER DryRun
  只报告分类结果，不改动任何文件。

.PARAMETER NoVerify
  融合完成后跳过 dart analyze / flutter test。

.PARAMETER CacheDir
  下载缓存目录，默认 %TEMP%\opencode\upstream_merge。

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1 -TargetRef v3.5.0

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [string]$TargetRef = 'master',
  [string]$BaseRef = '',
  [string]$Repo = 'umr-xiaomai/kgka_Music_hl',
  [switch]$DryRun,
  [switch]$NoVerify,
  [string]$CacheDir = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$toolDir = $PSScriptRoot
$repoRoot = Split-Path -Parent $toolDir
$statePath = Join-Path $toolDir 'upstream_sync.json'
$notesPath = Join-Path $toolDir 'merge_upstream_notes.md'
if (-not $CacheDir) { $CacheDir = Join-Path $env:TEMP 'opencode\upstream_merge' }
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# 本地魔改重灾区：上游一改就需以目标版本为基、按 notes 手工重贴本地特性
$ManualRebuild = @('lib/controllers/player_controller.dart')

function Write-Step([string]$msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Note([string]$msg) { Write-Host "    $msg" }
function Write-Problem([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }

function Get-Fingerprint([string]$path) {
  $bytes = [IO.File]::ReadAllBytes($path)
  $probe = [Math]::Min($bytes.Length, 8192)
  $binary = $false
  for ($i = 0; $i -lt $probe; $i++) {
    if ($bytes[$i] -eq 0) { $binary = $true; break }
  }
  $sha = [Security.Cryptography.SHA256]::Create()
  if (-not $binary) {
    try {
      $strict = New-Object System.Text.UTF8Encoding($false, $true)
      $text = $strict.GetString($bytes)
      if ($text.Length -gt 0 -and [int]$text[0] -eq 0xFEFF) {
        $text = $text.Substring(1)
      }
      $text = $text.Replace("`r`n", "`n")
      $norm = $utf8NoBom.GetBytes($text)
      return [BitConverter]::ToString($sha.ComputeHash($norm)).Replace('-', '')
    } catch {
      # 非 UTF-8 文本，按二进制处理
    }
  }
  return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
}

function Get-TreeMap([string]$root) {
  $map = @{}
  if (-not (Test-Path -LiteralPath $root)) { return $map }
  $di = New-Object IO.DirectoryInfo($root)
  $base = $di.FullName.TrimEnd('\')
  $prefixLen = $base.Length + 1
  foreach ($f in $di.EnumerateFiles('*', 'AllDirectories')) {
    $rel = $f.FullName.Substring($prefixLen).Replace('\', '/')
    if ($rel.StartsWith('__MACOSX/')) { continue }
    $map[$rel] = Get-Fingerprint $f.FullName
  }
  return $map
}

function Get-UpstreamZip([string]$ref) {
  $safe = ($ref -replace '[^A-Za-z0-9._-]', '_')
  $zip = Join-Path $CacheDir ($safe + '.zip')
  if (-not (Test-Path -LiteralPath $zip)) {
    $url = "https://codeload.github.com/$Repo/zip/$ref"
    Write-Step "下载 $url"
    $ProgressPreference = 'SilentlyContinue'
    try {
      Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 900
    } catch {
      Remove-Item -LiteralPath $zip -ErrorAction SilentlyContinue
      throw "下载失败：$url（$($_.Exception.Message)）"
    }
  } else {
    Write-Note "使用缓存 $zip"
  }
  $extractRoot = Join-Path $CacheDir ('extract\' + $safe)
  if (-not (Test-Path -LiteralPath $extractRoot)) {
    New-Item -ItemType Directory -Force -Path $extractRoot | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $extractRoot -Force
  }
  $dirs = @(Get-ChildItem -LiteralPath $extractRoot -Directory)
  if ($dirs.Count -ne 1) { throw "解压目录结构异常：$extractRoot" }
  return $dirs[0].FullName
}

function Copy-NormalizedText([string]$src, [string]$dst) {
  $bytes = [IO.File]::ReadAllBytes($src)
  $strict = New-Object System.Text.UTF8Encoding($false, $true)
  $text = $strict.GetString($bytes)
  if ($text.Length -gt 0 -and [int]$text[0] -eq 0xFEFF) { $text = $text.Substring(1) }
  $text = $text.Replace("`r`n", "`n")
  [IO.File]::WriteAllText($dst, $text, $utf8NoBom)
}

# 三方合并：结果写入 $outPath，返回冲突块数量（0 表示干净合并）；二进制/非 UTF-8 会抛异常
function Invoke-ThreeWayMerge([string]$basePath, [string]$oursPath, [string]$theirsPath, [string]$outPath) {
  $tmp = Join-Path $CacheDir ('work\' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    $b = Join-Path $tmp 'base'
    $o = Join-Path $tmp 'ours'
    $t = Join-Path $tmp 'theirs'
    Copy-NormalizedText $basePath $b
    Copy-NormalizedText $oursPath $o
    Copy-NormalizedText $theirsPath $t
    $ErrorActionPreference = 'Continue'
    & git merge-file -L local -L upstream-base -L upstream-target $o $b $t 2>$null | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -lt 0 -or $code -gt 1000) { throw "git merge-file 失败（exit=$code），可能是二进制文件" }
    [IO.File]::WriteAllText($outPath, [IO.File]::ReadAllText($o, $utf8NoBom), $utf8NoBom)
    return $code
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
}

# ---------- 前置检查 ----------
if (-not (Test-Path -LiteralPath $statePath)) { throw "缺少状态文件：$statePath" }
$state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $BaseRef) { $BaseRef = [string]$state.baseRef }
if (-not $BaseRef) { throw '未指定 -BaseRef，且 upstream_sync.json 中没有 baseRef' }

if (-not $DryRun) {
  Push-Location $repoRoot
  try {
    $dirty = @(git status --porcelain)
    if ($dirty.Count -gt 0) {
      throw '工作区不干净：请先 commit / stash（或加 -DryRun 仅预览分类）'
    }
    $tag = 'backup-pre-merge-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    git tag $tag
    Write-Note "已给当前 HEAD 打备份标签：$tag"
  } finally {
    Pop-Location
  }
}

if ($BaseRef -eq $TargetRef) {
  Write-Step "BaseRef 与 TargetRef 相同（$BaseRef），没有可融合的新改动。"
  exit 0
}

# ---------- 拉取上游两份快照 ----------
$baseRoot = Get-UpstreamZip $BaseRef
$targetRoot = Get-UpstreamZip $TargetRef
Write-Step "建立文件指纹：$BaseRef -> $TargetRef"
$baseMap = Get-TreeMap $baseRoot
$targetMap = Get-TreeMap $targetRoot

$changes = New-Object Collections.Generic.List[object]
foreach ($rel in $targetMap.Keys) {
  if (-not $baseMap.ContainsKey($rel)) {
    $changes.Add([pscustomobject]@{ Rel = $rel; Kind = 'ADD' })
  } elseif ($baseMap[$rel] -ne $targetMap[$rel]) {
    $changes.Add([pscustomobject]@{ Rel = $rel; Kind = 'MOD' })
  }
}
foreach ($rel in $baseMap.Keys) {
  if (-not $targetMap.ContainsKey($rel)) {
    $changes.Add([pscustomobject]@{ Rel = $rel; Kind = 'DEL' })
  }
}
$sorted = @($changes | Sort-Object Rel)
if ($sorted.Count -eq 0) {
  Write-Step "上游 $BaseRef..$TargetRef 没有文件级改动。"
  exit 0
}
Write-Step "上游改动文件数：$($sorted.Count)（$BaseRef -> $TargetRef）"

$mergeDir = Join-Path $CacheDir 'manual'
if (-not $DryRun) { New-Item -ItemType Directory -Force -Path $mergeDir | Out-Null }
$manualList = New-Object Collections.Generic.List[string]
$conflictList = New-Object Collections.Generic.List[string]
$autoMerged = New-Object Collections.Generic.List[string]

# ---------- 逐文件处理 ----------
foreach ($c in $sorted) {
  $rel = $c.Rel
  $localPath = Join-Path $repoRoot ($rel.Replace('/', '\'))
  $baseFile = Join-Path $baseRoot ($rel.Replace('/', '\'))
  $targetFile = Join-Path $targetRoot ($rel.Replace('/', '\'))
  $exists = Test-Path -LiteralPath $localPath -PathType Leaf
  $localFp = ''
  if ($exists) { $localFp = Get-Fingerprint $localPath }
  $status = ''
  $flag = ''

  if ($c.Kind -eq 'ADD') {
    if (-not $exists) {
      $status = '新增：采用上游版本'
      if (-not $DryRun) {
        $parent = Split-Path -Parent $localPath
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $targetFile -Destination $localPath -Force
      }
    } elseif ($localFp -eq $targetMap[$rel]) {
      $status = '已一致：跳过'
    } else {
      $status = '上游新增但本地已有同名文件：保留本地，请人工比对'
      $flag = 'manual'
      $manualList.Add($rel)
    }
  } elseif ($c.Kind -eq 'DEL') {
    if (-not $exists) {
      $status = '本地已不存在：跳过'
    } elseif ($localFp -eq $baseMap[$rel]) {
      $status = '上游已删除且本地未改：删除本地文件'
      if (-not $DryRun) { Remove-Item -LiteralPath $localPath -Force }
    } else {
      $status = '上游已删除但本地有修改：保留本地，请人工确认'
      $flag = 'manual'
      $manualList.Add($rel)
    }
  } else {
    # MOD
    if (-not $exists) {
      $status = '本地不存在该文件（被本地删过？）：跳过，请人工确认'
      $flag = 'manual'
      $manualList.Add($rel)
    } elseif ($localFp -eq $baseMap[$rel]) {
      $status = '本地未改过：采用上游版本'
      if (-not $DryRun) { Copy-Item -LiteralPath $targetFile -Destination $localPath -Force }
    } elseif ($localFp -eq $targetMap[$rel]) {
      $status = '已一致：跳过'
    } elseif ($ManualRebuild -contains $rel) {
      $status = '本地魔改重灾区：未覆盖本地文件，请以 target 版本为基按 notes 重贴本地特性'
      if (-not $DryRun) {
        $attempt = Join-Path $mergeDir (($rel -replace '[\\/]', '_') + '.merge-attempt.txt')
        try {
          Invoke-ThreeWayMerge $baseFile $localPath $targetFile $attempt | Out-Null
          $status = "$status（三方合并草稿：$attempt）"
        } catch {
          $status = "$status（三方合并失败：$($_.Exception.Message)）"
        }
      }
      $flag = 'manual'
      $manualList.Add($rel)
    } else {
      if ($DryRun) {
        $status = '两边都改过：需三方合并（DryRun 未执行）'
      } else {
        try {
          $conflictCount = Invoke-ThreeWayMerge $baseFile $localPath $targetFile $localPath
          if ($conflictCount -eq 0) {
            $status = '两边都改过：三方合并成功（0 冲突），请复核'
            $autoMerged.Add($rel)
          } else {
            $status = "两边都改过：三方合并有 $conflictCount 处冲突，已写入冲突标记"
            $flag = 'conflict'
            $conflictList.Add($rel)
          }
        } catch {
          $status = "两边都改过但无法文本合并：保留本地，请人工处理（$($_.Exception.Message)）"
          $flag = 'manual'
          $manualList.Add($rel)
        }
      }
    }
  }

  $prefix = ''
  if ($flag -eq 'conflict') { $prefix = '[CONFLICT] ' }
  elseif ($flag -eq 'manual') { $prefix = '[MANUAL]   ' }
  else { $prefix = '           ' }
  Write-Host ("{0}{1,-5} {2,-48} {3}" -f $prefix, $c.Kind, $rel, $status)
}

Write-Host ''
Write-Step "汇总：共 $($sorted.Count) 个上游改动；自动三方合并 $($autoMerged.Count)；冲突 $($conflictList.Count)；需人工 $($manualList.Count)"

if ($DryRun) {
  Write-Note 'DryRun 结束，未改动任何文件。'
  exit 0
}

if ($conflictList.Count -gt 0 -or $manualList.Count -gt 0) {
  Write-Problem '存在冲突或需人工处理的文件，已停止（未跑测试、未更新 upstream_sync.json）。'
  if ($conflictList.Count -gt 0) {
    Write-Host '  带冲突标记的文件（搜索 <<<<<<< / ======= / >>>>>>> 解决后删掉标记）：'
    foreach ($f in $conflictList) { Write-Host "    - $f" }
  }
  if ($manualList.Count -gt 0) {
    Write-Host '  需人工处理的文件：'
    foreach ($f in $manualList) { Write-Host "    - $f" }
  }
  Write-Host "  本地特性清单与重贴方法见：$notesPath"
  Write-Host '  处理完成后手动跑：dart analyze lib test; flutter test --no-pub'
  Write-Host '  全部通过后把 tool/upstream_sync.json 的 baseRef 改成本次目标提交 sha（或 tag）。'
  exit 2
}

# ---------- 验证 ----------
if (-not $NoVerify) {
  Push-Location $repoRoot
  try {
    Write-Step '运行 dart analyze lib test ...'
    $anaOut = (& dart analyze lib test 2>&1 | Out-String)
    if ($anaOut -match '(?m)^\s*error\s+-') {
      Write-Host $anaOut
      throw 'dart analyze 存在 error，请修复后重新验证'
    }
    Write-Note 'dart analyze 无 error'

    Write-Step '运行 flutter test --no-pub ...'
    $testOut = (& flutter test --no-pub 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
      Write-Host (($testOut -split "`n") | Select-Object -Last 40)
      throw 'flutter test 未通过，请修复后重新验证'
    }
    Write-Note 'flutter test 全部通过'
  } finally {
    Pop-Location
  }
}

# ---------- 更新同步状态 ----------
$targetSha = $TargetRef
try {
  $ProgressPreference = 'SilentlyContinue'
  $resp = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/commits/$TargetRef" -Headers @{ 'User-Agent' = 'ka-music-merge-script' } -TimeoutSec 20
  if ($resp.sha) { $targetSha = [string]$resp.sha }
} catch {
  Write-Note "无法解析 $TargetRef 的 commit sha，baseRef 将记录为 $TargetRef"
}
$newState = [ordered]@{
  repo               = $Repo
  baseRef            = $targetSha
  lastMergedAt       = (Get-Date -Format 'yyyy-MM-dd')
  notes              = 'baseRef 是上一次已融合的上游提交；下次运行 tool/merge_upstream.ps1 会自动从该提交到新 master 做三方融合。'
  localOnlyPatchesDoc = 'tool/merge_upstream_notes.md'
}
[IO.File]::WriteAllText($statePath, ($newState | ConvertTo-Json -Depth 4), $utf8NoBom)
Write-Note "已更新 $statePath -> baseRef=$targetSha"

Write-Host ''
Write-Step '融合完成！下一步：'
Write-Host '  1. git diff 复核改动（重点确认 notes 里列出的本地特性完好）'
Write-Host '  2. 提交：git add -A; git commit -m "merge: 合入上游新改动（保留本地特性）"'
Write-Host '  3. 构建：flutter build apk --release --no-pub'
Write-Host '  4. 安装：adb -s <手机地址> install -r build\app\outputs\flutter-apk\app-release.apk'
exit 0
