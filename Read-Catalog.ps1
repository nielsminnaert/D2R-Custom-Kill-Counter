param([string]$DataDirectory,[bool]$IncludeAll)
$ErrorActionPreference='Stop'
$script:catalog=@{}
function ResolveMiscGroup($code) {
 if(!$code){return 'Other'}
 $queue=New-Object System.Collections.Queue;$queue.Enqueue($code);$seen=@{};$best=$code
 while($queue.Count){$v=[string]$queue.Dequeue();if(!$v -or $seen.ContainsKey($v)){continue};$seen[$v]=1
 if($v -in @('gem','rune','poti','char','key','scro','book','jewl')){if($typeNames[$v]){return $typeNames[$v]}else{return $v}}
 if($v -in @('misc','item','weap','armo','all')){continue};$best=$v
 foreach($parent in $parents[$v]){if($parent){$queue.Enqueue($parent)}}
 };if($typeNames[$best]){return $typeNames[$best]};return $best
}
 $refs=@{};$excel=Join-Path $DataDirectory 'global\excel'
 $script:itemMeta=@{};$bases=@{};$typeNames=@{};$parents=@{}
 $fp=Join-Path $excel 'itemtypes.txt';if(Test-Path $fp){foreach($row in (Import-Csv $fp -Delimiter "`t")){if($row.Code){$typeNames[$row.Code]=[string]$row.ItemType;$parents[$row.Code]=@($row.Equiv1,$row.Equiv2)}}}
 foreach($table in @('weapons','armor','misc')){$fp=Join-Path $excel ($table+'.txt');if(Test-Path $fp){foreach($row in (Import-Csv $fp -Delimiter "`t")){if($row.code){$bases[$row.code]=@{Name=[string]$row.name;Kind=@{weapons='Weapons';armor='Armor';misc='Miscellaneous'}[$table]}}}}}

 foreach($file in @('cubemain.txt','treasureclassex.txt')){ $fp=Join-Path $excel $file;if(Test-Path $fp){foreach($row in (Import-Csv $fp -Delimiter "`t")){if($file -eq 'cubemain.txt' -and $row.enabled -ne '1'){continue};foreach($prop in $row.PSObject.Properties){if($prop.Name -match '^(output(?: [bc])?|Item[0-9]+)$'){ $v=([string]$prop.Value).Split(',')[0].Trim();if($v){$refs[$v]=1}}}}}}
 foreach($pair in @(@('misc','Miscellaneous'),@('uniqueitems','Unique Items'),@('setitems','Set Items'))){
  $fp=Join-Path $DataDirectory ("global\excel\"+$pair[0]+'.txt');$cat=$pair[1];$script:catalog[$cat]=@{};$rowOrder=0;if(!(Test-Path -LiteralPath $fp)){continue}
  foreach($row in (Import-Csv -LiteralPath $fp -Delimiter "`t")){ $rowOrder++;$code=if($pair[0] -eq 'misc'){$row.code}else{$row.index};if(!$code -or $code -eq 'Expansion'){continue};if($pair[0] -eq 'setitems' -and ([string]::IsNullOrWhiteSpace($row.item) -or [string]::IsNullOrWhiteSpace($row.set))){continue};if(!$IncludeAll){if($pair[0] -eq 'misc' -and $row.spawnable -ne '1' -and !$refs.ContainsKey($code) -and !(@($row.PSObject.Properties | Where-Object {$_.Name -match '(Min|Max)$' -and $_.Name -notmatch '^(min|max)$' -and $_.Value -match '^[1-9][0-9]*$'}).Count)){continue};if($pair[0] -ne 'misc' -and $row.PSObject.Properties['enabled'] -and $row.enabled -ne '1' -and !$refs.ContainsKey($code)){continue}};$name=if($pair[0] -eq 'misc' -and $row.name){$row.name}else{$code};$baseCode=if($pair[0] -eq 'misc'){$code}elseif($pair[0] -eq 'setitems'){$row.item}else{$row.code};$base=$bases[$baseCode];$kind=if($base){$base.Kind}else{'Other'};$group=if($pair[0] -eq 'setitems'){$row.set}elseif($pair[0] -eq 'misc'){ResolveMiscGroup $row.type}else{''};$display=if($pair[0] -eq 'misc'){"$name ($code)"}elseif($base -and $base.Name){"$name ($($base.Name))"}else{"$name ($baseCode)"};if($script:catalog[$cat].ContainsKey($display)){$display="$display [$code]"};$script:catalog[$cat][$display]=$code;$script:itemMeta["$cat|$display"]=@{Group=$group;Kind=$kind;Order=$rowOrder} }
 }
$cat='Base Weapons / Armor';$script:catalog[$cat]=@{};foreach($code in $bases.Keys){$base=$bases[$code];if($base.Kind -notin @('Weapons','Armor')){continue};$display="$($base.Name) ($code)";$script:catalog[$cat][$display]=$code;$script:itemMeta["$cat|$display"]=@{Group=$base.Kind;Kind=$base.Kind;Order=0}}
[pscustomobject]@{Catalog=$script:catalog;Meta=$script:itemMeta}
