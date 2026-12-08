function flushdnscache() {
    ipconfig /flushdns
}

function myip() {
    param([string]$Type = "")
    if ($Type -eq "-4" -or $Type -eq "ipv4") {
        try {
            (Invoke-WebRequest -Uri "https://ifconfig.me/ip" -UseBasicParsing -TimeoutSec 5).Content.Trim()
        } catch {
            Write-Host "Failed to get IPv4 address" -ForegroundColor Red
        }
    } elseif ($Type -eq "-6" -or $Type -eq "ipv6") {
        try {
            (Invoke-WebRequest -Uri "https://ifconfig.me/ip" -UseBasicParsing -TimeoutSec 5 -Headers @{"6"="6"}).Content.Trim()
        } catch {
            Write-Host "Failed to get IPv6 address" -ForegroundColor Red
        }
    } else {
        $ipv4 = try { (Invoke-WebRequest -Uri "https://ifconfig.me/ip" -UseBasicParsing -TimeoutSec 5).Content.Trim() } catch { "N/A" }
        Write-Host "IPv4: $ipv4" -ForegroundColor Cyan
        Write-Host "IPv6: Use -6 flag to get IPv6 address" -ForegroundColor Gray
    }
}

function Get-LocalIp() {
    param([ValidateSet("IPv4", "IPv6")][string]$Family)
    if ($Family -eq "IPv4") {
        $defaultPrefix = "0.0.0.0/0"; $exclude = '^(127\.|169\.254\.)'
    } else {
        $defaultPrefix = "::/0"; $exclude = '^(::|fe80:)'
    }
    [int[]]$routeIfIndexes = @(Get-NetRoute -DestinationPrefix $defaultPrefix -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -ExpandProperty ifIndex -Unique)
    Get-NetIPAddress -AddressFamily $Family -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notmatch $exclude } |
        Sort-Object -Stable { $rank = [array]::IndexOf($routeIfIndexes, [int]$_.InterfaceIndex); if ($rank -lt 0) { [int]::MaxValue } else { $rank } } |
        Select-Object -First 1 -ExpandProperty IPAddress
}

function localip() {
    param([string]$Type = "")
    if ($Type -eq "-4" -or $Type -eq "ipv4") {
        $ipv4 = Get-LocalIp IPv4
        if ($ipv4) { Write-Host $ipv4 } else { Write-Host "No IPv4 address found" -ForegroundColor Red }
    } elseif ($Type -eq "-6" -or $Type -eq "ipv6") {
        $ipv6 = Get-LocalIp IPv6
        if ($ipv6) { Write-Host $ipv6 } else { Write-Host "No IPv6 address found" -ForegroundColor Red }
    } else {
        $ipv4 = Get-LocalIp IPv4
        $ipv6 = Get-LocalIp IPv6
        Write-Host "IPv4: $($ipv4 ? $ipv4 : 'N/A')" -ForegroundColor Cyan
        Write-Host "IPv6: $($ipv6 ? $ipv6 : 'N/A')" -ForegroundColor Cyan
    }
}
$_SAVED_PROXIES_FILE = Join-Path $_QFIG_LOCAL 'savedProxies'
$_SAVED_NO_PROXY_FILE = Join-Path $_QFIG_LOCAL 'savedNoProxy'

function Set-QfigNoProxyEnvironment($Value) { #x keep both proxy bypass variables in sync
    $env:no_proxy = $Value
    if (!$IsWindows) {
        $env:NO_PROXY = $Value
    }
}

& {
    if (Test-Path -LiteralPath $_SAVED_PROXIES_FILE -PathType Leaf) {
        foreach ($line in Get-Content -LiteralPath $_SAVED_PROXIES_FILE) {
            $name, $value = $line -split '=', 2
            if ($null -ne $value -and $name -cin 'ALL_PROXY', 'http_proxy', 'https_proxy', 'ftp_proxy') {
                Set-Item -LiteralPath "Env:$name" -Value $value
            }
        }
    }
    if (Test-Path -LiteralPath $_SAVED_NO_PROXY_FILE -PathType Leaf) {
        Set-QfigNoProxyEnvironment (Get-Content -LiteralPath $_SAVED_NO_PROXY_FILE -TotalCount 1)
    }
}

function Save-QfigProxySettings($Path, [string[]]$Lines) { #x write and replace a saved settings file
    $tempPath = "$Path.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::WriteAllLines($tempPath, $Lines)
        [IO.File]::Move($tempPath, $Path, $true)
    } catch {
        throw "Could not save proxy settings to '$Path'. $($_.Exception.Message)"
    } finally {
        if ([IO.File]::Exists($tempPath)) {
            [IO.File]::Delete($tempPath)
        }
    }
}

function shellproxy() { #? show or set proxies and no_proxy. Run shellproxy -h for usage
    [CmdletBinding(DefaultParameterSetName = 'Endpoint', PositionalBinding = $false)]
    param(
        [Parameter(Position = 0, ParameterSetName = 'Endpoint')]
        [Parameter(Position = 0, ParameterSetName = 'NoProxy')]
        [string[]]$Value,
        [Parameter(Mandatory, ParameterSetName = 'Port')]
        [Alias('p')][string]$Port,
        [Parameter(Mandatory, ParameterSetName = 'NoProxy')]
        [Alias('n')][switch]$NoProxy,
        [Parameter(Mandatory, ParameterSetName = 'Clear')]
        [Parameter(ParameterSetName = 'NoProxy')]
        [Alias('c')][switch]$Clear,
        [Parameter(Mandatory, ParameterSetName = 'ClearNoProxy')]
        [Alias('nc', 'cn')][switch]$ClearNoProxy,
        [Parameter(Mandatory, ParameterSetName = 'Help')]
        [Alias('h')][switch]$Help
    )

    if ($Help) {
        logInfo @'
Usage: shellproxy [<host>[:<port>] | -p <port> | -n <list> | -c [-n] | -nc | -h]
  No arguments       Show proxies and no_proxy
  <host>[:<port>]    Set a proxy endpoint that supports HTTP and SOCKS5
  -p <port>          Set a local proxy endpoint that supports HTTP and SOCKS5
  -n <list>          Set no_proxy, e.g. localhost,127.0.0.1,.example.com
  -c                 Clear proxies
  -c -n, -nc         Clear no_proxy
  -h                 Show this help
'@
        return
    }

    if ($Clear -or $ClearNoProxy) {
        if ($PSBoundParameters.ContainsKey('Value')) {
            throw 'Clear takes no value. Run shellproxy -h for usage'
        }
        if ($NoProxy -or $ClearNoProxy) {
            [IO.File]::Delete($_SAVED_NO_PROXY_FILE)
            Set-QfigNoProxyEnvironment $null
            logInfo 'Unset no_proxy'
        } else {
            [IO.File]::Delete($_SAVED_PROXIES_FILE)
            $env:ALL_PROXY = $null
            $env:http_proxy = $null
            $env:https_proxy = $null
            $env:ftp_proxy = $null
            logInfo 'Unset proxies'
        }
        return
    }

    if ($NoProxy) {
        $list = $Value -join ','
        if ($list -like '-*' -or $list -cnotmatch '\A[^,\s\p{Cc}]+(?:,[^,\s\p{Cc}]+)*\z') {
            throw 'Specify a comma-separated no_proxy list without spaces or empty entries'
        }
        Save-QfigProxySettings $_SAVED_NO_PROXY_FILE @($list)
        Set-QfigNoProxyEnvironment $list
        logSuccess "Set no_proxy=$list"
        return
    }

    if ($PSCmdlet.ParameterSetName -eq 'Port') {
        $endpoint = "127.0.0.1:$Port"
    } elseif (!$PSBoundParameters.ContainsKey('Value')) {
        logInfo "ALL_PROXY=$env:ALL_PROXY"
        logInfo "http_proxy=$env:http_proxy"
        logInfo "https_proxy=$env:https_proxy"
        logInfo "ftp_proxy=$env:ftp_proxy"
        logInfo "no_proxy=$env:no_proxy"
        return
    } else {
        $hostPattern = '\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)*\.?|\[[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]*\])(?::(?<port>[0-9]{1,5}))?\z'
        if ($Value.Count -ne 1 -or $Value[0] -cnotmatch $hostPattern) {
            throw 'Specify a host or host:port. Enclose IPv6 addresses in brackets'
        }
        $endpoint = $Value[0]
        $Port = $Matches['port']
    }

    if ($Port) {
        if ($Port -cnotmatch '\A[0-9]{1,5}\z' -or [int]$Port -lt 1 -or [int]$Port -gt 65535) {
            throw 'Specify a decimal port from 1 to 65535'
        }
        $endpoint = $endpoint.Substring(0, $endpoint.LastIndexOf(':') + 1) + [int]$Port
    }

    $socksProxy = "socks5://$endpoint"
    $httpProxy = "http://$endpoint"
    Save-QfigProxySettings $_SAVED_PROXIES_FILE @(
        "ALL_PROXY=$socksProxy"
        "http_proxy=$httpProxy"
        "https_proxy=$httpProxy"
        "ftp_proxy=$httpProxy"
    )
    $env:ALL_PROXY = $socksProxy
    $env:http_proxy = $httpProxy
    $env:https_proxy = $httpProxy
    $env:ftp_proxy = $httpProxy
    logSuccess "Set proxies to $endpoint"
}

function direct() { #? curl directly without proxy
    curl.exe --noproxy '*' @args
}
