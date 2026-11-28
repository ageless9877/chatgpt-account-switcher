$ErrorActionPreference = 'Stop'

# 每一项对应一个独立浏览器会话。可按需修改显示名称。
$accounts = @(
    '账号 1（邮箱登录）',
    '账号 2（Apple 登录）'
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

while ($true) {
    Clear-Host
    Write-Host 'ChatGPT 账号切换'
    Write-Host '----------------'
    for ($i = 0; $i -lt $accounts.Count; $i++) {
        Write-Host ("{0}. {1}" -f ($i + 1), $accounts[$i])
    }
    Write-Host '0. 退出'
    $choice = Read-Host '选择要打开的账号'

    if ($choice -eq '0') { break }
    $accountIndex = 0
    if (-not [int]::TryParse($choice, [ref]$accountIndex) -or $accountIndex -lt 1 -or $accountIndex -gt $accounts.Count) {
        Write-Host '输入无效，请重新选择。' -ForegroundColor Yellow
        Start-Sleep -Seconds 1
        continue
    }

    $profilePath = Join-Path $dataRoot ("账号{0}" -f $accountIndex)
    New-Item -ItemType Directory -Path $profilePath -Force | Out-Null
    Start-Process -FilePath $browser -ArgumentList @("--user-data-dir=`"$profilePath`"", 'https://chatgpt.com/')
    Write-Host ("已打开：{0}。首次使用请在新窗口手动登录；之后该会话会保留。" -f $accounts[$accountIndex - 1])
    Start-Sleep -Seconds 2
}
