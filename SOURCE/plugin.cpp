#include <D2RLPlugin/api.h>
#include <windows.h>
#include <string>
#include <vector>
#include <map>
#include <algorithm>
#include <cstdio>
#include <atomic>
#include <filesystem>
#include <fstream>
#include <regex>
#include <shellapi.h>
#include <cwctype>
#include <iterator>
#include <cmath>
using namespace D2RL;
static constexpr PluginInfo info{.infoSize=PluginInfoSize,.abiVersion=D2RL_PLUGIN_ABI_VERSION,.id="custom-kill-hud-integration",.name="Custom Kill HUD Integration",.version="0.2.23",.author="Devangell",.description="Charm variant progression HUD",.flags=PluginFlags::Shared};
static const InventoryService* inv; static const ItemService* items; static const WidgetService* w; static const ThreadService* threads;
static bool showCompleted=true; static std::string completedText,counterLabel;
static std::string charmCode="cm2"; static std::wstring ini; static std::string title,prefix; static int x,y,width,height,key; static bool alwaysVisible=false; static bool enabled,showTitle,showBar,showMarks,showReward;
static std::atomic<int> difficulty{-1};
static int difficultyFallback=-1; static int verticalScale=80; static int verticalContentWidth=280; static bool compactVertical=false; static std::string horizontalPosition="Center", verticalPosition="Center"; static bool mirrorVertical=false; static int mirrorWidth=0; static bool showPending=false; static std::string probePanels;
static void __cdecl death(const PluginContext*,const Lifecycle::MonsterDeathEvent*,void*) noexcept;
struct Tier{int target; int required; std::vector<int> marks;}; static std::vector<Tier> tiers;
struct Variant{int tier,claimed;}; static std::map<int,Variant> variants;
static std::map<std::string,Widgets::WidgetHandle> handles; static Widgets::WidgetHandle root=0,panel=0;
static void debug(const char* msg) noexcept { if(ini.empty()) return; auto path=ini.substr(0,ini.find_last_of(L"\\/")+1)+L"CKC-debug.log"; if(auto f=_wfopen(path.c_str(),L"a")){std::fprintf(f,"%s\n",msg);std::fclose(f);} }
static bool traceDeaths=false;
static void __cdecl death(const PluginContext*,const Lifecycle::MonsterDeathEvent* e,void*) noexcept {
 if(!e || e->structSize<Lifecycle::MonsterDeathEventSize)return;
 if(e->difficulty<=2)difficulty.store(int(e->difficulty));
 if(traceDeaths){char b[192];std::snprintf(b,sizeof(b),"Death: game=%u monster=%u killerType=%u killerId=%u killerClass=%u",e->gameId,e->monster.id,unsigned(e->killer.type),e->killer.id,e->killer.classId);debug(b);}
}
static std::string read(const wchar_t* section,const std::wstring& name,const wchar_t* fallback=L""){wchar_t b[4096]{};GetPrivateProfileStringW(section,name.c_str(),fallback,b,4096,ini.c_str());std::string s;for(auto c:std::wstring(b))s+=char(c);return s;}
static int number(const wchar_t* s,const std::wstring& k,int d){return int(GetPrivateProfileIntW(s,k.c_str(),d,ini.c_str()));}
static bool flag(const wchar_t* s,const wchar_t* k){auto v=read(s,k,L"true");return v=="true"||v=="1"||v=="True";}
static std::vector<int> nums(std::string s){std::vector<int> r;size_t p=0;while(p<s.size()){auto e=s.find(',',p);r.push_back(std::stoi(s.substr(p,e-p)));if(e==std::string::npos)break;p=e+1;}return r;}
static Widgets::WidgetHandle widget(const PluginContext* c,const std::string& n){auto h=handles.find(n);if(h!=handles.end())return h->second;Widgets::WidgetHandle v=0;if(w->findWidget(c,root,n.c_str(),&v)==Widgets::Result::Success)handles[n]=v;return v;}
static std::map<std::string,Widgets::Rect> hudRects;
static void visible(const PluginContext* c,const std::string& n,bool b){if(auto h=widget(c,n))w->setWidgetVisible(c,h,b);}
static void rect(const PluginContext* c,const std::string& n,int a,int b,int d,int e){if(auto h=widget(c,n)){if(compactVertical){a=a*verticalContentWidth*verticalScale/28000;b=(b+80)*verticalScale/100;d=std::max(1,d*verticalContentWidth*verticalScale/28000);e=std::max(1,e*verticalScale/100);}if(compactVertical&&mirrorVertical)a=mirrorWidth-a-d;Widgets::Rect r{a,b,d,e};hudRects[n]=r;w->setWidgetRect(c,h,&r);}}
static void text(const PluginContext* c,const std::string& n,const std::string& s,bool b){if(auto h=widget(c,n)){w->setText(c,h,s.c_str());w->setWidgetVisible(c,h,b);}}
static bool cubeFallback=true; static bool vertical=false,fillUp=false,hideLeft=true,hideRight=false; static int vx=0,vy=-1250,vlength=500,vwidth=800; static std::string leftPanels,rightPanels;
// Discover native panel names from the active mod's layouts, as in Fix 18.
static std::map<std::string,std::vector<std::string>> layoutNames;
static void discoverPanels(const PluginContext* c){
 namespace fs=std::filesystem;
 try{
  wchar_t exe[32768]{};if(!GetModuleFileNameW(nullptr,exe,32768))return;
  auto base=fs::path(exe).parent_path();std::wstring mod;
  std::vector<fs::path> dirs;
  auto add=[&](fs::path p){p=p.lexically_normal();if(std::find(dirs.begin(),dirs.end(),p)==dirs.end())dirs.push_back(p);};
  wchar_t configured[32768]{};
  GetPrivateProfileStringW(L"Paths",L"LayoutsPath",L"",configured,32768,ini.c_str());
  if(!*configured)GetPrivateProfileStringW(L"Paths",L"PanelLayoutDirectory",L"",configured,32768,ini.c_str());
  if(*configured){fs::path p(configured);if(p.is_relative())p=fs::path(ini).parent_path()/p;add(p);}
  if(c && c->contextSize>=offsetof(PluginContext,modDirectory)+sizeof(c->modDirectory)){
   if(c->activeMod && *c->activeMod){mod=fs::path(std::u8string(reinterpret_cast<const char8_t*>(c->activeMod))).wstring();debug(("SDK active mod: "+std::string(c->activeMod)).c_str());}
   if(c->modDirectory && *c->modDirectory){fs::path d(c->modDirectory);debug(("SDK mod directory: "+d.string()).c_str());add(d/L"data/global/ui/layouts");if(_wcsicmp(d.extension().c_str(),L".mpq")!=0){if(!mod.empty())add(d/(mod+L".mpq")/L"data/global/ui/layouts");add(d/(d.filename().wstring()+L".mpq")/L"data/global/ui/layouts");}}
  }
  if(mod.empty()){
   int argc=0;auto argv=CommandLineToArgvW(GetCommandLineW(),&argc);
   if(argv){for(int i=1;i<argc;++i){std::wstring arg=argv[i];if(_wcsicmp(arg.c_str(),L"-mod")==0&&i+1<argc){mod=argv[i+1];break;}if(arg.size()>5&&_wcsnicmp(arg.c_str(),L"-mod=",5)==0){mod=arg.substr(5);break;}}LocalFree(argv);}
  }
  if(!mod.empty()&&fs::path(mod).filename()==fs::path(mod)){add(base/L"mods"/mod/(mod+L".mpq")/L"data/global/ui/layouts");add(base/L"mods"/mod/L"data/global/ui/layouts");}
  add(base/L"data/global/ui/layouts");
  bool found=false;
  std::regex name(R"rx("name"\s*:\s*"([^"\\]+)")rx");
  for(const auto& dir:dirs){if(!fs::is_directory(dir)){debug(("Layout directory missing: "+dir.string()).c_str());continue;}
   debug(("Layout directory found: "+dir.string()).c_str()); found=true;
   for(const auto& f:fs::directory_iterator(dir)){
    if(!f.is_regular_file()||f.path().extension()!=L".json")continue;
    auto stem=f.path().stem().string();auto lower=stem;for(auto& ch:lower)if(ch>='A'&&ch<='Z')ch+=32;
    bool right=lower.find("inventory")!=std::string::npos||(lower.find("skill")!=std::string::npos && (lower.find("panel")!=std::string::npos || lower.find("tree")!=std::string::npos || lower.find("layout")!=std::string::npos) && lower.find("select")==std::string::npos && lower.find("bind")==std::string::npos && lower.find("bar")==std::string::npos);
    bool left=lower.find("cube")!=std::string::npos||lower.find("waypoint")!=std::string::npos||lower.find("stash")!=std::string::npos||lower.find("hireling")!=std::string::npos||lower.find("mercenary")!=std::string::npos||lower.find("vendor")!=std::string::npos;
    if(!left&&!right)continue;
    auto& list=left?leftPanels:rightPanels;list+=","+stem;if(lower.size()>2&&lower.substr(lower.size()-2)=="hd")list+=","+stem.substr(0,stem.size()-2);
    std::ifstream in(f.path(),std::ios::binary);std::string raw((std::istreambuf_iterator<char>(in)),{});std::smatch m;
    if(std::regex_search(raw,m,name)&&m[1].length()<128){list+=","+m[1].str();if(left)probePanels+=","+m[1].str();debug(("Discovered panel: "+m[1].str()).c_str());}
    auto& names=layoutNames[stem];
    for(std::sregex_iterator it(raw.begin(),raw.end(),name),end;it!=end;++it){auto n=(*it)[1].str();if(!n.empty()&&n.size()<128&&std::find(names.begin(),names.end(),n)==names.end())names.push_back(n);}
    debug(("Layout names: "+stem+" count="+std::to_string(names.size())).c_str());
   }
  }
  if(!found)debug("No loose layouts found; archive-only layouts are not scanned");
 }catch(...){debug("Panel layout discovery unavailable");}
}
static constexpr int LetterCount=64;
static int column(const PluginContext* c,const std::string& id,const std::string& value,int px,int py,int length,bool show){
 std::vector<std::string> chars;
 for(size_t i=0;i<value.size()&&chars.size()<LetterCount;){if(value.compare(i,3,"(s)")==0){chars.push_back("(s)");i+=3;continue;}size_t n=1;unsigned char ch=value[i];if((ch&0xE0)==0xC0)n=2;else if((ch&0xF0)==0xE0)n=3;else if((ch&0xF8)==0xF0)n=4;n=std::min(n,value.size()-i);chars.push_back(value.substr(i,n));i+=n;}
 int step=std::max(1,std::min(id=="CKCVName"?54:40,length/std::max(1,int(chars.size()))));
 int top=py+(length-step*int(chars.size()))/2;
 for(int i=0;i<LetterCount;++i){auto name=id+std::to_string(i);if(show&&i<int(chars.size())&&chars[i]!=" "){rect(c,name,px-8,top+i*step,60,step);text(c,name,chars[i],true);}else visible(c,name,false);}
 return top+step*int(chars.size());
}
static bool showValues=true,autoOffset=false,hideSelect=true; static int bindings=-1; static int skillOffset=120,skillBaseY=80; static std::string skillWidget,secondWidget,titleColor,tierColor;
static bool shown(const PluginContext* c,Widgets::WidgetHandle h){Widgets::State st{};return h&&HasWidgetServiceField(w,WidgetServiceGetWidgetStateFieldEnd)&&w->getWidgetState(c,h,&st)==Widgets::Result::Success&&st.visible&&st.enabled;}
// Diagnostic only: sample all configured paths independently of HUD visibility.
static void panelTrace(const PluginContext* c){
 static ULONGLONG last=0; auto now=GetTickCount64(); if(now-last<1000)return; last=now;
 static std::map<std::string,std::string> previous;
 std::string changes;
 auto record=[&](const std::string& name,Widgets::Result r,Widgets::WidgetHandle h){
  Widgets::State st{}; std::string value="find="+std::to_string(unsigned(r));
  if(r==Widgets::Result::Success&&h&&HasWidgetServiceField(w,WidgetServiceGetWidgetStateFieldEnd)&&w->getWidgetState){
   auto sr=w->getWidgetState(c,h,&st); value+=" state="+std::to_string(unsigned(sr));
   if(sr==Widgets::Result::Success)value+=" visible="+std::to_string(st.visible)+" enabled="+std::to_string(st.enabled)+" focused="+std::to_string(st.focused);
  }
  auto it=previous.find(name); if(it==previous.end()||it->second!=value){previous[name]=value;changes+=name+" "+value+"\n";}
 };
 std::map<std::string,bool> names;
 auto add=[&](const std::string& list){size_t start=0;while(start<list.size()){auto end=list.find(',',start);auto n=list.substr(start,end-start);auto first=n.find_first_not_of(" \t");if(first!=std::string::npos)names[n.substr(first,n.find_last_not_of(" \t")-first+1)]=true;if(end==std::string::npos)break;start=end+1;}};
 add(leftPanels);add(rightPanels);add(probePanels);add("HUDPanel,GamePanel,InGamePanel,LeftPanel,RightPanel,LeftPanelContainer,RightPanelContainer,PlayerInventory,InventoryPanel,CharacterPanel");
 for(const auto& entry:names){Widgets::WidgetHandle h{};auto r=w->findPanel(c,entry.first.c_str(),&h);record(entry.first,r,h);}
 for(const char* parent:{"HUDPanel","GamePanel","InGamePanel","LeftPanel","RightPanel","LeftPanelContainer","RightPanelContainer","InventoryPanel","PlayerInventoryPanel","Inventory","PlayerInventory"}){
  Widgets::WidgetHandle ph{};if(w->findPanel(c,parent,&ph)!=Widgets::Result::Success||!ph)continue;
  for(const char* child:{"InventoryPanel","PlayerInventoryPanel","StashPanel","WaypointPanel","WaypointMenu","CubePanel","HoradricCubePanel","CubeInventory","CubeGrid","HoradricCubeGrid","CharacterPanel"}){
   Widgets::WidgetHandle h{};auto r=w->findWidget(c,ph,child,&h);record(std::string(parent)+"/"+child,r,h);
  }
 }
 // Probe actual layout names, including descendants, without treating generic widgets as panels.
 for(const auto& entry:layoutNames){
  for(const auto& n:entry.second){Widgets::WidgetHandle h{};auto r=w->findPanel(c,n.c_str(),&h);if(r==Widgets::Result::Success||previous.count("layout/"+entry.first+"/"+n))record("layout/"+entry.first+"/"+n,r,h);
   if(panel){h=0;r=w->findWidget(c,panel,n.c_str(),&h);auto k="HUD/layout/"+entry.first+"/"+n;if(r==Widgets::Result::Success||previous.count(k))record(k,r,h);}
  }
 }
 auto path=ini.substr(0,ini.find_last_of(L"\\/")+1)+L"CKC-panel-debug.log";
 if(auto f=_wfopen(path.c_str(),L"a")){std::fprintf(f,"[sample %llu ms] hideLeft=%d hideRight=%d orientation=%s root=%d\n%s",static_cast<unsigned long long>(now),int(hideLeft),int(hideRight),vertical?"vertical":"horizontal",int(root!=0),changes.empty()?"(no changes)\n":changes.c_str());std::fclose(f);}
}
static bool layoutProbe(const PluginContext* c){
 size_t start=0; while(start<probePanels.size()){
 auto end=probePanels.find(',',start); auto name=probePanels.substr(start,end-start);
 Widgets::WidgetHandle h{}; auto r=w->findPanel(c,name.c_str(),&h);
 Widgets::State st{}; if(r==Widgets::Result::Success&&h&&HasWidgetServiceField(w,WidgetServiceGetWidgetStateFieldEnd)&&w->getWidgetState(c,h,&st)==Widgets::Result::Success&&st.visible&&st.enabled){return true;}
 if(end==std::string::npos)break; start=end+1;
 } return false;
}
static bool panelListOpen(const PluginContext* c,const std::string& list){
 size_t start=0;
 while(start<list.size()){
  auto end=list.find(',',start);auto name=list.substr(start,end-start);
  auto first=name.find_first_not_of(" \t");
  if(first!=std::string::npos){
   name=name.substr(first,name.find_last_not_of(" \t")-first+1);
   Widgets::WidgetHandle h{};auto result=w->findPanel(c,name.c_str(),&h);
   if(result==Widgets::Result::Success && h && HasWidgetServiceField(w,WidgetServiceGetWidgetStateFieldEnd)){
    Widgets::State st{};auto sr=w->getWidgetState(c,h,&st);
    if(sr==Widgets::Result::Success && st.visible){
     static std::string lastPanel;
     if(lastPanel!=name){debug(("HUD hidden by panel: "+name).c_str());lastPanel=name;}
     return true;
    }
   }
  }
  if(end==std::string::npos)break;start=end+1;
 }
 if(list==leftPanels){
  for(const char* parentName:{"HUDPanel","GamePanel","InGamePanel","LeftPanel","LeftPanelContainer"}){
   Widgets::WidgetHandle p{};if(w->findPanel(c,parentName,&p)!=Widgets::Result::Success||!shown(c,p))continue;
   for(const char* childName:{"WaypointPanel","WaypointPanelHD","WaypointMenu","WaypointsPanel","HoradricCubePanel","CubePanel","CubePanelHD","HoradricCubePanelHD"}){
    Widgets::WidgetHandle h{};if(w->findWidget(c,p,childName,&h)==Widgets::Result::Success&&shown(c,h))return true;
   }
  }
  for(const char* parentName:{"InventoryPanel","PlayerInventoryPanel","Inventory","PlayerInventory","HUDPanel","GamePanel","InGamePanel"}){
   Widgets::WidgetHandle p{};if(w->findPanel(c,parentName,&p)!=Widgets::Result::Success||!p)continue;
   for(const char* childName:{"CubePanel","HoradricCubePanel","CubeInventory","CubeInventoryPanel","HoradricCube","Cube","CubeGrid","HoradricCubeGrid","CubeInventoryGrid"}){
    Widgets::WidgetHandle child{};if(w->findWidget(c,p,childName,&child)==Widgets::Result::Success&&child){Widgets::State st{};if(w->getWidgetState(c,child,&st)==Widgets::Result::Success&&st.visible){static std::string lastCube;auto found=std::string(parentName)+"/"+childName;if(lastCube!=found){debug(("Cube widget visible: "+found).c_str());lastCube=found;}return true;}}
   }
  }
  for(const char* parentName:{"InventoryPanel","PlayerInventoryPanel","Inventory","PlayerInventory"}){
   Widgets::WidgetHandle p{};if(w->findPanel(c,parentName,&p)!=Widgets::Result::Success||!shown(c,p))continue;
   if(cubeFallback){return true;}
   for(const char* childName:{"CubePanel","HoradricCubePanel","CubeInventory","CubeInventoryPanel","HoradricCube","Cube"}){
    Widgets::WidgetHandle child{};if(w->findWidget(c,p,childName,&child)==Widgets::Result::Success&&shown(c,child))return true;
   }
  }
 }
 return false;
}
static bool skillSelect(const PluginContext* c){Widgets::WidgetHandle h{};if(w->findPanel(c,"SkillSelect",&h)==Widgets::Result::Success&&shown(c,h))return true;h=0;return w->findWidget(c,panel,"SkillSelect",&h)==Widgets::Result::Success&&shown(c,h);}
static void readBindings(const PluginContext* c){if(!HasWidgetServiceField(w,WidgetServiceGetToggleStateFieldEnd))return;Widgets::WidgetHandle p{},h{},row{},scroll{},table{};if(w->findPanel(c,"GameplayOptionsPanel",&p)!=Widgets::Result::Success)return;bool on=false;
 if(w->findWidget(c,p,"DisplayActiveSkillBindings",&h)==Widgets::Result::Success&&w->getToggleState(c,h,&on)==Widgets::Result::Success){bindings=on;return;}
 if(w->findWidget(c,p,"ScrollView",&scroll)==Widgets::Result::Success&&w->findWidget(c,scroll,"OptionsTable",&table)==Widgets::Result::Success&&w->findWidget(c,table,"Row DisplayActiveSkillBindings",&row)==Widgets::Result::Success&&w->findWidget(c,row,"DisplayActiveSkillBindings",&h)==Widgets::Result::Success&&w->getToggleState(c,h,&on)==Widgets::Result::Success)bindings=on;
}
static int offset(const PluginContext* c){if(!autoOffset)return 0;if(bindings>=0)return bindings?skillOffset:0;Widgets::WidgetHandle h=0;Widgets::Rect r{};
 if(!secondWidget.empty()&&w->findWidget(c,panel,secondWidget.c_str(),&h)==Widgets::Result::Success&&shown(c,h))return skillOffset;
 if(!skillWidget.empty()&&w->findWidget(c,panel,skillWidget.c_str(),&h)==Widgets::Result::Success&&shown(c,h)&&w->getWidgetRect(c,h,&r)==Widgets::Result::Success&&r.y<=skillBaseY)return skillOffset;return 0;}
static Input::ActionResult __cdecl toggle(const PluginContext*,const Input::ActionEvent* e,void*) noexcept {
 if(e && e->structSize>=Input::ActionEventRequiredSize && e->kind==Input::ActionEventKind::Pressed){DWORD pid=0;GetWindowThreadProcessId(GetForegroundWindow(),&pid);if(pid==GetCurrentProcessId()){enabled=!enabled;return Input::ActionResult::Handled;}}return Input::ActionResult::Ignored;
}
static bool trace=false; static int rowOffset=3;
struct Snapshot{int tier=-1,claimed=0,kills=-1;};
static Inventory::IterationAction __cdecl visit(const PluginContext* c,const Items::ItemInfo* it,void* data) noexcept {
 try {
  if(!it || it->quality!=Items::Quality::Unique || (it->container!=Items::ItemContainer::Inventory && it->container!=Items::ItemContainer::Cursor) || it->code!=Items::MakeItemCode(charmCode[0],charmCode[1],charmCode[2])) return Inventory::IterationAction::Continue;
  char b[16384]{}; auto tr=items->getItemTooltip(c,it->handle,b,sizeof(b),nullptr);
  if(tr!=Items::Result::Success) return Inventory::IterationAction::Continue;
  std::string t=b;
  for(size_t j=0;(j=t.find("\xEE\x81\xBE",j))!=std::string::npos;)t.erase(j,std::min<size_t>(4,t.size()-j));
  for(size_t j=0;(j=t.find("\xC3\xBF" "c",j))!=std::string::npos;)t.erase(j,std::min<size_t>(4,t.size()-j));
  if(trace)debug(("Inventory charm row="+std::to_string(it->qualityRecordId)+" tooltip="+t).c_str());
  const char* roman[]={"I","II","III","IV","V","VI","VII","VIII","IX","X"};
  int tier=-1;
  for(int i=0;i<int(tiers.size());++i){auto n=title+" - Tier "+roman[i];auto p=t.find(n);if(p!=std::string::npos){auto e=p+n.size();if(e==t.size()||t[e]=='\r'||t[e]=='\n'||t[e]==' '||t[e]=='\t')tier=i;}}
  if(tier<0)return Inventory::IterationAction::Continue;
  auto v=variants.find(it->qualityRecordId-rowOffset);
  int claimed=-1;
  if(v!=variants.end()&&v->second.tier==tier)claimed=v->second.claimed;
  if(trace)debug(("Verified tooltip tier="+std::to_string(tier+1)+" claimed="+std::to_string(claimed)+" offset="+std::to_string(rowOffset)).c_str());
  auto& s=*static_cast<Snapshot*>(data);if(tier<s.tier)return Inventory::IterationAction::Continue;
  int k=-1;auto p=t.find(prefix);if(p!=std::string::npos){p+=prefix.size();while(p<t.size()&&(t[p]==' '||t[p]=='\t'))++p;if(p<t.size()&&t[p]>='0'&&t[p]<='9')k=std::stoi(t.substr(p));}
  s={tier,claimed,k};
 }catch(...){}return Inventory::IterationAction::Continue;
}
// Experimental client UI probe: only accept an explicit difficulty label.
// GameplayEvent::difficulty is NOT valid for GameJoined or LocalPlayerReady.
static void probeDifficulty(const PluginContext* c){
 if(difficulty.load()>=0 || !HasWidgetServiceField(w,WidgetServiceGetTextFieldEnd) || !w->getText)return;
 static ULONGLONG last=0; auto now=GetTickCount64(); if(now-last<500)return; last=now;
 for(const char* pn:{"AutomapPanel","AutomapPanelHD","AutoMapPanel","HUDPanel","GameInfoPanel"}){
  Widgets::WidgetHandle p{}; if(w->findPanel(c,pn,&p)!=Widgets::Result::Success||!p)continue;
  for(const char* wn:{"Difficulty","DifficultyText","DifficultyLabel","GameDifficulty","GameDifficultyText","GameDifficultyLabel","DifficultyName","DifficultyValue"}){
   Widgets::WidgetHandle h{}; if(w->findWidget(c,p,wn,&h)!=Widgets::Result::Success||!h)continue;
   char b[512]{}; if(w->getText(c,h,b,sizeof(b),nullptr)!=Widgets::Result::Success)continue;
   std::string v=b; auto a=v.find_first_not_of(" \t\r\n"); if(a==std::string::npos)continue; v=v.substr(a,v.find_last_not_of(" \t\r\n")-a+1);
   for(char& ch:v)if(ch>='A'&&ch<='Z')ch=char(ch-'A'+'a');
   int d=-1; if(v=="normal"||v=="difficulty: normal")d=0; else if(v=="nightmare"||v=="difficulty: nightmare")d=1; else if(v=="hell"||v=="difficulty: hell")d=2;
   if(d>=0){int expected=-1;if(difficulty.compare_exchange_strong(expected,d))debug((std::string("Difficulty UI probe: ")+pn+"/"+wn+" = "+v).c_str());return;}
  }
 }
}
// Screen-space bounds are converted back to local coordinates using the actual root scale.
static void keepHudOnScreen(const PluginContext* c, Widgets::Rect rr){
 static int lastDx=0,lastDy=0;
 auto apply=[&](int dx,int dy){if(dx||dy){rr.x+=dx;rr.y+=dy;w->setWidgetRect(c,root,&rr);}};
 auto retain=[&](){apply(lastDx,lastDy);};
 if(!HasWidgetServiceField(w,WidgetServiceGetWidgetScreenRectFieldEnd)||!w->getWidgetScreenRect){retain();return;}
 HWND hwnd=GetForegroundWindow(); DWORD pid=0; GetWindowThreadProcessId(hwnd,&pid);
 RECT client{}; if(pid!=GetCurrentProcessId()||!GetClientRect(hwnd,&client)){retain();return;}
 Widgets::ScreenRect sr{},ps{}; Widgets::Rect pr{};
 if(w->getWidgetScreenRect(c,root,&sr)!=Widgets::Result::Success||w->getWidgetScreenRect(c,panel,&ps)!=Widgets::Result::Success||w->getWidgetRect(c,panel,&pr)!=Widgets::Result::Success){retain();return;}
 if(rr.width<=0||rr.height<=0){retain();return;}
 double sx=double(sr.width)/rr.width,sy=double(sr.height)/rr.height;
 if(!std::isfinite(sx)||!std::isfinite(sy)||sx<=0||sy<=0){retain();return;}
 // HUDPanel is anchored at center/bottom. Derive native viewport dimensions from its anchor,
 // rather than assuming native UI coordinates equal physical client pixels.
 double pw=double(client.right-client.left),ph=double(client.bottom-client.top);
 double px=double(ps.x)-pr.x*sx,py=double(ps.y)-pr.y*sy;
 double sw=2*px,sh=py;
 if(!(sw>0&&sh>0&&pw>0&&ph>0)||!std::isfinite(sw)||!std::isfinite(sh)||std::abs(sw/sh-pw/ph)>0.12){retain();return;}
 double l=0,t=0,r=rr.width,b=rr.height;
 for(const auto& entry:hudRects){auto h=widget(c,entry.first);if(!shown(c,h))continue;const auto& a=entry.second;l=std::min(l,double(a.x));t=std::min(t,double(a.y));r=std::max(r,double(a.x)+a.width);b=std::max(b,double(a.y)+a.height);}
 double mx=20*sx,my=20*sy;
 double lo=mx-sr.x-l*sx,hi=sw-mx-sr.x-r*sx;
 double top=my-sr.y-t*sy,bottom=sh-my-sr.y-b*sy;
 auto shift=[](double low,double high,double scale){if(low>high)return int(std::round((low+high)/(2*scale)));if(low>0)return int(std::ceil(low/scale));if(high<0)return int(std::floor(high/scale));return 0;};
 // Align the full visible footprint, including children extending beyond the root.
 auto align=[](double low,double high,double scale,const std::string& pos,const char* first,const char* last){double target=low>high?(low+high)/2:(pos==first?low:pos==last?high:(low+high)/2);return int(std::round(target/scale));};
 int dx=0,dy=0;
 if(vertical){dx=align(lo,hi,sx,mirrorVertical?"Right":"Left","Left","Right");dy=0;}
 else {dx=align(lo,hi,sx,"Center","Left","Right");dy=shift(top,bottom,sy);}
 lastDx=dx;lastDy=dy;apply(dx,dy);
}
static void __cdecl tick(const PluginContext* c,void*) noexcept {try{static ULONGLONG last=0;auto now=GetTickCount64();if(now-last>=100){last=now;static ULONGLONG lastTrace=0;trace=now-lastTrace>=3000;if(trace){lastTrace=now;debug("UI tick");}handles.clear();panel=0;root=0;{auto r=w->findPanel(c,"HUDPanel",&panel);if(trace)debug(("HUDPanel result="+std::to_string(unsigned(r))).c_str());}if(!root&&panel){auto r=w->findWidget(c,panel,"CustomKillsRoot",&root);if(r!=Widgets::Result::Success)r=w->findWidget(c,panel,"LoHPrestigeRoot",&root);if(trace)debug(("HUD root result="+std::to_string(unsigned(r))).c_str());}panelTrace(c);if(root){static Snapshot previous;static PlayerHandle previousPlayer{};Snapshot s;PlayerHandle player{};auto pr=inv->getLocalPlayer(c,&player);if(trace)debug(("Player result="+std::to_string(unsigned(pr))).c_str());if(pr==Inventory::Result::Success){probeDifficulty(c);if(player!=previousPlayer){previous={};previousPlayer=player;}Inventory::ItemFilter f{Inventory::ItemFilterSize,0,Items::ContainerBit(Items::ItemContainer::Inventory),0};auto ir=inv->forEachInventoryItem(c,player,&f,visit,&s);ItemHandle cursor{};auto cr=inv->getCursorItem(c,player,&cursor);
 if(cr==Inventory::Result::Success){Items::ItemInfo ci{};ci.structSize=Items::ItemInfoSize;if(items->getItemInfo(c,cursor,&ci)==Items::Result::Success)visit(c,&ci,&s);if(s.tier<0 && previous.tier>=0)s=previous;}
 else if(cr!=Inventory::Result::NotFound && ir!=Inventory::Result::Success && s.tier<0)s=previous;
 previous=s;
 if(trace)debug(("Inventory result="+std::to_string(unsigned(ir))+" tier="+std::to_string(s.tier+1)+" kills="+std::to_string(s.kills)).c_str());}else{previous={};previousPlayer={};}readBindings(c);bool active=enabled&&s.tier>=0&&!skillSelect(c)&&(alwaysVisible||!( (hideLeft&&(layoutProbe(c)||panelListOpen(c,leftPanels))) || (hideRight&&panelListOpen(c,rightPanels)) ));w->setWidgetVisible(c,root,active);if(active){auto& t=tiers.at(s.tier);int layoutWidth=vertical?vwidth:width; Widgets::Rect rr=vertical?Widgets::Rect{vx+30,vy+60-80*verticalScale/100,std::max(vwidth,(height+245)*vwidth/280)*verticalScale/100,(vlength+370)*verticalScale/100}:Widgets::Rect{x,y-105,width,103+height+ (showMarks&&showValues?30:0)+60};mirrorWidth=rr.width;hudRects.clear();w->setWidgetRect(c,root,&rr);const char* roman[]={"I","II","III","IV","V","VI","VII","VIII","IX","X"};visible(c,"LoHTitle",false); auto suffix=std::string(vertical?" - Tier ":" - Tier ")+roman[s.tier]; int split=std::clamp(layoutWidth/2+(int(title.size())-int(suffix.size()))*8,0,layoutWidth); rect(c,"CKCName",0,0,split,42); rect(c,"CKCTier",split,0,layoutWidth-split,42); text(c,"CKCName",title,showTitle); text(c,"CKCTier",suffix,showTitle);if(vertical){rect(c,"CKCName",0,92,76,vlength-40);visible(c,"CKCName",false);visible(c,"CKCTier",false);}rect(c,"LoHKills",0,42,vertical?260:layoutWidth,42);text(c,"LoHKills",(s.kills<0?std::string("?"):std::to_string(s.kills))+" / "+std::to_string(t.target)+" "+counterLabel,true);int fill=int((width-4)*std::clamp(double(s.kills)/t.target,0.0,1.0));rect(c,"LoHBorder",0,101,width,height+4);rect(c,"LoHBackground",2,103,width-4,height);rect(c,"LoHFill",2,103,fill,height);rect(c,"LoHFull",2,103,width-4,height);if(vertical){int vf=int(vlength*std::clamp(double(s.kills)/t.target,0.0,1.0));int bx=85;rect(c,"LoHBorder",bx,90,height+4,vlength+4);rect(c,"LoHBackground",bx+2,92,height,vlength);rect(c,"LoHFill",bx+2,92+(fillUp?vlength-vf:0),height,vf);rect(c,"LoHFull",bx+2,92,height,vlength);fill=vf;}visible(c,"LoHBorder",showBar);visible(c,"LoHBackground",showBar);visible(c,"LoHFill",showBar&&fill>0&&s.kills<t.target);visible(c,"LoHFull",showBar&&s.kills>=t.target);const bool completed=showCompleted && s.tier==int(tiers.size())-1 && s.claimed>=int(t.marks.size());bool reward=false;for(int i=0;i<10;i++){bool valid=i<int(t.marks.size());int state=valid&&s.claimed>=0?(i<s.claimed?2:(s.kills>=t.marks[i]?1:0)):0;if(valid&&state==1)reward=true;visible(c,"CKCValue"+std::to_string(i),false);for(int v=0;v<3;v++){auto label="CKCNumber"+std::to_string(i)+"_"+std::to_string(v);if(valid&&showMarks&&showValues&&v==state){int center=std::clamp(int(double(t.marks[i])/t.target*(width-4))+2,6,std::max(6,width-6));int pos=center-50;if(vertical){int vp=int(double(t.marks[i])/t.target*vlength);rect(c,label,85+28+height,92+(fillUp?vlength-vp:vp)-15,100,30);}else rect(c,label,pos,103+height+2,100,30);text(c,label,std::to_string(t.marks[i]),true);}else visible(c,label,false);}for(int a=0;a<3;a++)for(int b=0;b<3;b++){char n[32];std::snprintf(n,sizeof(n),"LoHM%d_%d_%d",i,a,b);bool v=valid&&showMarks&&a==state;visible(c,n,v);if(v){int ww=12-b*4;int pos=std::clamp(int(double(t.marks[i])/t.target*(width-4))+2-ww/2,0,width-ww);if(vertical){int vp=int(double(t.marks[i])/t.target*vlength);rect(c,n,85+6+height+(2-b)*4,92+(fillUp?vlength-vp:vp)-ww/2,4,ww);}else rect(c,n,pos,84+b*4,ww,4);}}}rect(c,"LoHReward",0,vertical?(vlength+112):(103+height+4+(showMarks&&showValues?34:0)+8),layoutWidth,42);int diff=difficulty.load(); if(diff<0)diff=difficultyFallback; bool locked=t.required>0 && diff>=0 && diff<t.required; bool unknown=t.required>0 && diff<0; rect(c,"LoHRewardLocked",0,vertical?(vlength+112):(103+height+4+(showMarks&&showValues?34:0)+8),layoutWidth,42); text(c,"LoHReward",completed?completedText:"Reward(s) Available!",completed||(showReward&&reward&&!locked&&!unknown)); text(c,"LoHRewardLocked",unknown?"Reward(s) - Difficulty not detected":(t.required==1?"Reward(s) Available in Nightmare!":"Reward(s) Available in Hell!"),showReward&&reward&&(locked||unknown));if(vertical){visible(c,"LoHReward",false);visible(c,"LoHRewardLocked",false);int nameEnd=column(c,"CKCVName",title,25,92,vlength-48,showTitle);visible(c,"CKCTier",false);rect(c,"CKCVTier",-36,-72,260,40);text(c,"CKCVTier",std::string("T")+roman[s.tier],true);rect(c,"LoHKills",-36,-20,260,42);if(trace)debug(widget(c,"CKCVTier")?"Compact Test 4: vertical tier widget found":"Compact Test 4: vertical tier widget MISSING; regenerate HUD layout");column(c,"CKCVReward",completed?completedText:"Reward(s) Available!",std::max(210,85+height+132),92,vlength,completed||(showReward&&reward&&!locked&&!unknown));column(c,"CKCVLocked",unknown?"Reward(s) - Difficulty not detected":(t.required==1?"Reward(s) Available in Nightmare!":"Reward(s) Available in Hell!"),std::max(210,85+height+132),92,vlength,showReward&&reward&&(locked||unknown));}else{visible(c,"CKCVTier",false);column(c,"CKCVName","",0,0,0,false);column(c,"CKCVReward","",0,0,0,false);column(c,"CKCVLocked","",0,0,0,false);}keepHudOnScreen(c,rr);}}}}catch(const std::exception& e){debug(e.what());}catch(...){debug("UI tick exception");}auto qr=threads->runOnUiThread(c,tick,nullptr);if(qr!=Threads::Result::Success)debug(("UI requeue failed="+std::to_string(unsigned(qr))).c_str());}
static bool queued=false;
static void __cdecl session(const PluginContext*,const Lifecycle::GameplayEvent* e,void*) noexcept {if(e && e->structSize>=Lifecycle::GameplayEventSize && (e->kind==Lifecycle::GameplayEventKind::GameLeft || e->kind==Lifecycle::GameplayEventKind::GameJoined)) difficulty.store(-1);}
static void __cdecl timed(const PluginContext*,Combat::TimedStateEvent* e,void*) noexcept {if(Combat::HasTimedStateEventField(e,Combat::TimedStateEventRootOwnerFieldEnd)&&e->difficulty<=2) difficulty.store(int(e->difficulty));}
static void __cdecl quest(const PluginContext*,const Lifecycle::GameplayEvent* e,void*) noexcept {if(e && e->structSize>=Lifecycle::GameplayEventSize && e->difficulty<=2) difficulty.store(int(e->difficulty));}

static void __cdecl ready(const PluginContext* c,const Lifecycle::GameplayEvent*,void*) noexcept {if(queued)return;auto r=threads->runOnUiThread(c,tick,nullptr);queued=r==Threads::Result::Success;debug(queued?"UI queue started":"UI queue failed after player ready");}
D2RL_PLUGIN_EXPORT auto D2RLoaderGetPluginInfo() noexcept -> const PluginInfo* {return &info;}
D2RL_PLUGIN_EXPORT auto D2RLoaderLoadPlugin(const PluginContext* c) noexcept -> bool {try{if(!c)return false;HMODULE m{};wchar_t path[32768]{};if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,reinterpret_cast<LPCWSTR>(&info),&m))return false;if(!GetModuleFileNameW(m,path,32768))return false;ini=path;ini.resize(ini.find_last_of(L"\\/")+1);ini+=L"CKC-Generator.ini";debug("CKC v1.0 initialization started");int count=number(L"Progress",L"TierCount",0);if(count<1||count>10){debug("CKC: missing or invalid TierCount in CKC-Generator.ini");return false;}for(int i=1;i<=count;i++){auto k=L"Tier"+std::to_wstring(i);Tier t{number(L"Progress",k+L"Target",0),(flag(L"Progress",L"EnableDifficultyRestrictions")?std::clamp(number(L"Progress",k+L"Difficulty",0),0,2):0),nums(read(L"Progress",k+L"Milestones"))};if(t.target<=0||t.marks.empty()||t.marks.size()>10||t.marks.back()!=t.target){debug(("CKC: invalid milestones for tier "+std::to_string(i)).c_str());return false;}tiers.push_back(t);auto rows=nums(read(L"HUDRows",k));if(rows.size()%2||rows.empty()){debug(("CKC: missing HUDRows for tier "+std::to_string(i)+"; copy prepared INI beside DLL").c_str());return false;}for(size_t j=0;j<rows.size();j+=2)variants[rows[j]]={i-1,rows[j+1]};}charmCode=read(L"General",L"ItemCode",L"cm2");if(charmCode!="cm1"&&charmCode!="cm2"&&charmCode!="cm3")charmCode="cm2";rowOffset=number(L"General",L"UniqueRowOffset",3);title=read(L"Charm",L"CharmName",L"Sigil of Ascension");prefix=read(L"General",L"TooltipPrefix",L"Kills:");x=975;y=-50;horizontalPosition=read(L"Display",L"HorizontalPosition",L"Center");verticalPosition=read(L"Display",L"VerticalPosition",L"Center");mirrorVertical=false;width=950;height=15;vertical=read(L"Display",L"Orientation",L"Horizontal")=="Vertical";fillUp=true;vx=-470;vy=-1250;vlength=1000;vwidth=350;verticalContentWidth=vwidth;compactVertical=vertical;verticalScale=80;showPending=read(L"Display",L"ShowDifficultyPending",L"false")=="true";difficultyFallback=std::clamp(number(L"Display",L"DifficultyFallback",-1),-1,2);probePanels=read(L"Display",L"LayoutProbePanels");cubeFallback=flag(L"Display",L"CubeInventoryFallback");{ auto av=read(L"General",L"AlwaysVisible",L"false"); alwaysVisible=(av=="true"||av=="True"||av=="1"); }hideLeft=flag(L"Display",L"HideOnLeftPanel");hideRight=flag(L"Display",L"HideOnRightPanel");leftPanels=read(L"Display",L"LeftPanels",L"CharacterPanel,CharacterStatsPanel,QuestLogPanel,QuestPanel,WaypointPanel,StashPanel,VendorPanel,TradePanel,MercenaryPanel,HirelingPanel,CubePanel,HoradricCubePanel");rightPanels=read(L"Display",L"RightPanels",L"InventoryPanel,SkillTreePanel,TradePanel");leftPanels+=",WaypointPanelHD,WaypointsPanelHD,WaypointMenu,WaypointMenuPanel,WaypointMenuPanelHD,WaypointSelectionPanel,HoradricCubeDialog,CubeDialog,CharacterPanel,CharacterStatsPanel,Character,QuestLogPanel,QuestPanel,QuestLog,WaypointPanel,Waypoint,WaypointsPanel,StashPanel,Stash,SharedStashPanel,VendorPanel,Vendor,TradePanel,Trade,MercenaryPanel,Mercenary,HirelingPanel,HirelingInventoryPanel,HirelingInventory,Hireling,CubePanel,HoradricCubePanel,HoradricCube,Cube,NPCTradePanel,ShopPanel,HoradricCubePanelHD,CubePanelHD,HoradricCubeInventoryPanel,CubeInventoryPanel,HoradricCubeInventory,CubeInventory,InventoryCubePanel,HoradricCubeInventoryPanelHD,HoradricCubeInventoryHD,CubeInventoryHD,CubeInventoryPanelHD,HoradricCubeHD,CubeHD,HoradricCubePanel,PlayerCubePanel,PlayerCubeInventory,PlayerCubeInventoryPanel";rightPanels+=",InventoryPanel,Inventory,PlayerInventoryPanel,PlayerInventory,SkillTreePanel,SkillTree,SkillsPanel,TradePanel,Trade";leftPanels+=",StashPanelHD,StashInventoryPanel,SharedStashPanelHD,WaypointSelectionPanelHD";rightPanels+=",InventoryPanelHD,PlayerInventoryPanelHD,InventoryMenu,InventoryMenuPanel,SkillTreePanelHD";if(hideLeft||hideRight)discoverPanels(c);traceDeaths=read(L"General",L"TraceMonsterDeaths",L"false")=="true";auto hot=read(L"Display",L"ToggleHotkey",L"Y");key=(hot=="None"||hot=="none"||hot=="0")?0:(hot.empty()?'Y':(hot[0]>='a'&&hot[0]<='z'?hot[0]-32:hot[0]));enabled=flag(L"Display",L"VisibleOnStartup");showTitle=true;showBar=true;showMarks=true;showReward=true;showCompleted=true;completedText="COMPLETED";counterLabel="Kills";showValues=true;autoOffset=false;hideSelect=true;skillOffset=number(L"Display",L"SkillBarOffset",120);skillBaseY=number(L"Display",L"SkillBarBaseY",80);skillWidget=read(L"Display",L"SkillBarWidget",L"SkillBindTemplate");secondWidget=read(L"Display",L"SkillBarSecondRowWidget");titleColor=read(L"Colors",L"HUDTitleColor",L"LightBlue");tierColor=read(L"Colors",L"HUDTierColor",L"Orange");if(c->QueryService(&inv)!=ServiceQueryResult::Success||!HasInventoryServiceField(inv,InventoryServiceRequiredSize)){debug("CKC: InventoryService unavailable");return false;}if(c->QueryService(&items)!=ServiceQueryResult::Success||!HasItemServiceField(items,ItemServiceTooltipFieldEnd)){debug("CKC: ItemService unavailable");return false;}if(c->QueryService(&w)!=ServiceQueryResult::Success||!HasWidgetServiceField(w,WidgetServiceSetWidgetRectFieldEnd)){debug("CKC: WidgetService unavailable");return false;}if(c->QueryService(&threads)!=ServiceQueryResult::Success||!HasThreadServiceField(threads,ThreadServiceRequiredSize)){debug("CKC: ThreadService unavailable");return false;}const LifecycleService* life=nullptr;if(c->QueryService(&life)!=ServiceQueryResult::Success||!life){debug("LifecycleService unavailable");return false;}Lifecycle::GameplayEventListener listener{Lifecycle::GameplayEventListenerSize,0,Lifecycle::GameplayEventKind::LocalPlayerReady,0,ready,nullptr};Lifecycle::ListenerHandle handle{};auto result=life->registerGameplayEventListener(c,&listener,&handle);if(result!=Lifecycle::Result::Success){debug(("Lifecycle registration result "+std::to_string(static_cast<unsigned>(result))).c_str());return false;}if(HasLifecycleServiceField(life,static_cast<uint32_t>(offsetof(LifecycleService,registerMonsterDeathListener)+sizeof(Lifecycle::RegisterMonsterDeathListenerFn)))&&life->registerMonsterDeathListener){Lifecycle::MonsterDeathListener dl{Lifecycle::MonsterDeathListenerSize,0,death,nullptr};Lifecycle::ListenerHandle dh{};auto dr=life->registerMonsterDeathListener(c,&dl,&dh);debug(("Difficulty listener result="+std::to_string(unsigned(dr))).c_str());}for(auto kind:{Lifecycle::GameplayEventKind::GameLeft,Lifecycle::GameplayEventKind::GameJoined,Lifecycle::GameplayEventKind::QuestCompleted}){Lifecycle::GameplayEventListener extra{Lifecycle::GameplayEventListenerSize,0,kind,0,kind==Lifecycle::GameplayEventKind::QuestCompleted?quest:session,nullptr};Lifecycle::ListenerHandle eh{};auto er=life->registerGameplayEventListener(c,&extra,&eh);debug(("Extra gameplay listener result="+std::to_string(unsigned(er))).c_str());}const CombatService* combat=nullptr;if(c->QueryService(&combat)==ServiceQueryResult::Success&&HasCombatServiceField(combat,static_cast<uint32_t>(offsetof(CombatService,registerTimedStateListener)+sizeof(Combat::RegisterTimedStateListenerFn)))){Combat::TimedStateListener tl{Combat::TimedStateListenerSize,0,0,Combat::AnyState,timed,nullptr};Combat::ListenerHandle th{};auto tr=combat->registerTimedStateListener(c,&tl,&th);debug(("Timed state difficulty listener result="+std::to_string(unsigned(tr))).c_str());}const InputService* input=nullptr;
 if(c->QueryService(&input)==ServiceQueryResult::Success && HasInputServiceField(input,InputServiceRequiredSize)){
 auto k=static_cast<Input::Key>(key);Input::ActionRegistration ar{Input::ActionRegistrationSize,0,"toggle-hud","Toggle Custom Kill HUD","Custom Kill Counter",{k,Input::Modifier::None},{Input::Key::None,Input::Modifier::None},toggle,nullptr};Input::ActionHandle ah{};auto r=input->registerAction(c,&ar,&ah);debug(("CKC controls registration="+std::to_string(unsigned(r))).c_str());
 }else debug("CKC InputService unavailable; HUD toggle disabled");
 for(const auto& [id,v]:variants)debug(("Mapping row="+std::to_string(id)+" tier="+std::to_string(v.tier+1)+" claimed="+std::to_string(v.claimed)).c_str());debug("CKC: initialization successful");return true;}catch(const std::exception& e){if(c)debug(e.what());return false;}catch(...){if(c)debug("CKC: unknown initialization exception");return false;}}
D2RL_PLUGIN_EXPORT void D2RLoaderUnloadPlugin() noexcept {}
