$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
if (-not ('CKCWheelFilter' -as [type])) {
Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Windows.Forms;
using System.Runtime.InteropServices;
public sealed class CKCWheelFilter : IMessageFilter {
 [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
 public bool PreFilterMessage(ref Message m) {
  if (m.Msg != 0x020A) return false;
  Control c = Control.FromChildHandle(m.HWnd);
  while (c != null && !(c is ComboBox)) c = c.Parent;
  ComboBox combo = c as ComboBox;
  if (combo == null || combo.DroppedDown) return false;
  for (Control p = combo.Parent; p != null; p = p.Parent) {
   TabPage tab = p as TabPage;
   if (tab != null && tab.AutoScroll) { SendMessage(tab.Handle,m.Msg,m.WParam,m.LParam); break; }
  }
  return true;
 }
}
'@
}
$wheelFilter=New-Object CKCWheelFilter
[Windows.Forms.Application]::AddMessageFilter($wheelFilter)
Set-Location $PSScriptRoot
$iniPath=Join-Path $PSScriptRoot 'CKC-Generator.ini'
$cfg=@{};$section=''
foreach($line in Get-Content $iniPath){if($line -match '^\[(.+)\]'){$section=$Matches[1];$cfg[$section]=[ordered]@{}}elseif($line -match '^([^;#=]+)=(.*)$' -and $section){$cfg[$section][$Matches[1].Trim()]=$Matches[2].Trim()}}
if(!$cfg.ContainsKey('GUI')){$cfg.GUI=[ordered]@{}}
if (!$cfg.ContainsKey('Starter')) { $cfg['Starter'] = [ordered]@{Mode='Keep existing recipe'} }
$f=New-Object Windows.Forms.Form;$f.Text='Custom Kill Counter Generator | v0.3.12';$f.Size=New-Object Drawing.Size(1000,700);$f.MinimumSize=$f.Size;$f.StartPosition='CenterScreen';$f.BackColor='#202630';$f.ForeColor='White'
$tabs=New-Object Windows.Forms.TabControl;$tabs.Dock='Fill';$f.Controls.Add($tabs)
$bottom=New-Object Windows.Forms.Panel;$bottom.Dock='Bottom';$bottom.Height=60;$f.Controls.Add($bottom);$bottom.BringToFront()
function Page($name){$p=New-Object Windows.Forms.TabPage;$p.Text=$name;$p.BackColor='#202630';$p.ForeColor='White';$p.AutoScroll=$true;$tabs.TabPages.Add($p);return $p}
function Label($p,$s,$x,$y){$l=New-Object Windows.Forms.Label;$l.Text=$s;$l.Location=New-Object Drawing.Point($x,$y);$l.Size=New-Object Drawing.Size(220,24);$p.Controls.Add($l)}
function Field($p,$s,$v,$y){Label $p $s 20 $y;$b=New-Object Windows.Forms.TextBox;$b.Text=$v;$b.Location=New-Object Drawing.Point(250,$y);$b.Width=580;$b.BackColor='#303a48';$b.ForeColor='White';$p.Controls.Add($b);return $b}
function Button($p,$s,$x,$y,$w){$b=New-Object Windows.Forms.Button;$b.Text=$s;$b.Location=New-Object Drawing.Point($x,$y);$b.Size=New-Object Drawing.Size($w,32);$b.BackColor='#315d91';$b.ForeColor='White';$p.Controls.Add($b);return $b}
function Num($p,$v,$x,$y,$min,$max){$b=New-Object Windows.Forms.NumericUpDown;$b.Minimum=$min;$b.Maximum=$max;$b.Value=[Math]::Max($min,[Math]::Min($max,[int]$v));$b.Location=New-Object Drawing.Point($x,$y);$b.Width=90;$p.Controls.Add($b);return $b}
function Choice($p,$values,$v,$x,$y,$width){$b=New-Object Windows.Forms.ComboBox;$b.Location=New-Object Drawing.Point($x,$y);$b.Width=$width;$b.DropDownStyle='DropDownList';foreach($z in $values){[void]$b.Items.Add([string]$z)};if($b.Items.Contains([string]$v)){$b.SelectedItem=[string]$v}elseif($b.Items.Count){$b.SelectedIndex=0};$p.Controls.Add($b);return $b}
function Check($p,$v,$x,$y){$b=New-Object Windows.Forms.CheckBox;$b.Checked=$v -in @('true','1');$b.Location=New-Object Drawing.Point($x,$y);$p.Controls.Add($b);return $b}
$g=Page 'General';$path=Field $g 'Active mod DATA directory' $cfg.GUI.DataDirectory 30;$browse=Button $g 'Browse...' 250 65 120;$browse.Add_Click({$d=New-Object Windows.Forms.FolderBrowserDialog;if($d.ShowDialog() -eq 'OK'){$path.Text=$d.SelectedPath;[void](DetectPluginFolder);LoadCatalog}})
Label $g 'Tier count (1-10)' 20 115;$count=Num $g $cfg.Progress.TierCount 250 115 1 10
Label $g 'Difficulty restrictions' 20 150;$restrict=Check $g $cfg.Progress.EnableDifficultyRestrictions 250 150
Label $g 'Select an existing CKC-enabled mod.' 20 205
Label $g 'Show all items' 20 240;$showAll=Check $g $cfg.GUI.ShowAllItems 250 240;$showAll.Add_CheckedChanged({LoadCatalog})
$pluginPath=Field $g 'Plugin directory' $cfg.GUI.PluginDirectory 280
$pb=Button $g 'Browse...' 250 315 120;$pb.Add_Click({$d=New-Object Windows.Forms.FolderBrowserDialog;if($pluginPath.Text -and (Test-Path -LiteralPath $pluginPath.Text)){$d.SelectedPath=$pluginPath.Text};if($d.ShowDialog() -eq 'OK'){$pluginPath.Text=$d.SelectedPath}})
$t=Page 'Tiers & Milestones';$r=Page 'Rewards';$c=Page 'Charms & Sprites';$h=Page 'HUD Settings'
$marks=@{};$diff=@{};$rewards=@{};$fields=@{};$counts=@{};$tg=@{};$rg=@{};$catalog=@{};$types=@{};$slots=@{};$qty=@{};$add=@{};$remove=@{};$difficultyLabels=@{}
function New-TierGroup($p,$name){$b=New-Object Windows.Forms.GroupBox;$b.Text=$name;$b.ForeColor='White';$b.Width=900;$p.Controls.Add($b);return $b}
$sortMode=Choice $r @('Default grouping','Item name (A-Z)','Item type (Weapon / Armor / Misc)','Item code') $(if($cfg.GUI.SortMode){$cfg.GUI.SortMode}else{'Default grouping'}) 250 10 340
Label $r 'Sort by' 20 10
$script:itemMeta=@{}
$script:catalogKey='';$script:pending=$null;$script:lists=@{}
function LoadCatalog {
 if($script:pending -or [string]::IsNullOrWhiteSpace($path.Text)){return}
 $key=$path.Text.Trim()+'|'+$showAll.Checked;if($key -eq $script:catalogKey){return}
 $ps=[PowerShell]::Create();[void]$ps.AddCommand((Join-Path $PSScriptRoot 'Read-Catalog.ps1')).AddParameter('DataDirectory',$path.Text.Trim()).AddParameter('IncludeAll',$showAll.Checked)
 $script:pending=@{PS=$ps;Handle=$ps.BeginInvoke();Key=$key};$status.Text='Loading mod data...';$browse.Enabled=$false;$path.Enabled=$false;$showAll.Enabled=$false;$run.Enabled=$false;$save.Enabled=$false;$restore.Enabled=$false;$r.Enabled=$false;$c.Enabled=$false;$timer.Start()
}
$timer=New-Object Windows.Forms.Timer;$timer.Interval=100
$timer.Add_Tick({if(!$script:pending -or !$script:pending.Handle.IsCompleted){return};$timer.Stop();$job=$script:pending
 try{$result=@($job.PS.EndInvoke($job.Handle));if($job.PS.HadErrors -or !$result.Count){throw 'Unable to load mod data.'}
 $previous=@{};foreach($id in $types.Keys){$cat=$types[$id].Text;$v=$rewards[$id].Text;if($catalog.ContainsKey($cat) -and $catalog[$cat].ContainsKey($v)){$previous[$id]=$catalog[$cat][$v]}else{$previous[$id]=$v}}
 $script:catalog=$result[-1].Catalog;$script:itemMeta=$result[-1].Meta;$script:lists=@{};$script:catalogKey=$job.Key
 foreach($id in $types.Keys){$box=$types[$id];$dest=$rewards[$id];$old=$previous[$id];$cat=$box.Text;if($old -match '\[([^\]]+)\]$'){$old=$Matches[1]};foreach($k in $catalog.Keys){if($catalog[$k].Values -contains $old){$cat=$k;break}};$box.SelectedItem=$cat;$dest.Tag=$null;$match=@();if($cat -and $catalog.ContainsKey($cat)){$match=@($catalog[$cat].Keys | Where-Object {$catalog[$cat][$_] -eq $old})};$dest.Text=if($match.Count){$match[0]}else{$old}}

 UpdateVisibleLists
 $status.Text='Mod data loaded.'
 }catch{$status.Text='Mod data loading failed.';[void][Windows.Forms.MessageBox]::Show($_.Exception.Message)}finally{$job.PS.Dispose();$script:pending=$null;$browse.Enabled=$true;$path.Enabled=$true;$showAll.Enabled=$true;$run.Enabled=$true;$save.Enabled=$true;$restore.Enabled=$true;$r.Enabled=$true;$c.Enabled=$true}
})

function FillReward($id){$catalog=$script:catalog;$dest=$rewards[$id];$old=$dest.Text;$cat=$types[$id].Text;$key="$cat|$($sortMode.SelectedIndex)";if(!$script:lists.ContainsKey($key)){$list=New-Object System.Collections.Generic.List[object];if($catalog.ContainsKey($cat)){$names=if($sortMode.SelectedIndex -eq 3){@($catalog[$cat].Keys | Sort-Object @{Expression={$catalog[$cat][$_]}}, @{Expression={$_}})}elseif($cat -eq 'Miscellaneous' -and $sortMode.SelectedIndex -eq 0){@($catalog[$cat].Keys | Sort-Object {[int]$script:itemMeta["$cat|$_"].Order})}else{@($catalog[$cat].Keys | Sort-Object)};$groupKey=if($sortMode.SelectedIndex -eq 2){'Kind'}elseif($sortMode.SelectedIndex -eq 0 -and $cat -ne 'Unique Items'){'Group'}else{''};if($groupKey){foreach($grp in @($names | Group-Object {$script:itemMeta["$cat|$_"][$groupKey]} | Sort-Object Name)){$list.Add("--- $($grp.Name) ---");foreach($name in $grp.Group){$list.Add($name)}}}else{foreach($name in $names){$list.Add($name)}}};$script:lists[$key]=$list.ToArray()};$dest.BeginUpdate();try{$dest.AutoCompleteMode='None';$dest.Items.Clear();if($script:lists[$key].Count -gt 0){$dest.Items.AddRange([object[]]$script:lists[$key])};$dest.Text=$old;$dest.AutoCompleteMode='Suggest'}finally{$dest.EndUpdate()};$dest.Tag=$key}

function UpdateVisibleLists { foreach($id in $types.Keys){$dest=$rewards[$id];if($dest.Visible -and $dest.Tag -ne "$($types[$id].Text)|$($sortMode.SelectedIndex)"){FillReward $id}} }
$sortMode.Add_SelectedIndexChanged({UpdateVisibleLists})

for($i=1;$i -le 10;$i++){
 $m=@(([string]$cfg.Progress["Tier${i}Milestones"]).Split(',') | Where-Object {$_});$rr=([string]$cfg.Progress["Tier${i}Rewards"]).Split(',');$tg[$i]=New-TierGroup $t "Tier $i";$rg[$i]=New-TierGroup $r "Tier $i";Label $tg[$i] 'Number of milestones' 15 25;$counts[$i]=Num $tg[$i] ([Math]::Max(1,$m.Count)) 250 25 1 10;Label $tg[$i] 'Difficulty' 380 25;$difficultyLabels[$i]=$tg[$i].Controls[$tg[$i].Controls.Count-1];$diff[$i]=Choice $tg[$i] @('Normal','Nightmare','Hell') (@('Normal','Nightmare','Hell')[[int]$cfg.Progress["Tier${i}Difficulty"]]) 610 25 180
 for($j=0;$j -lt 10;$j++){$k="$i|$j";$marks[$k]=Num $tg[$i] $(if($j -lt $m.Count){$m[$j]}else{($j+1)*5}) (15+($j%5)*170) (70+[Math]::Floor($j/5)*55) 1 2147483647;$marks[$k].Tag=$j; $lab=New-Object Windows.Forms.Label;$lab.Text="Milestone $($j+1) kills";$lab.Location=New-Object Drawing.Point((15+($j%5)*170),(47+[Math]::Floor($j/5)*55));$lab.Width=150;$lab.Tag=$j;$tg[$i].Controls.Add($lab)
 $panel=New-Object Windows.Forms.Panel;$panel.Location=New-Object Drawing.Point(10,(20+$j*115));$panel.Size=New-Object Drawing.Size(875,115);$rg[$i].Controls.Add($panel);$slots[$k]=$panel;Label $panel "Reward $($j+1)" 0 0;$parts=@(if($j -lt $rr.Count){$rr[$j].Split('+')}else{''});for($z=0;$z -lt 2;$z++){$id="$k|$z";$type=Choice $panel @('Miscellaneous','Unique Items','Set Items') 'Miscellaneous' 5 (25+$z*27) 230;$types[$id]=$type;$item=New-Object Windows.Forms.ComboBox;$item.Location=New-Object Drawing.Point(250,(25+$z*27));$item.Width=455;$item.DropDownStyle='DropDown';$item.AutoCompleteMode='Suggest';$item.Add_SelectedIndexChanged({param($sender,$e) if($sender.SelectedIndex -ge 0 -and [string]$sender.SelectedItem -like '--- * ---'){$sender.SelectedIndex=-1;$sender.Text=''}});$item.Add_TextChanged({param($sender,$e) if($sender.Text -like '--- * ---'){$sender.SelectedIndex=-1;$sender.Text=''}});$item.AutoCompleteSource='ListItems';$item.Text=if($z -lt $parts.Count){$parts[$z]}else{''};$panel.Controls.Add($item);$rewards[$id]=$item;$type.Tag=$id;$type.Add_SelectedIndexChanged({param($sender,$e) if(!$script:pending){$id=[string]$sender.Tag;$rewards[$id].Text='';$rewards[$id].Tag=$null;FillReward $id}});$item.Width=590;if($item.Text -match '^(.*)~(\d+)$'){$item.Text=$Matches[1]}}
 $add[$k]=Button $panel '+ Add Item' 5 80 115;$add[$k].Tag=$k;$remove[$k]=Button $panel 'Remove item' 130 80 115;$remove[$k].Tag=$k
 $add[$k].Add_Click({param($sender,$e) $id="$($sender.Tag)|1";foreach($b in @($types[$id],$rewards[$id])){$b.Visible=$true};$sender.Enabled=$false;$remove[[string]$sender.Tag].Enabled=$true;UpdateVisibleLists})
 $remove[$k].Add_Click({param($sender,$e) $id="$($sender.Tag)|1";$rewards[$id].Text='';foreach($b in @($types[$id],$rewards[$id])){$b.Visible=$false};$add[[string]$sender.Tag].Enabled=$true;$sender.Enabled=$false})
 if(!$rewards["$k|1"].Text){$remove[$k].Enabled=$false;foreach($b in @($types["$k|1"],$rewards["$k|1"])){$b.Visible=$false}}else{$add[$k].Enabled=$false}

 }
}
function Relayout { $t.AutoScrollPosition=New-Object Drawing.Point(0,0);$r.AutoScrollPosition=New-Object Drawing.Point(0,0); $yt=10;$yr=50;for($i=1;$i -le 10;$i++){$active=$i -le $count.Value;$tg[$i].Visible=$active;$rg[$i].Visible=$active;if(!$active){continue};$n=[int]$counts[$i].Value;$diff[$i].Visible=$restrict.Checked;$difficultyLabels[$i].Visible=$restrict.Checked;foreach($control in $tg[$i].Controls){if($null -ne $control.Tag){$control.Visible=[int]$control.Tag -lt $n}};for($j=0;$j -lt 10;$j++){$slots["$i|$j"].Visible=$j -lt $n};$tg[$i].Top=$yt;$tg[$i].Height=if($n -gt 5){160}else{105};$yt+=$tg[$i].Height+10;$rg[$i].Top=$yr;$rg[$i].Height=25+$n*115;$yr+=$rg[$i].Height+10};$t.AutoScrollMinSize=New-Object Drawing.Size(0,($yt+70));$r.AutoScrollMinSize=New-Object Drawing.Size(0,($yr+70));UpdateVisibleLists}
$restrict.Add_CheckedChanged({Relayout});$count.Add_ValueChanged({Relayout});foreach($b in $counts.Values){$b.Add_ValueChanged({Relayout})};$path.Add_Leave({try{LoadCatalog}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message)}});Relayout
$fields['Charm|CharmName']=Field $c 'Charm name' $cfg.Charm.CharmName 20
Label $c 'Sprites: killtracker1 through killtracker10' 20 65
Label $c 'Existing sprites are never overwritten.' 20 100
Label $c 'Initial Charm Recipe' 20 145;$starter=Choice $c @('Keep existing recipe','Create custom recipe','No new recipe') $cfg.Starter.Mode 250 145 240
$ingredients=@();$ingredientControls=@();for($j=0;$j -lt 7;$j++){
 $id="starter|$j";$y=185+$j*34;Label $c "Ingredient $($j+1)" 20 $y;$ingredientControls+=$c.Controls[$c.Controls.Count-1]
 $type=Choice $c @('Miscellaneous','Unique Items','Set Items','Base Weapons / Armor') 'Miscellaneous' 250 $y 205;$types[$id]=$type;$type.Tag=$id;$ingredientControls+=$type
 $item=New-Object Windows.Forms.ComboBox;$item.Location=New-Object Drawing.Point(465,$y);$item.Width=380;$item.DropDownStyle='DropDown';$item.AutoCompleteSource='ListItems';$item.AutoCompleteMode='Suggest';$item.Text=$cfg.Starter["Input$($j+1)"]
 $item.Add_TextChanged({param($sender,$e) if($sender.Text -like '--- * ---'){$sender.SelectedIndex=-1;$sender.Text=''}})
 $c.Controls.Add($item);$rewards[$id]=$item;$ingredients+=$item;$ingredientControls+=$item;$type.Add_SelectedIndexChanged({param($sender,$e) if(!$script:pending){$id=[string]$sender.Tag;$rewards[$id].Text='';$rewards[$id].Tag=$null;FillReward $id}})
}
function LayoutStarter {foreach($control in $ingredientControls){$control.Visible=$starter.Text -eq 'Create custom recipe'};UpdateVisibleLists}
$starter.Add_SelectedIndexChanged({LayoutStarter});LayoutStarter
$c.AutoScrollMinSize=New-Object Drawing.Size(0,480)
$advanced=Check $h 'false' 250 15;Label $h 'Show advanced settings' 20 15;$tech=@();$y=55
$groups=@(
@{Title='General Settings';Keys='General:Title General:CounterLabel General:CompletedText General:ShowCompleted General:ShowRewardAvailable Display:ShowTitle Display:ShowProgressBar Display:ShowMilestones Display:ShowMilestoneValues Display:Orientation'}
@{Title='HUD Visibility';Keys='General:AlwaysVisible Display:VisibleOnStartup Display:HideOnLeftPanel Display:HideOnRightPanel'}
@{Title='Horizontal HUD';Keys='Display:X Display:Y Display:BarWidth Display:BarHeight Display:AutoSkillBarOffset Display:SkillBarBaseY Display:SkillBarOffset'}
@{Title='Vertical HUD';Keys='Display:VerticalX Display:VerticalY Display:VerticalLength Display:VerticalWidth Display:VerticalScale Display:VerticalFillDirection'}
@{Title='Colors';Keys='Colors:CharmNameColor Colors:CharmTierColor Colors:HUDTitleColor Colors:HUDTierColor Colors:HUDProgressBarColor Colors:HUDCompletedBarColor'}
@{Title='Advanced Settings';Keys='General:ItemCode General:UniqueOnly General:TooltipPrefix'}
)
foreach($group in $groups){$isTech=$group.Title -eq 'Advanced Settings';$before=$h.Controls.Count;Label $h $group.Title 20 $y;$heading=$h.Controls[$before];$heading.ForeColor=[Drawing.Color]::Gold;$heading.Font=New-Object Drawing.Font($heading.Font,[Drawing.FontStyle]::Bold);if($isTech){$tech+=$heading};$y+=34;foreach($entry in $group.Keys.Split(' ')){$sec,$key=$entry.Split(':');if(-not $cfg[$sec] -or -not $cfg[$sec].Contains($key)){continue};$v=$cfg[$sec][$key];$id="$sec|$key";$before=$h.Controls.Count
 if($v -in @('true','false') -or $key -eq 'VisibleOnStartup'){Label $h "$sec / $key" 20 $y;$fields[$id]=Check $h $v 250 $y}elseif($key -eq 'Orientation'){Label $h $key 20 $y;$fields[$id]=Choice $h @('Horizontal','Vertical') $v 250 $y 180}elseif($key -eq 'VerticalFillDirection'){Label $h $key 20 $y;$fields[$id]=Choice $h @('Up','Down') $v 250 $y 180}elseif($sec -eq 'Colors'){Label $h $key 20 $y;$fields[$id]=Choice $h @('White','Gray','Black','Red','Orange','Gold','Yellow','Green','DarkGreen','LightBlue','Blue','Pink','Purple') $v 250 $y 180}elseif($v -match '^-?\d+$'){Label $h $key 20 $y;$fields[$id]=Num $h $v 250 $y -100000 100000}else{$fields[$id]=Field $h "$sec / $key" $v $y};if($isTech){for($q=$before;$q -lt $h.Controls.Count;$q++){$tech+= $h.Controls[$q]}};$y+=34}}
$hudPositions=@{};foreach($control in $h.Controls){$hudPositions[$control]=$control.Top}
function LayoutHud { $h.AutoScrollPosition=New-Object Drawing.Point(0,0);$y=55;$rows=@($h.Controls | Where-Object {$hudPositions[$_] -ge 55} | Group-Object {$hudPositions[$_]} | Sort-Object {[int]$_.Name});foreach($row in $rows){$show=$advanced.Checked -or ($row.Group[0] -notin $tech);foreach($control in $row.Group){$control.Visible=$show;if($show){$control.Top=$y}};if($show){$y+=34}};$h.AutoScrollMinSize=New-Object Drawing.Size(0,($y+100))}
$advanced.Add_CheckedChanged({LayoutHud});LayoutHud
$tabs.Add_SelectedIndexChanged({UpdateVisibleLists;if($tabs.SelectedTab -eq $r -and [string]::IsNullOrWhiteSpace($path.Text)){[void][Windows.Forms.MessageBox]::Show('Please select a mod directory in the General tab to load available items.')}})
$run=Button $bottom 'Generate & Apply' 20 12 180;$save=Button $bottom 'Save configuration' 215 12 180;$status=New-Object Windows.Forms.Label;$restore=Button $bottom 'Restore configuration' 410 12 180;$status.Location=New-Object Drawing.Point(605,20);$status.Size=New-Object Drawing.Size(350,25);$bottom.Controls.Add($status)
$configBackupDir=Join-Path $PSScriptRoot 'CKC_Backups\Configurations'
function ConfigSignature([string]$content) {
 $values=@{};$section=''
 foreach($line in ($content -split '\r?\n')) {
  if($line -match '^\s*\[([^\]]+)\]'){$section=$Matches[1].Trim()}
  elseif($section -and $line -match '^\s*([^;#=]+)=(.*)$'){$values[($section+'|'+$Matches[1].Trim())]=$Matches[2].Trim()}
 }
 return (($values.Keys | Sort-Object | ForEach-Object {$_+'='+$values[$_]}) -join "`n")
}
function BackupConfig {
 if(!(Test-Path -LiteralPath $iniPath)){return}
 [void](New-Item -ItemType Directory -Path $configBackupDir -Force)
 $signature=ConfigSignature ([IO.File]::ReadAllText($iniPath))
 $old=@(Get-ChildItem -LiteralPath $configBackupDir -File | Where-Object {$_.Name -like 'CKC-Generator-*.ini' -or $_.Name -like 'CKC-Config_*.ini'} | Sort-Object LastWriteTimeUtc -Descending)
 foreach($entry in $old){if((ConfigSignature ([IO.File]::ReadAllText($entry.FullName))) -ceq $signature){return}}
 $name='CKC-Config_'+(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff')+'.ini'
 $destination=Join-Path $configBackupDir $name
 if(Test-Path -LiteralPath $destination){$destination=Join-Path $configBackupDir ('CKC-Config_'+(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fffffff')+'.ini')}
 Copy-Item -LiteralPath $iniPath -Destination $destination -ErrorAction Stop
 $old | Select-Object -Skip 9 | Remove-Item -Force -ErrorAction Stop
}
function WriteConfigBytes([byte[]]$bytes) {
 $target=[IO.Path]::GetFullPath($iniPath)
 $dir=[IO.Path]::GetDirectoryName($target)
 [void][IO.Directory]::CreateDirectory($dir)
 $tmp=Join-Path $dir ('CKC-'+[guid]::NewGuid().ToString('N')+'.tmp')
 $rollback=$tmp+'.rollback'
 try {
  [IO.File]::WriteAllBytes($tmp,$bytes)
  if([IO.File]::Exists($target)){
   [IO.File]::Replace($tmp,$target,$rollback)
  }else{[IO.File]::Move($tmp,$target)}
 }finally{
  if([IO.File]::Exists($tmp)){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
 }
 if([IO.File]::Exists($rollback)){Remove-Item -LiteralPath $rollback -Force -ErrorAction SilentlyContinue}
}
function SaveConfig { param([switch]$Apply) $cfg.GUI.ShowAllItems=([string]$showAll.Checked).ToLowerInvariant();$cfg.GUI.SortMode=$sortMode.Text;$cfg.GUI.DataDirectory=$path.Text.Trim();$cfg.GUI.PluginDirectory=$pluginPath.Text.Trim(); $cfg.Starter=[ordered]@{Mode=$starter.Text};for($j=0;$j -lt 7;$j++){$v=$ingredients[$j].Text.Trim();$cat=$types["starter|$j"].Text;if($catalog.ContainsKey($cat) -and $catalog[$cat].ContainsKey($v)){$v=$catalog[$cat][$v]};if($v -like '--- * ---'){throw 'Select an ingredient, not a group heading.'};$cfg.Starter["Input$($j+1)"]=$v;$cfg.Starter["Qty$($j+1)"]='1' };$n=[int]$count.Value;$cfg.Progress.TierCount="$n";$cfg.Progress.FirstGeneratedTier='1';$cfg.Progress.EnableDifficultyRestrictions=([string]$restrict.Checked).ToLowerInvariant();$cfg.Charm.DefaultSprite='uniquecharm/killtracker1'
for($i=1;$i -le $n;$i++){ $m=@();$rr=@();$prev=0;for($j=0;$j -lt $counts[$i].Value;$j++){$k=[int]$marks["$i|$j"].Value;if($k -le $prev){throw "Tier ${i}: kills must increase."};$prev=$k;$m+=$k;$codes=@();for($z=0;$z -lt 2;$z++){$id="$i|$j|$z";$v=$rewards[$id].Text.Trim();$cat=$types[$id].Text;if($v -like '--- * ---'){throw 'Select an item, not a group heading.'};if($catalog.ContainsKey($cat) -and $catalog[$cat].ContainsKey($v)){$v=$catalog[$cat][$v]};if($v -match '\[([^\]]+)\]$'){$v=$Matches[1]};if($v){if($v -match '[,+~\t\r\n]' ){throw "Invalid item code: $v"};$codes+=$v}};if($Apply -and !$codes.Count){throw "Tier ${i}: reward $($j+1) needs an item."};$rr+=($codes -join '+')};$cfg.Progress["Tier${i}Milestones"]=$m -join ',';$cfg.Progress["Tier${i}Target"]="$prev";$cfg.Progress["Tier${i}Rewards"]=$rr -join ',';$cfg.Progress["Tier${i}Difficulty"]=[string]$diff[$i].SelectedIndex;$cfg.Progress["Tier${i}Sprite"]="uniquecharm/killtracker$i"}
foreach($k in $fields.Keys){$a=$k.Split('|');$b=$fields[$k];$cfg[$a[0]][$a[1]]=if($b -is [Windows.Forms.CheckBox]){([string]$b.Checked).ToLowerInvariant()}else{$b.Text}};$lines=foreach($sec in ($cfg.Keys | Sort-Object)){"[$sec]";foreach($key in $cfg[$sec].Keys){"$key=$($cfg[$sec][$key])"};''};$newText=($lines -join "`r`n")+"`r`n";if((ConfigSignature ([IO.File]::ReadAllText($iniPath))) -cne (ConfigSignature $newText)){BackupConfig;WriteConfigBytes ([Text.UTF8Encoding]::new($false).GetBytes($newText))} }
function TestPluginFolder([string]$folder) {
 if([string]::IsNullOrWhiteSpace($folder)){return $false}
 try{return (Test-Path -LiteralPath (Join-Path $folder 'd2rl-custom-killhud.dll') -PathType Leaf -ErrorAction Stop)}catch{return $false}
}
function DetectPluginFolder {
 if(TestPluginFolder $pluginPath.Text.Trim()){return $true}
 if([string]::IsNullOrWhiteSpace($path.Text)){return $false}
 try{$parent=Get-Item -LiteralPath $path.Text.Trim() -ErrorAction Stop}catch{return $false}
 while($parent){
  foreach($relative in @('d2rloader\plugins','plugins')){
   $candidate=Join-Path $parent.FullName $relative
   if(TestPluginFolder $candidate){$pluginPath.Text=$candidate;return $true}
  }
  $parent=$parent.Parent
 }
 return $false
}
function ResolvePluginFolder {
 if(DetectPluginFolder){return}
 $d=New-Object Windows.Forms.FolderBrowserDialog;$d.Description='Select the folder containing d2rl-custom-killhud.dll'
 if($d.ShowDialog() -ne 'OK'){throw 'Plugin directory required.'}
 if(!(TestPluginFolder $d.SelectedPath)){throw 'CKC DLL not found in selected folder.'}
 $pluginPath.Text=$d.SelectedPath
}
function CopyRuntimeIni {$dest=Join-Path $pluginPath.Text 'CKC-Generator.ini';if(Test-Path $dest){Copy-Item -LiteralPath $dest -Destination ($dest+'.bak') -Force};Copy-Item -LiteralPath $iniPath -Destination $dest -Force}
$restore.Add_Click({try{
 if(!(Test-Path -LiteralPath $configBackupDir)){[void][Windows.Forms.MessageBox]::Show('No configuration backups yet.');return}
 $d=New-Object Windows.Forms.OpenFileDialog;$d.InitialDirectory=$configBackupDir;$d.Filter='Configuration backups|CKC-Generator-*.ini;CKC-Config_*.ini';$d.Title='Restore configuration';$d.CheckFileExists=$true
 if($d.ShowDialog() -ne 'OK'){return}
 $selected=[IO.File]::ReadAllBytes($d.FileName)
 if([Windows.Forms.MessageBox]::Show('Restore this configuration? Current settings will be saved first. The GUI will reopen; mod files will not change.','Restore configuration','YesNo') -ne 'Yes'){return}
 SaveConfig
 $selectedText=[Text.Encoding]::UTF8.GetString($selected).TrimStart([char]0xFEFF)
 if((ConfigSignature ([IO.File]::ReadAllText($iniPath))) -ceq (ConfigSignature $selectedText)){$status.Text='Configuration already active.';return}
 BackupConfig
 WriteConfigBytes $selected
 $global:CKCRestartGUI=$true;$f.Close()
 }catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message)}})
$save.Add_Click({try{SaveConfig;$status.Text='Configuration saved.'}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message)}})
$run.Add_Click({try{if(!(Test-Path -LiteralPath (Join-Path $path.Text 'global\excel\cubemain.txt'))){throw 'Select a valid mod DATA directory.'};if([Windows.Forms.MessageBox]::Show("Apply to $($path.Text)? Existing generator creates backups.",'Confirm','YesNo') -ne 'Yes'){return};ResolvePluginFolder;SaveConfig -Apply;$run.Enabled=$false;$status.Text='Generating...';$f.Refresh();$output=& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Sync.ps1') -DataDirectory $path.Text -Confirmed 2>&1;$code=$LASTEXITCODE;$output | Out-File (Join-Path $PSScriptRoot 'GUI-generation.log');if($code -ne 0){throw 'Generation failed. See GUI-generation.log.'};CopyRuntimeIni;$status.Text='Generation and INI installation successful.';[Windows.Forms.MessageBox]::Show('Generation and INI installation successful.')}catch{$status.Text='Error';[Windows.Forms.MessageBox]::Show($_.Exception.Message)}finally{$run.Enabled=$true}})
$f.Add_Shown({try{if($path.Text){[void](DetectPluginFolder);LoadCatalog}}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message)}})
Add-Content -LiteralPath (Join-Path $PSScriptRoot 'GUI-debug.log') -Value 'Opening main window.'
try{[void]$f.ShowDialog()}finally{[Windows.Forms.Application]::RemoveMessageFilter($wheelFilter);$timer.Stop();$timer.Dispose();$f.Dispose()}
