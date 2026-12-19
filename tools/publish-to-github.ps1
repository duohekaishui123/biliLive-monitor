# 把当前源码发布到 GitHub（源码 + Release + APK 资产）
#
# 为什么不用 `git push`：
#   本机实测 github.com:443 的 TCP 连接是断的（DNS 解析到 20.6.7.17，不可达），
#   而 api.github.com 与 uploads.github.com 是通的。所以这里全程走 GitHub
#   REST API（Git Data API 建 blob/tree/commit/ref，再建 Release 传 APK）。
#
# 用法（token 只放在当前进程的命令行里，不落盘）：
#   pwsh -File tools\publish-to-github.ps1 -Token ghp_xxx
#   pwsh -File tools\publish-to-github.ps1 -Token ghp_xxx -SkipSource    # 只发 Release
#   pwsh -File tools\publish-to-github.ps1 -Token ghp_xxx -SkipRelease   # 只推源码
#
# Token 权限：classic 勾 `repo`；fine-grained 需 Contents: Read and write。
param(
  [string]$Token = $env:GITHUB_TOKEN,
  # 留空则用 token 所属账号 + $RepoName 自动拼，不存在就新建
  [string]$Repo = '',
  [string]$RepoName = 'biliLive-monitor',
  [switch]$Private,
  [string]$SourceDir = (Split-Path -Parent $PSScriptRoot),
  [string]$Tag = 'v1.2.15',
  [string]$ApkPath = '',
  [string]$NotesFile = '',
  [switch]$SkipSource,
  [switch]$SkipRelease
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Token)) {
  throw '缺少 Token：-Token ghp_xxx 或设置环境变量 GITHUB_TOKEN'
}

$headers = @{
  Authorization          = "Bearer $Token"
  'User-Agent'           = 'biliLive-monitor-publisher'
  Accept                 = 'application/vnd.github+json'
  'X-GitHub-Api-Version' = '2022-11-28'
}

function Invoke-Gh {
  param(
    [string]$Method = 'GET',
    [string]$Path,
    $Body,
    [string]$Base = 'https://api.github.com'
  )
  $req = @{
    Uri         = "$Base$Path"
    Method      = $Method
    Headers     = $headers
    TimeoutSec  = 120
    ErrorAction = 'Stop'
  }
  if ($null -ne $Body) {
    $req.Body = ($Body | ConvertTo-Json -Depth 8 -Compress)
    $req.ContentType = 'application/json; charset=utf-8'
  }
  return Invoke-RestMethod @req
}

# ---------------------------------------------------------------- 目标仓库
# 仓库归属由 token 决定，跟本机登录无关：token 是谁的，就建在谁账号下。
if ([string]::IsNullOrWhiteSpace($Repo)) {
  $me = Invoke-Gh -Path '/user'
  $Repo = "$($me.login)/$RepoName"
  Write-Host "Token 所属账号：$($me.login)  ->  目标仓库：$Repo"
}

$probe = $null
try { $probe = Invoke-Gh -Path "/repos/$Repo" } catch { $probe = $null }
if (-not $probe) {
  $parts = $Repo.Split('/', 2)
  Write-Host "仓库不存在，新建：$Repo（private=$([bool]$Private)）"
  Invoke-Gh -Method POST -Path '/user/repos' -Body @{
    name        = $parts[1]
    private     = [bool]$Private
    description = 'biliLive 监控 · 安卓端（Flutter）'
    has_issues  = $true
    has_wiki    = $false
    auto_init   = $false
  } | Out-Null
  Start-Sleep -Seconds 3
} else {
  Write-Host "仓库已存在：$($probe.full_name)  default_branch=$($probe.default_branch)"
}
$branch = if ($probe) { $probe.default_branch } else { 'main' }

# ---------------------------------------------------------------- 源码上传
if (-not $SkipSource) {
  # .github 暂不上传：workflow 缺 ANDROID_KEYSTORE_BASE64 secret 会每次 push 都红叉，
  # 等 secrets 配好再单独补。
  $includeDirs = @('lib', 'android', 'ios', 'assets', 'test', 'docs', 'tools')
  $includeFiles = @(
    'pubspec.yaml', 'pubspec.lock', 'README.md', 'CHANGELOG.md',
    'LICENSE', 'analysis_options.yaml', '.gitignore'
  )
  $skipDirs = @('build', '.dart_tool', '.git', '.trae', '.screenshots', '.gradle', 'node_modules')
  $skipExt = @('.apk', '.aab', '.ipa', '.log', '.out', '.err', '.jks', '.keystore')

  $all = Get-ChildItem -LiteralPath $SourceDir -Recurse -File -Force
  $picked = @()
  foreach ($f in $all) {
    $rel = $f.FullName.Substring($SourceDir.Length).TrimStart('\', '/')
    $parts = $rel.Split('\')
    $top = $parts[0]
    $isIncluded = ($includeDirs -contains $top) -or ($includeFiles -contains $rel)
    if (-not $isIncluded) { continue }
    if ($parts | Where-Object { $skipDirs -contains $_ }) { continue }
    if ($skipExt -contains $f.Extension.ToLower()) { continue }
    $picked += [pscustomobject]@{ Rel = ($rel -replace '\\', '/'); File = $f }
  }

  Write-Host "待上传文件：$($picked.Count) 个，共 $([math]::Round(($picked | Measure-Object { $_.File.Length } -Sum).Sum / 1MB, 1)) MB"

  $tree = New-Object System.Collections.ArrayList
  $i = 0
  foreach ($item in $picked) {
    $i++
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($item.File.FullName))
    $blob = Invoke-Gh -Method POST -Path "/repos/$Repo/git/blobs" -Body @{
      content  = $b64
      encoding = 'base64'
    }
    [void]$tree.Add(@{
        path = $item.Rel
        mode = '100644'
        type = 'blob'
        sha  = $blob.sha
      })
    if ($i % 20 -eq 0 -or $i -eq $picked.Count) {
      Write-Host "  blob $i/$($picked.Count)"
    }
  }

  # 不带 base_tree：整棵树以本地为准，仓库里旧的过时文件会被清掉。
  $treeResp = Invoke-Gh -Method POST -Path "/repos/$Repo/git/trees" -Body @{ tree = $tree }
  Write-Host "tree: $($treeResp.sha)"

  # 空仓库（刚建的）没有分支，得先建 commit 再建 ref
  $parent = $null
  try { $parent = (Invoke-Gh -Path "/repos/$Repo/git/ref/heads/$branch").object.sha } catch { $parent = $null }

  $commitBody = @{
    message = "chore: sync $Tag source"
    tree    = $treeResp.sha
  }
  if ($parent) {
    Write-Host "parent commit: $parent"
    $commitBody.parents = @($parent)
  }
  $commit = Invoke-Gh -Method POST -Path "/repos/$Repo/git/commits" -Body $commitBody
  Write-Host "commit: $($commit.sha)"

  if ($parent) {
    Invoke-Gh -Method PATCH -Path "/repos/$Repo/git/refs/heads/$branch" -Body @{
      sha   = $commit.sha
      force = $true
    } | Out-Null
  } else {
    Invoke-Gh -Method POST -Path "/repos/$Repo/git/refs" -Body @{
      ref = "refs/heads/$branch"
      sha = $commit.sha
    } | Out-Null
  }
  Write-Host "$branch 已更新"
}

# ---------------------------------------------------------------- Release
if (-not $SkipRelease) {
  if ([string]::IsNullOrWhiteSpace($ApkPath)) {
    $candidate = Get-ChildItem -LiteralPath 'C:\Users\李硕\Documents\Trae-CN\temp_20261209_01' -Filter "biliLive-monitor-$($Tag.TrimStart('v')).apk" -ErrorAction SilentlyContinue |
      Select-Object -First 1
    if ($candidate) { $ApkPath = $candidate.FullName }
  }

  $notes = ''
  if (Test-Path -LiteralPath $NotesFile) {
    $notes = Get-Content -LiteralPath $NotesFile -Raw
  } else {
    $changelog = Join-Path $SourceDir 'CHANGELOG.md'
    if (Test-Path -LiteralPath $changelog) {
      $text = Get-Content -LiteralPath $changelog -Raw
      $m = [regex]::Match($text, "(?ms)^## $([regex]::Escape($Tag))\b.*?(?=^## |\z)")
      if ($m.Success) { $notes = $m.Value.Trim() }
    }
  }
  if ([string]::IsNullOrWhiteSpace($notes)) { $notes = "Release $Tag" }

  $existing = $null
  try { $existing = Invoke-Gh -Path "/repos/$Repo/releases/tags/$Tag" } catch { $existing = $null }

  if ($existing) {
    Write-Host "Release $Tag 已存在（id=$($existing.id)），更新说明"
    $release = Invoke-Gh -Method PATCH -Path "/repos/$Repo/releases/$($existing.id)" -Body @{
      name = $Tag
      body = $notes
    }
  } else {
    $release = Invoke-Gh -Method POST -Path "/repos/$Repo/releases" -Body @{
      tag_name         = $Tag
      target_commitish = 'main'
      name             = $Tag
      body             = $notes
      draft            = $false
      prerelease       = $false
    }
    Write-Host "Release $Tag 已创建（id=$($release.id)）"
  }

  if ($ApkPath -and (Test-Path -LiteralPath $ApkPath)) {
    $apkName = Split-Path -Leaf $ApkPath
    $already = $release.assets | Where-Object { $_.name -eq $apkName }
    if ($already) {
      Write-Host "资产已存在，跳过上传：$apkName"
    } else {
      $size = (Get-Item -LiteralPath $ApkPath).Length
      Write-Host "上传 $apkName（$([math]::Round($size / 1MB, 2)) MB）到 uploads.github.com ..."
      $resp = Invoke-RestMethod -Method Post `
        -Uri "https://uploads.github.com/repos/$Repo/releases/$($release.id)/assets?name=$apkName" `
        -Headers @{
          Authorization = "Bearer $Token"
          'User-Agent'  = 'biliLive-monitor-publisher'
          Accept        = 'application/vnd.github+json'
        } `
        -ContentType 'application/vnd.android.package-archive' `
        -InFile $ApkPath `
        -TimeoutSec 900
      Write-Host "资产已上传：$($resp.name) ($([math]::Round($resp.size / 1MB, 2)) MB)"
    }
  } else {
    Write-Host '没有找到 APK，Release 只创建了说明（资产未上传）'
  }

  Write-Host "完成：https://api.github.com/repos/$Repo/releases/tags/$Tag"
}
