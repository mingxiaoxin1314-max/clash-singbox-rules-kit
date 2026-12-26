<#
.SYNOPSIS
    桌面端网络与代理连通性、DNS 解析及 TLS 握手自检脚本 (Windows PowerShell)

.DESCRIPTION
    用于快速排查本地代理端口监听状态、系统代理环境变量、DNS 解析是否命中 Fake-IP
    (198.18.0.0/15) 以及通过代理访问海外站点的 TLS 握手与 HTTP 响应延迟。

.EXAMPLE
    .\check-network.ps1 -ProxyHost 127.0.0.1 -ProxyPort 7890
#>

param(
    [string]$ProxyHost = "127.0.0.1",
    [int]$ProxyPort = 7890,
    [int]$TimeoutSec = 5,
    [string[]]$TestDomains = @("www.baidu.com", "github.com", "www.google.com")
)

$ErrorActionPreference = "Stop"

function Write-CheckResult {
    param(
        [ValidateSet("PASS", "WARN", "FAIL", "INFO")]
        [string]$Level,
        [string]$Message
    )
    $color = switch ($Level) {
        "PASS" { "Green" }
        "WARN" { "Yellow" }
        "FAIL" { "Red" }
        default { "Cyan" }
    }
    Write-Host ("[{0}] {1}" -f $Level, $Message) -ForegroundColor $color
}

function Test-TcpPort {
    param([string]$TargetHost, [int]$Port, [int]$Timeout)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($TargetHost, $Port, $null, $null)
        $wait = $iar.AsyncWaitHandle.WaitOne($Timeout * 1000, $false)
        if (-not $wait) {
            return $false
        }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Test-IsFakeIp {
    param([string]$IpAddress)
    if ($IpAddress -match '^198\.(18|19)\.\d{1,3}\.\d{1,3}$') {
        return $true
    }
    return $false
}

Write-Host "=== 1. 本地代理端口与系统代理状态 ===" -ForegroundColor White
$portOk = Test-TcpPort -TargetHost $ProxyHost -Port $ProxyPort -Timeout $TimeoutSec
if ($portOk) {
    Write-CheckResult -Level "PASS" -Message "代理端口 ${ProxyHost}:${ProxyPort} TCP 连通正常"
} else {
    Write-CheckResult -Level "FAIL" -Message "无法连接代理端口 ${ProxyHost}:${ProxyPort}，请检查客户端是否运行"
}

foreach ($envName in @("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY")) {
    $val = [Environment]::GetEnvironmentVariable($envName, "Process")
    if (-not $val) { $val = [Environment]::GetEnvironmentVariable($envName, "User") }
    if ($val) {
        Write-CheckResult -Level "INFO" -Message "环境变量 ${envName} = ${val}"
    }
}

try {
    $inetKey = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" -ErrorAction SilentlyContinue
    if ($inetKey.ProxyEnable -eq 1) {
        Write-CheckResult -Level "INFO" -Message "Windows 系统代理已开启: $($inetKey.ProxyServer)"
    } else {
        Write-CheckResult -Level "INFO" -Message "Windows 系统代理当前未开启（若使用 TUN 模式属正常）"
    }
} catch {
    Write-CheckResult -Level "WARN" -Message "无法读取 Windows 系统代理注册表状态"
}

Write-Host "`n=== 2. DNS 解析与 Fake-IP 状态检测 ===" -ForegroundColor White
foreach ($domain in $TestDomains) {
    try {
        $ips = [System.Net.Dns]::GetHostAddresses($domain) | ForEach-Object { $_.IPAddressToString }
        $ipList = $ips -join ", "
        $hasFakeIp = ($ips | Where-Object { Test-IsFakeIp $_ }).Count -gt 0
        if ($hasFakeIp) {
            Write-CheckResult -Level "PASS" -Message "${domain} -> ${ipList} (命中 Fake-IP 198.18.0.0/15)"
        } else {
            Write-CheckResult -Level "INFO" -Message "${domain} -> ${ipList} (真实 IP 解析)"
        }
    } catch {
        Write-CheckResult -Level "FAIL" -Message "${domain} DNS 解析失败: $($_.Exception.Message)"
    }
}

Write-Host "`n=== 3. 代理 HTTP/TLS 握手自检 ===" -ForegroundColor White
if (-not $portOk) {
    Write-CheckResult -Level "WARN" -Message "跳过代理链路检测，因为本地代理端口未连通"
    exit 1
}

$proxyUri = "http://${ProxyHost}:${ProxyPort}"
foreach ($domain in $TestDomains) {
    $url = "https://${domain}/"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Method = "HEAD"
        $req.Timeout = $TimeoutSec * 1000
        $req.Proxy = New-Object System.Net.WebProxy($proxyUri)
        $req.UserAgent = "clash-singbox-rules-kit/1.0"
        $resp = [System.Net.HttpWebResponse]$req.GetResponse()
        $sw.Stop()
        Write-CheckResult -Level "PASS" -Message "${url} | HTTP $([int]$resp.StatusCode) | 耗时 ${($sw.ElapsedMilliseconds)} ms"
        $resp.Close()
    } catch [System.Net.WebException] {
        $sw.Stop()
        if ($_.Exception.Response) {
            $code = [int]([System.Net.HttpWebResponse]$_.Exception.Response).StatusCode
            Write-CheckResult -Level "WARN" -Message "${url} | HTTP ${code} | 耗时 ${($sw.ElapsedMilliseconds)} ms"
        } else {
            Write-CheckResult -Level "FAIL" -Message "${url} 握手或请求失败: $($_.Exception.Message)"
        }
    } catch {
        $sw.Stop()
        Write-CheckResult -Level "FAIL" -Message "${url} 检测异常: $($_.Exception.Message)"
    }
}
