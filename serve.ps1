# Serves the voice-emoji page with the headers Moonshine's browser build needs.
# The speech library itself comes from the jsDelivr CDN; this server only hosts the page.
#
#   powershell -ExecutionPolicy Bypass -File .\moonshine\serve.ps1
#   then open http://127.0.0.1:8088/

$Port = 8088
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$IndexPath = Join-Path $Root "index.html"

if (-not (Test-Path $IndexPath)) {
    Write-Host "Missing $IndexPath" -ForegroundColor Red
    exit 1
}

function Send-HttpResponse {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [int]$StatusCode,
        [string]$StatusText,
        [string]$ContentType,
        [byte[]]$Body
    )
    $header = "HTTP/1.1 $StatusCode $StatusText`r`n" +
              "Content-Type: $ContentType`r`n" +
              "Content-Length: $($Body.Length)`r`n" +
              "Cross-Origin-Opener-Policy: same-origin`r`n" +
              "Cross-Origin-Embedder-Policy: require-corp`r`n" +
              "Cross-Origin-Resource-Policy: same-origin`r`n" +
              "Connection: close`r`n" +
              "Cache-Control: no-store`r`n`r`n"
    $headerBytes = [Text.Encoding]::ASCII.GetBytes($header)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($Body -and $Body.Length -gt 0) { $Stream.Write($Body, 0, $Body.Length) }
    $Stream.Flush()
}

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
try {
    $listener.Start()
} catch {
    Write-Host "Could not bind 127.0.0.1:$Port. Is it already in use?" -ForegroundColor Red
    Write-Host $_
    exit 1
}

Write-Host ""
Write-Host "Emoji voice page:  http://127.0.0.1:$Port/" -ForegroundColor Cyan
Write-Host "Say happy, sad, love, party, and matching emoji pop on screen." -ForegroundColor DarkGray
Write-Host "Press Ctrl+C to stop." -ForegroundColor DarkGray
Write-Host ""

try {
    while ($true) {
        $client = $null
        try {
            $client = $listener.AcceptTcpClient()
        } catch {
            Start-Sleep -Milliseconds 200
            continue
        }
        try {
            $stream = $client.GetStream()
            $stream.ReadTimeout = 5000
            $buffer = New-Object byte[] 8192
            $sb = New-Object System.Text.StringBuilder
            $total = 0
            while ($stream.DataAvailable -or $total -eq 0) {
                try { $n = $stream.Read($buffer, 0, $buffer.Length) } catch { break }
                if ($n -le 0) { break }
                $null = $sb.Append([Text.Encoding]::ASCII.GetString($buffer, 0, $n))
                $total += $n
                $soFar = $sb.ToString()
                if ($soFar.Contains("`r`n`r`n") -or $soFar.Contains("`n`n")) { break }
                if ($total -gt 16000) { break }
                Start-Sleep -Milliseconds 15
            }

            $raw = $sb.ToString()
            $firstLine = ($raw -split "`r?`n")[0]
            if (-not $firstLine) { continue }

            if ($firstLine -notmatch '^(GET|HEAD)\s+(\S+)') {
                $body = [Text.Encoding]::UTF8.GetBytes("Bad Request")
                Send-HttpResponse -Stream $stream -StatusCode 400 -StatusText "Bad Request" -ContentType "text/plain; charset=utf-8" -Body $body
                continue
            }

            $method = $Matches[1]
            $target = $Matches[2]
            $path = $target
            $qi = $target.IndexOf('?')
            if ($qi -ge 0) { $path = $target.Substring(0, $qi) }
            $path = $path.TrimEnd('/').ToLowerInvariant()
            if ($path -eq '') { $path = '/' }

            if ($path -eq '/' -or $path -eq '/index.html') {
                $body = if ($method -eq 'HEAD') { [byte[]]::new(0) } else { [IO.File]::ReadAllBytes($IndexPath) }
                if ($method -eq 'HEAD') {
                    $real = [IO.File]::ReadAllBytes($IndexPath)
                    $header = "HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($real.Length)`r`n" +
                              "Cross-Origin-Opener-Policy: same-origin`r`nCross-Origin-Embedder-Policy: require-corp`r`n" +
                              "Cross-Origin-Resource-Policy: same-origin`r`nConnection: close`r`nCache-Control: no-store`r`n`r`n"
                    $headerBytes = [Text.Encoding]::ASCII.GetBytes($header)
                    $stream.Write($headerBytes, 0, $headerBytes.Length)
                    $stream.Flush()
                } else {
                    Send-HttpResponse -Stream $stream -StatusCode 200 -StatusText "OK" -ContentType "text/html; charset=utf-8" -Body $body
                }
            } else {
                $body = [Text.Encoding]::UTF8.GetBytes("")
                Send-HttpResponse -Stream $stream -StatusCode 404 -StatusText "Not Found" -ContentType "text/plain; charset=utf-8" -Body $body
            }
        } catch {
            Write-Host "Request error: $_" -ForegroundColor Red
        } finally {
            try { $client.Close() } catch {}
        }
    }
} finally {
    $listener.Stop()
}
