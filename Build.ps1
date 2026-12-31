#Requires -Version 7.4
[CmdletBinding()]
param(
    [string]$Output = (Join-Path $PSScriptRoot 'build'),
    [string]$LarpZip,
    [string]$DilihZip,
    [ValidateSet('Dilih','RecorderMain','Recorder','RecorderSampler','RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos','RecorderDilih','Baseline')]
    [string]$Series = 'Dilih',
    [string]$SourceMirror,
    [string]$ResumeFrom,
    [switch]$SourceOnly,
    [switch]$NativeTranslation,
    [string]$PerformanceTrial,
    [switch]$Test,
    [string]$DilihTablesZip
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($PerformanceTrial -and ($Series -ne 'RecorderDilihThanontos' -or $NativeTranslation)) {
    throw 'Performance trials require the regular RecorderDilihThanontos control'
}
if ($NativeTranslation -and $Series -ne 'RecorderDilihThanontos') {
    throw 'NativeTranslation requires the RecorderDilihThanontos series'
}
if ($DilihTablesZip -and ($SourceOnly -or $Series -notin 'RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos')) {
    throw 'Private tables require a compiled DILIH preview or performance build.'
}
if ($ResumeFrom -and (!$SourceOnly -or $Test -or $Series -notin 'RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos')) {
    throw 'ResumeFrom is only for source-only main preview or performance iterations.'
}
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
if (Test-Path -LiteralPath $Output) { throw "Use a fresh output directory: $Output" }
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Output))
if ($drive.Name -like 'E:*' -and $drive.AvailableFreeSpace -lt 730GB) { throw 'Reserve 700 GiB plus build space on E:' }
$lock = Get-Content "$PSScriptRoot/configuration/stack.json" -Raw | ConvertFrom-Json
$src = Join-Path $Output 'source'
$patches = Join-Path $PSScriptRoot 'patches'
New-Item -ItemType Directory -Path $src | Out-Null
function Assert-Equal($Actual, $Expected, $Label) {
    if ($Actual -cne $Expected) { throw "$Label mismatch: $Actual expected $Expected" }
}
function Get-Archive($Info, $Local, $Name) {
    if (!$Local) {
        $Local = Join-Path $Output "$Name.zip"
        Invoke-WebRequest -Uri $Info.zip -OutFile $Local
    }
    $file = (Resolve-Path -LiteralPath $Local).Path
    Assert-Equal (Get-FileHash -LiteralPath $file).Hash $Info.sha256 $Name
    return $file
}
git init -q $src
git -C $src config core.autocrlf true
$private = $Series -ne 'Dilih'
$early = $Series -in 'RecorderMain','Recorder','RecorderSampler','RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos'
if ($private) { $order = Get-Content "$PSScriptRoot/configuration/recorder.json" -Raw | ConvertFrom-Json }
# The main preview is separate from the complete historical donor series.
if ($Series -eq 'RecorderMain') {
    $order = Get-Content "$PSScriptRoot/configuration/recorder-main.json" -Raw | ConvertFrom-Json
    $lock.base.url = $order.url
    $lock.base.commit = $order.vanilla
} elseif ($early) {
    $order = $order.main
    $lock.base.commit = $order.vanilla
}
$sources = @($lock.base)
if (!$early) { $sources += $lock.dilih }
foreach ($source in $sources) {
    if ($SourceMirror) {
        git -C $src fetch --no-tags --depth=1 $SourceMirror $source.commit
    } elseif ($early) {
        git -C $src fetch --no-tags --depth=1 $source.url $source.commit
    } else {
        git -C $src fetch --no-tags --depth=1 $source.url "refs/tags/$($source.tag)"
    }
    if ($early) {
        Assert-Equal (git -C $src rev-parse 'FETCH_HEAD^{commit}') $source.commit 'Recorder base'
        continue
    }
    Assert-Equal (git -C $src rev-parse 'FETCH_HEAD^{commit}') $source.commit $source.tag
    git -C $src update-ref "refs/tags/$($source.tag)" $source.commit
}
$base = $lock.base.commit
$donor = $lock.dilih.commit
git -C $src checkout -q --detach $base
if ($private) {
    Assert-Equal $base $order.vanilla 'Recorder input'
    function Add-RecorderPatch($Name, $Expected) {
        $file = Join-Path $patches "$Name.patch"
        git -C $src apply --index --whitespace=error $file
        Assert-Equal (git -C $src write-tree) $Expected $Name
        Write-Host "$Name verified $Expected"
    }
    if ($Series -eq 'RecorderMain') {
        $file = Join-Path $patches "$($order.patch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $file).Hash $order.sha256 'Recorder integration'
        Add-RecorderPatch $order.patch $order.integrationTree
        $dispatch = Join-Path $patches "$($order.dispatchPatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $dispatch).Hash $order.dispatchSha256 'Dispatch probe'
        Add-RecorderPatch $order.dispatchPatch $order.dispatchTree
        $rtPatch = Join-Path $patches "$($order.rtPatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $rtPatch).Hash $order.rtSha256 'RT recorder'
        Add-RecorderPatch $order.rtPatch $order.rtTree
        $pending = Join-Path $patches "$($order.pendingPatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $pending).Hash $order.pendingSha256 'Pipeline waits'
        Add-RecorderPatch $order.pendingPatch $order.pendingTree
        $execute = Join-Path $patches "$($order.executePatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $execute).Hash $order.executeSha256 'Submission timing'
        Add-RecorderPatch $order.executePatch $order.executeTree
        $textures = Join-Path $patches "$($order.texturePatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $textures).Hash $order.textureSha256 'Texture submission timing'
        Add-RecorderPatch $order.texturePatch $order.textureTree
        $rtManifest = Join-Path $patches "$($order.rtManifestPatch).patch"
        Assert-Equal (Get-FileHash -LiteralPath $rtManifest).Hash $order.rtManifestSha256 'RT source registration'
        Add-RecorderPatch $order.rtManifestPatch $order.tree
        git -C $src diff --quiet
        if (!$SourceOnly) {
            & "$PSScriptRoot/scripts/Compile.ps1" -Source $src -Output $Output -StageShaders -Test:$Test
        }
        return
    }
    $firstPatch = if ($early) { 'recorder/first/compat-main/01-recorder' } else { 'recorder/first/01-recorder' }
    Add-RecorderPatch $firstPatch $order.recorder
    if ($early) {
        Add-RecorderPatch 'recorder/first/compat-main/02-late-submit-lock' $order.lateLock
    }
    if ($Series -ne 'Recorder') {
        Add-RecorderPatch 'DILIH/recorder/02-dilih-cpu-sampler' $order.sampler
        Add-RecorderPatch 'DILIH/recorder/03-sampler-adapter' $order.sampledRecorder
    }
    if ($early) {
        $manifestTree = if ($Series -eq 'Recorder') { $order.manifest } else { $order.sampledManifest }
        Add-RecorderPatch 'recorder/first/compat-main/03-recorder-manifest' $manifestTree
        $meterTree = if ($Series -eq 'Recorder') { $order.meter } else { $order.sampledMeter }
        Add-RecorderPatch 'recorder/first/compat-main/04-frame-intervals' $meterTree
        if ($Series -in 'RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos') {
            & "$PSScriptRoot/scripts/Replay-Ports.ps1" -Source $src -Output $Output -ResumeFrom $ResumeFrom -Series $Series
        }
        & "$PSScriptRoot/scripts/Apply-RecorderTiming.ps1" -Source $src
        if ($Series -eq 'RecorderDilihThanontos' -and !$NativeTranslation) {
            # Apply the baseline once, before any independent experiment.
            $experiments = Get-Content "$PSScriptRoot/configuration/performance-trials.json" -Raw | ConvertFrom-Json -AsHashtable
            Assert-Equal (git -C $src write-tree) $experiments.inputTree 'Performance baseline input'
            $changes = @()
            if ($PerformanceTrial -ne 'pre-6756') {
                if (!$experiments.baseline) { throw 'Missing performance baseline' }
                # Historical selectors stop at the named baseline revision.
                $last = [array]::IndexOf([string[]]$experiments.baseline.id, $PerformanceTrial)
                if ($last -ge 0) {
                    $changes += $experiments.baseline[0..$last]
                } else {
                    $changes += $experiments.baseline
                }
                if ($PerformanceTrial -and $last -lt 0) {
                    if (!$experiments.trials.Contains($PerformanceTrial)) { throw "Unknown performance trial $PerformanceTrial" }
                    $changes += $experiments.trials[$PerformanceTrial]
                }
            }
            foreach ($change in $changes) {
                $file = Join-Path $PSScriptRoot $change.path
                Assert-Equal (Get-FileHash -LiteralPath $file).Hash $change.sha256 $change.path
                git -C $src apply --index --whitespace=error $file
                Assert-Equal (git -C $src write-tree) $change.tree $change.path
            }
        }
        if ($NativeTranslation) {
            $native = Get-Content "$PSScriptRoot/configuration/native-translation.json" -Raw | ConvertFrom-Json
            Assert-Equal (git -C $src write-tree) $native.inputTree 'Native translation input'
            foreach ($change in $native.patches) {
                $file = Join-Path $patches $change.path
                Assert-Equal (Get-FileHash -LiteralPath $file).Hash $change.sha256 $change.path
                git -C $src apply --index --whitespace=error $file
                Assert-Equal (git -C $src write-tree) $change.tree $change.path
            }
        }
        # The same recorder probes follow the exact performance or native tree.
        # Only the standalone variant lacks the sampler's Windows bindings.
        $probes = @('08-mutex-scheduling')
        if ($Series -eq 'Recorder') { $probes += '09-runnable-standalone' } else { $probes += '10-sampler-log' }
        foreach ($probe in $probes) {
            $file = Join-Path $patches "recorder/first/compat-main/$probe.patch"
            Assert-Equal (Get-FileHash -LiteralPath $file).Hash $order.contention.$probe $probe
            git -C $src apply --index --whitespace=error $file
            Write-Host "$probe applied $(git -C $src write-tree)"
        }
        git -C $src diff --quiet
        if (!$SourceOnly) {
            & "$PSScriptRoot/scripts/Compile.ps1" -Source $src -Output $Output -StageShaders:(-not $NativeTranslation) -NativeTranslation:$NativeTranslation -Thanontos:($Series -eq 'RecorderDilihThanontos') -Test:$Test
            if ($Series -in 'RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos') {
                # Only seed a fresh package. Never replace a player's existing overrides.
                [IO.File]::Copy("$PSScriptRoot/configuration/user.env", (Join-Path $Output 'user.env'), $false)
                if ($DilihTablesZip) {
                    & "$PSScriptRoot/scripts/Stage-DilihTables.ps1" -Archive $DilihTablesZip -Output $Output
                }
                # Copy only the dependency notices in the verified preview tree.
                $notices = git -C $src ls-files -- package/bin/licenses/fontdue package/bin/licenses/libdeflate
                foreach ($notice in $notices) {
                    $destination = Join-Path $Output $notice.Substring('package/'.Length)
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
                    [IO.File]::Copy((Join-Path $src $notice), $destination)
                }
            }
        }
        return
    }
}
# The source tags supply excluded material without copying it into this repository.
# Match only paths fixed by the lock file. Removed paths must be absent in the donor.
$paths = @{}
foreach ($rev in $base,$donor) {
    foreach ($name in (git -C $src ls-tree -r --name-only $rev)) {
        $key = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($name)))
        if (!$paths.ContainsKey($key)) { $paths[$key] = @{Name=$name;Donor=$false} }
        if ($rev -eq $donor) { $paths[$key].Donor = $true }
    }
}
foreach ($stage in $lock.series) {
    $file = Join-Path $patches "DILIH/$($stage.name).patch"
    Assert-Equal (Get-FileHash -LiteralPath $file).Hash $stage.sha256 $stage.name
    $skip = @()
    if ($private) {
        # DILIH reorganizes the host. Take its locked versions of shared files
        # and attach the matching probes below. The recorder crate stays intact.
        $shared = @($order.overlap | Where-Object {
            ($stage.name -eq '01-workspace' -and $_ -eq 'Cargo.lock') -or
            ($stage.name -eq '03-gpu' -and $_ -like 'crates/larp-gpu/*')
        })
        if ($shared.Count) {
            $skip = @($shared | ForEach-Object { "--exclude=$_" })
            git -C $src --literal-pathspecs restore --source=$donor --worktree --staged -- @shared
        }
        if ($stage.name -eq '03-gpu') {
            $skip += '--exclude=crates/larp-gpu/src/cpusample.rs','--exclude=crates/larp-gpu/src/cpusample/*'
        }
    }
    git -C $src apply --index --check --whitespace=nowarn @skip $file
    git -C $src apply --index --whitespace=nowarn @skip $file
    if ($stage.external.Count) {
        $names = foreach ($item in $stage.external) {
            $entry = $paths[$item.pathHash]
            if (!$entry -or $item.action -notin 'restore','delete') { throw "Invalid external path in $($stage.name)" }
            Assert-Equal $entry.Donor ($item.action -eq 'restore') $stage.name
            # The exact sampler tests already live in the extracted crate.
            if ($private -and $entry.Name -eq 'crates/larp-gpu/src/cpusample/tests.rs') { continue }
            $entry.Name
        }
        if ($names) { git -C $src --literal-pathspecs restore --source=$donor --worktree --staged -- @names }
    }
    $expected = if ($private) { $order.stages.($stage.name) } else { $stage.tree }
    Assert-Equal (git -C $src write-tree) $expected $stage.name
    Write-Host "$($stage.name) verified $expected"
}
if ($private) {
    & "$PSScriptRoot/scripts/Apply-Recorder.ps1" -Source $src -Baseline:($Series -eq 'Baseline')
    if (!$SourceOnly) { & "$PSScriptRoot/scripts/Compile.ps1" -Source $src -Output $Output -Test:$Test }
    return
}
git -C $src diff --cached --quiet $donor -- . ':!AGENTS.md' ':!.github' ':!.githooks'
git -C $src diff --quiet
Get-ChildItem (Join-Path $patches 'DILIH') -File -Filter '*.patch' | Get-FileHash | ConvertTo-Json | Set-Content "$Output/replay.json"
if ($SourceOnly) { return }
if (!$IsWindows) { throw 'The native build requires Windows x64.' }
$baseZip = Get-Archive $lock.base $LarpZip 'larp'
$runtimeZip = Get-Archive $lock.dilih $DilihZip 'dilih'
& "$PSScriptRoot/scripts/Compile.ps1" -Source $src -Output $Output -Test:$Test
& "$PSScriptRoot/scripts/Package.ps1" -Output $Output -BaseZip $baseZip -RuntimeZip $runtimeZip
