$ErrorActionPreference = 'Stop'

# Id 是稳定的资料目录名。账号1/账号2 对应原有会话目录，保持不变。
# 已登录状态是用户确认记录，不会读取或修改浏览器凭据。
$accounts = @(
    [pscustomobject]@{ Id = '账号1'; LoginHint = 'Apple' },
    [pscustomobject]@{ Id = '账号2'; LoginHint = 'Apple' },
    [pscustomobject]@{ Id = 'google-1'; LoginHint = 'Google' },
    [pscustomobject]@{ Id = 'google-2'; LoginHint = 'Google' },
    [pscustomobject]@{ Id = '账号5'; LoginHint = 'Apple 或 Google' },
    [pscustomobject]@{ Id = '账号6'; LoginHint = 'Apple 或 Google' }
)

$browserCandidates = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
)

$browser = $browserCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $browser) {
    Write-Host '未找到 Chrome 或 Edge，请先安装其中一个浏览器。' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

$dataRoot = Join-Path $PSScriptRoot '浏览器会话'
New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null
$statePath = Join-Path $PSScriptRoot '账号状态.json'

# 首次升级时保留原来已有的账号1/账号2会话，并按用户说明标记为已登录。
if (Test-Path $statePath) {
    try {
        $state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Write-Host '账号状态文件无法读取；为安全起见不会覆盖它。' -ForegroundColor Red
        Read-Host '按回车退出'
        exit 1
    }
} else {
    $state = [pscustomobject]@{ LoggedIn = @('账号1', '账号2') }
}

$loggedInIds = @($state.LoggedIn | Where-Object { $_ -is [string] })
foreach ($id in @('账号1', '账号2')) {
    if ($loggedInIds -notcontains $id) { $loggedInIds += $id }
}

function Save-AccountState {
    $json = [pscustomobject]@{ LoggedIn = @($script:loggedInIds) } | ConvertTo-Json -Depth 3
    [System.IO.File]::WriteAllText($script:statePath, $json, [System.Text.UTF8Encoding]::new($true))
}

function Test-ProfileBrowserRunning {
    param([Parameter(Mandatory = $true)][string]$ProfilePath)

    $escapedPath = [regex]::Escape($ProfilePath.TrimEnd('\'))
    $pattern = '(?i)--user-data-dir=("' + $escapedPath + '"|' + $escapedPath + ')(\s|$)'
    $processes = Get-CimInstance -ClassName Win32_Process -Filter "Name='chrome.exe' OR Name='msedge.exe'" -ErrorAction SilentlyContinue
    return [bool](@($processes | Where-Object { $_.CommandLine -and $_.CommandLine -match $pattern }).Count -gt 0)
}

function Clear-ClosedProfileCaches {
    $cacheRelativePaths = @(
        'Default\Cache',
        'Default\Code Cache',
        'Default\GPUCache',
        'GPUPersistentCache',
        'BrowserMetrics',
        'component_crx_cache'
    )

    foreach ($account in $accounts) {
        $profilePath = Join-Path $dataRoot $account.Id
        if (-not (Test-Path -LiteralPath $profilePath -PathType Container)) { continue }

        if (Test-ProfileBrowserRunning -ProfilePath $profilePath) {
            Write-Host ('跳过仍在运行的会话缓存：' + $account.Id) -ForegroundColor Yellow
            continue
        }

        Start-Sleep -Seconds 2
        if (Test-ProfileBrowserRunning -ProfilePath $profilePath) {
            Write-Host ('检测到浏览器仍在运行，跳过：' + $account.Id) -ForegroundColor Yellow
            continue
        }

        foreach ($relativePath in $cacheRelativePaths) {
            $cachePath = Join-Path $profilePath $relativePath
            if (Test-Path -LiteralPath $cachePath -PathType Container) {
                try {
                    Get-ChildItem -LiteralPath $cachePath -Force -ErrorAction SilentlyContinue |
                        Remove-Item -Recurse -Force -ErrorAction Stop
                    Write-Host ('已清理缓存：' + $account.Id + '\' + $relativePath) -ForegroundColor Green
                } catch {
                    Write-Host ('缓存清理失败（不影响登录数据）：' + $account.Id + '\' + $relativePath) -ForegroundColor Yellow
                }
            }
        }
    }
}

while ($true) {
    $loggedInAccounts = @($accounts | Where-Object { $loggedInIds -contains $_.Id })
    $notLoggedInAccounts = @($accounts | Where-Object { $loggedInIds -notcontains $_.Id })
    $displayAccounts = @($loggedInAccounts) + @($notLoggedInAccounts)

    Clear-Host
    Write-Host 'ChatGPT 多账号会话切换'
    Write-Host '----------------------'
    for ($i = 0; $i -lt $displayAccounts.Count; $i++) {
        $account = $displayAccounts[$i]
        if ($loggedInIds -contains $account.Id) {
            $loggedIndex = [array]::IndexOf([object[]]$loggedInAccounts, $account) + 1
            $label = '已登录' + $loggedIndex
        } else {
            $label = '未登录'
        }
        Write-Host (([string]($i + 1)) + '. ' + $label + '（' + $account.LoginHint + '）')
    }
    Write-Host '0. 退出'
    $choice = Read-Host '输入账号前的数字并按回车'

    if ($choice -eq '0') {
        Clear-ClosedProfileCaches
        break
    }
    $accountIndex = 0
    if (-not [int]::TryParse($choice, [ref]$accountIndex) -or $accountIndex -lt 1 -or $accountIndex -gt $displayAccounts.Count) {
        Write-Host '输入无效，请重新选择。' -ForegroundColor Yellow
        Start-Sleep -Seconds 1
        continue
    }

    $account = $displayAccounts[$accountIndex - 1]
    $profilePath = Join-Path $dataRoot $account.Id
    $profileAlreadyExisted = Test-Path $profilePath
    New-Item -ItemType Directory -Path $profilePath -Force | Out-Null
    $browserArgs = @('--user-data-dir=' + [char]34 + $profilePath + [char]34, '--new-window', 'https://chatgpt.com/')
    Start-Process -FilePath $browser -ArgumentList $browserArgs

    if ($loggedInIds -contains $account.Id) {
        Write-Host ('已打开：已登录账号。')
    } else {
        if ($profileAlreadyExisted) {
            Write-Host '已打开该槽位现有会话；确认登录成功后可登记为已登录。'
        } else {
            Write-Host ('已打开新会话，请在 ChatGPT 页面选择 ' + $account.LoginHint + ' 登录。')
        }
        $confirm = Read-Host '完成登录并确认页面已进入 ChatGPT 后，输入 Y 登记为已登录；其他输入保持未登录'
        if ($confirm -match '^(?i)y$') {
            $loggedInIds += $account.Id
            Save-AccountState
            Write-Host '已登记，菜单会自动将此账号排入已登录列表。' -ForegroundColor Green
        }
    }
    Start-Sleep -Seconds 2
}
