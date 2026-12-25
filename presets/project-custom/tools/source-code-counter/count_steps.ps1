[CmdletBinding()]
param(
    [string]$Root = (Get-Location).Path,
    [Parameter(Mandatory)][string]$Mapping,
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$Scope,
    [string]$Cloc = 'cloc',
    [string]$Baseline
)

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$codePageProvider = [type]::GetType('System.Text.CodePagesEncodingProvider, System.Text.Encoding.CodePages')
if ($codePageProvider) {
    [Text.Encoding]::RegisterProvider($codePageProvider.GetProperty('Instance').GetValue($null))
}
$template = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../templates/source-code-list-template.md'))
$rootPath = (Get-Item -LiteralPath $Root).FullName
$rootPrefix = $rootPath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
$counter = (Get-Command $Cloc -CommandType Application -ErrorAction Stop).Source
$commit = ''
if ($Baseline) {
    $git = (Get-Command git -CommandType Application).Source
    $commit = & $git -C $rootPath rev-parse --verify --end-of-options "$Baseline^{commit}"
    if ($LASTEXITCODE -ne 0 -or $commit -notmatch '^[a-f0-9]+$') { throw 'Invalid baseline commit.' }
}

function Get-ProjectPath([string]$Path) {
    if (![IO.Path]::IsPathRooted($Path)) {
        $Path = Join-Path $rootPath $Path
    }
    $full = [IO.Path]::GetFullPath($Path)
    if (!$full.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path must be within the project: $Path"
    }
    $part = $rootPath
    foreach ($segment in ($full.Substring($rootPrefix.Length) -split '[\\/]')) {
        $part = Join-Path $part $segment
        $item = Get-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
        if ($item.LinkType -in 'SymbolicLink', 'Junction') {
            throw "Symbolic links and junctions are not accepted: $part"
        }
    }
    return $full
}

function Format-Cell([string]$Value) {
    return '<code>' + [Net.WebUtility]::HtmlEncode($Value).Replace('|', '&#124;') + '</code>'
}

function Format-Summary($Rows, [string]$Property) {
    $ordered = if ($Property) { $Rows | Group-Object -Property $Property, Language }
               else { $Rows | Group-Object -Property Language }
    foreach ($group in $ordered) {
        $first = $group.Group[0]
        $columns = if ($Property) { (Format-Cell $first.$Property); (Format-Cell $first.Language) }
                   else { Format-Cell $first.Language }
        '| ' + ($columns -join ' | ') + ' | ' + (Get-SizeCells $group.Group) + ' |'
    }
}

function Get-SizeCells($Rows) {
    $steps = [long]($Rows | Measure-Object -Property Steps -Sum).Sum
    if (!$commit) { return "$steps | — | — | —" }
    $added = [long]($Rows | Measure-Object -Property Added -Sum).Sum
    $deleted = [long]($Rows | Measure-Object -Property Deleted -Sum).Sum
    return "$steps | $added | $deleted | $($added + $deleted)"
}

function Get-SourceEncoding([string]$Name) {
    switch ($Name.ToLowerInvariant().Replace('_', '-')) {
        { $_ -in '', 'utf-8', 'utf8' } { return $utf8 }
        { $_ -in 'sjis', 'shift-jis', 'cp932', 'windows-31j' } { $codePage = 932; break }
        { $_ -in 'euc-jp', 'eucjp', 'euc' } { $codePage = 51932; break }
        default { throw "Unsupported source encoding: $Name" }
    }
    return [Text.Encoding]::GetEncoding($codePage, [Text.EncoderFallback]::ExceptionFallback,
        [Text.DecoderFallback]::ExceptionFallback)
}

function Save-StagedSource([string]$Key, [string]$SourcePath, [string]$OldPath, [Text.Encoding]$Encoding) {
    $target = Join-Path $stage $Key
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
    if ($OldPath) {
        $start = [Diagnostics.ProcessStartInfo]::new()
        $start.FileName = $git
        $start.WorkingDirectory = $rootPath
        $start.Arguments = 'cat-file blob "' + $commit + ':' + $OldPath + '"'
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($start)
        try {
            $stream = [IO.File]::Create($target)
            try { $process.StandardOutput.BaseStream.CopyTo($stream) } finally { $stream.Dispose() }
            $script:baselineError = $process.StandardError.ReadToEnd()
            $process.WaitForExit()
            if ($process.ExitCode -ne 0) {
                [IO.File]::Delete($target)
                return $false
            }
        } finally { $process.Dispose() }
    } else {
        [IO.File]::Copy($SourcePath, $target)
    }
    try {
        $normalized = $Encoding.GetString([IO.File]::ReadAllBytes($target))
    } catch {
        $label = if ($OldPath) { $OldPath } else { $SourcePath }
        throw "Cannot decode '$label' as $($Encoding.WebName): $($_.Exception.Message)"
    }
    if ($Encoding.CodePage -eq 65001 -and $normalized.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) {
        $normalized = $normalized.Substring(1)
    }
    $normalized = $normalized.Replace("`r`n", "`n").Replace("`r", "`n")
    if (!$normalized.Length) { $normalized = "`n" }
    [IO.File]::WriteAllText($target, $normalized, $utf8)
    return $true
}

$mappingPath = Get-ProjectPath $Mapping
$outputPath = Get-ProjectPath $Output
if ($outputPath -in $mappingPath, $template -or [IO.Path]::GetExtension($outputPath) -ne '.md') {
    throw 'Specify a Markdown output path distinct from the mapping and template.'
}
if ([string]::IsNullOrWhiteSpace($Scope) -or $Scope -match '[\r\n]') {
    throw 'Scope must be one non-empty line.'
}

Add-Type -AssemblyName Microsoft.VisualBasic
$reader = [Microsoft.VisualBasic.FileIO.TextFieldParser]::new($mappingPath, $utf8)
$reader.SetDelimiters(',')
$reader.HasFieldsEnclosedInQuotes = $true
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\', '/')
$stage = [IO.Path]::GetFullPath((Join-Path $tempRoot ([guid]::NewGuid().ToString('N'))))
$keepBackup = $false
$outputTemp = $null
try {
    $header = $reader.ReadFields()
    $columns = @('business_id', 'feature_id', 'path', 'baseline_path', 'encoding', 'baseline_encoding')
    if ($header.Count -lt 3 -or $header.Count -gt $columns.Count -or
        ($header -join ',') -cne ($columns[0..($header.Count - 1)] -join ',')) {
        throw 'Expected CSV header: business_id,feature_id,path[,baseline_path[,encoding[,baseline_encoding]]]'
    }
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    $seen = @{}
    $seenOld = @{}
    $entries = [Collections.Generic.List[object]]::new()
    $stagedKeys = [Collections.Generic.List[string]]::new()
    while (!$reader.EndOfData) {
        $fields = $reader.ReadFields()
        if ($fields.Count -ne $header.Count -or ($fields -match '[\x00-\x1f]')) {
            throw 'CSV rows must match the header and contain no control characters.'
        }
        $requested = $fields[2].Trim()
        if (!$requested -or $requested -match '^[/\\]|:|(^|[/\\])\.\.($|[/\\])') {
            throw "Expected a project-relative source path: $requested"
        }
        $source = Get-ProjectPath $requested
        if ($source -in $mappingPath, $outputPath, $template -or $seen.ContainsKey($source) -or [IO.Directory]::Exists($source)) {
            throw "Invalid, duplicate or reserved source path: $requested"
        }
        $seen[$source] = $true
        $name = [IO.Path]::GetFileName($source) -replace '[^a-zA-Z0-9._-]', '_'
        $id = '{0:D6}' -f ($entries.Count + 1)
        $explicit = if ($header.Count -ge 4) { $fields[3].Trim() } else { '' }
        $encodingName = if ($header.Count -ge 5) { $fields[4].Trim() } else { '' }
        $oldEncodingName = if ($header.Count -ge 6) { $fields[5].Trim() } else { '' }
        if (($explicit -or $oldEncodingName) -and !$commit) {
            throw 'baseline_path and baseline_encoding require -Baseline.'
        }
        $encoding = Get-SourceEncoding $encodingName
        $oldEncoding = if ($oldEncodingName) { Get-SourceEncoding $oldEncodingName } else { $encoding }
        $currentKey = $null
        if ([IO.File]::Exists($source)) {
            $currentKey = "$id/current/$name"
            $null = Save-StagedSource $currentKey $source '' $encoding
            $stagedKeys.Add($currentKey)
        }
        $oldKey = $null
        if ($commit) {
            $oldPath = if ($explicit) { $explicit } else { $requested }
            if ($oldPath -match '^[/\\]|[:"]|(^|[/\\])\.\.($|[/\\])') { throw "Invalid baseline path: $oldPath" }
            $oldPath = (Get-ProjectPath $oldPath).Substring($rootPrefix.Length).Replace('\', '/')
            $oldName = [IO.Path]::GetFileName($oldPath) -replace '[^a-zA-Z0-9._-]', '_'
            $candidate = "$id/before/$oldName"
            if (Save-StagedSource $candidate '' $oldPath $oldEncoding) {
                if ($seenOld.ContainsKey($oldPath)) { throw "Duplicate baseline path: $oldPath" }
                $seenOld[$oldPath] = $true
                $oldKey = $candidate
                $stagedKeys.Add($oldKey)
            } elseif ($explicit -or !$currentKey -or $baselineError -notmatch 'does not exist|exists on disk|Not a valid object name') {
                throw "Cannot read baseline path: $oldPath. $baselineError"
            }
        }
        if (!$currentKey -and !$oldKey) { throw "Source is missing: $requested" }
        $entries.Add(@{
            Business = if ($fields[0].Trim()) { $fields[0].Trim() } else { '未割当' }
            Feature = if ($fields[1].Trim()) { $fields[1].Trim() } else { '未割当' }
            Path = $source.Substring($rootPrefix.Length).Replace('\', '/')
            Current = $currentKey; Before = $oldKey
        })
    }

    $details = @()
    if ($entries.Count) {
        [IO.File]::WriteAllLines((Join-Path $stage 'files.txt'), $stagedKeys, $utf8)
        Push-Location -LiteralPath $stage
        try {
            $clocArgs = @('--by-file', '--csv', '--quiet', '--skip-uniqueness', '--skip-archive=.*', '--list-file=files.txt', '--report-file=counts.csv')
            if ($commit) { $clocArgs += '--strip-comments=lines', '--original-dir' }
            & $counter @clocArgs
            if ($LASTEXITCODE -ne 0) { throw "cloc exited with status $LASTEXITCODE." }
        } finally {
            Pop-Location
        }
        $counts = @{}
        Import-Csv -LiteralPath (Join-Path $stage 'counts.csv') -Encoding UTF8 |
            Where-Object { $_.filename } | ForEach-Object {
                $key = $_.filename.Replace('\', '/') -replace '^\./', ''
                if ($counts.ContainsKey($key) -or $_.code -notmatch '^\d+$' -or !$_.language) {
                    throw "Unexpected cloc result: $key"
                }
                $counts[$key] = $_
            }
        $details = @($entries | ForEach-Object {
                $entry = $_
                foreach ($key in @($entry.Current, $entry.Before)) {
                    if ($key -and !$counts.ContainsKey($key)) { throw "cloc did not count: $($entry.Path)" }
                }
                $current = if ($entry.Current) { $counts[$entry.Current] }
                $old = if ($entry.Before) { $counts[$entry.Before] }
                $language = if ($current) { $current.language } else { $old.language }
                $added = 0; $deleted = 0
                if ($commit) {
                    if (!$old -or [long]$old.code -eq 0) { $added = [long]$current.code }
                    elseif (!$current -or [long]$current.code -eq 0) { $deleted = [long]$old.code }
                    else {
                        $beforeFile = Join-Path $stage "$($entry.Before).lines"
                        $afterFile = Join-Path $stage "$($entry.Current).lines"
                        foreach ($file in $beforeFile, $afterFile) {
                            if (![IO.File]::Exists($file)) { throw "Missing stripped source: $file" }
                        }
                        $stat = & $git diff --no-index --no-ext-diff --no-textconv --ignore-cr-at-eol --text --numstat -- $beforeFile $afterFile
                        if ($LASTEXITCODE -gt 1) { throw "Cannot compare code: $($entry.Path)" }
                        if ($stat -match '^(\d+)\t(\d+)\t') {
                            $added = [long]$Matches[1]; $deleted = [long]$Matches[2]
                        } elseif ($LASTEXITCODE -eq 1) { throw "Invalid change count: $($entry.Path)" }
                    }
                }
                [pscustomobject]@{ Business = $entry.Business; Feature = $entry.Feature
                    Path = $entry.Path; Language = $language; Steps = [long]$current.code
                    Added = $added; Deleted = $deleted }
            } | Sort-Object Path)
    }
    $sum = ($details | Measure-Object -Property Steps -Sum).Sum
    $values = @{
        SCOPE = [Net.WebUtility]::HtmlEncode($Scope.Trim())
        FILE_COUNT = $details.Count
        TOTAL_STEPS = [long]$sum
        BASELINE = if ($commit) { $commit } else { '指定なし' }
        CHANGE_STEPS = if ($commit) {
            $added = [long]($details | Measure-Object -Property Added -Sum).Sum
            $deleted = [long]($details | Measure-Object -Property Deleted -Sum).Sum
            "追加 $added / 削除 $deleted / 修正 $($added + $deleted)"
        } else { '—' }
        BUSINESS_ROWS = (Format-Summary $details 'Business') -join "`n"
        FEATURE_ROWS = (Format-Summary $details 'Feature') -join "`n"
        LANGUAGE_ROWS = (Format-Summary $details '') -join "`n"
        DETAIL_ROWS = ($details | ForEach-Object {
            $cells = @($_.Business, $_.Feature, $_.Path, $_.Language) | ForEach-Object { Format-Cell $_ }
            '| ' + ($cells -join ' | ') + ' | ' + (Get-SizeCells @($_)) + ' |'
        }) -join "`n"
    }
    if (!$details.Count) {
        $cells = Get-SizeCells @()
        $values.BUSINESS_ROWS = "| — | — | $cells |"
        $values.FEATURE_ROWS = $values.BUSINESS_ROWS
        $values.LANGUAGE_ROWS = "| — | $cells |"
        $values.DETAIL_ROWS = "| — | — | — | — | $cells |"
    }
    $report = [regex]::Replace([IO.File]::ReadAllText($template, $utf8), '\{\{([A-Z_]+)\}\}', {
        param($match)
        return [string]$values[$match.Groups[1].Value]
    })
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outputPath)) | Out-Null
    $outputTemp = $outputPath + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    [IO.File]::WriteAllText($outputTemp, $report, $utf8)
    if ([IO.File]::Exists($outputPath)) {
        $keepBackup = $true
        [IO.File]::Replace($outputTemp, $outputPath, "$outputTemp.bak")
        $keepBackup = $false
    }
    else { [IO.File]::Move($outputTemp, $outputPath) }
    Write-Output "$($details.Count) files, $($values.TOTAL_STEPS) Step: $outputPath"
} finally {
    $reader.Dispose()
    if ($outputTemp) {
        [IO.File]::Delete($outputTemp)
        if (!$keepBackup) { [IO.File]::Delete("$outputTemp.bak") }
    }
    if ([IO.Directory]::Exists($stage) -and [IO.Path]::GetDirectoryName($stage) -eq $tempRoot) {
        [IO.Directory]::Delete($stage, $true)
    }
}
