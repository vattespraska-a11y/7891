# 《山河剑行》全量门禁并行执行脚本（Windows PowerShell 5.1）
# 同时检查退出码与 ERROR:/SCRIPT ERROR:/USER ERROR/Parse Error，严禁放水。
param(
    [switch]$Sequential
)

$ErrorActionPreference = 'Continue'
$g = if ($env:GODOT) { $env:GODOT } else { 'G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64_console.exe' }
$py = 'G:\反重力\ai软件\Python312\python.exe'
$root = (Get-Location).Path

# 负向用例白名单（与 tests/run_all.sh 保持一致）
$allowPatterns = @(
    'bad condition dictionary',
    'unknown quest',
    'unknown event',
    'belongs to',
    'unknown battleId',
    'bad/duplicate',
    'corrupt'
)

$suites = @(
    @{ Name='run_tests';    Args=@('--headless','--path',$root,'-s','tests/run_tests.gd') },
    @{ Name='ui_tests';     Args=@('--headless','--path',$root,'res://tests/ui_tests.tscn','--quit-after','1800') },
    @{ Name='idle_breath';  Args=@('--headless','--path',$root,'--fixed-fps','60','-s','tests/test_idle_breath.gd') },
    @{ Name='foot_lock';    Args=@('--headless','--path',$root,'--fixed-fps','60','-s','tests/test_foot_lock.gd') },
    @{ Name='movement';     Args=@('--headless','--path',$root,'--fixed-fps','60','-s','tests/test_movement.gd') },
    @{ Name='open_world';   Args=@('--headless','--path',$root,'res://tests/test_open_world.tscn','--quit-after','1800') },
    @{ Name='rust_core';    Args=@('--headless','--path',$root,'-s','tests/test_rust_core.gd') },
    @{ Name='smoke_main';   Args=@('--headless','--path',$root,'res://scenes/main.tscn','--quit-after','30') },
    @{ Name='properties';   Args=@('--headless','--path',$root,'res://tests/test_properties.tscn','--quit-after','600') }
)

$totalSw = [System.Diagnostics.Stopwatch]::StartNew()
$results = @()

if ($Sequential) {
    foreach ($s in $suites) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $out = & $g @($s.Args) 2>&1 | Out-String
        $ec = $LASTEXITCODE
        $sw.Stop()
        $results += [PSCustomObject]@{ Name=$s.Name; Exit=$ec; Sec=[math]::Round($sw.Elapsed.TotalSeconds, 2); Out=$out }
    }
} else {
    # 将可能写同一 user://save_v1.json 的测试放一组顺序跑，其余完全并行，避免存档文件竞争
    $saveGroup = @('run_tests', 'properties')
    $jobs = @()
    foreach ($s in $suites) {
        if ($s.Name -in $saveGroup) { continue }
        $jobs += Start-Job -ScriptBlock {
            param($exe, $a, $name)
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $out = & $exe @a 2>&1 | Out-String
            $ec = $LASTEXITCODE
            $sw.Stop()
            [PSCustomObject]@{ Name=$name; Exit=$ec; Sec=[math]::Round($sw.Elapsed.TotalSeconds, 2); Out=$out }
        } -ArgumentList $g, $s.Args, $s.Name
    }
    $jobs += Start-Job -ScriptBlock {
        param($exe, $sList)
        $res = @()
        foreach ($s in $sList) {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $out = & $exe @($s.Args) 2>&1 | Out-String
            $ec = $LASTEXITCODE
            $sw.Stop()
            $res += [PSCustomObject]@{ Name=$s.Name; Exit=$ec; Sec=[math]::Round($sw.Elapsed.TotalSeconds, 2); Out=$out }
        }
        $res
    } -ArgumentList $g, ($suites | Where-Object { $_.Name -in $saveGroup })

    Wait-Job $jobs | Out-Null
    foreach ($j in $jobs) {
        $r = Receive-Job $j
        Remove-Job $j
        $results += $r
    }
}

# 形式化验证
$fsw = [System.Diagnostics.Stopwatch]::StartNew()
$fout = & $py (Join-Path $root 'tests\formal_verify_invariants.py') --mode=after 2>&1 | Out-String
$fec = $LASTEXITCODE
$fsw.Stop()
$results += [PSCustomObject]@{ Name='formal_inv'; Exit=$fec; Sec=[math]::Round($fsw.Elapsed.TotalSeconds, 2); Out=$fout }

$totalSw.Stop()
$failed = 0
foreach ($r in $results) {
    $errLines = ($r.Out -split "`r?`n") | Where-Object {
        $_ -match '^(ERROR:|SCRIPT ERROR:|USER ERROR|Parse Error)' -and -not ($allowPatterns | Where-Object { $line = $_; $false })
    }
    $realErrs = @()
    foreach ($el in (($r.Out -split "`r?`n") | Where-Object { $_ -match 'ERROR:|SCRIPT ERROR:|USER ERROR|Parse Error' })) {
        $allowed = $false
        foreach ($ap in $allowPatterns) {
            if ($el -match $ap) { $allowed = $true; break }
        }
        if (-not $allowed) { $realErrs += $el }
    }
    $status = if ($r.Exit -eq 0 -and $realErrs.Count -eq 0) { 'PASS' } else { 'FAIL' }
    if ($status -eq 'FAIL') { $failed++ }
    Write-Output ("{0,-12} {1,-4} exit={2} err={3} time={4}s" -f $r.Name, $status, $r.Exit, $realErrs.Count, $r.Sec)
    if ($status -eq 'FAIL') {
        $realErrs | Select-Object -First 8 | ForEach-Object { Write-Output "   ! $_" }
        ($r.Out -split "`r?`n") | Select-Object -Last 6 | ForEach-Object { Write-Output "   > $_" }
    }
}
Write-Output ("WALL_CLOCK_TOTAL={0}s FAILED={1}" -f [math]::Round($totalSw.Elapsed.TotalSeconds, 2), $failed)
exit $(if ($failed -eq 0) { 0 } else { 1 })
