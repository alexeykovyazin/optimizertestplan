# every 5 s: clock of the busiest core and the load of the machine, until ab.log has ABEND
$f='<STAND>\out\clock.csv'; 'time;core;core_load;ghz;total_load;gpu_c' | Out-File $f -Encoding ascii
for($i=0;$i -lt 900;$i++){
 $a=Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation; $c=$a | Where-Object {$_.Name -notmatch 'Total'} | Sort-Object PercentProcessorTime -Descending | Select-Object -First 1
 $g=if($i%6 -eq 0){ nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader } else {''}
 "$(Get-Date -f HH:mm:ss);$($c.Name);$($c.PercentProcessorTime);$([math]::Round($c.PercentProcessorPerformance*2.304/100,2));$(($a | Where-Object {$_.Name -eq '_Total'}).PercentProcessorTime);$g" | Out-File $f -Append -Encoding ascii
 if(Select-String -Path <STAND>\out\ab.log -Pattern 'ABEND' -Quiet){ break }; Start-Sleep 5 }
