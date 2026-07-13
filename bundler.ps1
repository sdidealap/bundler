#Requires -Version 5.1

$BundlerVersion = '0.1.0'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ----------------------------------------------------------------------
# Alapbeállítások
# ----------------------------------------------------------------------

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $ScriptDir 'bundler.config.json'

$AllowedExtensions = @(
  '.php',
  '.ctp',

  '.js',
  '.jsx',
  '.ts',
  '.tsx',

  '.html',
  '.htm',

  '.css',
  '.scss',
  '.sass',
  '.less',

  '.json',
  '.jsonc',

  '.xml',

  '.md',
  '.txt',

  '.yml',
  '.yaml',

  '.ini',
  '.env',

  '.htaccess',

  '.sql',

  '.graphql',
  '.gql',

  '.vue',

  '.astro',

  '.svelte',

  '.twig'
)

$ExcludedFileNames = @(
  'package-lock.json',
  'composer.lock',
  'yarn.lock',
  'pnpm-lock.yaml',
  'bun.lockb',
  'bun.lock',
  '.phpunit.result.cache',
  '.eslintcache',
  '.stylelintcache',
  'tsconfig.tsbuildinfo'
)

$ExcludedDirectoryNames = @(
  'vendor',
  'node_modules',
  '.git',

  'log',
  'logs',
  'cache',
  '.cache',

  'dist',
  'build',
  'out',
  'coverage',

  '.next',
  '.nuxt',
  '.svelte-kit',

  '.idea',
  '.vscode'
)

$DefaultConfig = [pscustomobject]@{
  sources        = @()
  outputDir      = ''
  bundleFileName = 'bundle.txt'
  task           = ''
}

# ----------------------------------------------------------------------
# Config
# ----------------------------------------------------------------------

function New-DefaultConfig {
  return [pscustomobject]@{
    sources        = @()
    outputDir      = ''
    bundleFileName = 'bundle.txt'
    task           = ''
  }
}

function Load-Config {
  if (-not (Test-Path -LiteralPath $ConfigPath)) {
    return New-DefaultConfig
  }

  try {
    $config = Get-Content `
      -LiteralPath $ConfigPath `
      -Raw `
      -Encoding UTF8 |
      ConvertFrom-Json

    if ($null -eq $config.sources) {
      $config | Add-Member `
        -NotePropertyName sources `
        -NotePropertyValue @() `
        -Force
    }

    if ($null -eq $config.outputDir) {
      $config | Add-Member `
        -NotePropertyName outputDir `
        -NotePropertyValue '' `
        -Force
    }

    if ([string]::IsNullOrWhiteSpace($config.bundleFileName)) {
      $config.bundleFileName = 'bundle.txt'
    }

    if ($null -eq $config.task) {
      $config | Add-Member `
        -NotePropertyName task `
        -NotePropertyValue '' `
        -Force
    }

    return $config
  }
  catch {
    [System.Windows.Forms.MessageBox]::Show(
      "A config fájl olvasása sikertelen.`r`n`r`n$($_.Exception.Message)",
      'Config hiba',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Warning
    ) | Out-Null

    return New-DefaultConfig
  }
}

function Save-Config {
  param(
    [Parameter(Mandatory = $true)]
    $Config
  )

  try {
    $json = $Config | ConvertTo-Json -Depth 5

    # PowerShell 5.1 alatt így biztosítható az UTF-8 BOM nélkül.
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    [System.IO.File]::WriteAllText(
      $ConfigPath,
      $json,
      $utf8NoBom
    )
  }
  catch {
    [System.Windows.Forms.MessageBox]::Show(
      "A config mentése sikertelen.`r`n`r`n$($_.Exception.Message)",
      'Config hiba',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  }
}

# ----------------------------------------------------------------------
# Segédfüggvények
# ----------------------------------------------------------------------

function Get-NormalizedFullPath {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Path
  )

  $fullPath = [System.IO.Path]::GetFullPath($Path)
  $rootPath = [System.IO.Path]::GetPathRoot($fullPath)

  if (
    [string]::Equals(
      $fullPath,
      $rootPath,
      [System.StringComparison]::OrdinalIgnoreCase
    )
  ) {
    return $fullPath
  }

  return $fullPath.TrimEnd([char[]]@('\', '/'))
}

function Test-AllowedFile {
  param(
    [Parameter(Mandatory = $true)]
    [System.IO.FileInfo]$File
  )

  $name = $File.Name.ToLowerInvariant()
  $extension = $File.Extension.ToLowerInvariant()

  # Kizárt fájlnevek, például package-lock.json vagy composer.lock.
  if ($name -in $ExcludedFileNames) {
    return $false
  }

  # Az olyan kiterjesztés nélküli fájlok miatt, mint a ".env" és
  # ".htaccess".
  if ($name -in $AllowedExtensions) {
    return $true
  }

  return $extension -in $AllowedExtensions
}

function Get-IncludedFiles {
  param(
    [Parameter(Mandatory = $true)]
    [string]$FolderPath
  )

  $result = New-Object System.Collections.Generic.List[object]
  $directories = New-Object System.Collections.Generic.Stack[string]

  $directories.Push(
    [System.IO.Path]::GetFullPath($FolderPath)
  )

  while ($directories.Count -gt 0) {
    $currentDirectory = $directories.Pop()

    try {
      $items = Get-ChildItem `
        -LiteralPath $currentDirectory `
        -Force `
        -ErrorAction Stop
    }
    catch {
      continue
    }

    foreach ($item in $items) {
      if ($item.PSIsContainer) {
        $directoryName = $item.Name.ToLowerInvariant()

        if ($directoryName -in $ExcludedDirectoryNames) {
          continue
        }

        # Junctionök és szimbolikus mappák kihagyása.
        if (
          ($item.Attributes -band
            [System.IO.FileAttributes]::ReparsePoint) -ne 0
        ) {
          continue
        }

        $directories.Push($item.FullName)
        continue
      }

      if (Test-AllowedFile $item) {
        $result.Add($item)
      }
    }
  }

  return $result | Sort-Object FullName
}

function Get-RelativePath {
  param(
    [Parameter(Mandatory = $true)]
    [string]$BasePath,

    [Parameter(Mandatory = $true)]
    [string]$FullPath
  )

  $normalizedBase = Get-NormalizedFullPath $BasePath
  $normalizedFull = [System.IO.Path]::GetFullPath($FullPath)

  if (
    [string]::Equals(
      $normalizedBase,
      $normalizedFull,
      [System.StringComparison]::OrdinalIgnoreCase
    )
  ) {
    return [System.IO.Path]::GetFileName($normalizedFull)
  }

  $baseWithSeparator = $normalizedBase

  if (
    -not $baseWithSeparator.EndsWith('\') -and
    -not $baseWithSeparator.EndsWith('/')
  ) {
    $baseWithSeparator += '\'
  }

  if (
    $normalizedFull.StartsWith(
      $baseWithSeparator,
      [System.StringComparison]::OrdinalIgnoreCase
    )
  ) {
    return $normalizedFull.Substring($baseWithSeparator.Length)
  }

  return [System.IO.Path]::GetFileName($normalizedFull)
}

function Get-SafeSourceName {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Path
  )

  $normalizedPath = Get-NormalizedFullPath $Path
  $name = [System.IO.Path]::GetFileName($normalizedPath)

  if ([string]::IsNullOrWhiteSpace($name)) {
    $root = [System.IO.Path]::GetPathRoot($normalizedPath)

    if (-not [string]::IsNullOrWhiteSpace($root)) {
      $name = $root.Replace(':', '').Trim('\', '/')
    }
  }

  if ([string]::IsNullOrWhiteSpace($name)) {
    $name = 'root'
  }

  return $name
}

function Get-UniqueBundleFiles {
  param(
    [Parameter(Mandatory = $true)]
    [string[]]$Sources,

    [Parameter(Mandatory = $true)]
    [string]$OutputFile
  )

  $result = New-Object System.Collections.Generic.List[object]

  # A comparer miatt Windows alatt a kis- és nagybetű nem számít.
  $processedFiles = New-Object `
    'System.Collections.Generic.HashSet[string]' `
    ([System.StringComparer]::OrdinalIgnoreCase)

  $normalizedOutputFile = [System.IO.Path]::GetFullPath($OutputFile)

  foreach ($sourcePath in $Sources) {
    if ([string]::IsNullOrWhiteSpace($sourcePath)) {
      continue
    }

    if (-not (Test-Path -LiteralPath $sourcePath)) {
      continue
    }

    $item = Get-Item -LiteralPath $sourcePath -Force

    # --------------------------------------------------------------
    # Közvetlenül hozzáadott fájl
    # --------------------------------------------------------------

    if (-not $item.PSIsContainer) {
      if (-not (Test-AllowedFile $item)) {
        continue
      }

      $fullPath = $item.FullName

      if ($fullPath -eq $normalizedOutputFile) {
        continue
      }

      if ($processedFiles.Add($fullPath)) {
        $result.Add(
          [pscustomobject]@{
            FullPath   = $fullPath
            DisplayPath = $item.Name
          }
        )
      }

      continue
    }

    # --------------------------------------------------------------
    # Hozzáadott mappa
    # --------------------------------------------------------------

    $folderPath = Get-NormalizedFullPath $item.FullName
    $sourceName = Get-SafeSourceName $folderPath

    $files = Get-IncludedFiles -FolderPath $folderPath

    foreach ($file in $files) {
      $fullPath = $file.FullName

      if ($fullPath -eq $normalizedOutputFile) {
        continue
      }

      if (-not $processedFiles.Add($fullPath)) {
        continue
      }

      $relativePath = Get-RelativePath `
        -BasePath $folderPath `
        -FullPath $fullPath

      $displayPath = Join-Path $sourceName $relativePath
      $displayPath = $displayPath.Replace('\', '/')

      $result.Add(
        [pscustomobject]@{
          FullPath    = $fullPath
          DisplayPath = $displayPath
        }
      )
    }
  }

  return $result
}

function Build-Bundle {
  param(
    [Parameter(Mandatory = $true)]
    [string[]]$Sources,

    [Parameter(Mandatory = $true)]
    [string]$OutputFile
  )

  if ($Sources.Count -eq 0) {
    throw 'Nincs hozzáadva egyetlen fájl vagy mappa sem.'
  }

  $outputDirectory = Split-Path -Parent $OutputFile

  if ([string]::IsNullOrWhiteSpace($outputDirectory)) {
    throw 'Nincs beállítva kimeneti mappa.'
  }

  if (-not (Test-Path -LiteralPath $outputDirectory)) {
    [System.IO.Directory]::CreateDirectory($outputDirectory) | Out-Null
  }

  $files = Get-UniqueBundleFiles `
    -Sources $Sources `
    -OutputFile $OutputFile

  if ($files.Count -eq 0) {
    throw 'A kiválasztott fájlokban és mappákban nem található feldolgozható fájl.'
  }

  $stringBuilder = New-Object System.Text.StringBuilder
  $utf8 = New-Object System.Text.UTF8Encoding($false)

  foreach ($file in $files) {
    [void]$stringBuilder.AppendLine(
      "-----BEGIN FILE $($file.DisplayPath)-----"
    )

    try {
      $content = [System.IO.File]::ReadAllText(
        $file.FullPath,
        $utf8
      )
    }
    catch {
      throw "Nem sikerült beolvasni a fájlt: $($file.FullPath)`r`n$($_.Exception.Message)"
    }

    [void]$stringBuilder.AppendLine($content)

    [void]$stringBuilder.AppendLine(
      "-----END FILE $($file.DisplayPath)-----"
    )

    [void]$stringBuilder.AppendLine()
  }

  # UTF-8 BOM-mal mentés.
  $utf8WithBom = New-Object System.Text.UTF8Encoding($true)

  [System.IO.File]::WriteAllText(
    $OutputFile,
    $stringBuilder.ToString(),
    $utf8WithBom
  )

  return $files.Count
}

# ----------------------------------------------------------------------
# UI
# ----------------------------------------------------------------------

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Bundler'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(760, 730)
$form.MinimumSize = New-Object System.Drawing.Size(776, 769)
$form.Topmost = $false

# ----------------------------------------------------------------------
# Források
# ----------------------------------------------------------------------

$lblSources = New-Object System.Windows.Forms.Label
$lblSources.Text = 'Hozzáadott fájlok és mappák:'
$lblSources.AutoSize = $true
$lblSources.Location = New-Object System.Drawing.Point(15, 15)

$listSources = New-Object System.Windows.Forms.ListBox
$listSources.Location = New-Object System.Drawing.Point(15, 40)
$listSources.Size = New-Object System.Drawing.Size(610, 260)
$listSources.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right
$listSources.SelectionMode = `
  [System.Windows.Forms.SelectionMode]::MultiExtended
$listSources.HorizontalScrollbar = $true
$listSources.AllowDrop = $true

$btnAddFiles = New-Object System.Windows.Forms.Button
$btnAddFiles.Text = '+ Fájl'
$btnAddFiles.Location = New-Object System.Drawing.Point(640, 40)
$btnAddFiles.Size = New-Object System.Drawing.Size(105, 30)
$btnAddFiles.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$btnAddFolder = New-Object System.Windows.Forms.Button
$btnAddFolder.Text = '+ Mappa'
$btnAddFolder.Location = New-Object System.Drawing.Point(640, 80)
$btnAddFolder.Size = New-Object System.Drawing.Size(105, 30)
$btnAddFolder.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$btnRemove = New-Object System.Windows.Forms.Button
$btnRemove.Text = 'Kijelölt törlése'
$btnRemove.Location = New-Object System.Drawing.Point(640, 140)
$btnRemove.Size = New-Object System.Drawing.Size(105, 30)
$btnRemove.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$btnClear = New-Object System.Windows.Forms.Button
$btnClear.Text = 'Lista ürítése'
$btnClear.Location = New-Object System.Drawing.Point(640, 180)
$btnClear.Size = New-Object System.Drawing.Size(105, 30)
$btnClear.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$lblDragDrop = New-Object System.Windows.Forms.Label
$lblDragDrop.Text = 'Fájlokat és mappákat rá is húzhatsz a listára.'
$lblDragDrop.AutoSize = $true
$lblDragDrop.ForeColor = [System.Drawing.Color]::DimGray
$lblDragDrop.Location = New-Object System.Drawing.Point(15, 307)
$lblDragDrop.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left

# ----------------------------------------------------------------------
# Kimenet
# ----------------------------------------------------------------------

$grpOutput = New-Object System.Windows.Forms.GroupBox
$grpOutput.Text = 'Kimenet'
$grpOutput.Location = New-Object System.Drawing.Point(15, 340)
$grpOutput.Size = New-Object System.Drawing.Size(730, 100)
$grpOutput.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$lblOutputDir = New-Object System.Windows.Forms.Label
$lblOutputDir.Text = 'Kimeneti mappa:'
$lblOutputDir.AutoSize = $true
$lblOutputDir.Location = New-Object System.Drawing.Point(12, 28)

$txtOutputDir = New-Object System.Windows.Forms.TextBox
$txtOutputDir.Location = New-Object System.Drawing.Point(115, 25)
$txtOutputDir.Size = New-Object System.Drawing.Size(480, 20)
$txtOutputDir.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$btnBrowseOutput = New-Object System.Windows.Forms.Button
$btnBrowseOutput.Text = 'Tallózás...'
$btnBrowseOutput.Location = New-Object System.Drawing.Point(610, 23)
$btnBrowseOutput.Size = New-Object System.Drawing.Size(100, 25)
$btnBrowseOutput.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$lblBundleFileName = New-Object System.Windows.Forms.Label
$lblBundleFileName.Text = 'Bundle fájlnév:'
$lblBundleFileName.AutoSize = $true
$lblBundleFileName.Location = New-Object System.Drawing.Point(12, 65)

$txtBundleFileName = New-Object System.Windows.Forms.TextBox
$txtBundleFileName.Location = New-Object System.Drawing.Point(115, 62)
$txtBundleFileName.Size = New-Object System.Drawing.Size(220, 20)

$grpOutput.Controls.AddRange(@(
  $lblOutputDir,
  $txtOutputDir,
  $btnBrowseOutput,
  $lblBundleFileName,
  $txtBundleFileName
))

# ----------------------------------------------------------------------
# AI prompt
# ----------------------------------------------------------------------

$grpPrompt = New-Object System.Windows.Forms.GroupBox
$grpPrompt.Text = 'AI prompt'
$grpPrompt.Location = New-Object System.Drawing.Point(15, 452)
$grpPrompt.Size = New-Object System.Drawing.Size(730, 145)
$grpPrompt.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$txtPrompt = New-Object System.Windows.Forms.TextBox
$txtPrompt.Location = New-Object System.Drawing.Point(12, 22)
$txtPrompt.Size = New-Object System.Drawing.Size(590, 45)
$txtPrompt.Multiline = $true
$txtPrompt.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
$txtPrompt.ReadOnly = $true
$txtPrompt.WordWrap = $true
$txtPrompt.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$txtPrompt.Text = @'
A teljes bundle alapján válaszolj, ne a snippetből. Mondd meg lépésről lépésre, melyik fájlba pontosan mit és hova írjak.
'@

$lblTask = New-Object System.Windows.Forms.Label
$lblTask.Text = 'Feladat:'
$lblTask.AutoSize = $true
$lblTask.Location = New-Object System.Drawing.Point(12, 75)
$lblTask.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Bottom

$txtTask = New-Object System.Windows.Forms.TextBox
$txtTask.Location = New-Object System.Drawing.Point(65, 72)
$txtTask.Size = New-Object System.Drawing.Size(537, 55)
$txtTask.Multiline = $true
$txtTask.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
$txtTask.WordWrap = $true
$txtTask.AcceptsReturn = $true
$txtTask.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right -bor
  [System.Windows.Forms.AnchorStyles]::Bottom

$btnCopyPrompt = New-Object System.Windows.Forms.Button
$btnCopyPrompt.Text = 'Másolás'
$btnCopyPrompt.Location = New-Object System.Drawing.Point(610, 22)
$btnCopyPrompt.Size = New-Object System.Drawing.Size(100, 30)
$btnCopyPrompt.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Top -bor
  [System.Windows.Forms.AnchorStyles]::Right

$grpPrompt.Controls.AddRange(@(
  $txtPrompt,
  $lblTask,
  $txtTask,
  $btnCopyPrompt
))
# ----------------------------------------------------------------------
# Futtatás és státusz
# ----------------------------------------------------------------------

$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = 'Bundle készítése'
$btnRun.Location = New-Object System.Drawing.Point(15, 610)
$btnRun.Size = New-Object System.Drawing.Size(200, 32)
$btnRun.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left

$btnOpenOutput = New-Object System.Windows.Forms.Button
$btnOpenOutput.Text = 'Kimeneti mappa megnyitása'
$btnOpenOutput.Location = New-Object System.Drawing.Point(225, 610)
$btnOpenOutput.Size = New-Object System.Drawing.Size(180, 32)
$btnOpenOutput.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = 'Készen áll.'
$lblStatus.AutoEllipsis = $true
$lblStatus.Location = New-Object System.Drawing.Point(15, 652)
$lblStatus.Size = New-Object System.Drawing.Size(730, 20)
$lblStatus.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$footerSeparator = New-Object System.Windows.Forms.Label
$footerSeparator.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
$footerSeparator.AutoSize = $false
$footerSeparator.Location = New-Object System.Drawing.Point(15, 674)
$footerSeparator.Size = New-Object System.Drawing.Size(730, 2)
$footerSeparator.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$lnkGitHub = New-Object System.Windows.Forms.LinkLabel
$lnkGitHub.Text = 'github.com/sdidealap/bundler'
$lnkGitHub.AutoSize = $false
$lnkGitHub.Location = New-Object System.Drawing.Point(15, 682)
$lnkGitHub.Size = New-Object System.Drawing.Size(730, 18)
$lnkGitHub.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lnkGitHub.LinkColor = [System.Drawing.Color]::RoyalBlue
$lnkGitHub.ActiveLinkColor = [System.Drawing.Color]::MediumBlue
$lnkGitHub.VisitedLinkColor = [System.Drawing.Color]::Purple
$lnkGitHub.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$lblVersion = New-Object System.Windows.Forms.Label
$lblVersion.Text = "v$BundlerVersion"
$lblVersion.AutoSize = $false
$lblVersion.Location = New-Object System.Drawing.Point(15, 702)
$lblVersion.Size = New-Object System.Drawing.Size(730, 18)
$lblVersion.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lblVersion.ForeColor = [System.Drawing.Color]::DimGray
$lblVersion.Anchor = `
  [System.Windows.Forms.AnchorStyles]::Bottom -bor
  [System.Windows.Forms.AnchorStyles]::Left -bor
  [System.Windows.Forms.AnchorStyles]::Right

$form.Controls.AddRange(@(
  $lblSources,
  $listSources,
  $btnAddFiles,
  $btnAddFolder,
  $btnRemove,
  $btnClear,
  $lblDragDrop,
  $grpOutput,
  $grpPrompt,
  $btnRun,
  $btnOpenOutput,
  $lblStatus,
  $footerSeparator,
  $lnkGitHub,
  $lblVersion
))

# ----------------------------------------------------------------------
# Lista és config kezelése
# ----------------------------------------------------------------------

function Get-SourceList {
  $sources = @()

  foreach ($item in $listSources.Items) {
    $sources += [string]$item
  }

  return $sources
}

function Save-CurrentConfig {
  $config = [pscustomobject]@{
    sources        = @(Get-SourceList)
    outputDir      = $txtOutputDir.Text
    bundleFileName = $txtBundleFileName.Text
    task           = $txtTask.Text
  }

  Save-Config -Config $config
}

function Add-SourceToList {
  param(
    [Parameter(Mandatory = $true)]
    [string]$Path
  )

  if ([string]::IsNullOrWhiteSpace($Path)) {
    return
  }

  if (-not (Test-Path -LiteralPath $Path)) {
    return
  }

  $normalizedPath = Get-NormalizedFullPath $Path

  foreach ($existingItem in $listSources.Items) {
    if (
      [string]::Equals(
        [string]$existingItem,
        $normalizedPath,
        [System.StringComparison]::OrdinalIgnoreCase
      )
    ) {
      return
    }
  }

  [void]$listSources.Items.Add($normalizedPath)
}

# ----------------------------------------------------------------------
# Eseménykezelők
# ----------------------------------------------------------------------

$btnAddFiles.Add_Click({
  $dialog = New-Object System.Windows.Forms.OpenFileDialog
  $dialog.Title = 'Válaszd ki a hozzáadandó fájlokat'
  $dialog.Multiselect = $true
  $dialog.CheckFileExists = $true
  $dialog.Filter = 'Minden fájl (*.*)|*.*'

  if (
    $dialog.ShowDialog() -eq
    [System.Windows.Forms.DialogResult]::OK
  ) {
    foreach ($fileName in $dialog.FileNames) {
      Add-SourceToList -Path $fileName
    }

    Save-CurrentConfig
    $lblStatus.Text = "$($dialog.FileNames.Count) fájl hozzáadva."
  }
})

$btnAddFolder.Add_Click({
  $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description = 'Válaszd ki a hozzáadandó mappát'
  $dialog.ShowNewFolderButton = $false

  if (
    $dialog.ShowDialog() -eq
    [System.Windows.Forms.DialogResult]::OK
  ) {
    Add-SourceToList -Path $dialog.SelectedPath
    Save-CurrentConfig

    $lblStatus.Text = 'Mappa hozzáadva.'
  }
})

$btnRemove.Add_Click({
  if ($listSources.SelectedIndices.Count -eq 0) {
    $lblStatus.Text = 'Nincs kijelölve törlendő elem.'
    return
  }

  # Hátulról törlünk, hogy az indexek ne tolódjanak el.
  for (
    $index = $listSources.SelectedIndices.Count - 1
    $index -ge 0
    $index--
  ) {
    $selectedIndex = $listSources.SelectedIndices[$index]
    $listSources.Items.RemoveAt($selectedIndex)
  }

  Save-CurrentConfig
  $lblStatus.Text = 'A kijelölt elemek törölve.'
})

$btnClear.Add_Click({
  if ($listSources.Items.Count -eq 0) {
    return
  }

  $answer = [System.Windows.Forms.MessageBox]::Show(
    'Biztosan törlöd az összes hozzáadott fájlt és mappát?',
    'Lista ürítése',
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Question
  )

  if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
    $listSources.Items.Clear()
    Save-CurrentConfig

    $lblStatus.Text = 'A lista kiürítve.'
  }
})

$btnBrowseOutput.Add_Click({
  $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description = 'Válaszd ki a bundle kimeneti mappáját'

  if (
    -not [string]::IsNullOrWhiteSpace($txtOutputDir.Text) -and
    (Test-Path -LiteralPath $txtOutputDir.Text)
  ) {
    $dialog.SelectedPath = $txtOutputDir.Text
  }

  if (
    $dialog.ShowDialog() -eq
    [System.Windows.Forms.DialogResult]::OK
  ) {
    $txtOutputDir.Text = $dialog.SelectedPath
    Save-CurrentConfig

    $lblStatus.Text = 'Kimeneti mappa beállítva.'
  }
})

$listSources.Add_DragEnter({
  param($sender, $eventArgs)

  if (
    $eventArgs.Data.GetDataPresent(
      [System.Windows.Forms.DataFormats]::FileDrop
    )
  ) {
    $eventArgs.Effect = [System.Windows.Forms.DragDropEffects]::Copy
  }
  else {
    $eventArgs.Effect = [System.Windows.Forms.DragDropEffects]::None
  }
})

$listSources.Add_DragDrop({
  param($sender, $eventArgs)

  $paths = $eventArgs.Data.GetData(
    [System.Windows.Forms.DataFormats]::FileDrop
  )

  foreach ($path in $paths) {
    Add-SourceToList -Path $path
  }

  Save-CurrentConfig
  $lblStatus.Text = "$($paths.Count) elem hozzáadva."
})

$txtOutputDir.Add_Leave({
  Save-CurrentConfig
})

$txtBundleFileName.Add_Leave({
  Save-CurrentConfig
})

$txtTask.Add_Leave({
  Save-CurrentConfig
})

$btnCopyPrompt.Add_Click({
  try {
    $promptText = $txtPrompt.Text.TrimEnd()
    $taskText = $txtTask.Text.Trim()

    if ([string]::IsNullOrWhiteSpace($taskText)) {
      $lblStatus.Text = 'Először írd be a feladatot.'
      $txtTask.Focus()
      return
    }

    $clipboardText = (
      $promptText +
      "`r`n`r`n" +
      "Feladat: " +
      $taskText
    )

    Save-CurrentConfig

    [System.Windows.Forms.Clipboard]::SetText($clipboardText)

    $lblStatus.Text = 'A prompt és a feladat a vágólapra másolva.'
  }
  catch {
    $lblStatus.Text = (
      "A prompt másolása sikertelen: $($_.Exception.Message)"
    )
  }
})

$lnkGitHub.Add_LinkClicked({
  try {
    Start-Process 'https://github.com/sdidealap/bundler'
    $lnkGitHub.LinkVisited = $true
  }
  catch {
    $lblStatus.Text = (
      "A GitHub oldal megnyitása sikertelen: " +
      $_.Exception.Message
    )
  }
})

$btnOpenOutput.Add_Click({
  try {
    if ([string]::IsNullOrWhiteSpace($txtOutputDir.Text)) {
      throw 'Nincs beállítva kimeneti mappa.'
    }

    if (-not (Test-Path -LiteralPath $txtOutputDir.Text)) {
      throw 'A kimeneti mappa nem létezik.'
    }

    Start-Process explorer.exe -ArgumentList @(
      "`"$($txtOutputDir.Text)`""
    )
  }
  catch {
    $lblStatus.Text = "Hiba: $($_.Exception.Message)"
  }
})

$btnRun.Add_Click({
  try {
    $btnRun.Enabled = $false
    $lblStatus.Text = 'Bundle készítése...'
    $form.Refresh()

    $sources = @(Get-SourceList)

    if ($sources.Count -eq 0) {
      throw 'Először adj hozzá legalább egy fájlt vagy mappát.'
    }

    $outputDirectory = $txtOutputDir.Text.Trim()

    if ([string]::IsNullOrWhiteSpace($outputDirectory)) {
      $outputDirectory = $ScriptDir
      $txtOutputDir.Text = $outputDirectory
    }

    $bundleFileName = $txtBundleFileName.Text.Trim()

    if ([string]::IsNullOrWhiteSpace($bundleFileName)) {
      $bundleFileName = 'bundle.txt'
      $txtBundleFileName.Text = $bundleFileName
    }

    if (
      $bundleFileName.IndexOfAny(
        [System.IO.Path]::GetInvalidFileNameChars()
      ) -ge 0
    ) {
      throw 'A bundle fájlneve érvénytelen karaktert tartalmaz.'
    }

    $outputFile = Join-Path $outputDirectory $bundleFileName

    Save-CurrentConfig

    $fileCount = Build-Bundle `
      -Sources $sources `
      -OutputFile $outputFile

    $lblStatus.Text = (
      "Bundle elkészült: $fileCount fájl → $outputFile"
    )

    [System.Windows.Forms.MessageBox]::Show(
      "A bundle sikeresen elkészült.`r`n`r`n" +
      "Fájlok száma: $fileCount`r`n" +
      "Kimenet: $outputFile",
      'Bundle elkészült',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
  }
  catch {
    $lblStatus.Text = "Hiba: $($_.Exception.Message)"

    [System.Windows.Forms.MessageBox]::Show(
      $_.Exception.Message,
      'Bundler hiba',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  }
  finally {
    $btnRun.Enabled = $true
  }
})

# ----------------------------------------------------------------------
# Inicializálás
# ----------------------------------------------------------------------

$config = Load-Config

foreach ($source in @($config.sources)) {
  if (
    -not [string]::IsNullOrWhiteSpace([string]$source) -and
    (Test-Path -LiteralPath ([string]$source))
  ) {
    Add-SourceToList -Path ([string]$source)
  }
}

if ([string]::IsNullOrWhiteSpace($config.outputDir)) {
  $txtOutputDir.Text = $ScriptDir
}
else {
  $txtOutputDir.Text = $config.outputDir
}

if ([string]::IsNullOrWhiteSpace($config.bundleFileName)) {
  $txtBundleFileName.Text = 'bundle.txt'
}
else {
  $txtBundleFileName.Text = $config.bundleFileName
}

if ($null -eq $config.task) {
  $txtTask.Text = ''
}
else {
  $txtTask.Text = [string]$config.task
}

[void]$form.ShowDialog()
