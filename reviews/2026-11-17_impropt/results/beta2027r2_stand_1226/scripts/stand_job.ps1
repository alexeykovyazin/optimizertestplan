param([string]$Job)
$cmd = "cmd /c <STAND>\$Job.cmd > <STAND>\out\$Job.log 2>&1"
$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{CommandLine=$cmd}
"$Job pid=$($r.ProcessId) rc=$($r.ReturnValue)"
