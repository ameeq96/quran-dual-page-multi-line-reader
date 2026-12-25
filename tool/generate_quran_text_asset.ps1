$ErrorActionPreference = 'Stop'

$outputPath = Join-Path $PSScriptRoot '..\\assets\\quran_pages\\quran_text_by_page.json'
$pages = New-Object System.Collections.Generic.List[object]
$generatedAt = [DateTime]::UtcNow.ToString('o')

$index = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot '..\assets\quran_pages\quran_page_insights.json') | ConvertFrom-Json
$verifiedCount = 0
$ignoreLayout = '[\s\p{Cf}\u06de]'

for ($page = 1; $page -le 604; $page++) {
  Write-Host "Fetching page $page of 604..."
  $uri = "https://api.quran.com/api/v4/verses/by_page/${page}?words=true&word_fields=text_indopak,line_number,page_number&fields=verse_key,text_indopak&per_page=50"
  $response = Invoke-RestMethod -Uri $uri -Headers @{ Accept = 'application/json' }
  $lineMap = @{}

  $expected = $index.pages[$page - 1].verses.verseKey
  if (($response.verses.verse_key -join ',') -cne ($expected -join ',')) {
    throw "Incomplete or out-of-order verse list on page $page"
  }

  foreach ($verse in $response.verses) {
    # by_page follows the index. Word page_number can refer to a different layout.
    $key = $verse.verse_key
    $words = @($verse.words)
    if ($words.Count -lt 2 -or $words[-1].char_type_name -ne 'end') { throw "Incomplete verse $key" }
    $body = $words[0..($words.Count - 2)]
    $reference = $verse.text_indopak -replace $ignoreLayout, ''
    # Preserve the word source's sajdah and avoid an unattached fatha in the verse feed.
    if ($key -eq '38:24' -and !$reference.EndsWith([char]0x06e9)) { $reference += [char]0x06e9 }
    if ($key -eq '59:7') { $reference = ($verse.text_indopak -replace '\s\u064e(?=\u0646\u064e\u0647)', ' ') -replace $ignoreLayout, '' }
    if (![string]::Equals((($body.text_indopak -join '') -replace $ignoreLayout, ''), $reference, [StringComparison]::Ordinal)) {
      # Only reconcile known pause/annotation differences. Never substitute letters.
      foreach ($w in $body) {
        $s = $w.text_indopak
        switch ($key) {
          '2:10' { $s = ($s -replace '\u06e2\u06d9', ([string][char]0xe021 + [string][char]0x06d9 + [string][char]0x06e2)) -replace '^\ue021(?=\u0628)', '' }
          { $_ -in '7:206','16:50','25:60','53:62' } { $s = $s -replace '\ue022\s*\u06e9', ([string][char]0x06e9 + [string][char]0xe022) }
          '22:18' { $s = $s -replace '\u06e9', ([string][char]0x06e9 + ' ' + [string][char]0x0615) }
          '22:77' { $s = $s -replace '\u06da\s*\u06e9', ([string][char]0x06e9 + ' ' + [string][char]0x06da) }
          '24:17' { if ($w -eq $body[-1]) { $s += [char]0x06da } }
          '68:43' { if ($w.position -eq 4) { $s += (' ' + [string][char]0x0615) } }
          '96:19' { $s = $s -replace '\ue022', ([string][char]0x06e9 + [string][char]0xe022) }
        }
        $w.text_indopak = $s
      }
    }
    if (![string]::Equals((($body.text_indopak -join '') -replace $ignoreLayout, ''), $reference, [StringComparison]::Ordinal)) {
      throw "Unverified IndoPak text at $key"
    }
    $verifiedCount++
    foreach ($word in $words) {
      if ($word.line_number -lt 1 -or [string]::IsNullOrWhiteSpace($word.text_indopak)) {
        throw "Missing word or line at $key"
      }

      $lineNumber = [int]$word.line_number
      if (-not $lineMap.ContainsKey($lineNumber)) {
        $lineMap[$lineNumber] = New-Object System.Collections.Generic.List[string]
      }

      $lineMap[$lineNumber].Add($word.text_indopak)
    }
  }

  $lines = New-Object System.Collections.Generic.List[object]
  foreach ($entry in $lineMap.GetEnumerator() | Sort-Object Key) {
    $lines.Add([ordered]@{
      lineNumber = [int]$entry.Key
      text = [string]::Join(' ', $entry.Value).Trim()
    })
  }

  $pages.Add([ordered]@{
    pageNumber = $page
    lines = $lines
  })
}

if ($verifiedCount -ne 6236) { throw "Expected 6236 verified verses" }

$payload = [ordered]@{
  source = [ordered]@{
    name = 'Quran.com API v4'
    endpoint = 'https://api.quran.com/api/v4/verses/by_page/{page}'
    generatedAt = $generatedAt
    script = 'text_indopak'
    notes = 'Bundled IndoPak 16-line-compatible page text grouped by Mushaf line number for offline app use.'
  }
  pages = $pages
}

$json = $payload | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($outputPath, $json, [System.Text.Encoding]::UTF8)
Write-Host "Saved Quran text asset to $outputPath"
