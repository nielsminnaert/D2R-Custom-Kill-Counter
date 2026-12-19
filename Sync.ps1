param([string]$DataDirectory, [switch]$Confirmed, [string]$BackupRoot)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
function ReadTable($path) {
 $bytes=[IO.File]::ReadAllBytes($path)
 $enc=[Text.UTF8Encoding]::new($false,$true)
 $s=$enc.GetString($bytes); $bom=$s.StartsWith([string][char]0xFEFF)
 $lines=$s.TrimStart([char]0xFEFF) -split '\r?\n'
 $h=$lines[0] -split "`t"; $rows=[Collections.Generic.List[object]]::new()
 foreach($l in $lines[1..($lines.Count-1)]) {if($l -eq ''){continue}; $c=$l -split "`t"; if($c.Count -ne $h.Count){throw "Invalid column count in $path"}; $rows.Add($c)}
 $map=@{}; for($i=0;$i -lt $h.Count;$i++){ $map[$h[$i]]=$i }
 return @{path=$path;bytes=$bytes;header=$h;rows=$rows;map=$map;bom=$bom;newline=if($s.Contains("`r`n")){"`r`n"}else{"`n"}}
}
function SaveText($t){
 $sb=[Text.StringBuilder]::new()
 # D2R tables use UTF-8 without BOM.
 [void]$sb.Append(($t.header -join [char]9)); [void]$sb.Append($t.newline)
 foreach($r in $t.rows){
  if($r.Count -ne $t.header.Count){throw "Invalid output column count: $($t.path)"}
  $line=[string]::Join([string][char]9,[string[]]$r)
  if(($line.Split([char]9)).Count -ne $t.header.Count){throw 'Invalid output tabs'}
  [void]$sb.Append($line); [void]$sb.Append($t.newline)
 }
 return $sb.ToString()
}
try {
 $ini=@{}; $section=''
 foreach($line in Get-Content 'CKC-Generator.ini'){if($line -match '^\s*\[(.+)\]'){$section=$Matches[1]}elseif($section -in @('General','Progress','Charm','Paths','Colors','Starter') -and $line -match '^\s*([^=;#]+)=(.*)$'){$ini[$Matches[1].Trim()]=$Matches[2].Trim()}}
 $restrictDifficulty=$true; if($ini.ContainsKey("EnableDifficultyRestrictions")){if($ini.EnableDifficultyRestrictions -notin @("true","false","1","0")){throw "Invalid EnableDifficultyRestrictions"}; $restrictDifficulty=$ini.EnableDifficultyRestrictions -in @("true","1")}
 $count=[int]$ini.TierCount; $first=[int]$ini.FirstGeneratedTier; if($first -lt 1 -or $first -gt $count){throw "FirstGeneratedTier must be between 1 and TierCount"}; if($count -lt 1 -or $count -gt 10){throw 'CKC supports 1-10 tiers.'}
 $charmCode=([string]$ini['ItemCode']).Trim().ToLowerInvariant()
 if(!$charmCode){$charmCode='cm2'}
 if($charmCode -notin @('cm1','cm2','cm3')){throw 'Invalid charm type'}
 $spritePrefix=@{cm1='killtrackersmall';cm2='killtracker';cm3='killtrackergrand'}[$charmCode]
 function CharmSprite([int]$tier){return ('uniquecharm/{0}{1}' -f $spritePrefix,$tier)}
 for($t=1;$t -le 10;$t++){$ini["Tier${t}Sprite"]=CharmSprite $t}
 $ini['DefaultSprite']=CharmSprite 1
 $ini['UniqueOnly']='true';$ini['TooltipPrefix']='Kills:'
 $data=[IO.Path]::GetFullPath($(if($DataDirectory){$DataDirectory}else{Read-Host 'Active mod DATA directory (not backup)'}).Trim().Trim('"')); $dir=Join-Path $data 'global\excel'; $p=Join-Path $dir 'cubemain.txt'; Write-Host "Active DATA: $data"; if(!$Confirmed -and (Read-Host 'Type YES to confirm') -cne 'YES'){throw 'Cancelled'}
 $c=ReadTable $p; $u=ReadTable (Join-Path $dir 'uniqueitems.txt'); $cm=$c.map; $um=$u.map
 $codes=@{}; foreach($f in @('misc.txt','armor.txt','weapons.txt','itemtypes.txt')){ $fp=Join-Path $dir $f; if(Test-Path -LiteralPath $fp){foreach($r in (Import-Csv -LiteralPath $fp -Delimiter "`t")){if($r.code){$codes[$r.code]=1}; if($r.Code){$codes[$r.Code]=1}}}}
 foreach($file in @('uniqueitems.txt','setitems.txt')){ $fp=Join-Path $dir $file;if(Test-Path -LiteralPath $fp){foreach($entry in (Import-Csv -LiteralPath $fp -Delimiter "`t")){if($entry.index){$codes[$entry.index]=1}}}}
 if(!$codes.Count){throw 'No item code tables found.'}
 $randomTypes=@{}; $typeFile=Join-Path $dir 'itemtypes.txt'; if(Test-Path -LiteralPath $typeFile){foreach($entry in (Import-Csv -LiteralPath $typeFile -Delimiter "`t")){if($entry.Code){$randomTypes[$entry.Code]=1}}}
 function ValidReward([string]$token){if($token -match '^random:(any|uni|set):([A-Za-z0-9_]{1,4})$'){return $randomTypes.ContainsKey($Matches[2])};return $codes.ContainsKey(($token -replace '~[0-9]+$',''))}
 function RewardOutput([string]$token){if($token -match '^random:(any|uni|set):([A-Za-z0-9_]{1,4})$'){$quality=$Matches[1];$type=$Matches[2];if($quality -eq 'any'){return $type};return "$type,$quality"};return ($token -replace '~([0-9]+)$',',qty=$1')}
 function RewardLevel([string]$token){if($token -match '^random:' -or $token -in @('pgem','porb')){return '100'};return '1'}

 $names=@{}; $max=-1; foreach($r in $u.rows){$n=$r[$um['index']]; if($n){$names[$n]=$r}; $id=0; if([int]::TryParse($r[$um['*ID']],[ref]$id)){$max=[Math]::Max($max,$id)}}
 $st=ReadTable (Join-Path $dir 'itemstatcost.txt'); $pr=ReadTable (Join-Path $dir 'properties.txt'); $sk=ReadTable (Join-Path $dir 'skills.txt'); $ss=ReadTable (Join-Path $dir 'states.txt')
 function FindRow($tab,$key,$val){foreach($rr in $tab.rows){if($rr[$tab.map[$key]] -eq $val){return ,$rr}}; return $null}
 function CloneRow($tab,$key,$old,$new,$idkey){$rr=FindRow $tab $key $new; if($null -ne $rr){return ,$rr}; $src=FindRow $tab $key $old; if($null -eq $src){throw "Missing template $old"}; $rr=[string[]]$src.Clone(); $maxid=-1; foreach($x in $tab.rows){$n=0;if([int]::TryParse($x[$tab.map[$idkey]],[ref]$n)){$maxid=[Math]::Max($maxid,$n)}}; if($key -eq 'skill'){$maxid=[Math]::Max($maxid,$tab.rows.Count-1)}; $rr[$tab.map[$key]]=$new;$rr[$tab.map[$idkey]]=[string]($maxid+1);$tab.rows.Add($rr);return ,$rr}
 # Bootstrap only missing CKC rows, using tested templates and target table IDs.
 $seed=Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'Bootstrap.json') | ConvertFrom-Json
 function SeedRows($tab,$key,$idkey,$source){
  foreach($entry in $source){
   $name=$entry.$key
   if($name -match '^(?:Killtracker|kill-skill-rank|killstate|kill-display-|kill_(?:base|dummy|display)_)([0-9]+)$' -and [int]$Matches[1] -gt $count){continue}
   if($null -ne (FindRow $tab $key $name)){continue}
   $rr=[string[]]::new($tab.header.Count);foreach($field in $entry.PSObject.Properties){if($tab.map.ContainsKey($field.Name)){$rr[$tab.map[$field.Name]]=[string]$field.Value}}
   $maxid=-1;foreach($x in $tab.rows){$n=0;if([int]::TryParse($x[$tab.map[$idkey]],[ref]$n)){$maxid=[Math]::Max($maxid,$n)}}
   if($key -eq 'skill'){$maxid=[Math]::Max($maxid,$tab.rows.Count-1)}; $rr[$tab.map[$idkey]]=[string]($maxid+1);if($key -eq 'Stat' -and ($maxid+1) -ge 511){throw 'CKC stat ID limit reached'}
   $tab.rows.Add($rr)
  }
 }
 SeedRows $st 'Stat' '*ID' $seed.itemstatcost
 SeedRows $pr 'code' '*Id' $seed.properties
 SeedRows $ss 'state' '*ID' $seed.states
 SeedRows $sk 'skill' '*Id' $seed.skills
 # Correct RC2 skill IDs where implicit vanilla rows occupy those positions.
 for($i=0;$i -lt $sk.rows.Count;$i++){
  $sr=$sk.rows[$i];if($sr[$sk.map['skill']] -match '^kill-skill-(?:new|rank[0-9]+)$' -and [int]$sr[$sk.map['*Id']] -lt $i){$sr[$sk.map['*Id']]=[string]$i}
 }
 # Allocate a shared CKC carry group from existing active and base unique tables.
 $ckcPattern='^Killtracker[0-9]+(?:Reward(?:[0-9]+|Final|Recovery))?$'
 $usedCarry=[Collections.Generic.HashSet[int]]::new()
 $oldCarry=[Collections.Generic.HashSet[int]]::new()
 $carryTables=@($u)
 $baseUnique=Join-Path $dir 'base\uniqueitems.txt'
 if(Test-Path -LiteralPath $baseUnique){$carryTables+= (ReadTable $baseUnique)}
 foreach($ct in $carryTables){
  foreach($field in @('index','carry1','spawnable')){if(!$ct.map.ContainsKey($field)){throw "Missing uniqueitems column: $field"}}
  foreach($rr in $ct.rows){
   $v=0; if(![int]::TryParse($rr[$ct.map['carry1']],[ref]$v) -or $v -le 0){continue}
   if($rr[$ct.map['index']] -match $ckcPattern){if($ct -eq $u){[void]$oldCarry.Add($v)}}else{[void]$usedCarry.Add($v)}
  }
 }
 $carryGroup=1500
 if($oldCarry.Count -eq 1){foreach($v in $oldCarry){if($v -ge 1500 -and !$usedCarry.Contains($v)){$carryGroup=$v}}}
 if($carryGroup -eq 1500 -and !($oldCarry.Count -eq 1 -and $oldCarry.Contains(1500) -and !$usedCarry.Contains(1500))){
  foreach($v in $usedCarry){if($v -ge $carryGroup){if($v -eq [int]::MaxValue){throw 'No available CKC carry group'};$carryGroup=$v+1}}
 }
 Write-Host "CKC carry1 group: $carryGroup"
 SeedRows $u 'index' '*ID' $seed.uniqueitems
 $names=@{};$max=-1;foreach($r in $u.rows){$n=$r[$um['index']];if($n){$names[$n]=$r};$id=0;if([int]::TryParse($r[$um['*ID']],[ref]$id)){$max=[Math]::Max($max,$id)}}
 for($t=1;$t -le [Math]::Min(5,$count);$t++){
  $skillName=if($t -eq 1){'kill-skill-new'}else{"kill-skill-rank$t"}
  $skillRow=FindRow $sk 'skill' $skillName
  $names["Killtracker$t"][$um['par1']]=$skillRow[$sk.map['*Id']]
 }
 foreach($n in @($names.Keys)){if($n -match '^Killtracker([0-9]+)(?:Reward(?:[0-9]+|Final|Recovery))?$'){$t=[int]$Matches[1];$sn=if($t -eq 1){'kill-skill-new'}else{"kill-skill-rank$t"};$sr=FindRow $sk 'skill' $sn;if($null -ne $sr){$names[$n][$um['par1']]=$sr[$sk.map['*Id']]}}}
 $stats=@(); $hud=@(); for($t=1;$t -le $count;$t++){
 if($t -le 5){$suffix=if($t -eq 1){''}else{"_$t"};$b=FindRow $st 'Stat' "kill_base$suffix";$d=FindRow $st 'Stat' "kill_display$suffix";$stats+=[int]$b[$st.map['*ID']];$hud+=[int]$d[$st.map['*ID']];continue}
 $base=CloneRow $st 'Stat' 'kill_base_5' "kill_base_$t" '*ID'; $dummy=CloneRow $st 'Stat' 'kill_dummy_5' "kill_dummy_$t" '*ID'; $display=CloneRow $st 'Stat' 'kill_display_5' "kill_display_$t" '*ID'; $display[$st.map['op base']]="kill_base_$t";$display[$st.map['op stat1']]="kill_dummy_$t";$display[$st.map['op stat2']]=''; if([int]$display[$st.map['*ID']] -ge 511){throw 'Stat ID limit reached'}
 $prop=CloneRow $pr 'code' 'kill-display-5' "kill-display-$t" '*Id';$prop[$pr.map['stat1']]="kill_display_$t"
 $state=CloneRow $ss 'state' 'killstate5' "killstate$t" '*ID'
 $skill=CloneRow $sk 'skill' 'kill-skill-rank5' "kill-skill-rank$t" '*Id';$skill[$sk.map['aurastate']]="killstate$t";$skill[$sk.map['auratargetstate']]="killstate$t";$skill[$sk.map['aurastat1']]="kill_base_$t"
 $stats+=[int]$base[$st.map['*ID']];$hud+=[int]$display[$st.map['*ID']]
 $name="Killtracker$t";if(!$names.ContainsKey($name)){$new=[string[]]$names['Killtracker5'].Clone();$max++;$new[$um['index']]=$name;$new[$um['*ID']]=[string]$max;$u.rows.Add($new);$names[$name]=$new};$names[$name][$um['par1']]=$skill[$sk.map['*Id']];$names[$name][$um['prop2']]="kill-display-$t"
 }
 # Test21: reserve a saved character stat and a hidden item progress stat.
 $claimedStat=CloneRow $st 'Stat' 'kill_base' 'ckc_rewards_claimed' '*ID'
 $progressStat=CloneRow $st 'Stat' 'kill_dummy' 'ckc_charm_progress' '*ID'
 foreach($r0 in @($claimedStat,$progressStat)){if([int]$r0[$st.map['*ID']] -ge 511){throw 'CKC stat ID limit reached'}}
 $progressStat[$st.map['Save Bits']]='8';$progressStat[$st.map['Save Add']]='0'
 $progressProp=CloneRow $pr 'code' 'str' 'ckc-charm-progress' '*Id';$progressProp[$pr.map['stat1']]='ckc_charm_progress'
 foreach($k in @('*Tooltip','*Parameter','*Min','*Max','*Notes')){if($pr.map.ContainsKey($k)){$progressProp[$pr.map[$k]]=''}}
 function SetCharmProgress($name,[int]$value){
  $r0=$names[$name];$slot=0
  for($j=1;$j -le 12;$j++){if($r0[$um["prop$j"]] -eq 'ckc-charm-progress'){if(!$slot){$slot=$j}else{foreach($field in @('prop','par','min','max')){$r0[$um["$field$j"]]=''}}}}
  if(!$slot){for($j=1;$j -le 12;$j++){if(!$r0[$um["prop$j"]]){$slot=$j;break}}}
  if(!$slot){throw "No free property slot on $name"}
  $r0[$um["prop$slot"]]='ckc-charm-progress';$r0[$um["par$slot"]]='';$r0[$um["min$slot"]]=[string]$value;$r0[$um["max$slot"]]=[string]$value
 }
  $jp=Join-Path $data 'local\lng\strings\item-names.json';$gp=Join-Path $data 'hd\items\uniques.json'; if(!(Test-Path -LiteralPath $jp) -or !(Test-Path -LiteralPath $gp)){throw "JSON files not found in same mod data directory: $data"}; Write-Host "Using $jp and $gp";$jbytes=[IO.File]::ReadAllBytes($jp);$gbytes=[IO.File]::ReadAllBytes($gp);$strings=[Collections.Generic.List[object]]::new();foreach($x in (Get-Content -Raw -Encoding UTF8 -LiteralPath $jp | ConvertFrom-Json)){$strings.Add($x)};$graphics=[Collections.Generic.List[object]]::new();foreach($x in (Get-Content -Raw -Encoding UTF8 -LiteralPath $gp | ConvertFrom-Json)){$graphics.Add($x)}
 $duplicateIds=@($strings | Group-Object id | Where-Object Count -gt 1); if($duplicateIds.Count){throw 'Duplicate string IDs in item-names.json'}
 $duplicateKeys=@($strings | Where-Object {$_.Key -match '^Killtracker'} | Group-Object Key | Where-Object Count -gt 1); if($duplicateKeys.Count){throw 'Duplicate killtracker string keys in item-names.json'}
 $palette=@{White='0';Gray='5';Black='6';Red='1';Orange='8';Gold='4';Yellow='9';Green='2';DarkGreen='A';LightBlue='U';Turquoise='U';Blue='3';Pink='P';Purple=';'}; function ColorCode($name) {if(!$name){$name='Gold'};if(!$palette.ContainsKey($name)){throw "Unknown color: $name"};return ([string][char]255+'c'+$palette[$name])}; $nameColor=ColorCode $ini.CharmNameColor;$tierColor=ColorCode $ini.CharmTierColor; $assets=@{};$maxString=89999
 $usedStringIds=[Collections.Generic.HashSet[int]]::new()
 foreach($sf in (Get-ChildItem -LiteralPath (Split-Path $jp -Parent) -Filter '*.json' -File -Recurse)){
  foreach($se in (Get-Content -Raw -Encoding UTF8 -LiteralPath $sf.FullName | ConvertFrom-Json)){
   if($sf.FullName -eq $jp -and $se.Key -match '^(?:KillStat|Killtracker[0-9]+(?:Reward(?:[0-9]+|Final|Recovery))?)$'){continue}
   if($null -ne $se.id){[void]$usedStringIds.Add([int]$se.id)}
  }
 }
 function NextStringId {do{$script:maxString++}while($usedStringIds.Contains($script:maxString));[void]$usedStringIds.Add($script:maxString);return $script:maxString}
 foreach($se in $strings){if($se.Key -match '^(?:KillStat|Killtracker[0-9]+(?:Reward(?:[0-9]+|Final|Recovery))?)$'){
  if([int]$se.id -lt 90000 -or !$usedStringIds.Add([int]$se.id)){$se.id=NextStringId}
 }}
 if(!($strings | Where-Object {$_.Key -eq 'KillStat'})){$entry=[pscustomobject]@{id=(NextStringId);Key='KillStat';enUS='Kills:'};foreach($lang in @('zhTW','deDE','esES','frFR','itIT','koKR','plPL','esMX','jaJP','ptBR','ruRU','zhCN')){$entry | Add-Member NoteProperty $lang 'Kills:'};$strings.Add($entry)}
 function SyncCharm($name,$tier,$sprite){
 $sprite=CharmSprite $tier
 $leaf=($sprite -split '/')[-1];if($sprite -notmatch '^uniquecharm/[A-Za-z0-9_-]+$'){throw 'Invalid sprite path'}
 $names[$name][$um['invfile']]=$leaf
 $charmCode=$ini.ItemCode;if(!$charmCode){$charmCode='cm2'};if($charmCode -notin @('cm1','cm2','cm3')){throw 'Invalid charm type'};$names[$name][$um['code']]=$charmCode; if($um.ContainsKey('*ItemName')){$names[$name][$um['*ItemName']]=@{cm1='Small Charm';cm2='Large Charm';cm3='Grand Charm'}[$charmCode]}
 $key="killtracker_$tier";if($name -match 'Reward(\d+|Final|Recovery)$'){$key+="_reward_$($Matches[1].ToLowerInvariant())"}
 $mapping=[pscustomobject]@{normal=$sprite;uber=$sprite;ultra=$sprite};$found=$false;foreach($g in $graphics){if($g.PSObject.Properties[$key]){$g.PSObject.Properties[$key].Value=$mapping;$found=$true;break}};if(!$found){$graphics.Add([pscustomobject]@{$key=$mapping})}
 $entry=$null;foreach($x in $strings){if($x.Key -ceq $name){$entry=$x;break}};if($null -eq $entry){$entry=[pscustomobject]@{id=(NextStringId);Key=$name;enUS=''};foreach($lang in @('zhTW','deDE','esES','frFR','itIT','koKR','plPL','esMX','jaJP','ptBR','ruRU','zhCN')){$entry | Add-Member NoteProperty $lang ''};$strings.Add($entry)};foreach($prop in $entry.PSObject.Properties){if($prop.Name -notin @('id','Key')){$prop.Value="$nameColor$($ini.CharmName)$tierColor - Tier $(@("I","II","III","IV","V","VI","VII","VIII","IX","X")[$tier-1])"}}

 }

 $template=[string[]]::new($c.header.Count)
 if(!$cm.ContainsKey('description')){throw 'Missing recipe column'}; $template[$cm['description']]='CKC TEST Tier 1 Reward 1'
 if(!$cm.ContainsKey('enabled')){throw 'Missing recipe column'}; $template[$cm['enabled']]='1'
 if(!$cm.ContainsKey('min diff')){throw 'Missing recipe column'}; $template[$cm['min diff']]='0'
 if(!$cm.ContainsKey('version')){throw 'Missing recipe column'}; $template[$cm['version']]='100'
 if(!$cm.ContainsKey('op')){throw 'Missing recipe column'}; $template[$cm['op']]='3'
 if(!$cm.ContainsKey('param')){throw 'Missing recipe column'}; $template[$cm['param']]='453'
 if(!$cm.ContainsKey('value')){throw 'Missing recipe column'}; $template[$cm['value']]='10'
 if(!$cm.ContainsKey('numinputs')){throw 'Missing recipe column'}; $template[$cm['numinputs']]='1'
 if(!$cm.ContainsKey('input 1')){throw 'Missing recipe column'}; $template[$cm['input 1']]='Killtracker1'
 if(!$cm.ContainsKey('output')){throw 'Missing recipe column'}; $template[$cm['output']]='Killtracker1Reward1'
 if(!$cm.ContainsKey('lvl')){throw 'Missing recipe column'}; $template[$cm['lvl']]='100'
 if(!$cm.ContainsKey('output b')){throw 'Missing recipe column'}; $template[$cm['output b']]='pgem'
 if(!$cm.ContainsKey('b lvl')){throw 'Missing recipe column'}; $template[$cm['b lvl']]='100'
 if(!$cm.ContainsKey('*eol')){throw 'Missing recipe column'}; $template[$cm['*eol']]='0'
 for($t=$first;$t -le $count;$t++){
  $base="Killtracker$t"; $next="${base}RewardFinal"; if(!$names.ContainsKey($base)){throw 'Missing base charm'}
  $m=@($ini["Tier${t}Milestones"].Split(',') | ForEach-Object {[int]$_.Trim()}); $r=@($ini["Tier${t}Rewards"].Split(',') | ForEach-Object {$_.Trim()})
  if($m.Count -lt 1 -or $m.Count -gt 10 -or $m.Count -ne $r.Count -or $m[-1] -ne [int]$ini["Tier${t}Target"]){throw "Invalid tier $t configuration"}
  for($i=0;$i -lt $m.Count;$i++){if($m[$i] -le 0 -or ($i -gt 0 -and $m[$i] -le $m[$i-1]) -or (@($r[$i].Split('+') | Where-Object {!(ValidReward ($_.Trim()))}).Count -gt 0) -or $r[$i].Split('+').Count -gt 2){throw "Invalid milestone or reward: tier $t, $($r[$i])"}}
  $difficulty=[int]$ini["Tier${t}Difficulty"];if($difficulty -lt 0 -or $difficulty -gt 2){throw 'Invalid difficulty'};if(!$restrictDifficulty){$difficulty=0}
  $sprite=$ini["Tier${t}Sprite"];if(!$sprite){$sprite=$ini.DefaultSprite};SyncCharm $base $t $sprite;SetCharmProgress $base 2
  # Remove only our generated recipes; keep all existing unique rows and IDs.
  for($j=$c.rows.Count-1;$j -ge 0;$j--){if($c.rows[$j][$cm['description']] -match "^(CKC TEST Tier $t (Reward [0-9]+|Entry|Completed Upgrade|Recovery Entry|Recovery Upgrade)$|LoH Prestige Rank $t Collector )"){$c.rows.RemoveAt($j)}}
  for($i=0;$i -lt $m.Count;$i++){
   $inputName=if($i -eq 0){$base}else{"${base}Reward$i"}; $outputName=if($i -eq $m.Count-1 -and $t -lt $count){"Killtracker$($t+1)"}elseif($i -eq $m.Count-1){$next}else{"${base}Reward$($i+1)"}
   if(!$names.ContainsKey($outputName)){ $new=[string[]]$names[$base].Clone(); $max++; $new[$um['index']]=$outputName; $new[$um['*ID']]=[string]$max; $u.rows.Add($new); $names[$outputName]=$new }
   if($outputName -ne "Killtracker$($t+1)"){$names[$outputName][$um['par1']]=$names[$base][$um['par1']]; $names[$outputName][$um['prop2']]=$names[$base][$um['prop2']]; SyncCharm $outputName $t $sprite;SetCharmProgress $outputName ($i+3)}
   $row=[string[]]$template.Clone(); $row[$cm['description']]="CKC TEST Tier $t Reward $($i+1)"; $row[$cm['min diff']]=[string]$difficulty; $row[$cm['param']]=[string]$stats[$t-1]; $row[$cm['value']]=[string]$m[$i]; $row[$cm['input 1']]=$inputName; $row[$cm['output']]=$outputName;  $rewardCodes=@($r[$i].Split('+') | ForEach-Object {$_.Trim()}); $row[$cm['output b']]=(RewardOutput $rewardCodes[0]); $row[$cm['b lvl']]=(RewardLevel $rewardCodes[0]); if($rewardCodes.Count -eq 2){if(!$cm.ContainsKey('output c') -or !$cm.ContainsKey('c lvl')){throw 'Missing third output columns'};$row[$cm['output c']]=(RewardOutput $rewardCodes[1]);$row[$cm['c lvl']]=(RewardLevel $rewardCodes[1])}; $c.rows.Add($row)
   Write-Host "Tier $t reward $($i+1): $($m[$i]) -> $($r[$i])"
  }
 }
 # Recovery variants never match ordinary reward recipes.
 for($t=$first;$t -le $count;$t++){
  $base="Killtracker$t";$recovery="${base}RewardRecovery";$final="${base}RewardFinal"
  $marks=@($ini["Tier${t}Milestones"].Split(',') | ForEach-Object {[int]$_.Trim()})
  $sprite=$ini["Tier${t}Sprite"];if(!$sprite){$sprite=$ini.DefaultSprite}
  foreach($name in @($recovery,$final)){
   if(!$names.ContainsKey($name)){$new=[string[]]$names[$base].Clone();$max++;$new[$um['index']]=$name;$new[$um['*ID']]=[string]$max;$u.rows.Add($new);$names[$name]=$new}
   $names[$name][$um['par1']]=$names[$base][$um['par1']];$names[$name][$um['prop2']]=$names[$base][$um['prop2']]
   SyncCharm $name $t $sprite
  }
  SetCharmProgress $recovery 1
  SetCharmProgress $final ($marks.Count+2)
  $row=[string[]]$template.Clone();$row[$cm['description']]="CKC TEST Tier $t Recovery Upgrade"
  foreach($k in @('output b','b lvl','output c','c lvl')){$row[$cm[$k]]=''}
  $row[$cm['op']]='7';$row[$cm['param']]=[string]$stats[$t-1];$row[$cm['value']]=[string]$marks[-1]
  $row[$cm['min diff']]=if($restrictDifficulty){[string]$ini["Tier${t}Difficulty"]}else{'0'}
  $row[$cm['input 1']]=$recovery;$row[$cm['output']]=if($t -lt $count){"Killtracker$($t+1)"}else{$final};$c.rows.Add($row)
 }
 # Repair progress on retained variants without changing unique IDs or recipes.
 $expectedProgress=@{}
 foreach($name in @($names.Keys)){
  if($name -notmatch '^Killtracker([0-9]+)(?:Reward([0-9]+|Final|Recovery))?$'){continue}
  $tier=[int]$Matches[1];$variant=$Matches[2];$value=2
  if($variant -eq 'Recovery'){$value=1}
  elseif($variant -eq 'Final'){
   $value=0;$rr=$names[$name]
   # Preserve a valid historical final value when present.
   for($j=1;$j -le 12;$j++){if($rr[$um["prop$j"]] -eq 'ckc-charm-progress'){
    $v=0;if([int]::TryParse($rr[$um["min$j"]],[ref]$v) -and $v -ge 3 -and $v -le 12 -and $rr[$um["max$j"]] -eq [string]$v){$value=$v;break}
   }}
   if(!$value){
    # For legacy finals infer the milestone count from retained numbered variants.
    $highest=0
    foreach($other in $names.Keys){if($other -match ("^Killtracker${tier}Reward([0-9]+)$")){$highest=[Math]::Max($highest,[int]$Matches[1])}}
    $value=$highest+3
    Write-Warning "Inferred historical progress $value for $name from retained reward variants"
   }
  }elseif($variant){$value=[int]$variant+2}
  if($value -lt 1 -or $value -gt 255){throw "Invalid CKC progress for $name"}
  SetCharmProgress $name $value
  $expectedProgress[$name]=$value
 }
 function VerifyCharmProgress($table){
  foreach($rr in $table.rows){$name=$rr[$table.map['index']];if(!$expectedProgress.ContainsKey($name)){continue}
   $found=0;$value=[string]$expectedProgress[$name]
   for($j=1;$j -le 12;$j++){if($rr[$table.map["prop$j"]] -eq 'ckc-charm-progress'){$found++;if($rr[$table.map["min$j"]] -ne $value -or $rr[$table.map["max$j"]] -ne $value){throw "Progress verification failed: $name"}}}
   if($found -ne 1){throw "Progress property count mismatch: $name"}
  }
 }
 VerifyCharmProgress $u
 Write-Host "Verified progress on $($expectedProgress.Count) CKC variants"
 # Refresh names of retained variants, including old completed charms.
 foreach($name in @($names.Keys)){
  if($name -match '^Killtracker([0-9]+)(?:Reward(?:[0-9]+|Final|Recovery))?$'){
   $tier=[int]$Matches[1]; if($tier -lt 1 -or $tier -gt 10){continue}
   SyncCharm $name $tier (CharmSprite $tier)
   foreach($entry in $strings){if($entry.Key -ieq $name){foreach($prop in $entry.PSObject.Properties){if($prop.Name -notin @('id','Key')){$prop.Value="$nameColor$($ini.CharmName)$tierColor - Tier $(@("I","II","III","IV","V","VI","VII","VIII","IX","X")[$tier-1])"}}}}
  }
 }
 # Apply to every CKC variant, including retained tiers.
 foreach($rr in $u.rows){if($rr[$um['index']] -match $ckcPattern){$rr[$um['spawnable']]='0';$rr[$um['carry1']]=[string]$carryGroup}}
 # A previously completed final charm can advance after appending tiers.
 # Only the completed variant qualifies; legacy items may lack the new stat.
 for($t=$first;$t -lt $count;$t++){
  $old="Killtracker${t}RewardFinal"; if(!$names.ContainsKey($old)){continue}
  $row=[string[]]$template.Clone();$row[$cm['description']]="CKC TEST Tier $t Completed Upgrade"
  foreach($k in @('op','param','value','output b','b lvl','output c','c lvl')){if($cm.ContainsKey($k)){$row[$cm[$k]]=''}}
  $row[$cm['min diff']]='0';$row[$cm['numinputs']]='1';$row[$cm['input 1']]=$old;$row[$cm['input 2']]='';$row[$cm['output']]="Killtracker$($t+1)";$c.rows.Add($row)
 }
 # Remove obsolete generated recipes after reducing the tier count. Preserve unique IDs.
 for($j=$c.rows.Count-1;$j -ge 0;$j--){if($c.rows[$j][$cm['description']] -match '^(?:CKC TEST Tier ([0-9]+) (?:Reward [0-9]+|Entry|Completed Upgrade|Recovery Entry|Recovery Upgrade)|LoH Prestige Rank ([0-9]+) Collector )'){ $oldTier=if($Matches[1]){[int]$Matches[1]}else{[int]$Matches[2]};if($oldTier -gt $count){$c.rows.RemoveAt($j)}}}
 # Preserve external starter recipes; only manage CKC-owned entry.
 $mode=$ini.Mode;if(!$mode){$mode='Keep existing recipe'}
 if($mode -ne 'Keep existing recipe'){for($j=$c.rows.Count-1;$j -ge 0;$j--){if($c.rows[$j][$cm['description']] -match '^CKC TEST Tier [0-9]+ (?:Entry|Recovery Entry)$'){$c.rows.RemoveAt($j)}}}
 if($mode -eq 'Create custom recipe'){$entry=[string[]]$template.Clone();$entry[$cm['description']]='CKC TEST Tier 1 Entry';$entry[$cm['min diff']]='0';foreach($k in @('op','param','value','output b','b lvl','output c','c lvl')){if($cm.ContainsKey($k)){$entry[$cm[$k]]=''}};$n=0;$total=0;for($j=1;$j -le 7;$j++){$v=$ini["Input$j"];if(!$v){continue};if(!$codes.ContainsKey($v)){throw "Invalid starter ingredient: $v"};$q=[int]$ini["Qty$j"];if($q -lt 1){throw 'Invalid starter quantity'};$n++;$total+=$q;$entry[$cm["input $n"]]=if($q -gt 1){"$v,qty=$q"}else{$v}};if(!$n){throw 'Starter recipe needs ingredients'};$entry[$cm['numinputs']]=[string]$total;$entry[$cm['output']]='Killtracker1';$c.rows.Add($entry)}
 # Custom starter: recover the highest tier whose first milestone was reached.
 if($mode -eq 'Create custom recipe'){
  if($first -ne 1){throw 'Recovery test requires FirstGeneratedTier=1'}
  $starter=FindRow $c 'description' 'CKC TEST Tier 1 Entry'
  $firstMark=[int]($ini.Tier1Milestones.Split(',')[0])
  $starter[$cm['op']]='8';$starter[$cm['param']]=[string]$stats[0];$starter[$cm['value']]=[string]($firstMark-1)
  $pos=$c.rows.IndexOf($starter)
  for($t=$count;$t -ge 1;$t--){
   $entry=[string[]]$starter.Clone();$entry[$cm['description']]="CKC TEST Tier $t Recovery Entry"
   $entry[$cm['op']]='7';$entry[$cm['param']]=[string]$stats[$t-1];$entry[$cm['value']]=[string]($ini["Tier${t}Milestones"].Split(',')[0])
   $entry[$cm['output']]="Killtracker${t}RewardRecovery";$c.rows.Insert($pos,$entry);$pos++
  }
 }
 $hp=Join-Path $data 'global\ui\layouts\hudpanelhd.json'; if(!(Test-Path -LiteralPath $hp)){throw "Missing HUD layout: $hp"}; $hb=[IO.File]::ReadAllBytes($hp); $ht=[Text.Encoding]::UTF8.GetString($hb); $newHud=$ht
 if($ht -notmatch '"name"\s*:\s*"CustomKillsRoot"'){
 if($ht -match '"name"\s*:\s*"LoHPrestigeRoot"'){throw 'Legacy HUD root found; refusing duplicate'}
 $match=[regex]::Match($ht,'"children"\s*:\s*\[');if(!$match.Success){throw 'HUD children not found'}; $pos=$match.Index+$match.Length; $widget=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'HUDWidget.json'));$newHud=$ht.Insert($pos,"`r`n$widget,`r`n")
 }
 # Add the centered vertical tier widget to existing installations as well.
 if($newHud -notmatch '"name"\s*:\s*"CKCVTier"'){
  $template=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'HUDWidget.json') | ConvertFrom-Json
  $tierWidget=$template.children | Where-Object {$_.name -eq 'CKCVTier'} | ConvertTo-Json -Depth 20 -Compress
  $tierAnchor=[regex]::Match($newHud,'\{\s*"type"\s*:\s*"TextBoxWidget"\s*,\s*"name"\s*:\s*"CKCTier"')
  if(!$tierAnchor.Success){throw 'Missing CKCTier widget for vertical layout upgrade'}
  $newHud=$newHud.Insert($tierAnchor.Index,"$tierWidget,`r`n")
 }
 # Update only CKC title/tier font colors, including previously installed HUDs.
 $hudPalette=@{White='[255,255,255,255]';Gray='[128,128,128,255]';Black='[0,0,0,255]';Red='[255,64,64,255]';Orange='[255,128,0,255]';Gold='[230,186,97,255]';Yellow='[255,255,0,255]';Green='[0,255,0,255]';DarkGreen='[0,128,0,255]';LightBlue='[0,255,255,255]';Turquoise='[0,255,255,255]';Blue='[41,102,181,255]';Pink='[255,128,192,255]';Purple='[160,32,240,255]'}
 foreach($pair in @(@('CKCName|CKCVName\d+','HUDTitleColor','LightBlue'),@('CKCTier|CKCVTier','HUDTierColor','Orange'))){
  $choice=$ini[$pair[1]];if(!$choice){$choice=$pair[2]};if(!$hudPalette.ContainsKey($choice)){throw "Unknown HUD color: $choice"}
  $pattern='(?s)("name"\s*:\s*"(?:'+$pair[0]+')"(?:(?!"name"\s*:).)*?"fontColor"\s*:\s*)(?:"[^"\r\n]*"|\[[^\]]*\])'
  $replacement=$hudPalette[$choice]; $matchesFound=[regex]::Matches($newHud,$pattern);if(!$matchesFound.Count){throw "HUD color widgets not found: $($pair[0])"}; $newHud=[regex]::Replace($newHud,$pattern,[System.Text.RegularExpressions.MatchEvaluator]{param($m) $m.Groups[1].Value+$replacement})
 }
 $barPalette=@{White='[1.0,1.0,1.0,1]';Gray='[0.501961,0.501961,0.501961,1]';Black='[0.0,0.0,0.0,1]';Red='[1.0,0.25098,0.25098,1]';Orange='[1.0,0.501961,0.0,1]';Gold='[0.901961,0.729412,0.380392,1]';Yellow='[1.0,1.0,0.0,1]';Green='[0.0,1.0,0.0,1]';DarkGreen='[0.0,0.501961,0.0,1]';LightBlue='[0.0,1.0,1.0,1]';Turquoise='[0.0,1.0,1.0,1]';Blue='[0.160784,0.4,0.709804,1]';Pink='[1.0,0.501961,0.752941,1]';Purple='[0.627451,0.12549,0.941176,1]'}
 foreach($pair in @(@('LoHFill','HUDProgressBarColor','Blue'),@('LoHFull','HUDCompletedBarColor','Gold'))){
  $barChoice=$ini[$pair[1]];if(!$barChoice){$barChoice=$pair[2]};if(!$barPalette.ContainsKey($barChoice)){throw "Unknown bar color: $barChoice"}
  $barPattern='(?s)("name"\s*:\s*"'+$pair[0]+'"(?:(?!"name"\s*:).)*?"color"\s*:\s*)\[[^\]]*\]';if([regex]::Matches($newHud,$barPattern).Count -ne 1){throw "Missing CKC bar widget: $($pair[0])"};$barReplacement=$barPalette[$barChoice];$newHud=[regex]::Replace($newHud,$barPattern,[System.Text.RegularExpressions.MatchEvaluator]{param($m) $m.Groups[1].Value+$barReplacement})
 }
 # Verify all generated and retained CKC charm mappings before writing.
 foreach($name in @($names.Keys)){
  if($name -match '^Killtracker([0-9]+)(?:Reward(?:[0-9]+|Final|Recovery))?$'){
   $tier=[int]$Matches[1];if($tier -lt 1 -or $tier -gt 10){continue}
   $expectedSprite=CharmSprite $tier;$expectedLeaf=($expectedSprite -split '/')[-1]
   if($names[$name][$um['invfile']] -cne $expectedLeaf -or $names[$name][$um['code']] -ne $charmCode){throw "Charm mapping mismatch: $name"}
   $key="killtracker_$tier";if($name -match 'Reward(\d+|Final|Recovery)$'){$key+="_reward_$($Matches[1].ToLowerInvariant())"}
   $entries=@($graphics | Where-Object {$_.PSObject.Properties[$key]})
   if($entries.Count -ne 1){throw "JSON mapping count mismatch: $key"}
   $entry=$entries[0].PSObject.Properties[$key].Value
   foreach($quality in @('normal','uber','ultra')){if($entry.$quality -cne $expectedSprite){throw "JSON sprite mismatch: $key"}}
   Write-Host "$name : $charmCode / $expectedLeaf"
  }
 }
 # Merge only CKC rows into the base tables, preserving unrelated rows.
 $allTables=@($u,$c,$st,$pr,$sk,$ss)
 $baseDir=Join-Path $dir 'base'
 if(!(Test-Path -LiteralPath $baseDir -PathType Container)){[void][IO.Directory]::CreateDirectory($baseDir)}
 foreach($table in $allTables){$destPath=Join-Path $baseDir ([IO.Path]::GetFileName($table.path));if(!(Test-Path -LiteralPath $destPath)){[IO.File]::WriteAllBytes($destPath,$table.bytes)}}
 $specs=@(
 @{table=$u;key='index';id='*ID';pattern='^Killtracker[0-9]+(?:Reward(?:[0-9]+|Final|Recovery))?$'},
 @{table=$c;key='description';id='';pattern='^CKC TEST Tier [0-9]+ (?:Reward [0-9]+|Entry|Completed Upgrade|Recovery Entry|Recovery Upgrade)$'},
 @{table=$st;key='Stat';id='*ID';pattern='^(?:kill_(?:base|dummy|display)(?:_[0-9]+)?|kill_skill|kill_reward_available|ckc_rewards_claimed|ckc_charm_progress)$'},
 @{table=$pr;key='code';id='*Id';pattern='^(?:kill-display(?:-[0-9]+)?|kill-skill-new|kill-reward-spent|ckc-charm-progress)$'},
 @{table=$sk;key='skill';id='*Id';pattern='^kill-skill-(?:new|rank[0-9]+)$'},
 @{table=$ss;key='state';id='*ID';pattern='^killstate[0-9]*$'}
 )
 foreach($spec in $specs){
  $source=$spec.table; $dest=ReadTable (Join-Path $baseDir ([IO.Path]::GetFileName($source.path)))
  $key=$spec.key; $id=$spec.id
  if(($source.header -join "`t") -cne ($dest.header -join "`t")){throw "Different columns in $($dest.path); no files written"}
  if(!$id){for($j=$dest.rows.Count-1;$j -ge 0;$j--){if($dest.rows[$j][$dest.map[$key]] -match $spec.pattern -or ($dest.rows[$j][$dest.map[$key]] -match '^LoH Prestige Rank ([0-9]+) Collector ' -and [int]$Matches[1] -ge $first -and [int]$Matches[1] -le 10)){$dest.rows.RemoveAt($j)}}}
  foreach($rr in $source.rows){
   $name=$rr[$source.map[$key]]; if($name -notmatch $spec.pattern){continue}
   $old=FindRow $dest $key $name
   if($id){
    $number=$rr[$source.map[$id]]
    if($null -ne $old -and $old[$dest.map[$id]] -ne $number -and $key -ne 'skill'){throw "Different existing ID for $name in $($dest.path); no files written"}
    foreach($other in $dest.rows){if($other[$dest.map[$id]] -eq $number -and $other[$dest.map[$key]] -ne $name){throw "ID collision for $name in $($dest.path); no files written"}}
   }
   if($null -eq $old){$dest.rows.Add([string[]]$rr.Clone())}else{for($k=0;$k -lt $rr.Count;$k++){$old[$k]=$rr[$k]}}
  }
  $allTables+= $dest
 }
 foreach($table in $allTables){if([IO.Path]::GetFileName($table.path) -eq 'uniqueitems.txt'){VerifyCharmProgress $table}}
 $stamp=Get-Date -Format 'yyyyMMdd-HHmmssfff'; $enc=[Text.UTF8Encoding]::new($false)
 if(!$BackupRoot){$normalized=$data.TrimEnd('\','/').ToUpperInvariant();$sha=[Security.Cryptography.SHA256]::Create();try{$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($normalized)))).Replace('-','').Substring(0,12)}finally{$sha.Dispose()};$name=Split-Path (Split-Path $data -Parent) -Leaf;$BackupRoot=Join-Path (Join-Path $PSScriptRoot 'CKC_Backups') ($name+'_'+$hash)};$backupRoot=$BackupRoot;$runBackup=Join-Path $backupRoot $stamp;$original=Join-Path $backupRoot 'Original'
 function BackupChanged($file,$bytes,$newBytes){if([Convert]::ToBase64String($bytes) -ceq [Convert]::ToBase64String($newBytes)){return};$rel=$file.Substring($data.Length).TrimStart('\','/');foreach($root in @($original,$runBackup)){$target=Join-Path $root $rel;if(!(Test-Path $target)){[void][IO.Directory]::CreateDirectory((Split-Path $target -Parent));[IO.File]::WriteAllBytes($target,$bytes)}};[IO.File]::WriteAllBytes($file,$newBytes)}
 try {foreach($table in $allTables){BackupChanged $table.path $table.bytes ($enc.GetBytes((SaveText $table)))};BackupChanged $jp $jbytes ($enc.GetBytes((ConvertTo-Json -InputObject @($strings.ToArray()) -Depth 20)));BackupChanged $gp $gbytes ($enc.GetBytes((ConvertTo-Json -InputObject @($graphics.ToArray()) -Depth 20)));if($newHud -cne $ht){BackupChanged $hp $hb ($enc.GetBytes($newHud))}}catch{foreach($table in $allTables){[IO.File]::WriteAllBytes($table.path,$table.bytes)};[IO.File]::WriteAllBytes($jp,$jbytes);[IO.File]::WriteAllBytes($gp,$gbytes);[IO.File]::WriteAllBytes($hp,$hb);throw}
 # Verify actual files on disk, not just generated in-memory rows.
 $checkC=ReadTable (Join-Path $dir 'cubemain.txt'); $checkU=ReadTable (Join-Path $dir 'uniqueitems.txt')
 VerifyCharmProgress $checkU
 foreach($rr in $checkU.rows){
  if($rr[$checkU.map['index']] -match $ckcPattern){if($rr[$checkU.map['spawnable']] -ne '0' -or $rr[$checkU.map['carry1']] -ne [string]$carryGroup){throw 'CKC carry/drop verification failed'}}
  elseif($rr[$checkU.map['carry1']] -eq [string]$carryGroup){throw 'CKC carry group collision'}
 }
 for($t=$first;$t -le $count;$t++){
  $milestones=@($ini["Tier${t}Milestones"].Split(','))
  $expected=@(); for($i=1;$i -le $milestones.Count;$i++){$expected+="CKC TEST Tier $t Reward $i"}
  foreach($label in $expected){$actual=@($checkC.rows | Where-Object {$_[$checkC.map['description']] -eq $label}); if($actual.Count -ne 1){throw "Recipe verification failed: $label"}}
  foreach($name in @("Killtracker$t") + @(for($i=1;$i -le $milestones.Count;$i++){ $rr=FindRow $checkC 'description' "CKC TEST Tier $t Reward $i"; if($rr[$checkC.map['numinputs']] -ne '1' -or $rr[$checkC.map['input 2']]){throw "Invalid milestone inputs: tier $t reward $i"}; $rr[$checkC.map['output']]})){if($null -eq (FindRow $checkU 'index' $name)){throw "Unique verification failed: $name"}}
  Write-Host "Verified tier $t in $($checkC.path) and $($checkU.path)" -ForegroundColor Cyan
 }
 $entries=@($checkC.rows | Where-Object {$_[$checkC.map['description']] -match '^CKC TEST Tier [0-9]+ Entry$'})
 if($mode -eq 'Create custom recipe' -and $entries.Count -ne 1){throw 'Starter recipe verification failed'}
 foreach($table in $allTables){
  $actual=ReadTable $table.path
  if((SaveText $actual) -cne (SaveText $table)){throw "Disk verification failed: $($table.path)"}
  Write-Host "Verified $($table.path)" -ForegroundColor Cyan
 }
 $iniPath=Join-Path $PSScriptRoot 'CKC-Generator.ini'
 $iniText=[IO.File]::ReadAllText($iniPath)
 $iniText=[regex]::Replace($iniText,'(?ms)^\[HUDRows\]\s*.*?(?=^\[|\z)','')
 # Runtime quality record index excludes the initial Expansion separator.
 $runtimeRows=@{}; $rowIndex=0
 foreach($rr in $checkU.rows){$rn=$rr[$checkU.map['index']];if($rn -eq 'Expansion' -and !$rr[$checkU.map['*ID']]){continue};$runtimeRows[$rn]=$rowIndex;$rowIndex++}
 $iniText=[regex]::Replace($iniText,'(?m)^UniqueRowOffset=.*$','UniqueRowOffset=0')
 $mapping=@('[HUDRows]')
 for($t=1;$t -le $count;$t++){
  $pairs=@();$baseName="Killtracker$t";$baseRow=FindRow $checkU 'index' $baseName
  if($null -eq $baseRow){throw "Missing HUD base $baseName"}
  $pairs+= $runtimeRows[$baseName];$pairs+='0'
  $marks=@($ini["Tier${t}Milestones"].Split(','))
  for($i=1;$i -le $marks.Count;$i++){
   $recipe=FindRow $checkC 'description' "CKC TEST Tier $t Reward $i"
   if($null -eq $recipe){throw "Missing HUD recipe tier $t reward $i"}
   $out=$recipe[$checkC.map['output']]
   if($out -eq "Killtracker$($t+1)"){continue}
   $ur=FindRow $checkU 'index' $out;$pairs+=$runtimeRows[$out];$pairs+=[string]$i
  }
  $finalRow=FindRow $checkU 'index' "Killtracker${t}RewardFinal"
  if($t -lt $count -and $null -ne $finalRow){$pairs+=$runtimeRows["Killtracker${t}RewardFinal"];$pairs+=[string]$marks.Count}
  $recoveryRow=FindRow $checkU 'index' "Killtracker${t}RewardRecovery"
  if($null -ne $recoveryRow){$pairs+=$runtimeRows["Killtracker${t}RewardRecovery"];$pairs+=[string]$marks.Count}
  $mapping+="Tier$t="+($pairs -join ',')
 }
 [IO.File]::WriteAllText($iniPath,$iniText.TrimEnd()+"`r`n`r`n"+($mapping -join "`r`n")+"`r`n",$enc)
 if(Test-Path $backupRoot){Get-ChildItem -LiteralPath $backupRoot -Directory | Where-Object {$_.Name -match '^\d{8}-\d{9}$'} | Sort-Object Name -Descending | Select-Object -Skip 3 | Remove-Item -Recurse -Force}
 $assetDir=Join-Path $data 'hd\items\misc\uniquecharm';[void][IO.Directory]::CreateDirectory($assetDir)
 $spriteDir=Join-Path $data 'hd\global\ui\items\misc\uniquecharm';[void][IO.Directory]::CreateDirectory($spriteDir)
 $asset=Join-Path $assetDir 'killtracker.json';if(!(Test-Path $asset)){Copy-Item (Join-Path $PSScriptRoot 'killtracker.json') $asset}
 Get-ChildItem (Join-Path $PSScriptRoot 'SPRITES') -Filter '*.sprite' | ForEach-Object { $dest=Join-Path $spriteDir $_.Name;if(!(Test-Path $dest)){Copy-Item $_.FullName $dest} }
 Write-Host 'Updated both excel directories and JSON. Backups created.'    -ForegroundColor Green
} catch {Write-Host $_ -ForegroundColor Red; Write-Host $_.InvocationInfo.PositionMessage -ForegroundColor Red; exit 1}
