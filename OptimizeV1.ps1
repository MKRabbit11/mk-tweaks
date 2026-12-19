param([switch]$Tray)
trap { Write-Host ('ERROR: ' + $_) -ForegroundColor Red; Write-Host $_.InvocationInfo.PositionMessage; if(-not $Tray -and -not $env:OPTIMIZEV1_HIDDEN){ Read-Host 'Press Enter to close' }; exit 1 }
Add-Type -AssemblyName System.Windows.Forms
# System.Drawing has to be asked for by name. It used to arrive only as a side effect of building
# the first Form, which left every [Drawing.*] call before that point throwing - the DPI probe
# silently fell back to 1.0 scaling, and the app icon silently fell back to the generic one.
Add-Type -AssemblyName System.Drawing
$pr = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if(-not $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
  Start-Process powershell -Verb RunAs -ArgumentList ("-NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`"" + $(if($Tray){' -Tray'}))
  Write-Host 'Asking for administrator permission. Click Yes on the Windows prompt (check your taskbar if you do not see it).'
  Start-Sleep 4
  exit
}
$script:AppVersion = '19.42'
# Only one copy at a time. A second launch asks the first one (maybe hidden in the tray) to show its window, then quits.
$script:isFirst=$false
$script:mutex = New-Object Threading.Mutex($true,'Global\PCTweakerSingleInstance',[ref]$script:isFirst)
$script:showEv = New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::AutoReset,'Global\PCTweakerShowWindow')
if(-not $script:isFirst){ [void]$script:showEv.Set(); exit }
$bk = "$env:APPDATA\PCTweaker-backup.csv"
$D = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'

# Find active network adapters (for the Nagle tweak)
$nicItems=@()
$IFS='HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
Get-ChildItem $IFS -ErrorAction SilentlyContinue | ForEach-Object {
  $q = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  if($q.DhcpIPAddress -or ($q.IPAddress -and $q.IPAddress[0] -ne '0.0.0.0')){
    $np = "$IFS\$($_.PSChildName)"
    $nicItems += ,@($np,'TcpAckFrequency',1,'DWord')
    $nicItems += ,@($np,'TCPNoDelay',1,'DWord')
  }
}

$T = @(
 @{r='now'; n='High Performance power plan'; d='Switches Windows to the High Performance power plan so the CPU does not slow itself down between bursts of work. Uses a bit more power.'; power=$true},
 @{r='refresh'; n='Disable window animations and menu delay'; d='Turns off window open and close animations and removes the delay before menus appear, so Windows feels snappier.'; i=@(
   @("$D\Explorer\VisualEffects",'VisualFXSetting',2,'DWord'),
   @('HKCU:\Control Panel\Desktop','MenuShowDelay','0','String'))},
 @{r='refresh'; n='Disable transparency effects'; d='Turns off see-through window effects. A little less GPU work, and the desktop looks plainer.'; i=@(@("$D\Themes\Personalize",'EnableTransparency',0,'DWord'))},
 @{r='now'; n='Enable Game Mode'; d='Tells Windows to give your game priority and hold back background tasks while you play.'; i=@(@('HKCU:\Software\Microsoft\GameBar','AutoGameModeEnabled',1,'DWord'))},
 @{r='now'; n='Disable Game DVR background recording'; d='Stops Windows from recording game video in the background, which can cost a little FPS.'; i=@(@('HKCU:\System\GameConfigStore','GameDVR_Enabled',0,'DWord'))},
 @{r='restart'; n='Remove startup app delay'; d='Removes the built-in wait before your startup apps launch after you sign in.'; i=@(@("$D\Explorer\Serialize",'StartupDelayInMSec',0,'DWord'))},
 @{r='now'; n='Disable background apps'; d='Stops Store apps from running in the background when you are not using them.'; w='Store apps stop working in the background. Controller apps (such as GameSir Nexus, Xbox Accessories) and other Store apps can lose their connection or settings. Skip this if you use a controller app.'; off=$true; i=@(@("$D\BackgroundAccessApplications",'GlobalUserDisabled',1,'DWord'))},
 @{r='refresh'; n='Disable Start menu web search (Bing)'; d='Stops the Start menu from sending what you type to Bing, so searching stays local and quick.'; i=@(@("$D\Search",'BingSearchEnabled',0,'DWord'))},
 @{r='now'; n='Disable tips, suggestions and ads in Windows'; d='Turns off Windows tips, suggested apps and ads in Start and in notifications.'; i=@(
   @("$D\ContentDeliveryManager",'SubscribedContent-338389Enabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SubscribedContent-338388Enabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SystemPaneSuggestionsEnabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SoftLandingEnabled',0,'DWord'),
   @("$D\AdvertisingInfo",'Enabled',0,'DWord'))},
 @{r='now'; n='Faster shutdown (2s app kill timeout)'; d='Gives apps only 2 seconds to close at shutdown, so shutting down is quicker. A frozen app loses unsaved work sooner.'; i=@(
   @('HKCU:\Control Panel\Desktop','WaitToKillAppTimeout','2000','String'),
   @('HKCU:\Control Panel\Desktop','HungAppTimeout','2000','String'))},
 @{r='now'; n='Force-close apps at shutdown without asking'; d='Closes apps automatically at shutdown instead of showing the "this app is preventing shutdown" screen.'; w='Apps with unsaved work are closed with no chance to save. Off by default for that reason. Undo fixes it.'; off=$true; i=@(@('HKCU:\Control Panel\Desktop','AutoEndTasks','1','String'))},
 @{r='refresh'; n='Disable mouse acceleration (better aim)'; d='Turns off Enhance pointer precision, so the pointer moves the same distance for the same hand movement. Better for aiming.'; i=@(
   @('HKCU:\Control Panel\Mouse','MouseSpeed','0','String'),
   @('HKCU:\Control Panel\Mouse','MouseThreshold1','0','String'),
   @('HKCU:\Control Panel\Mouse','MouseThreshold2','0','String'))},
 @{r='refresh'; n='INPUT: Mouse pointer speed 1:1 (middle notch, 6 of 11)'; d='Sets the Windows pointer speed to the middle notch (6 of 11), which is 1:1 with no scaling.'; w='Changes how fast your mouse pointer moves, so it may feel different at first. If you do not like it, click Undo. If it does not change right away, sign out and back in.'; off=$true; i=@(@('HKCU:\Control Panel\Mouse','MouseSensitivity','10','String'))},
 @{r='now'; n='GAMING: Ultimate Performance plan (little proven benefit)'; d='Adds and switches to the Ultimate Performance power plan. Little proven benefit, and some PCs do not have it.'; w='Runs the CPU hotter and uses more power for very little gain. Undo switches the plan back.'; off=$true; ultimate=$true},
 @{r='restart'; n='GAMING: Hardware GPU scheduling (restart needed)'; d='Lets the graphics card manage its own memory scheduling. Works with newer features like frame generation. Needs a restart.'; w='On some older graphics drivers this causes stutter or crashes. If your games get worse, click Undo and restart.'; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers','HwSchMode',2,'DWord'))},
 @{r='restart'; n='GAMING: Higher CPU/GPU priority (little proven benefit)'; d='Raises the CPU and GPU priority of games. Little proven benefit.'; w='Little proven benefit. Can make the PC less smooth when other things are running. Undo fixes it.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games','GPU Priority',8,'DWord'),
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games','Priority',6,'DWord'),
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games','Scheduling Category','High','String'),
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games','SFIO Priority','High','String'))},
 @{r='restart'; n='GAMING: System response / network throttle (little proven benefit)'; d='Changes a Windows multimedia scheduling setting. Little proven benefit.'; w='Little proven benefit. Can make downloads or background tasks behave oddly. Undo fixes it.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile','SystemResponsiveness',0,'DWord'),
   @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile','NetworkThrottlingIndex',-1,'DWord'))},
 @{r='now'; n='GAMING: Disable fullscreen optimizations (can hurt DX12 games)'; d='Turns off a Windows layer around fullscreen games. It can make DirectX 12 games stutter more, so most players should leave it off.'; w='Fortnite uses DirectX 12, so this can make it stutter MORE. Leave unchecked for Fortnite. Undo fixes it.'; off=$true; i=@(
   @('HKCU:\System\GameConfigStore','GameDVR_FSEBehaviorMode',2,'DWord'),
   @('HKCU:\System\GameConfigStore','GameDVR_HonorUserFSEBehaviorMode',1,'DWord'),
   @('HKCU:\System\GameConfigStore','GameDVR_DXGIHonorFSEWindowsCompatible',1,'DWord'),
   @('HKCU:\System\GameConfigStore','GameDVR_FSEBehavior',2,'DWord'))},
 @{r='now'; n='GAMING: Disable Game Bar capture'; d='Turns off Game Bar video and screenshot capture.'; i=@("$D\GameDVR",'AppCaptureEnabled',0,'DWord'),@("$D\GameDVR",'HistoricalCaptureEnabled',0,'DWord')},
 @{r='refresh'; n='GAMING: Stop Sticky Keys popups'; d='Stops the Sticky Keys, Filter Keys and Toggle Keys popups that appear when you tap Shift or other keys many times in a game.'; i=@(
   @('HKCU:\Control Panel\Accessibility\StickyKeys','Flags','506','String'),
   @('HKCU:\Control Panel\Accessibility\Keyboard Response','Flags','122','String'),
   @('HKCU:\Control Panel\Accessibility\ToggleKeys','Flags','58','String'))},
 @{r='refresh'; n='POTATO: Windows low-graphics mode'; d='Turns off a few extra Windows visual effects: window dragging effect, taskbar animation, shadows and Aero Peek.'; i=@(
   @('HKCU:\Control Panel\Desktop','DragFullWindows','0','String'),
   @("$D\Explorer\Advanced",'TaskbarAnimations',0,'DWord'),
   @("$D\Explorer\Advanced",'ListviewShadow',0,'DWord'),
   @("$D\Explorer\Advanced",'ListviewAlphaSelect',0,'DWord'),
   @('HKCU:\Software\Microsoft\Windows\DWM','EnableAeroPeek',0,'DWord'))},
 @{r='now'; n='Disable toast popups (no notifications over games)'; d='Turns off pop-up notifications so they do not appear over your game.'; i=@(@("$D\PushNotifications",'ToastEnabled',0,'DWord'))},
 @{r='refresh'; n='Faster keyboard response'; d='Sets the shortest keyboard repeat delay and the fastest repeat rate.'; i=@(
   @('HKCU:\Control Panel\Keyboard','KeyboardDelay','0','String'),
   @('HKCU:\Control Panel\Keyboard','KeyboardSpeed','31','String'))},
 @{r='restart'; n='Disable power throttling (keeps games at full speed)'; d='Stops Windows from slowing down apps it thinks are in the background. Keeps games at full speed. Uses more power on laptops.'; w='Uses more power and runs hotter. On a desktop this is fine, on a laptop the battery drains faster.'; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling','PowerThrottlingOff',1,'DWord'))},
 @{r='restart'; n='GAMING: Turn off Memory integrity / VBS (more FPS, lowers security)'; d='Turns off Windows Memory integrity and virtualization-based security (core isolation). This can give a few percent more FPS in some games, mostly in CPU-heavy ones.'; w='Lowers Windows security: it becomes easier for a malicious driver to load. Only use it on a PC you keep clean, with Defender on. Needs a restart. Undo turns it back on. If UEFI or a policy locks it, nothing changes.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity','Enabled',0,'DWord'),@('HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard','EnableVirtualizationBasedSecurity',0,'DWord'))},
 @{r='now'; n='NETWORK: Ethernet power saving off (fewer ping spikes)'; d='Turns off the energy-saving options on your wired network card (Energy-Efficient Ethernet, Green Ethernet, Power Saving Mode). These can cause short lag spikes or link drops.'; w='Your network connection drops for a few seconds while this applies. Uses a little more power. Undo restores each setting.'; off=$true; eee=$true},
 @{r='now'; n='INPUT: USB and HID devices never power down (per device)'; d='Turns off "allow the computer to turn off this device to save power" for every USB hub and USB or HID input device (mouse, keyboard, controller). A device that dozes off and wakes up can add a delayed first input.'; w='Uses a little more power. Your devices may flicker for a second while this applies. Undo puts each device back to what it was.'; off=$true; usbpwr=$true},
 @{r='now'; n='NETWORK: Ethernet low-latency options (little proven benefit)'; d='Turns off Interrupt Moderation and Large Send Offload on your wired network card. These batch packets to save CPU time, and turning them off can trim a little delay.'; w='Your network connection drops for a few seconds while this applies. Uses slightly more CPU while downloading. Gain is small and varies by card. Undo restores each setting.'; off=$true; ethlat=$true},
 @{r='restart'; n='GAMING: Let games use a faster Windows timer (little proven benefit)'; d='Lets programs ask for a faster Windows timer for the whole system. A few games respond slightly better.'; w='Little proven benefit on its own. Can use a bit more power. Needs a restart. Undo removes it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel','GlobalTimerResolutionRequests',1,'DWord'))},
 @{r='now'; n='GAMING: Favor the game you are in (CPU scheduling) (little proven benefit)'; d='Tells Windows to give the program in front (your game) longer, steadier slices of CPU time over background programs. This is the Windows setting behind Adjust for best performance of Programs.'; w='Little proven benefit on a fast CPU like yours. Background programs get a little less CPU while a game is in front. Undo restores what you had.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl','Win32PrioritySeparation',38,'DWord'))},
 @{r='restart'; n='GAMING: Turn off Multiplane Overlay (only if you see stutter or flicker) (little proven benefit)'; d='Turns off a Windows display feature (MPO) that causes stutter or flicker for some NVIDIA setups. It does nothing for most people.'; w='Only useful if you see stutter or flickering when switching windows or in games. Little proven benefit otherwise. Needs a restart. Undo removes it.'; off=$true; i=@(@('HKLM:\SOFTWARE\Microsoft\Windows\Dwm','OverlayTestMode',5,'DWord'))},
 @{r='now'; n='Disable Fast Startup (cleaner boots)'; d='Turns off Fast Startup so Shut down really powers off and the PC boots clean. Helps with odd problems after shutdown.'; w='Boots can be a little slower. Only turn this on if you have odd problems after shutting down. Undo restores it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power','HiberbootEnabled',0,'DWord'))},
 @{r='restart'; n='Stop update sharing with other PCs'; d='Stops your PC from sending Windows updates to other PCs on the internet, which saves bandwidth.'; i=@(@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config','DODownloadMode',0,'DWord'))},
 @{r='now'; n='Turn off Windows automatic maintenance (all the time)'; d='Turns off Windows automatic maintenance completely: background cleanup, disk optimization and scheduled scans. It does not only pause during games.'; w='This is permanent until you click Undo, not just while you play. Windows will not tidy itself up. Run the Maintenance tab now and then. Off by default.'; off=$true; i=@(@('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance','MaintenanceDisabled',1,'DWord'))},
 @{r='now'; n='Disable Windows error reporting'; d='Stops Windows from sending crash reports to Microsoft.'; w='Windows will stop sending crash reports. Harmless, but it makes troubleshooting crashes harder. Off by default.'; off=$true; i=@(@('HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting','Disabled',1,'DWord'))},
 @{r='restart'; n='Disable OneDrive sync (off by default)'; d='Turns off OneDrive file syncing. Do not use this if you rely on OneDrive as a backup.'; w='Stops OneDrive syncing and backing up your files. Do NOT use it if you rely on OneDrive backup.'; off=$true; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive','DisableFileSyncNGSC',1,'DWord'))},
 @{r='restart'; n='INPUT: USB devices never sleep (controllers, mouse, keyboard)'; d='Stops Windows from putting USB devices such as your mouse, keyboard and controller to sleep.'; w='Uses a little more power. Mostly matters on laptops.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Services\USB','DisableSelectiveSuspend',1,'DWord'))},
 @{r='now'; n='INPUT: Xbox button no longer opens Game Bar'; d='Stops the Xbox button on a controller from opening Game Bar.'; w='Changes how the Xbox button on controllers works with Windows. Skip it if you use a controller app such as GameSir Nexus.'; off=$true; i=@(@('HKCU:\Software\Microsoft\GameBar','UseNexusForGameBarEnabled',0,'DWord'))},
 @{r='refresh'; n='CLEANUP: Stop Aero Shake (shaking a window no longer minimizes the others)'; d='Turns off the Windows feature where grabbing a window and shaking it minimizes every other window. Handy if you drag windows around a lot while gaming.'; off=$true; i=@(@("$D\Explorer\Advanced",'DisallowShaking',1,'DWord'))},
 @{r='now'; n='CLEANUP: Stop apps reopening after you sign in'; d='Stops Windows from reopening the apps that were open before a restart, so your PC starts clean and quiet.'; off=$true; i=@(@('HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon','RestartApps',0,'DWord'))},
 @{r='restart'; n='PROCESSES: Group Windows services into fewer processes (restart needed)'; d='On a PC with plenty of memory, Windows splits each service into its own svchost process. This groups them again, which cuts the process and handle count a lot after a restart. It does not change FPS or ping.'; w='If one grouped service crashes it can take its neighbours down with it. Needs a restart. Undo puts the default back. Off by default.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control','SvcHostSplitThresholdInKB',67108864,'DWord'))},
 @{r='refresh'; n='CLEANUP: Turn off the Widgets board'; d='Turns off the news and weather Widgets board and its background fetching.'; off=$true; i=@(@("$D\Explorer\Advanced",'TaskbarDa',0,'DWord'))},
 @{r='refresh'; n='SPEED: Folders open faster (stop folder type guessing)'; d='Stops Explorer from checking every file to pick a folder layout, so big folders open faster.'; off=$true; i=@(@('HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell','FolderType','NotSpecified','String'))},
 @{r='refresh'; n='SPEED: Stop Windows searching for moved shortcut targets'; d='Stops Windows hunting for a shortcut target that moved, which can freeze Explorer for a moment.'; off=$true; i=@(@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer','NoResolveSearch',1,'DWord'))},
 @{r='refresh'; n='PROCESSES: Open folder windows in separate processes (one hung window will not take Explorer down)'; d='Each folder window runs on its own, so a hung one does not freeze the desktop. Adds a few processes.'; w='Uses a little more memory and adds a few processes. Undo removes it.'; off=$true; i=@(@("$D\Explorer\Advanced",'SeparateProcess',1,'DWord'))},
 @{r='restart'; n='DISK: Skip last-access timestamps (fewer disk writes)'; d='Stops Windows from writing a time stamp every time a file is read. Fewer small writes.'; w='Programs that rely on "last accessed" times will not see them. Needs a restart. Undo restores it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem','NtfsDisableLastAccessUpdate',-2147483647,'DWord'))},
 @{r='restart'; n='DISK: Stop creating old-style 8.3 short file names'; d='Skips the old DOS-style short names Windows makes for every new file.'; w='Very old programs that need short names can break. Needs a restart. Undo restores it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem','NtfsDisable8dot3NameCreation',1,'DWord'))},
 @{r='restart'; n='MEMORY: Keep the Windows kernel in RAM (needs plenty of memory)'; d='Stops Windows from paging its own core code out to disk. Fine on a PC with lots of RAM like yours.'; w='Do not use on a PC with little memory. Needs a restart. Undo restores it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management','DisablePagingExecutive',1,'DWord'))},
 @{r='restart'; n='GAMING: Spread Windows timers across CPU cores (little proven benefit)'; d='Lets timer work run on several cores instead of one.'; w='Little proven benefit. Needs a restart. Undo removes it.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel','DistributeTimers',1,'DWord'))},
 @{r='now'; n='PRIVACY: Stop Windows pushing suggested apps and consumer content'; d='Turns off Windows cloud-delivered suggested apps and promotions.'; off=$true; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent','DisableWindowsConsumerFeatures',1,'DWord'))},
 @{r='now'; n='GAMING: Turn off Game DVR by policy'; d='Turns off Windows game recording and capture for every user, on top of the per-user setting.'; off=$true; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR','AllowGameDVR',0,'DWord'))},
 @{r='restart'; n='INPUT: Smaller mouse and keyboard input queues (little proven benefit)'; d='Shrinks the queue Windows keeps for mouse and keyboard events so each one is handled sooner.'; w='Little proven benefit. If the mouse or keyboard feels off, click Undo and restart. Needs a restart.'; off=$true; i=@(@('HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters','MouseDataQueueSize',20,'DWord'),@('HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters','KeyboardDataQueueSize',20,'DWord'))},
 @{r='now'; n='INPUT: Lower latency for windowed/borderless games'; d='Lets Windows use a faster way of showing frames for windowed and borderless games, which can lower latency.'; i=@(@('HKCU:\Software\Microsoft\DirectX\UserGpuPreferences','DirectXUserGlobalSettings','SwapEffectUpgradeEnable=1;','String'))},
 @{r='refresh'; n='CLEANUP: Turn off Widgets and news'; d='Turns off the Widgets and news panel.'; off=$true; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Dsh','AllowNewsAndInterests',0,'DWord'))},
 @{r='refresh'; n='CLEANUP: Turn off Copilot'; d='Turns off Windows Copilot and its taskbar button.'; off=$true; i=@(
   @('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1,'DWord'),
   @("$D\Explorer\Advanced",'ShowCopilotButton',0,'DWord'))},
 @{r='refresh'; n='CLEANUP: Turn off Windows Spotlight and Start suggestions'; d='Turns off Windows Spotlight and third-party suggestions in Start.'; off=$true; i=@(
   @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent','DisableWindowsSpotlightFeatures',1,'DWord'),
   @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent','DisableThirdPartySuggestions',1,'DWord'))},
 @{r='now'; n='CLEANUP: Stop Start menu tracking recent items'; d='Stops Start from tracking recently opened programs and documents.'; off=$true; i=@(
   @("$D\Explorer\Advanced",'Start_TrackProgs',0,'DWord'),
   @("$D\Explorer\Advanced",'Start_TrackDocs',0,'DWord'))},
 @{r='restart'; n='CLEANUP: Turn off activity history'; d='Turns off Windows activity history (Timeline).'; w='Timeline and cross-device history stop working. Harmless otherwise.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System','EnableActivityFeed',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System','PublishUserActivities',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System','UploadUserActivities',0,'DWord'))},
 @{r='now'; n='CLEANUP: Stop Edge running in background (Edge will say "managed")'; d='Stops Edge from starting in the background when you sign in. Edge will say it is managed by your organization.'; w='Edge will show a message saying it is managed by your organization. Harmless, Undo removes it.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Policies\Microsoft\Edge','StartupBoostEnabled',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Edge','BackgroundModeEnabled',0,'DWord'))},
 @{r='now'; n='SAFETY: No surprise restarts after updates while logged in'; d='Stops Windows from restarting by itself after an update while you are signed in.'; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU','NoAutoRebootWithLoggedOnUsers',1,'DWord'))},
 @{r='restart'; n='CONVENIENCE: Num Lock on at sign-in'; d='Makes the Num Lock key start turned on when you sign in to Windows. Takes effect the next time you sign in.'; off=$true; i=@(@('HKCU:\Control Panel\Keyboard','InitialKeyboardIndicators','2','String'))},
 @{r='now'; n='PRIVACY: Turn off the advertising ID'; d='Stops Windows from giving apps an ID to show you targeted ads. Does not change FPS; it only reduces tracking. Some apps may show less relevant ads.'; off=$true; i=@(@("$D\AdvertisingInfo",'Enabled',0,'DWord'))},
 @{r='now'; n='PRIVACY: Stop tailored experiences from diagnostic data'; d='Stops Windows from using your diagnostic data to suggest tips and ads tailored to you. Does not change FPS.'; off=$true; i=@(@("$D\Privacy",'TailoredExperiencesWithDiagnosticDataEnabled',0,'DWord'))},
 @{r='now'; n='PRIVACY: Stop inking and typing personalization'; d='Stops Windows from collecting what you type and write to personalize suggestions. Does not change FPS.'; off=$true; i=@(@('HKCU:\Software\Microsoft\InputPersonalization','RestrictImplicitTextCollection',1,'DWord'),@('HKCU:\Software\Microsoft\InputPersonalization','RestrictImplicitInkCollection',1,'DWord'))},
 @{r='now'; n='PRIVACY: Turn off online speech recognition'; d='Stops voice recognition from sending your speech to Microsoft. Cloud voice typing (Win+H) may stop working. Does not change FPS.'; w='Online voice typing and cloud speech features may stop working. Undo brings them back.'; off=$true; i=@(@('HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy','HasAccepted',0,'DWord'))},
 @{r='now'; n='PRIVACY: Do not share my language list with websites'; d='Stops websites from seeing your list of languages through Windows. Does not change FPS.'; off=$true; i=@(@('HKCU:\Control Panel\International\User Profile','HttpAcceptLanguageOptOut',1,'DWord'))},
 @{r='now'; n='PRIVACY: Stop Windows silently installing suggested apps'; d='Stops Windows from quietly adding suggested or sponsored apps to Start after you sign in or after updates.'; off=$true; i=@(
   @("$D\ContentDeliveryManager",'SilentInstalledAppsEnabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'PreInstalledAppsEnabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'OemPreInstalledAppsEnabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'PreInstalledAppsEverEnabled',0,'DWord'))},
 @{r='now'; n='PRIVACY: Turn off suggestions in Settings and after updates'; d='Turns off the "suggested" cards in the Settings app and the welcome or "finish setting up" screens that appear after updates.'; off=$true; i=@(
   @("$D\ContentDeliveryManager",'SubscribedContent-338393Enabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SubscribedContent-353694Enabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SubscribedContent-353696Enabled',0,'DWord'),
   @("$D\ContentDeliveryManager",'SubscribedContent-310093Enabled',0,'DWord'),
   @("$D\UserProfileEngagement",'ScoobeSystemSettingEnabled',0,'DWord'))},
 @{r='now'; n='PRIVACY: Stop Windows asking for feedback'; d='Stops the pop-ups that ask you to rate Windows or give feedback.'; off=$true; i=@(
   @('HKCU:\Software\Microsoft\Siuf\Rules','NumberOfSIUFInPeriod',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','DoNotShowFeedbackNotifications',1,'DWord'))},
 @{r='refresh'; n='PRIVACY: Turn off web highlights in search'; d='Removes the changing pictures and "highlights" from the search box. Search itself still works.'; off=$true; i=@(@("$D\SearchSettings",'IsDynamicSearchBoxEnabled',0,'DWord'))},
 @{r='refresh'; n='PRIVACY: Hide sync-provider ads in File Explorer'; d='Stops File Explorer from showing OneDrive and other promotional notices.'; off=$true; i=@(@("$D\Explorer\Advanced",'ShowSyncProviderNotifications',0,'DWord'))},
 @{r='refresh'; n='PRIVACY: Turn off Start menu recommendations (Windows 11)'; d='Hides the Recommended list of recent files and apps in the Windows 11 Start menu.'; off=$true; i=@(@("$D\Explorer\Advanced",'Start_IrisRecommendations',0,'DWord'))},
 @{r='restart'; n='PRIVACY: Limit diagnostic data to the minimum'; d='Sets Windows diagnostic data to the lowest level Windows Home allows ("required" data only) and limits diagnostic logs and crash dumps sent to Microsoft.'; w='Windows Home always sends the required minimum, this only lowers the optional part. Microsoft has less information to fix problems on your PC. Takes effect after a restart. Undo restores it.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','AllowTelemetry',1,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','LimitDiagnosticLogCollection',1,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection','LimitDumpCollection',1,'DWord'))},
 @{r='now'; n='PRIVACY: Stop Microsoft Edge sending usage data'; d='Turns off Edge usage statistics and personalization reporting.'; w='Edge will say it is managed by your organization. Harmless, Undo removes it.'; off=$true; i=@(
   @('HKLM:\SOFTWARE\Policies\Microsoft\Edge','MetricsReportingEnabled',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Edge','PersonalizationReportingEnabled',0,'DWord'),
   @('HKLM:\SOFTWARE\Policies\Microsoft\Edge','SendSiteInfoToImproveServices',0,'DWord'))},
 @{r='refresh'; n='CONVENIENCE: Show file extensions (.exe, .ps1, .txt)'; d='Shows file extensions like .exe and .txt, which helps you spot fake files.'; i=@(@("$D\Explorer\Advanced",'HideFileExt',0,'DWord'))},
 @{r='now'; n='POWER: Wi-Fi adapter never sleeps (uses a bit more power)'; d='Stops Windows from turning off your Wi-Fi adapter to save power. Only matters if you have Wi-Fi.'; w='Uses a little more power. Mostly matters on laptops.'; off=$true; wifi=$true},
 @{r='now'; n='POWER: PCIe link power saving off (uses a bit more power)'; d='Turns off power saving on PCIe links (graphics card, SSD) while plugged in. A little more power and heat.'; w='Uses a little more power and a little more heat. Undo restores it.'; off=$true; pcie=$true},
 @{r='now'; n='CLEANUP: Turn off hibernation (frees disk space, also turns off Fast Startup)'; d='Turns off hibernation and deletes its large file, which frees disk space. Also turns off Fast Startup.'; w='You lose Hibernate and Fast Startup until you Undo. Laptops should NOT use this.'; off=$true; hiber=$true},
 @{r='now'; n='CLEANUP: Turn off telemetry scheduled tasks'; d='Turns off five Windows scheduled tasks that collect usage and compatibility data.'; w='Safe and reversible, but big Windows updates can turn these back on.'; off=$true; tasks=$true},
 @{r='restart'; n='NETWORK: Disable Nagle (no effect on UDP games)'; d='Turns off a TCP network setting that can delay small packets. Does nothing for UDP games like Fortnite.'; w='Does nothing for Fortnite (it uses UDP). Rarely changes how other network programs behave. Undo restores it.'; off=$true; i=$nicItems},
 @{r='now'; n='Flush DNS cache (cannot be undone)'; d='Clears the saved website addresses. Harmless, but it runs once and cannot be undone.'; w='Cannot be undone, but harmless: websites just look up addresses again.'; dns=$true},
 @{r='now'; n='Empty Recycle Bin (cannot be undone)'; d='Permanently empties the Recycle Bin. Cannot be undone.'; w='PERMANENT. Anything in the Recycle Bin is gone for good.'; bin=$true},
 @{r='now'; n='Clear temp files (cannot be undone)'; d='Deletes temporary files that have not been touched for 24 hours. Cannot be undone.'; w='PERMANENT. Deletes temp files older than 24 hours. Files in use or changed recently are left alone.'; temp=$true}
)

# ---- Extra tweaks (risky ones are labelled DANGER, start OFF, and stay hidden until "Show advanced tweaks" is ticked) ----
$svcSet = @(
 @('SysMain','Turn off SysMain (Superfetch)','Stops the preloading service. Ideal on an SSD/NVMe.','Apps may open a little slower the first time on a hard drive.',0),
 @('DiagTrack','Turn off the Diagnostic Tracking service','Stops DiagTrack and the Connected User Experiences service.','Windows stops sending usage data. Some troubleshooters lose detail.',0),
 @('WerSvc','Turn off the Windows Error Reporting service','Stops the crash-report service running in the background.','Crash reports are no longer collected.',0),
 @('PcaSvc','Turn off the Program Compatibility Assistant','Stops the pop-up that detects app compatibility issues.','Old programs will not get compatibility prompts.',0),
 @('DoSvc','Turn off Delivery Optimization','Stops peer-to-peer update sharing from eating bandwidth.','Windows downloads updates only from Microsoft.',0),
 @('RemoteRegistry','Turn off Remote Registry','Closes remote access to the registry. Nothing on a home PC uses it.','None on a home PC.',0),
 @('MapsBroker','Turn off Downloaded Maps Manager','Background access to downloaded maps. Rarely used.','Offline maps stop updating.',0),
 @('lfsvc','Turn off the Geolocation service','Stops tracking device location and geofences.','Apps that ask for your location will not get it.',0),
 @('WpcMonSvc','Turn off Parental Controls','Stops the parental controls service, which runs even when unused.','Family safety rules stop working.',0),
 @('TapiSrv','Turn off Telephony','Stops the TAPI telephony support service. Rarely needed.','Old dial-up or telephony programs stop working.',0),
 @('lmhosts','Turn off TCP/IP NetBIOS Helper','Stops old NetBIOS-over-TCP/IP name lookups.','Very old file-sharing setups may stop finding computers.',0),
 @('SharedAccess','Turn off Internet Connection Sharing','Stops sharing this PC''s connection with other devices.','Mobile hotspot sharing from this PC stops working.',0),
 @('RemoteAccess','Turn off Routing and Remote Access','Off by default on most PCs anyway.','VPN server features stop working.',0),
 @('WMPNetworkSvc','Turn off Media Player network sharing','Stops sharing media libraries over the network.','Streaming your library to TVs stops.',0),
 @('CertPropSvc','Turn off Certificate Propagation','Smart card certificate handling.','Smart cards stop working.',0),
 @('SCardSvr','Turn off the Smart Card service','Only needed for smart card readers.','Smart card readers stop working.',0),
 @('SEMgrSvc','Turn off Payments and NFC (SEMgr)','NFC payment support. No effect on desktops without NFC.','NFC payments stop.',0),
 @('PhoneSvc','Turn off the Phone service','Supports Phone Link.','Phone Link stops working.',0),
 @('SensrSvc','Turn off the Sensor Monitoring service','Handles light and orientation sensors. Safe on desktops.','Auto-brightness and rotation stop on laptops.',0),
 @('SensorService','Turn off the Sensor service','Handles sensor data. Safe on desktops without sensors.','Auto-brightness and rotation stop on laptops.',0),
 @('CDPSvc','Turn off Connected Devices Platform','Cross-device sync (casting, Phone Link).','Casting to a TV and Phone Link may stop working.',0),
 @('PrintNotify','Turn off Printer Extensions and Notifications','Stops printer popups and extensions.','Printer pop-ups stop.',0),
 @('NetTcpPortSharing','Turn off Net.Tcp Port Sharing','Developer service, off by default.','None unless you build WCF programs.',0),
 @('FDResPub','Turn off Function Discovery Resource Publication','Stops advertising this PC on the network.','Other PCs stop seeing this one in the network list.',0),
 @('fdPHost','Turn off Function Discovery Provider Host','Stops network device discovery.','Network printers and devices may not be found.',0),
 @('WPDBusEnum','Turn off the Portable Device Enumerator','Stops media transfer with phones and cameras.','Phones and cameras may not show up in File Explorer.',0),
 @('VacSvc','Turn off Spatial Data / Mixed Reality audio','Unused without a VR headset.','VR headset audio stops.',0),
 @('DusmSvc','Turn off the Data Usage service','Stops tracking per-app network use.','Settings > Data usage shows nothing. Wi-Fi can show as disconnected in places.',0),
 @('autotimesvc','Turn off Cellular Time','Cellular network time sync.','None on a desktop.',0),
 @('GraphicsPerfSvc','Turn off the Graphics Performance Monitor','Graphics performance telemetry.','Some GPU stats in Task Manager may vanish.',0),
 @('smphost','Turn off the Storage Spaces agent','Unused unless you use Storage Spaces.','Storage Spaces pools stop working.',0),
 @('RetailDemo','Turn off Retail Demo','Store demo mode cleanup.','None.',0),
 @('EntAppSvc','Turn off Enterprise App Management','Enterprise app deployment.','Work-managed apps stop installing.',0),
 @('CscService','Turn off Offline Files','Enterprise offline file sync.','Offline Files stops working.',0),
 @('MessagingService','Turn off the Messaging service','SMS routing, unused on desktops.','Text-message routing stops.',0),
 @('PimIndexMaintenanceSvc','Turn off Contact Data indexing','Indexes People app data.','Contacts search in some apps slows.',0),
 @('DevicePickerUserSvc','Turn off the Device Picker','Cast and project device picker.','The Bluetooth and Cast pages in Settings can stop opening.',1),
 @('DevicesFlowUserSvc','Turn off Devices Flow','Device pairing flow.','The Bluetooth page in Settings can stop opening.',1),
 @('CaptureService','Turn off the Capture Service','Screen capture broker used by OBS, TikTok LIVE Studio and Snipping Tool.','Window capture in OBS, TikTok LIVE Studio and Snipping Tool can show a black screen.',1),
 @('Spooler','Turn off Print Spooler','Turn off if you never print.','You cannot print.',1),
 @('WSearch','Turn off Windows Search indexing','Stops background indexing.','On Windows 11 the Start menu search box stops working.',1),
 @('BITS','Turn off Background Intelligent Transfer (BITS)','Background file transfer used by Windows Update.','Windows Update and Store downloads can fail.',1),
 @('GameInputSvc','Turn off the GameInput service','Input API most people never use.','Some newer games that use GameInput can lose controller input.',1),
 @('XblAuthManager','Turn off Xbox Live Auth Manager','Only if you never use Xbox app games.','Xbox app and Game Pass games stop signing in.',1),
 @('XblGameSave','Turn off Xbox Live Game Save','Only if you never use Xbox app games.','Xbox cloud saves stop.',1),
 @('XboxNetApiSvc','Turn off Xbox Live Networking','Only if you never use Xbox app games.','Xbox online features stop.',1),
 @('bthserv','Turn off the Bluetooth service','Disable if you use no Bluetooth devices.','Every Bluetooth device (headphones, controllers) stops working.',1),
 @('wuauserv','Turn off the Windows Update service','Stops updates entirely.','You stop getting security patches. Do not leave this off long-term. Undo turns it back on.',1),
 @('TermService','Turn off Remote Desktop','Disable if you never remote in.','You cannot connect to this PC with Remote Desktop.',1),
 @('SecurityHealthService','__SKIP__','','',1)
)
foreach($sv in $svcSet){
  if($sv[1] -eq '__SKIP__'){ continue }
  $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $sv[0]
  if(-not (Test-Path $key)){ continue }
  $h = @{ r='restart'; n=('SERVICES: ' + $sv[1]); d=$sv[2]; w=$sv[3]; off=$true; i=@(,@($key,'Start',4,'DWord')) }
  if($sv[4] -eq 1){ $h.dg = $true }
  $T += $h
}
$T += @{ r='restart'; n='SERVICES: Stop Windows rebooting while you are signed in'; d='Windows will not restart by itself to finish updates while someone is signed in.'; w='Updates can wait until you restart yourself. Pending updates may sit for a while.'; off=$true; dg=$true; i=@(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU','NoAutoRebootWithLoggedOnUsers',1,'DWord')) }
$T += @{ r='restart'; n='SERVICES: Keep drivers out of Windows Update'; d='Stops Windows from replacing your graphics and other drivers through Windows Update.'; w='You must update drivers yourself (for example from NVIDIA).'; off=$true; dg=$true; i=@(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate','ExcludeWUDriversInQualityUpdate',1,'DWord')) }
$T += @{ r='restart'; n='PRIVACY: Stop Edge preloading at sign-in and running in the background'; d='Stops Edge from launching processes at startup and staying alive after you close it.'; w='Edge opens a little slower. Changes a browser policy.'; off=$true; i=@(@('HKLM:\SOFTWARE\Policies\Microsoft\Edge','StartupBoostEnabled',0,'DWord'),@('HKLM:\SOFTWARE\Policies\Microsoft\Edge','BackgroundModeEnabled',0,'DWord')) }
$T += @{ r='restart'; n='PRIVACY: Turn off Cortana'; d='Turns off Cortana by policy.'; w='Cortana features stop.'; off=$true; i=@(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search','AllowCortana',0,'DWord')) }
$T += @{ r='restart'; n='MEMORY: Turn off Prefetch (little proven benefit)'; d='Fully turns off the prefetching Windows does at startup and app launch.'; w='Can slow the first launch of apps. Little proven benefit on an SSD.'; off=$true; dg=$true; i=@(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters','EnablePrefetcher',0,'DWord')) }
$T += @{ r='restart'; n='POWER: Turn off Connected Standby'; d='Stops background network wake while the PC sleeps.'; w='Sleep behaviour changes. Laptops can drain faster or not wake properly.'; off=$true; dg=$true; i=@(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Power','CsEnabled',0,'DWord')) }
$T += @{ r='restart'; n='MEMORY: Bigger system cache (desktops)'; d='Tunes the Windows cache toward file caching, which can help desktops with lots of memory.'; w='Can make games and apps less smooth on some PCs. Needs a restart.'; off=$true; dg=$true; i=@(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management','LargeSystemCache',1,'DWord')) }
$T += @{ r='restart'; n='GAMING: Serialize timer expiration (little proven benefit)'; d='Makes Windows handle timer events in a more serial way for steadier frame pacing in some games.'; w='Little proven benefit. Can hurt on some CPUs. Needs a restart.'; off=$true; dg=$true; i=@(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel','SerializeTimerExpiration',2,'DWord')) }

$T = @($T | Where-Object{ $_.r -eq 'now' }) + @($T | Where-Object{ $_.r -eq 'refresh' }) + @($T | Where-Object{ $_.r -eq 'restart' })

function Get-Old($p,$n){ try{ $v=(Get-ItemProperty -Path $p -Name $n -ErrorAction Stop).$n; if($null -eq $v){ '<none>' } else { $v } }catch{ '<none>' } }

$script:fail = 0

# Power-saving switches on the wired network card (names differ by maker). Only on/off ones are listed.
function Get-EthPowerProps{
  $out=@()
  foreach($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Up' -and $_.InterfaceDescription -notmatch 'Wi-?Fi|Wireless|802\.11|WLAN|Bluetooth' })){
    foreach($pr in @(Get-NetAdapterAdvancedProperty -Name $ad.Name -ErrorAction SilentlyContinue)){
      if($pr.DisplayName -match 'Energy|Green Ethernet|Power Saving|EEE' -and (@($pr.ValidDisplayValues) -contains 'Disabled') -and (@($pr.ValidDisplayValues) -contains 'Enabled')){
        $out += [pscustomobject]@{Adapter=$ad.Name;DisplayName=$pr.DisplayName;DisplayValue="$($pr.DisplayValue)"}
      }
    }
  }
  return $out
}

# Packet-batching options on the wired network card (names differ by maker). Only on/off ones are listed.
function Get-EthLatencyProps{
  $out=@()
  foreach($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Up' -and $_.InterfaceDescription -notmatch 'Wi-?Fi|Wireless|802\.11|WLAN|Bluetooth' })){
    foreach($pr in @(Get-NetAdapterAdvancedProperty -Name $ad.Name -ErrorAction SilentlyContinue)){
      if($pr.DisplayName -match 'Interrupt Moderation|Large Send Offload' -and (@($pr.ValidDisplayValues) -contains 'Disabled') -and (@($pr.ValidDisplayValues) -contains 'Enabled')){
        $out += [pscustomobject]@{Adapter=$ad.Name;DisplayName=$pr.DisplayName;DisplayValue="$($pr.DisplayValue)"}
      }
    }
  }
  return $out
}
$qosName='PCTweaker Fortnite DSCP'
# Per-device "allow the computer to turn off this device" switches for USB hubs and USB/HID devices
function Get-UsbPowerItems{ return @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | Where-Object{ $_.InstanceName -match '^(USB|HID)\\' }) }

function Save-Rows($rows){ if(@($rows).Count){ @($rows) | Export-Csv $bk -NoTypeInformation } }

# Delete only temp files not touched for a day, and never this app's own files
function Clear-OldTemp{
  $cut=(Get-Date).AddHours(-24)
  $own= if($PSCommandPath){ Split-Path -Parent $PSCommandPath } else { '<none>' }
  Get-ChildItem $env:TEMP -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object{ $_.LastWriteTime -lt $cut -and $_.FullName -notlike "$own*" -and $_.Name -notlike 'OptimizeV1*' } | Remove-Item -Force -ErrorAction SilentlyContinue
  Get-ChildItem $env:TEMP -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending | Where-Object{ $_.FullName -notlike "$own*" -and -not (Get-ChildItem $_.FullName -Force -ErrorAction SilentlyContinue) } | Remove-Item -Force -ErrorAction SilentlyContinue
}

function Apply($t){
  $rows=@(); if(Test-Path $bk){$rows=@(Import-Csv $bk)}
  if($t.power -or $t.ultimate){
    if(-not($rows|Where-Object{$_.p -eq 'POWER'})){
      [void]((powercfg /getactivescheme) -match '([0-9a-f-]{36})')
      $rows+=[pscustomobject]@{p='POWER';n='';t='';o=$Matches[1]}; Save-Rows $rows
    }
    if($t.ultimate){
      $dup = (powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1 | Out-String)
      if($dup -match '([0-9a-f]{8}-[0-9a-f-]{27})'){ powercfg /setactive $Matches[1] 2>&1 | Out-Null } else { $script:fail++ }
    } else { powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>&1 | Out-Null }
  }
  if($t.wifi){
    foreach($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.InterfaceDescription -match 'Wi-?Fi|Wireless|802\.11|WLAN' })){
      $pm = Get-NetAdapterPowerManagement -Name $ad.Name -ErrorAction SilentlyContinue
      if($pm -and "$($pm.AllowComputerToTurnOffDevice)" -eq 'Enabled'){
        if(-not($rows|Where-Object{$_.p -eq 'NETPM' -and $_.n -eq $ad.Name})){ $rows+=[pscustomobject]@{p='NETPM';n=$ad.Name;t='';o='Enabled'}; Save-Rows $rows }
        Set-NetAdapterPowerManagement -Name $ad.Name -AllowComputerToTurnOffDevice Disabled -ErrorAction SilentlyContinue
      }
    }
  }
  if($t.eee){
    foreach($pr in @(Get-EthPowerProps)){
      if($pr.DisplayValue -eq 'Enabled'){
        $key="$($pr.Adapter)|$($pr.DisplayName)"
        if(-not($rows|Where-Object{$_.p -eq 'NICPROP' -and $_.n -eq $key})){ $rows+=[pscustomobject]@{p='NICPROP';n=$key;t='';o='Enabled'}; Save-Rows $rows }
        Set-NetAdapterAdvancedProperty -Name $pr.Adapter -DisplayName $pr.DisplayName -DisplayValue 'Disabled' -ErrorAction SilentlyContinue
      }
    }
  }
  if($t.ethlat){
    foreach($pr in @(Get-EthLatencyProps)){
      if($pr.DisplayValue -eq 'Enabled'){
        $key="$($pr.Adapter)|$($pr.DisplayName)"
        if(-not($rows|Where-Object{$_.p -eq 'NICPROP' -and $_.n -eq $key})){ $rows+=[pscustomobject]@{p='NICPROP';n=$key;t='';o='Enabled'}; Save-Rows $rows }
        Set-NetAdapterAdvancedProperty -Name $pr.Adapter -DisplayName $pr.DisplayName -DisplayValue 'Disabled' -ErrorAction SilentlyContinue
      }
    }
  }
  if($t.usbpwr){
    foreach($u in @(Get-UsbPowerItems)){
      if($u.Enable){
        if(-not($rows|Where-Object{$_.p -eq 'USBPWR' -and $_.n -eq $u.InstanceName})){ $rows+=[pscustomobject]@{p='USBPWR';n=$u.InstanceName;t='';o='True'} }
        try{ Set-CimInstance -InputObject $u -Property @{Enable=$false} -ErrorAction Stop }catch{ $script:fail++ }
      }
    }
    Save-Rows $rows
  }
  if($t.qos){
    if(-not($rows|Where-Object{$_.p -eq 'QOS'})){ $rows+=[pscustomobject]@{p='QOS';n=$qosName;t='';o='absent'}; Save-Rows $rows }
    if(-not (Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue)){
      New-NetQosPolicy -Name $qosName -AppPathNameMatchCondition 'FortniteClient-Win64-Shipping.exe' -DSCPAction 46 -ErrorAction Stop | Out-Null
    }
  }
  if($t.pcie){
    $act = [regex]::Match((powercfg /getactivescheme | Out-String),'[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}').Value
    $m =[regex]::Match((powercfg /query $act SUB_PCIE ASPM 2>&1 | Out-String),'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)')
    if($act -and $m.Success){
      if(-not($rows|Where-Object{$_.p -eq 'PCIE' -and $_.n -eq $act})){ $rows+=[pscustomobject]@{p='PCIE';n=$act;t='';o=[Convert]::ToInt32($m.Groups[1].Value,16)}; Save-Rows $rows }
      powercfg /setacvalueindex $act SUB_PCIE ASPM 0 2>&1 | Out-Null
      powercfg /setactive $act 2>&1 | Out-Null
    } else { $script:fail++ }
  }
  if($t.hiber){
    $hv = try{ (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction Stop).HibernateEnabled }catch{ $null }
    if($null -ne $hv){
      if(-not($rows|Where-Object{$_.p -eq 'HIBER'})){ $rows+=[pscustomobject]@{p='HIBER';n='';t='';o=[int]$hv}; Save-Rows $rows }
      powercfg /h off
    } else { $script:fail++ }
  }
  if($t.tasks){
    foreach($tk in @( @('\Microsoft\Windows\Application Experience\','Microsoft Compatibility Appraiser'), @('\Microsoft\Windows\Application Experience\','ProgramDataUpdater'), @('\Microsoft\Windows\Customer Experience Improvement Program\','Consolidator'), @('\Microsoft\Windows\Customer Experience Improvement Program\','UsbCeip'), @('\Microsoft\Windows\Feedback\Siuf\','DmClient') )){
      $st = Get-ScheduledTask -TaskPath $tk[0] -TaskName $tk[1] -ErrorAction SilentlyContinue
      if($st -and "$($st.State)" -ne 'Disabled'){
        if(-not($rows|Where-Object{$_.p -eq 'TASK' -and $_.n -eq ($tk[0]+$tk[1])})){ $rows+=[pscustomobject]@{p='TASK';n=($tk[0]+$tk[1]);t='';o='Enabled'}; Save-Rows $rows }
        Disable-ScheduledTask -TaskPath $tk[0] -TaskName $tk[1] -ErrorAction SilentlyContinue | Out-Null
      }
    }
  }
  if($t.temp){ Clear-OldTemp }
  if($t.dns){ ipconfig /flushdns | Out-Null }
  if($t.bin){ Clear-RecycleBin -Force -ErrorAction SilentlyContinue }
  $items = $t.i
  if($items -and ($items[0] -isnot [array])){ $items = ,$items }
  foreach($x in $items){
    $p,$n,$v,$ty=$x
    if(-not($rows|Where-Object{$_.p -eq $p -and $_.n -eq $n})){ $rows+=[pscustomobject]@{p=$p;n=$n;t=$ty;o=(Get-Old $p $n)}; Save-Rows $rows }
    try{
      if(-not(Test-Path $p)){ New-Item $p -Force -ErrorAction Stop | Out-Null }
      Set-ItemProperty -Path $p -Name $n -Value $v -Type $ty -ErrorAction Stop
    }catch{ $script:fail++ }
  }
  Save-Rows $rows
}

function Restore-Rows($rows){
  $orig=$null; $pcie=$null
  foreach($r in $rows){
    if($r.p -eq 'POWER'){ $orig=$r.o; continue }
    if($r.p -eq 'PCIE'){ powercfg /setacvalueindex $r.n SUB_PCIE ASPM ([int]$r.o); $pcie=$r.n; continue }
    if($r.p -eq 'HIBER'){ if([int]$r.o -eq 1){ powercfg /h on }; continue }
    if($r.p -eq 'TASK'){ $ix=$r.n.LastIndexOf('\'); Enable-ScheduledTask -TaskPath $r.n.Substring(0,$ix+1) -TaskName $r.n.Substring($ix+1) -ErrorAction SilentlyContinue | Out-Null; continue }
    if($r.p -eq 'NETPM'){ Set-NetAdapterPowerManagement -Name $r.n -AllowComputerToTurnOffDevice Enabled -ErrorAction SilentlyContinue; continue }
    if($r.p -eq 'QOS'){ Remove-NetQosPolicy -Name $r.n -Confirm:$false -ErrorAction SilentlyContinue; continue }
    if($r.p -eq 'USBPWR'){ try{ $u=Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction Stop | Where-Object{ $_.InstanceName -eq $r.n } | Select-Object -First 1; if($u){ Set-CimInstance -InputObject $u -Property @{Enable=($r.o -eq 'True')} -ErrorAction Stop } }catch{}; continue }
    if($r.p -eq 'NICPROP'){ $sp=$r.n -split '\|',2; if($sp.Count -eq 2){ Set-NetAdapterAdvancedProperty -Name $sp[0] -DisplayName $sp[1] -DisplayValue $r.o -ErrorAction SilentlyContinue }; continue }
    try{
      if($r.o -eq '<none>'){ Remove-ItemProperty -Path $r.p -Name $r.n -ErrorAction SilentlyContinue }
      else{ $val = if($r.t -eq 'DWord'){[int]$r.o}else{$r.o}; Set-ItemProperty -Path $r.p -Name $r.n -Value $val -Type $r.t -ErrorAction Stop }
    }catch{}
  }
  if($orig){ powercfg /setactive $orig }
  elseif($pcie){
    # re-activate whichever plan is active NOW (not the one that was active when the tweak was applied)
    $curPlan=[regex]::Match((powercfg /getactivescheme | Out-String),'[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}').Value
    if($curPlan){ powercfg /setactive $curPlan 2>&1 | Out-Null }
  }
}

function Restore{
  if(-not(Test-Path $bk)){ return 'Nothing to restore.' }
  Restore-Rows @(Import-Csv $bk)
  Remove-Item $bk
  'Restored original settings.'
}

# Which saved-backup rows belong to one tweak
function Get-UndoRows($tw,$rows){
  $items=$tw.i
  if($items -and ($items[0] -isnot [array])){ $items=,$items }
  $sel=@()
  foreach($r in $rows){
    $hit=$false
    if(($tw.power -or $tw.ultimate) -and $r.p -eq 'POWER'){ $hit=$true }
    elseif($tw.pcie -and $r.p -eq 'PCIE'){ $hit=$true }
    elseif($tw.wifi -and $r.p -eq 'NETPM'){ $hit=$true }
    elseif($tw.eee -and $r.p -eq 'NICPROP' -and $r.n -match 'Energy|Green Ethernet|Power Saving|EEE'){ $hit=$true }
    elseif($tw.ethlat -and $r.p -eq 'NICPROP' -and $r.n -match 'Interrupt Moderation|Large Send Offload'){ $hit=$true }
    elseif($tw.qos -and $r.p -eq 'QOS'){ $hit=$true }
    elseif($tw.usbpwr -and $r.p -eq 'USBPWR'){ $hit=$true }
    elseif($tw.hiber -and $r.p -eq 'HIBER'){ $hit=$true }
    elseif($tw.tasks -and $r.p -eq 'TASK'){ $hit=$true }
    else{ foreach($x in $items){ if($r.p -eq $x[0] -and $r.n -eq $x[1]){ $hit=$true } } }
    if($hit){ $sel += $r }
  }
  return $sel
}

# Undo just one tweak. Returns $null if this app has nothing saved for it.
function Restore-One($tw){
  if(-not(Test-Path $bk)){ return $null }
  $rows=@(Import-Csv $bk)
  $sel=@(Get-UndoRows $tw $rows)
  if(-not $sel.Count){ return $null }
  # Keep any registry value that another tweak you still have applied also uses
  $keep=@()
  foreach($r in $sel){
    if($r.p -match '^(POWER|PCIE|HIBER|TASK|NETPM|NICPROP|QOS|USBPWR)$'){ continue }
    foreach($o in $T){
      if($o.n -eq $tw.n -or -not $o.i){ continue }
      $oi=$o.i; if($oi[0] -isnot [array]){ $oi=,$oi }
      $uses=$false; foreach($x in $oi){ if($x[0] -eq $r.p -and $x[1] -eq $r.n){ $uses=$true } }
      if($uses -and ((Test-Applied $o) -eq $true)){ $keep+=$r; break }
    }
  }
  $sel=@($sel | Where-Object{ $keep -notcontains $_ })
  if($sel.Count){ Restore-Rows $sel }
  $rest=@($rows | Where-Object{ $sel -notcontains $_ })
  if($rest.Count){ $rest | Export-Csv $bk -NoTypeInformation } else { Remove-Item $bk }
  return 'ok'
}


# ---------- Detect which tweaks are already on ($true = on, $false = off, $null = cannot tell / one-time action) ----------
function Test-Applied($t){
  try{
    if($t.power){
      # High Performance or Ultimate Performance both count (Ultimate gets its own GUID, so it is matched by name)
      $pw=(powercfg /getactivescheme | Out-String)
      $act=[regex]::Match($pw,'[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}').Value
      return (($act -eq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') -or ($act -eq 'e9a42b02-d5df-448d-aa00-03f14749eb61') -or ($pw -match '\(Ultimate Performance\)'))
    }
    if($t.ultimate -or $t.dns -or $t.bin -or $t.temp){ return $null }
    if($t.wifi){
      $ads=@(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.InterfaceDescription -match 'Wi-?Fi|Wireless|802\.11|WLAN' })
      if(-not $ads.Count){ return $null }
      foreach($ad in $ads){ $pm=Get-NetAdapterPowerManagement -Name $ad.Name -ErrorAction SilentlyContinue; if((-not $pm) -or ("$($pm.AllowComputerToTurnOffDevice)" -eq 'Enabled')){ return $false } }
      return $true
    }
    if($t.eee){
      $pp=@(Get-EthPowerProps)
      if(-not $pp.Count){ return $null }
      foreach($x in $pp){ if($x.DisplayValue -eq 'Enabled'){ return $false } }
      return $true
    }
    if($t.ethlat){
      $pp=@(Get-EthLatencyProps)
      if(-not $pp.Count){ return $null }
      foreach($x in $pp){ if($x.DisplayValue -eq 'Enabled'){ return $false } }
      return $true
    }
    if($t.qos){ return [bool](Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue) }
    if($t.usbpwr){
      $ui=@(Get-UsbPowerItems); if(-not $ui.Count){ return $null }
      foreach($u in $ui){ if($u.Enable){ return $false } }
      return $true
    }
    if($t.pcie){
      $act=[regex]::Match((powercfg /getactivescheme | Out-String),'[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}').Value
      $m=[regex]::Match((powercfg /query $act SUB_PCIE ASPM 2>&1 | Out-String),'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)')
      if(-not $m.Success){ return $null }
      return ([Convert]::ToInt32($m.Groups[1].Value,16) -eq 0)
    }
    if($t.hiber){
      $hv = try{ (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction Stop).HibernateEnabled }catch{ $null }
      if($null -eq $hv){ return $null }
      return ([int]$hv -eq 0)
    }
    if($t.tasks){
      $any=$false
      foreach($tk in @( @('\Microsoft\Windows\Application Experience\','Microsoft Compatibility Appraiser'), @('\Microsoft\Windows\Application Experience\','ProgramDataUpdater'), @('\Microsoft\Windows\Customer Experience Improvement Program\','Consolidator'), @('\Microsoft\Windows\Customer Experience Improvement Program\','UsbCeip'), @('\Microsoft\Windows\Feedback\Siuf\','DmClient') )){
        $tsk=$null; try{ if(-not $ts){ $ts=New-Object -ComObject Schedule.Service; $ts.Connect() }; $tsk=$ts.GetFolder($tk[0].TrimEnd('\')).GetTask($tk[1]) }catch{}
        if($tsk){ $any=$true; if($tsk.Enabled){ return $false } }
      }
      if($any){ return $true } else { return $null }
    }
    $items=$t.i
    if(-not $items){ return $null }
    if($items[0] -isnot [array]){ $items=,$items }
    foreach($x in $items){
      $cur = try{ (Get-ItemProperty -Path $x[0] -Name $x[1] -ErrorAction Stop).($x[1]) }catch{ $null }
      if(($null -eq $cur) -or ("$cur" -ne "$($x[2])")){ return $false }
    }
    return $true
  }catch{ return $null }
}

# ---------- Potato Graphics ----------
$UE = '^(sg\.(ViewDistance|Shadow|AntiAliasing|Texture|Effects|PostProcess|Foliage|Shading|GlobalIllumination|Reflection)Quality)=\d+'
$MC = @{renderDistance='6';particles='2';entityShadows='false';mipmapLevels='0';biomeBlendRadius='0';fancyGraphics='false';graphicsMode='0'}

$MCX = @{ao='false';enableVsync='false';entityDistanceScaling='0.5';simulationDistance='5';renderDistance='4';renderClouds='false';bobView='false'}
$MCI = @{renderDistance='2';fovEffectScale='0.0';screenEffectScale='0.0';damageTiltStrength='0.0'}

function Backup-File($p){ if(-not(Test-Path "$p.pctweaker.bak")){ Copy-Item $p "$p.pctweaker.bak" } }

function Set-Potato($g,$level=0){
  # A running game rewrites its settings on exit and undoes our edit, so refuse
  $proc = switch($g.Type){ 'mc' {'javaw'} 'rbx' {'RobloxPlayerBeta'} 'cs2' {'cs2'} default { if($g.Name -like 'FortniteGame*'){ 'FortniteClient-Win64-Shipping' } else { $null } } }
  if($proc -and @(Get-Process -Name $proc -ErrorAction SilentlyContinue).Count){ throw "$($g.Name) is running. Close it first." }
  Backup-File $g.Path
  $wasRO = (Get-Item -LiteralPath $g.Path).IsReadOnly
  if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $false }
  $c = Get-Content $g.Path
  if($level -eq -1){
    if($g.Type -notin 'ue','rbx'){ if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $true }; throw "$($g.Name) has no high graphics preset. Set it inside the game." }
    $out = foreach($ln in $c){
      if($g.Type -eq 'rbx'){ $ln -replace '(<int name="(?:GraphicsQualityLevel|SavedQualityLevel)">)\d+(</int>)','${1}10${2}' }
      elseif($ln -match '^sg\.ResolutionQuality='){ 'sg.ResolutionQuality=100' }
      elseif($ln -match '^(sg\.\w+Quality)=\d+'){ $Matches[1] + '=3' }
      else{ $ln }
    }
    [IO.File]::WriteAllLines($g.Path, [string[]]$out)
    if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $true }
    try{ Remove-PotatoRec $g.Path }catch{}
    return
  }
  if($g.Type -eq 'mc'){
    $map = $MC.Clone()
    if($level -ge 1){ foreach($x in $MCX.Keys){ $map[$x]=$MCX[$x] } }
    if($level -ge 1){ foreach($x in $MCI.Keys){ $map[$x]=$MCI[$x] } }
    $out = foreach($ln in $c){
      $k=$ln.Split(':')[0]
      if($map.ContainsKey($k)){ $nv=$map[$k]; if($ln -match '^[^:]+:"'){ $nv='"'+$nv+'"' }; "${k}:$nv" } else { $ln }
    }
  } elseif($g.Type -eq 'cs2'){
    # CS2: only existing lines are changed. Resolution, refresh rate and fullscreen lines are never touched.
    $cs = @{ 'setting.shaderquality'='0'; 'setting.r_aoproxy_enable'='0'; 'setting.r_ssao'='0'; 'setting.r_texturefilteringquality'='0'; 'setting.msaa_samples'='0'; 'setting.r_csgo_cmaa_enable'='0'; 'setting.r_particle_shadows'='0'; 'setting.mat_vsync'='0' }
    $out = foreach($ln in $c){
      if($ln -match '^\s*"([^"]+)"\s+"[^"]*"\s*$' -and $cs.ContainsKey($Matches[1])){ '"' + $Matches[1] + '"' + "`t`t" + '"' + $cs[$Matches[1]] + '"' } else { $ln }
    }
  } elseif($g.Type -eq 'rbx'){
    # Roblox: quality level 1 is the lowest. Only lines that already exist are changed; FramerateCap is left alone.
    $out = foreach($ln in $c){
      if($ln -match '<int name="(GraphicsQualityLevel|SavedQualityLevel)">\d+</int>'){ ($ln -replace '(<int name="(?:GraphicsQualityLevel|SavedQualityLevel)">)\d+(</int>)','${1}1${2}') }
      else { $ln }
    }
  } else {
    # Fortnite stores its 3D render size twice: sg.ResolutionQuality (a percent) and DesiredScreenWidth/Height
    # (pixels). Keep the two in step so the lower percent really applies. Only ever lowers them.
    $rx=0; $ry=0; $curQ=100.0
    foreach($ln in $c){
      if($ln -match '^ResolutionSizeX=(\d+)'){ $rx=[int]$Matches[1] }
      elseif($ln -match '^ResolutionSizeY=(\d+)'){ $ry=[int]$Matches[1] }
      elseif($ln -match '^sg\.ResolutionQuality=(\d+(\.\d+)?)'){ $curQ=[double]$Matches[1] }
    }
    $tq = if($level -ge 4){ 40.0 } elseif($level -ge 3){ 50.0 } elseif($level -ge 2){ 75.0 } else { $null }
    $newQ = if($tq -and $curQ -gt $tq){ $tq } else { $curQ }
    $out = foreach($ln in $c){
      if($ln -match $UE){ ($ln -replace $UE,'$1=0') }
      elseif($ln -match '^sg\.LandscapeQuality=\d+'){ 'sg.LandscapeQuality=0' }
      elseif($ln -match '^bUseVSync='){ 'bUseVSync=False' }
      elseif($ln -match '^bMotionBlur='){ 'bMotionBlur=False' }
      elseif($ln -match '^bShowGrass='){ 'bShowGrass=False' }
      # A HUD effect with a small render cost and no effect on what you can see.
      elseif($ln -match '^bAllowUIParallax='){ 'bAllowUIParallax=False' }
      elseif($tq -and $ln -match '^sg\.ResolutionQuality=' -and $curQ -gt $tq){ 'sg.ResolutionQuality=' + [int]$tq }
      # Newer Fortnite builds keep the real 3D resolution here and rebuild sg.ResolutionQuality from it on every launch
      elseif($tq -and $ln -match '^(NeverUpscaledResolutionQuality|PotentiallyUpscaledResolutionQuality)=(\d+(\.\d+)?)' -and [double]$Matches[2] -gt $tq){ $Matches[1] + '=' + ('{0:0.000000}' -f $tq) }
      elseif($tq -and $rx -gt 0 -and $newQ -lt 100 -and $ln -match '^(LastUserConfirmed)?DesiredScreenWidth='){ $Matches[1] + 'DesiredScreenWidth=' + [int][math]::Round($rx*$newQ/100) }
      elseif($tq -and $ry -gt 0 -and $newQ -lt 100 -and $ln -match '^(LastUserConfirmed)?DesiredScreenHeight='){ $Matches[1] + 'DesiredScreenHeight=' + [int][math]::Round($ry*$newQ/100) }
      else { $ln }
    }
  }
  [IO.File]::WriteAllLines($g.Path, [string[]]$out)
  if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $true }
  if($g.Type -eq 'ue' -or $g.Type -eq 'cs2'){ try{ Add-PotatoRec $g $level }catch{} }
}

function Find-Games{
  $g=@()
  $mc="$env:APPDATA\.minecraft\options.txt"
  if(Test-Path $mc){ $g+=[pscustomobject]@{Name='Minecraft Java';Path=$mc;Type='mc'} }
  $rbx="$env:LOCALAPPDATA\Roblox\GlobalBasicSettings_13.xml"
  if(Test-Path $rbx){ $g+=[pscustomobject]@{Name='Roblox';Path=$rbx;Type='rbx'} }
  try{
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
    if($steam){ Get-ChildItem (Join-Path $steam 'userdata') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      $cf = Join-Path $_.FullName '730\local\cfg\cs2_video.txt'
      if(Test-Path $cf){ $g+=[pscustomobject]@{Name='Counter-Strike 2 (Steam)';Path=$cf;Type='cs2'} } } }
  }catch{}
  # Unreal Engine games keep GameUserSettings.ini at a fixed spot, so check those spots instead of scanning all of LocalAppData
  foreach($d in Get-ChildItem $env:LOCALAPPDATA -Directory -ErrorAction SilentlyContinue){
    foreach($sub in 'WindowsClient','WindowsNoEditor','Windows'){
      $ini = Join-Path $d.FullName "Saved\Config\$sub\GameUserSettings.ini"
      if(Test-Path -LiteralPath $ini){ $g+=[pscustomobject]@{Name="$($d.Name) (Unreal Engine)";Path=$ini;Type='ue'}; break }
    }
  }
  $g
}

# ---------- Frame rate caps for other games ----------
# One entry per settings format the app already knows how to find. Each regex captures the key as
# group 1 and the value as group 2, and stops before the line ending, so replacing group 2 leaves
# the file's own line endings alone - Minecraft's options.txt is LF, the Unreal ini is CRLF.
# Roblox and Minecraft keep plain integers; Unreal keeps a 6-decimal float.
# CS2 is deliberately absent: fps_max is a console command, not something in cs2_video.txt.
$FPSFMT = @{
  'ue'  = @{ Key='FrameRateLimit'; Rx='(?m)(^FrameRateLimit=)([^\r\n]*)';          Fmt='float6'; Label='Frame rate limit' }
  'mc'  = @{ Key='maxFps';         Rx='(?m)(^maxFps:)([^\r\n]*)';                  Fmt='int';    Label='Max FPS' }
  'rbx' = @{ Key='FramerateCap';   Rx='(<int name="FramerateCap">)([^<]*)';        Fmt='int';    Label='Framerate cap' }
}
function Get-GameProc($g){
  switch($g.Type){ 'mc' {'javaw'} 'rbx' {'RobloxPlayerBeta'} 'cs2' {'cs2'} default { if($g.Name -like 'FortniteGame*'){ 'FortniteClient-Win64-Shipping' } else { $null } } }
}
function Get-GameFps($g){
  if(-not $g){ return $null }
  $fm = $FPSFMT[$g.Type]; if(-not $fm){ return $null }
  if(-not (Test-Path -LiteralPath $g.Path)){ return $null }
  try{
    $m = [regex]::Match([IO.File]::ReadAllText($g.Path), $fm.Rx)
    if($m.Success){ return $m.Groups[2].Value.Trim() }
  }catch{}
  return $null
}
# Shares Read-FpsBox with the Fortnite page (0 = uncapped, otherwise 1-1000). Only ever called
# from a button, long after the whole script has run, so where that function sits does not matter.
function Set-GameFps($g,$val){
  if(-not $g){ return 'Click a game in the list first, so it is highlighted.' }
  $fm = $FPSFMT[$g.Type]
  if(-not $fm){ return "The app does not know where $($g.Name) keeps a frame rate cap, so nothing was changed." }
  $pc = Get-GameProc $g
  if($pc -and @(Get-Process -Name $pc -ErrorAction SilentlyContinue).Count){ return "$($g.Name) is running, and it rewrites its settings when it closes - the change would be lost. Close it first." }
  $d = Read-FpsBox $val
  if($null -eq $d){ return 'Type a number in the box first.' }
  if([double]::IsNaN($d)){ return 'Type 0 for uncapped, or a number from 1 to 1000.' }
  $new = if($fm.Fmt -eq 'float6'){ ([double]$d).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture) } else { [string][int]$d }
  Backup-File $g.Path
  $wasRO = (Get-Item -LiteralPath $g.Path).IsReadOnly
  if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $false }
  $old = $null
  try{
    $raw = [IO.File]::ReadAllText($g.Path)
    $rxo = New-Object Text.RegularExpressions.Regex($fm.Rx)
    $m = $rxo.Match($raw)
    if(-not $m.Success){ return "$($fm.Key) is not in $($g.Name)'s settings file, so nothing was written." }
    $old = $m.Groups[2].Value.Trim()
    $raw = $rxo.Replace($raw, ('${1}' + $new), 1)
    # No BOM: none of these files has one, and adding one would break the game's own parser.
    [IO.File]::WriteAllText($g.Path, $raw, (New-Object Text.UTF8Encoding($false)))
  } finally { if($wasRO){ Set-ItemProperty -LiteralPath $g.Path -Name IsReadOnly -Value $true } }
  Write-Log ("$($g.Name) $($fm.Key): $old -> $new")
  return "$($g.Name): $($fm.Label) $old -> $new. Start the game to try it."
}

# ---------- Services & Processes ----------
$sbk = "$env:APPDATA\PCTweaker-services.csv"
$SV = @(
 @('DiagTrack','Telemetry',$true), @('dmwappushservice','Telemetry push',$true),
 @('WerSvc','Error reporting',$true), @('MapsBroker','Offline maps',$true),
 @('lfsvc','Location service',$true), @('Fax','Fax',$true), @('RetailDemo','Retail demo',$true),
 @('SysMain','Superfetch (HDD users may want it on)',$false),
 @('WSearch','Search indexing (slows file search)',$false),
 @('Spooler','Printing (breaks printers)',$false),
 @('XblGameSave','Xbox game saves (breaks Xbox/Store games)',$false),
 @('XblAuthManager','Xbox sign-in (breaks Xbox/Store games)',$false),
 @('XboxNetApiSvc','Xbox networking (breaks Xbox/Store games)',$false),
 @('Mystic_Light_Service','MSI RGB lighting - stops LEDKeeper2, which leaks handles (your lights stop changing)',$false)
)
function Disable-Svc($n,$mode='Disabled'){
  $sv = Get-Service $n -ErrorAction SilentlyContinue; if(-not $sv){ return }
  $rows=@(); if(Test-Path $sbk){ $rows=@(Import-Csv $sbk) }
  if(-not($rows | Where-Object{ $_.n -eq $n })){
    # Windows 'Automatic' hides the delayed-start flag, so save that separately
    $dl = try{ [int](Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$n" -Name DelayedAutostart -ErrorAction Stop).DelayedAutostart }catch{ 0 }
    $rows += [pscustomobject]@{n=$n;o=$sv.StartType.ToString();d=$dl}
    $rows | Export-Csv $sbk -NoTypeInformation
  }
  Stop-Service $n -Force -ErrorAction SilentlyContinue
  Set-Service $n -StartupType $mode -ErrorAction SilentlyContinue
}
function Restore-Svc{
  if(-not(Test-Path $sbk)){ return 'No service changes to restore.' }
  foreach($r in Import-Csv $sbk){
    Set-Service $r.n -StartupType $r.o -ErrorAction SilentlyContinue
    if($r.o -eq 'Automatic' -and "$($r.d)" -eq '1'){ try{ Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$($r.n)" -Name DelayedAutostart -Value 1 -Type DWord -ErrorAction Stop }catch{} }
    if($r.o -eq 'Automatic'){ Start-Service $r.n -ErrorAction SilentlyContinue }
  }
  Remove-Item $sbk; 'Services restored.'
}
$PROT = 'System','Idle','svchost','csrss','wininit','winlogon','services','lsass','smss','dwm','explorer','fontdrvhost','Registry','MsMpEng','SecurityHealthService','powershell','pwsh','conhost','ctfmon','sihost','RuntimeBroker','taskhostw','audiodg','spoolsv','WmiPrvSE','dllhost','SearchHost','SearchApp','StartMenuExperienceHost','ShellExperienceHost','TextInputHost','ApplicationFrameHost','LockApp','SearchIndexer','MemCompression','WUDFHost','nvcontainer','NVDisplay.Container','RadeonSoftware','AMDRSServ','claude','node','Claude',
  # Windows Defender and the rest of Windows security. Never touched by anything in this app.
  'MpDefenderCoreService','MpCmdRun','MpCopyAccelerator','NisSrv','SecurityHealthSystray','SecurityHealthHost','smartscreen','MsSense','SenseIR','SenseNdr','SenseCncProxy','SenseTVM','SenseSampleUploader','SgrmBroker','LsaIso','wscsvc','TrustedInstaller','TiWorker','mpextms'
# Hard stop list. Any process whose name matches this is never closed, whatever list it appears on.
# Covers Windows Defender, Windows security services and common third-party antivirus.
$SECRE = '(?i)^(MsMpEng|MpDefenderCoreService|MpCmdRun|MpCopyAccelerator|NisSrv|SecurityHealthService|SecurityHealthSystray|SecurityHealthHost|smartscreen|MsSense|SenseIR|SenseNdr|SenseCncProxy|SenseTVM|SenseSampleUploader|SgrmBroker|LsaIso|lsass|wscsvc|TrustedInstaller|TiWorker|mpextms)$|(?i)(defender|antimalware|antivirus|malwarebytes|mbam|avast|avgui|avgsvc|avgnt|norton|mcafee|mcshield|masvc|macmnsvc|mfe|ccsvchst|rtvscan|bitdefender|bdservice|vsserv|epsecurity|kaspersky|eset|egui|ekrn|sophos|savservice|swi_|trendmicro|pccntmon|coreservice|ds_agent|webroot|wrsa|crowdstrike|csfalcon|sentinel|xagt|tanium|carbonblack|cylance|cybereason|huntress|threatlocker|firewall)'
# Returns $false for anything that must never be closed.
function Test-Killable($nm){
  if([string]::IsNullOrWhiteSpace($nm)){ return $false }
  if($nm -match $SECRE){ return $false }
  if($PROT -contains $nm){ return $false }
  return $true
}
# Apps that are normally safe to close before gaming. Games, launchers, drivers and security software are never on this list.
$SAFE = 'chrome','msedge','firefox','brave','opera','vivaldi','discord','spotify','onedrive','dropbox','googledrivefs','teams','ms-teams','slack','zoom','skype','telegram','whatsapp','notion','ccxprocess','adobeipcbroker','adobedesktopservice','creative cloud','acrotray','widgets','yourphone','phoneexperiencehost','itunes','icloudservices','lghub_updater','razer synapse service','eosoverlayrenderer-win64-shipping'
# Overlays, RGB and vendor monitoring apps. These hook into the game's render path or leak handles.
# Drivers (nvcontainer, Radeon Software) and the Epic launcher itself are deliberately absent.
$OVL = 'EOSOverlayRenderer-Win64-Shipping','EpicWebHelper','EpicOnlineServicesUserHelper','GameBarPresenceWriter','SpotifyXboxGamebarWebView','XboxGameBarWidgets','GameBar','LEDKeeper2','LEDKeeper','MSI.CentralServer','MSI.TerminalServer','MSI.True Color','MSI_Case_Service','MSI_Central_Service','Nahimic3','NahimicService','NahimicSvc32','NahimicSvc64','RTSS','discord'
function Get-OverlayTargets{
  @(Get-Process -ErrorAction SilentlyContinue | Where-Object{ ($OVL -contains $_.ProcessName) -and (Test-Killable $_.ProcessName) }) |
    Group-Object ProcessName | ForEach-Object{
      [pscustomobject]@{Name=$_.Name; Count=$_.Group.Count; MB=[math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum/1MB); Handles=[int]($_.Group | Measure-Object HandleCount -Sum).Sum} } |
    Sort-Object Handles -Descending
}
# Executable name (no folder, no .exe) of a service, taken from its command line. Empty if it cannot be worked out.
function Get-SvcExeName($path){
  try{ if("$path" -match '(?i)([^\\/"]+?)\.exe'){ return $matches[1] } }catch{}
  return ''
}
# Services that belong to the same programs as the overlay list and start by themselves (Automatic).
# Closing the process alone does not stop these coming back, so Purge overlays also sets them to Manual.
# Read-only: this only looks. Disable-Svc makes the change and saves the old start type for Restore services.
function Get-OverlayServices{
  @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object{
    $x = Get-SvcExeName $_.PathName
    ($_.StartMode -eq 'Auto') -and $x -and (($OVL -contains $x) -or ($OVL -contains $_.Name)) -and (Test-Killable $x) -and (Test-Killable $_.Name)
  } | ForEach-Object{ [pscustomobject]@{Name=$_.Name; Display=$_.DisplayName; State=$_.State} })
}
# ---------- Where does the lag start? Your router, your provider's first router, or the internet (read-only: small pings only) ----------
function Test-PrivateIp($ip){
  try{
    $b=[Net.IPAddress]::Parse($ip).GetAddressBytes()
    if($b[0] -eq 10){ return $true }
    if($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31){ return $true }
    if($b[0] -eq 192 -and $b[1] -eq 168){ return $true }
    if($b[0] -eq 169 -and $b[1] -eq 254){ return $true }
    return $false
  }catch{ return $true }
}
# The first public router past your own router is your provider's first hop. A short traceroute finds it.
function Get-IspFirstHop($gw){
  $out = & tracert.exe -d -h 6 -w 800 1.1.1.1 2>$null
  foreach($ln in @($out)){
    if("$ln" -match '^\s*\d+\s+.*\s(\d{1,3}(?:\.\d{1,3}){3})\s*$'){
      $ip=$Matches[1]
      if($ip -ne $gw -and -not (Test-PrivateIp $ip)){ return $ip }
    }
  }
  return $null
}
function Test-WhereIsTheLag{
  $gw=(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
  $hasGw=($gw -and $gw -ne '0.0.0.0')
  $isp=$null; if($hasGw){ $isp=Get-IspFirstHop $gw }
  $names=@(); $addr=@{}
  if($hasGw){ $names+='Your router'; $addr['Your router']=$gw }
  if($isp){ $names+='Provider first router'; $addr['Provider first router']=$isp }
  $names+='Internet (1.1.1.1)'; $addr['Internet (1.1.1.1)']='1.1.1.1'
  $png=New-Object Net.NetworkInformation.Ping
  $ms=@{}; $lost=@{}
  foreach($k in $names){ $ms[$k]=New-Object Collections.Generic.List[double]; $lost[$k]=0 }
  $rounds=60
  for($i=0;$i -lt $rounds;$i++){
    foreach($k in $names){
      try{ $r=$png.Send($addr[$k],1000); if($r.Status -eq 'Success'){ $ms[$k].Add([double]$r.RoundtripTime) } else { $lost[$k]++ } }catch{ $lost[$k]++ }
    }
    Start-Sleep -Milliseconds 200
  }
  $st=@{}
  foreach($k in $names){
    $v=@($ms[$k]); $o=@{Lost=$lost[$k];Pct=[math]::Round(100.0*$lost[$k]/$rounds,1);Avg=$null;Min=$null;Max=$null;Jit=0.0}
    if($v.Count){
      $m=$v | Measure-Object -Average -Minimum -Maximum
      $o.Avg=[math]::Round($m.Average,1); $o.Min=[int]$m.Minimum; $o.Max=[int]$m.Maximum
      if($v.Count -gt 1){ $d=@(); for($j=1;$j -lt $v.Count;$j++){ $d+=[math]::Abs($v[$j]-$v[$j-1]) }; $o.Jit=[math]::Round(($d | Measure-Object -Average).Average,1) }
    }
    $st[$k]=$o
  }
  $L=@("Where does the lag start?  ($rounds pings each, about 25 seconds. Read-only: only small ping packets are sent.)",'')
  foreach($k in $names){
    $o=$st[$k]
    if($null -eq $o.Avg){ $L += ("{0,-24} no reply   (lost {1} of {2})" -f $k,$o.Lost,$rounds) }
    else{ $L += ("{0,-24} avg {1,5} ms  best {2,3}  worst {3,4}  jitter {4,5} ms  lost {5} of {6} ({7}%)" -f $k,$o.Avg,$o.Min,$o.Max,$o.Jit,$o.Lost,$rounds,$o.Pct) }
  }
  $L += ''
  $R=$st['Your router']; $P=$st['Provider first router']; $I=$st['Internet (1.1.1.1)']
  $rUnk = ($null -ne $R -and $null -eq $R.Avg)
  $rBad = ($null -ne $R -and $null -ne $R.Avg -and ($R.Pct -ge 2 -or $R.Avg -gt 15 -or $R.Jit -ge 8 -or $R.Max -ge 80))
  $pBad = ($null -ne $P -and ($null -eq $P.Avg -or $P.Pct -ge 2 -or $P.Jit -ge 8 -or ($P.Max -ge 80 -and $P.Max -ge 3*$P.Avg)))
  $iBad = ($null -ne $I -and ($null -eq $I.Avg -or $I.Pct -ge 2 -or $I.Jit -ge 8 -or ($I.Max -ge 120 -and $I.Max -ge 3*$I.Avg)))
  if($rBad){ $L += "RESULT: the link between this PC and your router looks unhealthy (slow, spiky or losing packets). Check the cable and ports, try another cable or port, and restart the router. If you are on Wi-Fi, try a cable." }
  elseif($pBad){ $L += "RESULT: the lag starts at your PROVIDER's first router ($isp). Your own router answers cleanly, so nothing on this PC or in your home is causing it and no setting here can fix it. Save these numbers and the time, and give them to your provider. If it only happens in the evening, that points to a busy shared line." }
  elseif($iBad){ $L += "RESULT: your router and your provider's first router look fine, but the internet leg is spiky. That is further along the route. Run it again in a few minutes and try the Fortnite region test." }
  else{ $L += "RESULT: everything looks clean right now. This is only a snapshot. If the lag comes and goes (evenings, busy hours), run it again at the moment you lag. Past runs are listed below." }
  if($rUnk){ $L += "Note: your router did not answer pings, so it could not be judged." }
  if($hasGw -and -not $isp){ $L += "Note: no public router was found past your own, so the provider step was skipped." }
  $L += "Note: routers often answer pings more slowly than they pass real traffic, so a small gap to a router is normal. Look for spikes and lost packets."
  $log="$env:APPDATA\OptimizeV1-where-lag.csv"
  try{
    if(-not (Test-Path $log)){ 'time,router_avg,router_max,router_lost_pct,isp_ip,isp_avg,isp_max,isp_jitter,isp_lost_pct,net_avg,net_max,net_jitter,net_lost_pct' | Set-Content -Path $log }
    $cells=@((Get-Date -Format 'yyyy-MM-dd HH:mm'))
    foreach($o in @($R)){ if($o){ $cells += @($o.Avg,$o.Max,$o.Pct) } else { $cells += @('','','') } }
    $cells += $(if($isp){$isp}else{''})
    foreach($o in @($P,$I)){ if($o){ $cells += @($o.Avg,$o.Max,$o.Jit,$o.Pct) } else { $cells += @('','','','') } }
    Add-Content -Path $log -Value ($cells -join ',')
    $hist=@(Import-Csv $log | Select-Object -Last 6)
    if($hist.Count -gt 1){
      $L += ''; $L += 'Your last runs (time of day matters: shared lines slow down when the neighbourhood is online):'
      foreach($h in $hist){ $L += ("  {0}   provider: avg {1} ms, worst {2} ms, lost {3}%    router: avg {4} ms" -f $h.time,$h.isp_avg,$h.isp_max,$h.isp_lost_pct,$h.router_avg) }
    }
  }catch{}
  return ($L -join "`r`n")
}
function Start-WhereLag($out){
  $out.Text='Testing... about 25 seconds. It only sends small ping packets. For the most useful answer, run it while you are actually lagging.'
  $cb={ param($o,$e) $out.Text = $(if($e){'Could not run the test: '+$e}else{$o}) }.GetNewClosure()
  if(-not (Start-Async 'Finding where the lag starts...' @('Test-PrivateIp','Get-IspFirstHop','Test-WhereIsTheLag') 'Test-WhereIsTheLag' $cb)){ $out.Text='Another test is still running. Wait for it to finish.' }
}
# Removes the leftover Windows QoS rule an earlier version of this app made for Fortnite (DSCP 46). Needs administrator, which this app already has.
function Remove-OldDscp{
  if(-not (Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue)){ return 'The old Fortnite priority tag is not on this PC. Nothing to remove.' }
  foreach($st in @('localhost','')){
    try{
      if($st){ Remove-NetQosPolicy -Name $qosName -PolicyStore $st -Confirm:$false -ErrorAction Stop }
      else{ Remove-NetQosPolicy -Name $qosName -Confirm:$false -ErrorAction Stop }
    }catch{}
    if(-not (Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue)){ break }
  }
  if(Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue){ return 'Could not remove it. Make sure the app is running as administrator and try again.' }
  try{ if(Test-Path $bk){ $keep=@(Import-Csv $bk | Where-Object{ $_.p -ne 'QOS' }); if($keep.Count){ $keep | Export-Csv $bk -NoTypeInformation } else { Remove-Item $bk -Force } } }catch{}
  try{ Write-Log 'Removed the old Fortnite DSCP priority tag' }catch{}
  return 'Removed. Windows no longer tags Fortnite packets. Restart Fortnite for it to take effect. Nothing else was changed.'
}
# ---------- Fortnite input settings (read-only: this never writes the file) ----------
# Reads one value from ClientSettings.Sav. The 4 bytes before a name hold its length, which stops "EditButtonHoldTime" matching inside "InitialEditButtonHoldTime".
function Read-SavProp($b,$s,[string]$name){
  $found=@(); $from=0
  while($true){
    $i=$s.IndexOf(($name+[string][char]0),$from,[StringComparison]::Ordinal)
    if($i -lt 0){ break }
    if($i -ge 4 -and [BitConverter]::ToInt32($b,$i-4) -eq ($name.Length+1)){
      $p=$i+$name.Length+1
      if($p+4 -le $b.Length){
        $tl=[BitConverter]::ToInt32($b,$p)
        if($tl -gt 1 -and $tl -le 40 -and ($p+4+$tl+8+1) -lt $b.Length){
          $type=[Text.Encoding]::ASCII.GetString($b,$p+4,$tl-1); $q=$p+4+$tl+8
          $val=$null
          switch($type){
            'FloatProperty'  { if($q+5 -le $b.Length){ $val=[math]::Round([double][BitConverter]::ToSingle($b,$q+1),4) } }
            'UInt32Property' { if($q+5 -le $b.Length){ $val=[BitConverter]::ToUInt32($b,$q+1) } }
            'IntProperty'    { if($q+5 -le $b.Length){ $val=[BitConverter]::ToInt32($b,$q+1) } }
            'BoolProperty'   { $val=[bool]($b[$q]) }
          }
          if($null -ne $val){ $found += ,$val }
        }
      }
    }
    $from=$i+1
  }
  return @{Count=$found.Count; First=$(if($found.Count){$found[0]}else{$null})}
}
function Get-FortInputReport{
  $p="$env:LOCALAPPDATA\FortniteGame\Saved\Config\ClientSettings.Sav"
  if(-not (Test-Path $p)){ return "Fortnite's settings file was not found:`r`n$p`r`nStart Fortnite once, then try again." }
  $b=$null; $fs=$null
  try{ $fs=New-Object IO.FileStream($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite); $br=New-Object IO.BinaryReader($fs); $b=$br.ReadBytes([int]$fs.Length) }
  catch{ return 'Could not read the file: '+$_.Exception.Message }
  finally{ if($fs){ $fs.Dispose() } }
  $s=[Text.Encoding]::ASCII.GetString($b)
  $rows=@(
    @('EditButtonHoldTime','sec','e'), @('InitialEditButtonHoldTime','sec','e'), @('SimpleEditButtonHoldTime','sec','e'), @('InitialSimpleEditButtonHoldTime','sec','e'),
    @('GamepadMoveStickDeadZone','pct','d'), @('GamepadLookStickDeadZone','pct','d'),
    @('GamepadLeftTriggerReleaseThreshold','pct','t'), @('GamepadRightTriggerReleaseThreshold','pct','t'),
    @('LookEaseTime','sec','z'), @('LookBoostAccelerationTime','sec','z'), @('LookBoostAccelerationTimeAds','sec','z'),
    @('bEditConfirmOnReleaseEnabled','bool','b')
  )
  $L=@('Your Fortnite input settings (READ-ONLY - this app never changes this file).',"Local copy last saved: $((Get-Item $p).LastWriteTime.ToString('yyyy-MM-dd HH:mm')). Fortnite keeps these in your Epic account, so a change made a moment ago or on another device may not show here yet.",'')
  $flag=0
  foreach($r in $rows){
    $v=Read-SavProp $b $s $r[0]
    if($v.Count -eq 0){ $L += ("{0,-36} not found" -f $r[0]); continue }
    $x=$v.First
    $show = switch($r[1]){ 'sec' { "{0} s ({1} ms)" -f $x,[int][math]::Round($x*1000) } 'pct' { "{0}%" -f [math]::Round($x*100,1) } default { "$x" } }
    $note = switch($r[2]){
      'e' { if($x -gt 0){ $flag++; '<- the game waits this long before an edit starts. Lower it in Fortnite (look for Edit Hold Time); 0 is instant.' } else { 'no wait before an edit.' } }
      'd' { 'lower reacts sooner; too low can let a worn stick drift.' }
      't' { 'lower fires on a lighter pull.' }
      'z' { if($x -gt 0){ 'adds a ramp before full turn speed.' } else { 'no ramp, full speed at once.' } }
      'b' { if($x){ 'edits confirm when you let go of the button.' } else { 'edits wait for a second press to confirm.' } }
    }
    $extra = if($v.Count -gt 1){ "  (name appears $($v.Count) times; first one shown)" } else { '' }
    $L += ("{0,-36} {1,-16} {2}{3}" -f $r[0],$show,$note,$extra)
  }
  $L += ''
  if($flag){ $L += "$flag edit hold time(s) above are not 0. Those are in-game settings, so change them in Fortnite itself." } else { $L += 'No edit hold time delay found.' }
  return ($L -join "`r`n")
}
# ---------- Where did my Fortnite matches land? (read-only: only reads Fortnite's own log files) ----------
# Fortnite logs two things for every match: what your PC asked for (your preferred data center and your ping to each one)
# and which data center the matchmaker answered with. Putting them side by side shows which games land far from you.
function Show-TextDialog($title,$text){
  $d = New-Object Windows.Forms.Form; $d.Text=$title; $d.StartPosition='CenterScreen'; $d.ShowInTaskbar=$false; $d.MinimizeBox=$false
  $d.ClientSize = New-Object Drawing.Size((Scale-Px 860),(Scale-Px 610))
  $tb = New-Object Windows.Forms.TextBox; $tb.Multiline=$true; $tb.ReadOnly=$true; $tb.ScrollBars='Both'; $tb.WordWrap=$false
  $tb.Font = New-Object Drawing.Font('Consolas',10); $tb.Text=$text; $tb.SelectionStart=0; $tb.SelectionLength=0
  $tb.Location = New-Object Drawing.Point(10,10); $tb.Size = New-Object Drawing.Size(((Scale-Px 860)-20),((Scale-Px 610)-64)); $tb.Anchor='Top,Bottom,Left,Right'
  $bt = New-Object Windows.Forms.Button; $bt.Text='Close'
  $bt.Location = New-Object Drawing.Point(10,((Scale-Px 610)-44)); $bt.Size = New-Object Drawing.Size(((Scale-Px 860)-20),34); $bt.Anchor='Bottom,Left,Right'
  $bt.Add_Click({ $d.Close() }.GetNewClosure())
  $d.Controls.Add($tb); $d.Controls.Add($bt)
  try{ $d.BackColor=$cBg; $d.ForeColor=$cText; Set-Theme $d.Controls }catch{}
  [void]$d.ShowDialog()
}
function Get-MatchPlacementReport([int]$MaxFiles=15){
  $dir="$env:LOCALAPPDATA\FortniteGame\Saved\Logs"
  $files=@(Get-ChildItem $dir -Filter 'FortniteGame*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First $MaxFiles | Sort-Object LastWriteTime)
  if(-not $files.Count){ return "No Fortnite log files were found in:`r`n$dir`r`n`r`nPlay a few matches, then try again." }
  $reReg=[regex]'^\[(\d{4}\.\d\d\.\d\d-\d\d\.\d\d\.\d\d).*?\[MatchmakingClient:(\w+)\]\[register\].*?LinkCode:([^,\}\s]+).*?PreferredSubRegions:\[([^\]]*)\].*?SubRegionPings:\{([^\}]*)\}'
  $reAs=[regex]'^\[(\d{4}\.\d\d\.\d\d-\d\d\.\d\d\.\d\d).*?\[MatchmakingClient:(\w+)\]\[client_match_assigned\].*?SubRegion:(\w+)'
  $rows=New-Object Collections.Generic.List[object]; $skipped=0
  foreach($f in $files){
    $cur=@{}; $fs=$null; $sr=$null
    try{
      $fs=New-Object IO.FileStream($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
      $sr=New-Object IO.StreamReader($fs)
      while($null -ne ($line=$sr.ReadLine())){
        if($line.IndexOf('[MatchmakingClient:',[StringComparison]::Ordinal) -lt 0){ continue }
        $m=$reReg.Match($line)
        if($m.Success){
          $pings=@{}
          foreach($pp in ($m.Groups[5].Value -split ',')){ $kv=$pp.Trim() -split ':'; if($kv.Count -eq 2){ $v=0; if([int]::TryParse($kv[1],[ref]$v)){ $pings[$kv[0]]=$v } } }
          $cur[$m.Groups[2].Value]=@{Link=$m.Groups[3].Value; Pref=(($m.Groups[4].Value -split ',')[0]).Trim(); Pings=$pings}
          continue
        }
        $a=$reAs.Match($line)
        if($a.Success -and $cur.ContainsKey($a.Groups[2].Value)){
          $c=$cur[$a.Groups[2].Value]; $asg=$a.Groups[3].Value
          $t=[DateTime]::SpecifyKind([DateTime]::ParseExact($a.Groups[1].Value,'yyyy.MM.dd-HH.mm.ss',[Globalization.CultureInfo]::InvariantCulture),[DateTimeKind]::Utc).ToLocalTime()
          $rows.Add([pscustomobject]@{Time=$t; Link=$c.Link; Pref=$c.Pref; Assigned=$asg; Ping=$c.Pings[$asg]; PrefPing=$c.Pings[$c.Pref]})
        }
      }
    }catch{ $skipped++ }
    finally{ if($sr){ $sr.Dispose() } elseif($fs){ $fs.Dispose() } }
  }
  $n=$rows.Count
  if(-not $n){ return "Fortnite's log files do not contain any match placements yet (looked at $($files.Count) files).`r`nPlay a match, then try again." }
  $rows=@($rows | Sort-Object Time)
  $names=@{VA='Virginia';OH='Ohio';TX='Texas';IA='Iowa';MX='Mexico';NCAL='N. California';OR='Oregon';GB='Great Britain';DE='Germany';FR='France';SAO='Sao Paulo';TOK='Tokyo';SYD='Sydney';BAH='Bahrain';MUM='Mumbai';IL='Israel'}
  function Dc($c){ if($names.ContainsKey($c)){ "$c ($($names[$c]))" } else { "$c" } }
  $L=@()
  $L += 'WHERE DID MY FORTNITE MATCHES LAND?'
  $L += "Read-only: this only reads Fortnite's own log files. Nothing is changed. Times are your local time."
  $L += ("Looked at {0} log files, {1} to {2}: {3} matches." -f $files.Count,$rows[0].Time.ToString('MMM d HH:mm'),$rows[-1].Time.ToString('MMM d HH:mm'),$n)
  if($skipped){ $L += "($skipped log file(s) could not be read and were skipped.)" }
  $L += ''
  $L += 'Fortnite asks for your preferred data center, then its matchmaker decides where each match runs.'
  $prefs=(($rows | Group-Object Pref | Sort-Object Count -Descending | ForEach-Object{ "$(Dc $_.Name) x$($_.Count)" }) -join ', ')
  $L += "You asked for: $prefs"
  $on=@($rows | Where-Object{ $_.Assigned -eq $_.Pref }).Count
  $L += ("{0} of {1} matches ({2}%) were placed in the data center you asked for. {3} were placed somewhere else." -f $on,$n,[math]::Round(100.0*$on/$n),($n-$on))
  $off=@($rows | Where-Object{ $_.Assigned -ne $_.Pref -and $null -ne $_.Ping -and $null -ne $_.PrefPing })
  if($off.Count){ $extra=[math]::Round((($off | ForEach-Object{ $_.Ping-$_.PrefPing }) | Measure-Object -Average).Average); $L += "When a match was placed somewhere else it added about $extra ms to your ping." }
  $L += ''
  $L += 'WHERE THEY LANDED'
  foreach($g in ($rows | Group-Object Assigned | Sort-Object { $q=@($_.Group | Where-Object{ $null -ne $_.Ping }); if($q.Count){ ($q | Measure-Object Ping -Average).Average } else { 9999 } })){
    $q=@($g.Group | Where-Object{ $null -ne $_.Ping }); $avg = if($q.Count){ [math]::Round(($q | Measure-Object Ping -Average).Average) } else { $null }
    $L += ("  {0,-22} {1,3} match(es), {2,2}%   your ping about {3} ms" -f (Dc $g.Name),$g.Count,[math]::Round(100.0*$g.Count/$n),$(if($null -ne $avg){$avg}else{'?'}))
  }
  $L += ''
  $L += "BY GAME  (the code is the game's island code; names starting with playlist_ are Epic's own modes)"
  $L += ("  {0,-42} {1,7}   {2,-19}   {3,-8}   {4}" -f 'game','matches','in your data center','avg ping','where they landed')
  foreach($g in ($rows | Group-Object Link | Sort-Object Count -Descending | Select-Object -First 15)){
    $gn=$g.Count; $gon=@($g.Group | Where-Object{ $_.Assigned -eq $_.Pref }).Count
    $q=@($g.Group | Where-Object{ $null -ne $_.Ping }); $avg = if($q.Count){ [math]::Round(($q | Measure-Object Ping -Average).Average) } else { $null }
    $q2=@($g.Group | Where-Object{ $null -ne $_.PrefPing }); $pav = if($q2.Count){ ($q2 | Measure-Object PrefPing -Average).Average } else { $null }
    $flag = if($gn -ge 2 -and $null -ne $avg -and $null -ne $pav -and $avg -ge ($pav+15)){ '   <- often far from you' } else { '' }
    $where=(($g.Group | Group-Object Assigned | Sort-Object Count -Descending | ForEach-Object{ "$($_.Name) x$($_.Count)" }) -join ', ')
    $L += ("  {0,-42} {1,7}   {2,18}%   {3,5} ms   {4}{5}" -f $g.Name,$gn,[math]::Round(100.0*$gon/$gn),$(if($null -ne $avg){$avg}else{'?'}),$where,$flag)
  }
  $L += ''
  $L += 'LATEST 8 MATCHES'
  foreach($r in ($rows | Select-Object -Last 8)){ $L += ("  {0}   {1,-26} {2,-22} {3} ms" -f $r.Time.ToString('MMM d HH:mm'),$r.Link,(Dc $r.Assigned),$(if($null -ne $r.Ping){$r.Ping}else{'?'})) }
  $L += ''
  $L += 'WHAT YOU CAN DO'
  $L += "  - In Fortnite: Settings > Game > Matchmaking Region. Switch it off Auto, then set the Subregion preference to your closest data center. The subregion box is greyed out while the region is on Auto."
  $L += "  - That is only a preference. Epic's matchmaker can still place a match somewhere else, and it can make queue times longer. Nothing on this PC can force it."
  $L += "  - Games marked '<- often far from you' are probably short of players near you. Try the same game at a busier time of day, or pick a busier game."
  return ($L -join "`r`n")
}
function Start-MatchPlacement($out){
  $out.Text="Reading Fortnite's log files... usually a few seconds. You can keep using the app."
  $cb={ param($o,$e)
    if($e){ $out.Text='Could not read the logs: '+$e; return }
    $out.Text='Done. The report is open in its own window.'
    Show-TextDialog 'Where did my Fortnite matches land?' $o
  }.GetNewClosure()
  if(-not (Start-Async 'Reading Fortnite logs...' @('Get-MatchPlacementReport') 'Get-MatchPlacementReport' $cb)){ $out.Text='Another test is still running. Wait for it to finish.' }
}
function Get-Procs{
  Get-Process | Where-Object{ (Test-Killable $_.ProcessName) -and $_.Id -ne $PID -and $_.SessionId -ne 0 -and $_.ProcessName -notlike 'GameSir*' -and $_.ProcessName -notlike '*Nexus*' -and $_.ProcessName -notlike 'DS4Windows*' -and $_.ProcessName -notlike 'steam*' -and $_.ProcessName -notlike 'Xbox*' -and $_.ProcessName -notlike 'GamingServices*' } |
    Group-Object ProcessName | ForEach-Object{
      [pscustomobject]@{Name=$_.Name; MB=[math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum/1MB); Handles=[int]($_.Group | Measure-Object HandleCount -Sum).Sum; Count=$_.Group.Count} } |
    Sort-Object MB -Descending | ForEach-Object -Begin { $script:gpAll=@() } -Process { $script:gpAll += $_ } -End {
      # the 40 biggest by memory, plus anything holding a very large number of handles (a possible leak) even if it is small
      @($script:gpAll | Select-Object -First 40) + @($script:gpAll | Select-Object -Skip 40 | Where-Object{ $_.Handles -gt 20000 })
    }
}

# ---------- Startup apps ----------
function Get-Startup{
  $out=@()
  foreach($h in 'HKCU:','HKLM:'){
    $run="$h\Software\Microsoft\Windows\CurrentVersion\Run"
    $ap="$h\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
    if(Test-Path $run){
      foreach($n in (Get-Item $run).Property){
        $b=(Get-ItemProperty $ap -Name $n -ErrorAction SilentlyContinue).$n
        $off = ($b -and ($b[0] -band 1))
        $out+=[pscustomobject]@{Name=$n;Ap=$ap;Hive=$h.TrimEnd(':');Off=[bool]$off}
      }
    }
  }
  $out
}
function Set-Startup($e,$on){
  if(-not(Test-Path $e.Ap)){ New-Item $e.Ap -Force | Out-Null }
  $b = New-Object byte[] 12; $b[0] = $(if($on){2}else{3})
  Set-ItemProperty -Path $e.Ap -Name $e.Name -Value $b -Type Binary
}

# ---------- Network ----------
$dbk = "$env:APPDATA\PCTweaker-dns.csv"
# Physical adapters only (VPN and virtual adapters are left alone). The DNS you had before is saved the first time, so Reset can put it back.
function Set-Dns($addr){
  $saved=@(); if(Test-Path $dbk){ $saved=@(Import-Csv $dbk) }
  foreach($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Up' })){
    $key = "$($ad.InterfaceGuid)"
    if($addr){
      if(-not($saved | Where-Object{ $_.g -eq $key })){
        $old = (Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses -join ','
        $saved += [pscustomobject]@{g=$key;a=$old}
        $saved | Export-Csv $dbk -NoTypeInformation
      }
      Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses $addr
    } else {
      $prev = $saved | Where-Object{ $_.g -eq $key } | Select-Object -First 1
      if($prev -and $prev.a){ Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses ($prev.a -split ',') }
      else { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ResetServerAddresses }
    }
  }
  if(-not $addr -and (Test-Path $dbk)){ Remove-Item $dbk -Force -ErrorAction SilentlyContinue }
  ipconfig /flushdns | Out-Null
}

# ---------- Helpers: memory, info, maintenance, restore point ----------
function Update-UserParams{ try{ Start-Process rundll32.exe -ArgumentList 'user32.dll,UpdatePerUserSystemParameters 1, True' -WindowStyle Hidden }catch{} }

function Clear-Folder($path){ if(Test-Path $path){ Get-ChildItem $path -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue } }
function Get-FolderMB($path){ if(-not(Test-Path $path)){ return 0 }; [math]::Round((Get-ChildItem $path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum/1MB) }

function Clear-Shaders{
  $paths = "$env:LOCALAPPDATA\D3DSCache","$env:LOCALAPPDATA\NVIDIA\DXCache","$env:LOCALAPPDATA\NVIDIA\GLCache","$env:LOCALAPPDATA\AMD\DxCache","$env:LOCALAPPDATA\AMD\GLCache"
  $mb=0; foreach($d in $paths){ $mb += (Get-FolderMB $d); Clear-Folder $d }
  "Cleared the shader cache (about $mb MB). Games rebuild it, so the first launch of each may be a little slower."
}

function Get-DefaultGateway{
  foreach($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()){
    if($ni.OperationalStatus -ne 'Up'){ continue }
    foreach($g in $ni.GetIPProperties().GatewayAddresses){ if($g.Address.AddressFamily -eq 'InterNetwork' -and "$($g.Address)" -ne '0.0.0.0'){ return "$($g.Address)" } }
  }
}
# While hidden in the tray: run behind games and hand unused memory back to Windows. Opening the window undoes the priority.
function Set-Quiet($on){
  try{
    $me=[Diagnostics.Process]::GetCurrentProcess()
    $me.PriorityClass=$(if($on){'BelowNormal'}else{'Normal'})
    if($on){
      if(-not ('PCT.Mem' -as [type])){ Add-Type -Namespace PCT -Name Mem -MemberDefinition '[DllImport("psapi.dll")] public static extern bool EmptyWorkingSet(System.IntPtr h);' }
      [GC]::Collect(); [void][PCT.Mem]::EmptyWorkingSet($me.Handle)
    }
  }catch{}
}

# ---------- Discord / Epic / NVIDIA ----------
# Settings and leftover files only. The programs' own code is never touched.
function Set-AppsPriority($to){
  $from = if($to -eq 'BelowNormal'){ 'Normal' } else { 'BelowNormal' }
  foreach($pr in @(Get-Process -Name 'Discord','EpicGamesLauncher','EpicWebHelper' -ErrorAction SilentlyContinue)){ try{ if("$($pr.PriorityClass)" -eq $from){ $pr.PriorityClass=$to } }catch{} }
}
function Get-AppJunk($which){
  $out=@()
  switch($which){
    'discord' { $out = 'Cache','Code Cache','GPUCache','logs' | ForEach-Object { "$env:APPDATA\discord\$_" } }
    'epic'    { $out = 'Logs','Crashes' | ForEach-Object { "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\$_" } }
    'fortnite'{ $out = @("$env:LOCALAPPDATA\FortniteGame\Saved\Crashes")
                $out += @(Get-ChildItem "$env:LOCALAPPDATA\FortniteGame\Saved\Logs" -File -ErrorAction SilentlyContinue | Where-Object{ $_.Name -ne 'FortniteGame.log' -and $_.LastWriteTime -lt (Get-Date).AddDays(-7) } | ForEach-Object FullName) }
    'nvidia'  { $out = @("$env:ProgramData\NVIDIA Corporation\Downloader") }
  }
  @($out | Where-Object{ Test-Path -LiteralPath $_ })
}
function Get-AppJunkMB($paths){
  $b=0; foreach($d in $paths){ $b += (Get-ChildItem -LiteralPath $d -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
  [math]::Round($b/1MB)
}
function Remove-AppJunk($paths){
  foreach($d in $paths){
    if(Test-Path -LiteralPath $d -PathType Container){ Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
    else { Remove-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue }
  }
}
function Do-AppClean($which,$label,$procs,$note){
  if($procs -and @(Get-Process -Name $procs -ErrorAction SilentlyContinue).Count){ return "Close $label first (right-click its icon next to the clock and choose Quit or Exit), then click again. Nothing was deleted." }
  $paths=@(Get-AppJunk $which); $mb=Get-AppJunkMB $paths
  if(-not $paths.Count -or $mb -lt 1){ return "Nothing to clean for $label." }
  $ans=[Windows.Forms.MessageBox]::Show("Delete about $mb MB of $label leftover files? $note`n`nThey are deleted for good, not sent to the Recycle Bin.",'Clean up','YesNo','Question')
  if($ans -ne 'Yes'){ return 'Cancelled. Nothing was deleted.' }
  Remove-AppJunk $paths
  $left=Get-AppJunkMB @(Get-AppJunk $which)
  "Cleaned $label. Freed about $($mb-$left) MB."
}
function Switch-AppStartup($match,$label){
  $e=@(Get-Startup | Where-Object{ $_.Name -match $match })
  if(-not $e.Count){ return "$label is not set to start with Windows." }
  $turnOn = -not @($e | Where-Object{ -not $_.Off }).Count
  foreach($x in $e){ Set-Startup $x $turnOn }
  if($turnOn){ "$label will start with Windows again." } else { "$label will no longer start with Windows. Click again to undo. (An update of $label can switch it back on.)" }
}
function Switch-DiscordAccel{
  $j="$env:APPDATA\discord\settings.json"
  if(-not (Test-Path -LiteralPath $j)){ return 'Discord settings were not found on this PC.' }
  if(@(Get-Process -Name Discord -ErrorAction SilentlyContinue).Count){ return 'Quit Discord first (right-click its icon next to the clock), then click again. Nothing was changed.' }
  $txt=[IO.File]::ReadAllText($j); $m=[regex]::Match($txt,'("enableHardwareAcceleration"\s*:\s*)(true|false)')
  if(-not $m.Success){ return 'Discord has not saved this setting yet. In Discord open Settings > Advanced > Hardware Acceleration once, then try again.' }
  $new = if($m.Groups[2].Value -eq 'true'){ 'false' } else { 'true' }
  Copy-Item -LiteralPath $j -Destination "$j.pctweaker.bak" -Force
  [IO.File]::WriteAllText($j, $txt.Substring(0,$m.Groups[2].Index) + $new + $txt.Substring($m.Groups[2].Index+$m.Groups[2].Length))
  "Discord hardware acceleration is now $(if($new -eq 'true'){'ON'}else{'OFF'}). Click again to switch it back."
}

# One click: stop Discord and the Epic launcher loading with Windows and give them lower priority while Fortnite runs.
# What was on before is written down first, so Undo puts back exactly that.
function Set-GameReady{
  $file="$env:APPDATA\PCTweaker-gameready.txt"
  if(Test-Path -LiteralPath $file){ return 'Already done. Use "Undo game ready" to go back.' }
  $on=@(Get-Startup | Where-Object{ $_.Name -match '^Discord|Epic' -and -not $_.Off })
  $rows=@($on | ForEach-Object{ "startup|$($_.Name)" }) + "low|$([int]$apLow.Checked)"
  Set-Content -LiteralPath $file -Value $rows
  foreach($x in $on){ Set-Startup $x $false }
  $apLow.Checked=$true
  $what = if($on.Count){ 'Turned off start with Windows for: ' + (($on | ForEach-Object Name) -join ', ') + '.' } else { 'Discord and Epic were already not starting with Windows.' }
  "$what Lower priority while Fortnite runs is ticked; it works while MK Tweaks stays in the tray."
}
function Undo-GameReady{
  $file="$env:APPDATA\PCTweaker-gameready.txt"
  if(-not (Test-Path -LiteralPath $file)){ return 'Nothing to undo.' }
  $rows=@(Get-Content -LiteralPath $file)
  $names=@($rows | Where-Object{ $_ -like 'startup|*' } | ForEach-Object{ $_.Substring(8) })
  foreach($x in @(Get-Startup | Where-Object{ $names -contains $_.Name })){ Set-Startup $x $true }
  $apLow.Checked = ($rows -contains 'low|1')
  Remove-Item -LiteralPath $file -Force
  'Put back the way it was.'
}
function Get-OverlayReport{
  $known=@(
    @('^NVIDIA Overlay$|^nvsphelper64$','NVIDIA overlay: in the NVIDIA app open Settings and turn off NVIDIA Overlay.'),
    @('^GameBar$|^GameBarFTServer$','Xbox Game Bar: Windows Settings > Gaming > Game Bar, turn it off.'),
    @('^Discord$','Discord is open. In Discord: User Settings > Game Overlay, turn it off. (MK Tweaks cannot read that switch.)'),
    @('^EOSOverlayRenderer','Epic overlay is running. It belongs to the game, so leave it.'),
    @('^Medal','Medal is recording or overlaying: close it if you do not need clips.'),
    @('^Overwolf','Overwolf overlay: close it if you do not use it.'),
    @('^RTSS$','RivaTuner overlay: close it if you do not need the on-screen numbers.'))
  $names=@(Get-Process | ForEach-Object ProcessName)
  $hit=@($known | Where-Object{ $rx=$_[0]; @($names -match $rx).Count } | ForEach-Object{ $_[1] })
  if($hit.Count){ $hit -join "`r`n" } else { 'No known overlay is running right now. Check again while Fortnite is open.' }
}

# ---------- Automatic Game Mode ----------
# What was changed is written to a file first, so it is still undone if MK Tweaks is restarted mid-game.
function Get-AutoSet{ @(Get-Content "$env:APPDATA\PCTweaker-automode.txt" -ErrorAction SilentlyContinue) }
function Start-AutoGame{
  $state="$env:APPDATA\PCTweaker-automode-active.txt"
  $rows=@('active'); $set=Get-AutoSet
  $pw=@($T | Where-Object{ $_.power })[0]
  if($pw -and ((Test-Applied $pw) -eq $false)){ Apply $pw; $rows+='power' }
  Set-Content -LiteralPath $state -Value $rows
  foreach($nm in @($set | Where-Object{ $_ -like 'close|*' } | ForEach-Object{ $_.Substring(6) })){
    $procs=@(Get-Process -Name $nm -ErrorAction SilentlyContinue); if(-not $procs.Count){ continue }
    $win=@($procs | Where-Object{ $_.MainWindowHandle -ne 0 })
    $path=$null; try{ $path=$(if($win.Count){$win[0].Path}else{$procs[0].Path}) }catch{}
    if($win.Count){ foreach($w in $win){ [void]$w.CloseMainWindow() } }          # asks politely, so the app can save
    elseif($nm -eq 'OneDrive' -or $nm -eq 'PhoneExperienceHost'){ $procs | Stop-Process -Force -ErrorAction SilentlyContinue }
    else{ continue }                                                             # nothing on screen: leave it alone
    if($path){ Add-Content -LiteralPath $state -Value "reopen|$path" }
  }
  Write-Log 'Automatic Game Mode on (Fortnite started)'
}
function Stop-AutoGame{
  $state="$env:APPDATA\PCTweaker-automode-active.txt"
  if(-not (Test-Path -LiteralPath $state)){ return }
  $rows=@(Get-Content -LiteralPath $state)
  Remove-Item -LiteralPath $state -Force
  if($rows -contains 'power'){ $null = Restore-One (@($T | Where-Object{ $_.power })[0]) }
  # opened through Explorer so they do not get MK Tweaks's administrator rights
  foreach($r in @($rows | Where-Object{ $_ -like 'reopen|*' })){ $exe=$r.Substring(7); if(Test-Path -LiteralPath $exe){ Start-Process explorer.exe -ArgumentList ('"' + $exe + '"') } }
  Write-Log 'Automatic Game Mode off (Fortnite closed)'
}

function Clear-Junk{
  $mb = (Get-FolderMB "$env:LOCALAPPDATA\CrashDumps") + (Get-FolderMB "$env:SystemRoot\Minidump")
  Clear-Folder "$env:LOCALAPPDATA\CrashDumps"; Clear-Folder "$env:SystemRoot\Minidump"
  Remove-Item "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache_*.db" -Force -ErrorAction SilentlyContinue
  "Cleared crash dumps (about $mb MB) and thumbnail caches. Windows rebuilds thumbnails as needed."
}

function Invoke-Trim{
  $out=@()
  foreach($vol in @(Get-Volume | Where-Object{ $_.DriveType -eq 'Fixed' -and $_.DriveLetter })){
    try{ Optimize-Volume -DriveLetter $vol.DriveLetter -ReTrim -ErrorAction Stop; $out+="$($vol.DriveLetter): TRIM finished." }
    catch{ $out+="$($vol.DriveLetter): skipped (not an SSD, or not supported)." }
  }
  if($out.Count){ $out -join "`r`n" } else { 'No drives found.' }
}

function New-RestorePoint{
  $rk='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
  $old = try{ (Get-ItemProperty $rk -Name SystemRestorePointCreationFrequency -ErrorAction Stop).SystemRestorePointCreationFrequency }catch{ $null }
  try{
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    Set-ItemProperty $rk -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord
    Checkpoint-Computer -Description ('MK Tweaks ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    'Restore point created. To use it later: Start, type "Create a restore point", then System Restore.'
  }catch{ 'Could not create a restore point: ' + $_.Exception.Message + ' You can make one by hand: Start, type "Create a restore point".' }
  finally{
    if($null -ne $old){ Set-ItemProperty $rk -Name SystemRestorePointCreationFrequency -Value $old -Type DWord -ErrorAction SilentlyContinue }
    else{ Remove-ItemProperty $rk -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
  }
}

function Get-SysInfo{
  $os=Get-CimInstance Win32_OperatingSystem
  $cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
  $mem=@(Get-CimInstance Win32_PhysicalMemory)
  $rated=($mem | Measure-Object Speed -Maximum).Maximum
  $run=($mem | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
  $lines=@()
  $lines+="Windows: $($os.Caption) (build $($os.BuildNumber))"
  $lines+="CPU: $($cpu.Name.Trim()) - $($cpu.NumberOfCores) cores, $($cpu.NumberOfLogicalProcessors) threads"
  $lines+="RAM: $([math]::Round($os.TotalVisibleMemorySize/1MB)) GB"
  if($run -and $rated){
    $lines+="RAM speed: running at $run MHz, rated for $rated MHz"
    if($run -lt $rated){ $lines+="   -> Your RAM is running slower than its rating. XMP / EXPO may be off in the BIOS." }
  }
  foreach($gp in @(Get-CimInstance Win32_VideoController | Where-Object{ $_.Name -notmatch 'Basic|Remote|Virtual' })){
    $dd = if($gp.DriverDate){ $gp.DriverDate.ToString('yyyy-MM-dd') } else { 'unknown' }
    $lines+="Graphics: $($gp.Name) - driver $($gp.DriverVersion), dated $dd"
    if($gp.CurrentRefreshRate){
      $lines+="Display: $($gp.CurrentHorizontalResolution) x $($gp.CurrentVerticalResolution) at $($gp.CurrentRefreshRate) Hz"
      if($gp.CurrentRefreshRate -le 60){ $lines+="   -> If your monitor can do more than 60 Hz, set it in Settings > System > Display > Advanced display. This is one of the biggest free latency fixes." }
    }
  }
  $lines+="   (If the graphics driver is more than 6 months old, check the maker's website for an update.)"
  foreach($dk in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)){ $lines+="Disk: $($dk.FriendlyName) - $($dk.MediaType), $([math]::Round($dk.Size/1GB)) GB" }
  $cd=Get-PSDrive C -ErrorAction SilentlyContinue; if($cd){ $lines+="C: drive free space: $([math]::Round($cd.Free/1GB,1)) GB" }
  $up=(Get-Date)-$os.LastBootUpTime; $lines+="Time since last restart: $([math]::Floor($up.TotalHours)) hours"
  $lines+="Startup apps enabled: $(@(Get-Startup | Where-Object{ -not $_.Off }).Count)"
  $lines -join "`r`n"
}

function Test-DnsSpeed{
  Clear-DnsClientCache -ErrorAction SilentlyContinue
  $servers=[ordered]@{ 'Your current DNS'=$null; 'Cloudflare 1.1.1.1'='1.1.1.1'; 'Google 8.8.8.8'='8.8.8.8'; 'Quad9 9.9.9.9'='9.9.9.9'; 'OpenDNS 208.67.222.222'='208.67.222.222' }
  $sites='www.google.com','www.youtube.com','www.amazon.com','www.wikipedia.org','www.reddit.com'
  $results=@()
  foreach($sv in $servers.Keys){
    $times=@()
    foreach($site in $sites){
      $sw=[Diagnostics.Stopwatch]::StartNew()
      try{
        if($servers[$sv]){ [void](Resolve-DnsName $site -Server $servers[$sv] -Type A -DnsOnly -ErrorAction Stop) }
        else { [void](Resolve-DnsName $site -Type A -DnsOnly -NoHostsFile -ErrorAction Stop) }
        $times+=$sw.ElapsedMilliseconds
      }catch{}
      [Windows.Forms.Application]::DoEvents()
    }
    $avg = if($times.Count){ [math]::Round(($times | Measure-Object -Average).Average) } else { $null }
    $results+=[pscustomobject]@{Name=$sv;Avg=$avg}
  }
  $lines=@()
  foreach($r in $results){ $lines += $(if($null -ne $r.Avg){ "$($r.Name): $($r.Avg) ms" } else { "$($r.Name): no answer" }) }
  $best=@($results | Where-Object{ $null -ne $_.Avg } | Sort-Object Avg)
  if($best.Count){ $lines+=''; $lines+="Fastest: $($best[0].Name). Use the DNS buttons above to switch to it." }
  $lines -join "`r`n"
}

function Test-PingMany{
  $gw=(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
  $targets=[ordered]@{}
  if($gw -and $gw -ne '0.0.0.0'){ $targets["Your router ($gw)"]=$gw }
  $targets['Cloudflare 1.1.1.1']='1.1.1.1'; $targets['Google 8.8.8.8']='8.8.8.8'; $targets['Quad9 9.9.9.9']='9.9.9.9'
  $png=New-Object Net.NetworkInformation.Ping; $lines=@(); $routerAvg=$null
  foreach($tg in $targets.Keys){
    $good=@(); $lost=0
    for($i=0;$i -lt 5;$i++){
      try{ $r=$png.Send($targets[$tg],1000); if($r.Status -eq 'Success'){ $good+=$r.RoundtripTime } else { $lost++ } }catch{ $lost++ }
      [Windows.Forms.Application]::DoEvents()
    }
    if($good.Count){
      $avg=[math]::Round(($good | Measure-Object -Average).Average)
      $lines+="${tg}: $avg ms average, lost $lost of 5"
      if($tg -like 'Your router*'){ $routerAvg=$avg }
    } else { $lines+="${tg}: no reply" }
  }
  if($null -ne $routerAvg -and $routerAvg -gt 15){ $lines+=''; $lines+="Your router answers slowly ($routerAvg ms). That points to Wi-Fi or a weak link inside your home. Try an ethernet cable." }
  $lines -join "`r`n"
}

# ---------- PC health check and before/after snapshot (read-only: nothing here changes your PC) ----------
function Get-PingAvg($ip,$cnt){
  try{
    $png=New-Object Net.NetworkInformation.Ping; $ms=@()
    for($i=0;$i -lt $cnt;$i++){ try{ $r=$png.Send($ip,1000); if($r.Status -eq 'Success'){ $ms += $r.RoundtripTime } }catch{} }
    if($ms.Count){ return [math]::Round(($ms | Measure-Object -Average).Average) } else { return $null }
  }catch{ return $null }
}

function Get-HealthCheck{
  $L=@(); $n=0
  try{
    $mem=@(Get-CimInstance Win32_PhysicalMemory)
    if($mem.Count){
      $rated=($mem | Measure-Object Speed -Maximum).Maximum; $run=($mem | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
      $type = switch([int]$mem[0].SMBIOSMemoryType){ 34 {'DDR5'} 26 {'DDR4'} 24 {'DDR3'} default {'DDR'} }
      $gb = [math]::Round((($mem | Measure-Object Capacity -Sum).Sum)/1GB)
      if($run -and $rated){
        if($run -lt ($rated*0.95)){ $L+="[CHECK] RAM: $gb GB $type is running at $run MHz but is rated for $rated MHz. XMP / EXPO is probably off in the BIOS. That is a BIOS setting you change yourself, so read your motherboard manual first."; $n++ }
        else { $L+="[OK] RAM: $gb GB $type running at $run MHz (rated $rated MHz)." }
      } else { $L+="[INFO] RAM: $gb GB $type (Windows did not report the speed)." }
      if($mem.Count -eq 1){ $L+='[CHECK] RAM: only one memory stick was found. Two sticks (dual channel) are faster in most games.'; $n++ }
      else { $L+="[OK] RAM: $($mem.Count) sticks installed." }
    }
  }catch{ $L+='[INFO] Could not read the RAM details.' }
  try{
    $gpus=@(Get-CimInstance Win32_VideoController | Where-Object{ $_.Name -notmatch 'Basic|Remote|Virtual|Meta' })
    $disc=@($gpus | Where-Object{ $_.Name -match 'NVIDIA|GeForce|Radeon RX|Radeon Pro|Arc ' })
    $integ=@($gpus | Where-Object{ $_.Name -match 'Radeon\(TM\) Graphics|Radeon Graphics|UHD|Iris|Intel\(R\) Graphics' })
    foreach($g in $gpus){
      $L+="[INFO] Graphics: $($g.Name)"
      if($g.DriverDate){
        $days=((Get-Date)-$g.DriverDate).Days
        if($days -gt 180){ $L+="[CHECK] Graphics driver for $($g.Name) is about $([math]::Floor($days/30)) months old. Check the maker's website for a newer one."; $n++ }
        else { $L+="[OK] Graphics driver is recent (about $([math]::Max(0,[math]::Floor($days/30))) months old)." }
      }
    }
    if($disc.Count -and $integ.Count){ $L+="[CHECK] Your PC has a basic graphics chip and a real graphics card. Make sure Fortnite uses the real one: Settings > System > Display > Graphics, add Fortnite, then Options > High performance."; $n++ }
    $rr = ($gpus | Where-Object{ $_.CurrentRefreshRate } | Select-Object -First 1).CurrentRefreshRate
    if($rr){ if($rr -le 60){ $L+="[CHECK] Monitor is set to $rr Hz. If it can do more, set it in Settings > System > Display > Advanced display."; $n++ } else { $L+="[OK] Monitor refresh rate: $rr Hz." } }
  }catch{ $L+='[INFO] Could not read the graphics details.' }
  try{
    $c=Get-PSDrive C -ErrorAction Stop; $tot=$c.Used+$c.Free; $pct=[math]::Round(100*$c.Free/$tot)
    if($pct -lt 15){ $L+="[CHECK] C: drive has only $pct% free ($([math]::Round($c.Free/1GB)) GB). Low space slows Windows and game updates."; $n++ } else { $L+="[OK] C: drive has $pct% free ($([math]::Round($c.Free/1GB)) GB)." }
  }catch{}
  try{
    $up=@(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object{ $_.Status -eq 'Up' })
    $wifi=@($up | Where-Object{ $_.InterfaceDescription -match 'Wi-?Fi|Wireless|802\\.11|WLAN' })
    $eth=@($up | Where-Object{ $_.InterfaceDescription -notmatch 'Wi-?Fi|Wireless|802\\.11|WLAN|Bluetooth' })
    if($eth.Count){ $L+="[OK] Network: wired Ethernet is connected ($($eth[0].LinkSpeed))." }
    elseif($wifi.Count){ $L+='[CHECK] Network: you are on Wi-Fi. A wired Ethernet cable usually gives lower and steadier ping.'; $n++ }
  }catch{}
  $pg = Get-PingAvg '1.1.1.1' 4
  if($null -ne $pg){ if($pg -gt 50){ $L+="[CHECK] Internet: ping to a nearby test server is $pg ms, which is high. Try Ethernet or restarting your router."; $n++ } else { $L+="[OK] Internet: ping to a test server is $pg ms." } }
  else { $L+='[INFO] Internet: the ping test got no reply.' }
  try{
    $pp=(powercfg /getactivescheme | Out-String)
    $pn=[regex]::Match($pp,'\(([^)]+)\)').Groups[1].Value
    if($pn -match 'saver'){ $L+="[CHECK] Power plan is '$pn'. On a desktop, Balanced or High performance is better for games."; $n++ } elseif($pn){ $L+="[OK] Power plan: $pn." }
  }catch{}
  try{
    $os=Get-CimInstance Win32_OperatingSystem; $d=[math]::Floor(((Get-Date)-$os.LastBootUpTime).TotalDays)
    if($d -ge 14){ $L+="[CHECK] Your PC has not been restarted for $d days. A restart can clear slowdowns."; $n++ } else { $L+="[OK] Time since last restart: $d day(s)." }
  }catch{}
  try{
    $sc=@(Get-Startup | Where-Object{ -not $_.Off }).Count
    if($sc -gt 15){ $L+="[CHECK] $sc startup apps are enabled. See the Startup tab."; $n++ } else { $L+="[OK] $sc startup app(s) enabled." }
  }catch{}
  try{
    $pf=Get-PCProfile
    if($pf.RamGB -and $pf.RamGB -le 8){ $L+="[CHECK] Only $($pf.RamGB) GB of RAM. Modern games and Windows want 16 GB. Closing background apps (Close Apps tab) helps a lot on this PC. More RAM is the real fix."; $n++ }
    if($pf.HDD){ $L+='[CHECK] A hard drive (HDD) was found. Games and Windows load much faster from an SSD. Install games on an SSD if you can.'; $n++ }
    if($pf.IntegratedOnly){ $L+='[CHECK] No separate graphics card was found (built-in graphics only). Use the Potato tab at the lowest level and keep the game on low settings.'; $n++ }
    if($pf.Cores -and $pf.Cores -le 4){ $L+="[CHECK] Only $($pf.Cores) CPU cores. Close other programs before gaming (Close Apps tab)."; $n++ }
    if($pf.Laptop){ $L+='[INFO] This looks like a laptop. The Recommended preset skips power tweaks that drain the battery or run hot. Plug in for gaming.' }
  }catch{}
  $L+=''
  if($n){ $L+="$n thing(s) marked [CHECK] may be worth looking at. This check only reads information; it changed nothing." } else { $L+='Nothing needs attention. This check only reads information; it changed nothing.' }
  $L -join "`r`n"
}

$snapFile = "$env:APPDATA\OptimizeV1-snapshot.json"
function Get-Snapshot{
  $os=Get-CimInstance Win32_OperatingSystem
  $used=[math]::Round(($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1MB,1)
  $cpus=@(); for($i=0;$i -lt 3;$i++){ $cpus += (Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average; Start-Sleep -Milliseconds 700 }
  [pscustomobject]@{
    When=(Get-Date).ToString('yyyy-MM-dd HH:mm')
    RamUsedGB=$used
    Processes=@(Get-Process).Count
    CpuPct=[math]::Round(($cpus | Measure-Object -Average).Average)
    PingMs=(Get-PingAvg '1.1.1.1' 4)
    StartupApps=@(Get-Startup | Where-Object{ -not $_.Off }).Count
    TweaksOn=@($script:ap | Where-Object{ $_ -eq $true }).Count
  }
}
function Save-Snapshot{ $s1=Get-Snapshot; $s1 | ConvertTo-Json | Set-Content $snapFile; return $s1 }
function Compare-Snapshot{
  if(-not(Test-Path $snapFile)){ return "No 'before' snapshot yet. Click 'Save BEFORE snapshot' first (ideally before applying tweaks), apply your tweaks, then click this button." }
  $b = Get-Content $snapFile -Raw | ConvertFrom-Json
  $n = Get-Snapshot
  function Row($label,$bv,$nv,$lowerBetter,$unit){
    if($null -eq $bv -or $null -eq $nv){ return ("{0,-26} {1,10} {2,10}   (not measured)" -f $label,$bv,$nv) }
    $dv=[math]::Round($nv-$bv,1)
    $note = if($dv -eq 0){'same'}elseif(($dv -lt 0) -eq $lowerBetter){"better by $([math]::Abs($dv))$unit"}else{"worse by $([math]::Abs($dv))$unit"}
    return ("{0,-26} {1,10} {2,10}   {3}" -f $label,"$bv$unit","$nv$unit",$note)
  }
  $o=@()
  $o+="BEFORE: $($b.When)     NOW: $($n.When)"
  $o+=("{0,-26} {1,10} {2,10}" -f '','Before','Now')
  $o+=Row 'Memory in use (GB)' $b.RamUsedGB $n.RamUsedGB $true ''
  $o+=Row 'Background processes' $b.Processes $n.Processes $true ''
  $o+=Row 'CPU load (%)' $b.CpuPct $n.CpuPct $true '%'
  $o+=Row 'Ping (ms)' $b.PingMs $n.PingMs $true 'ms'
  $o+=Row 'Startup apps' $b.StartupApps $n.StartupApps $true ''
  $o+=("{0,-26} {1,10} {2,10}" -f 'Tweaks that are on',$b.TweaksOn,$n.TweaksOn)
  $o+=''
  $o+='These numbers move around with whatever you have open. For a fair comparison, take both snapshots in similar conditions (same apps open, game closed). They do not measure FPS or input delay; use a tool like CapFrameX or PresentMon, or just play a match.'
  $o -join "`r`n"
}

# ---------- What kind of PC is this? (read-only) ----------
function Get-PCProfile{
  $o=[ordered]@{ Laptop=$false; RamGB=$null; Cores=$null; HDD=$false; IntegratedOnly=$false; Notes=@() }
  try{ $cs=Get-CimInstance Win32_ComputerSystem; $o.RamGB=[math]::Round($cs.TotalPhysicalMemory/1GB)
       if($cs.PCSystemType -eq 2){ $o.Laptop=$true } }catch{}
  try{ if(@(Get-CimInstance Win32_Battery -ErrorAction Stop).Count){ $o.Laptop=$true } }catch{}
  try{ $o.Cores=(Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum }catch{}
  try{ $sd=@(Get-PhysicalDisk -ErrorAction Stop | Where-Object{ $_.MediaType -eq 'HDD' }); if($sd.Count){ $o.HDD=$true } }catch{}
  try{
    $gp=@(Get-CimInstance Win32_VideoController | Where-Object{ $_.Name -notmatch 'Basic|Remote|Virtual|Meta' })
    $disc=@($gp | Where-Object{ $_.Name -match 'NVIDIA|GeForce|Radeon RX|Radeon Pro|Arc ' })
    if($gp.Count -and -not $disc.Count){ $o.IntegratedOnly=$true }
  }catch{}
  $o.Weak = (($o.RamGB -and $o.RamGB -le 8) -or $o.IntegratedOnly -or ($o.Cores -and $o.Cores -le 4) -or $o.HDD)
  [pscustomobject]$o
}

# ---------- Fortnite region test (read-only, approximate) ----------
function Get-TcpMs($h,$cnt){
  $best=$null
  for($i=0;$i -lt $cnt;$i++){
    try{
      $sw=[Diagnostics.Stopwatch]::StartNew(); $c=New-Object Net.Sockets.TcpClient
      $ar=$c.BeginConnect($h,443,$null,$null)
      if($ar.AsyncWaitHandle.WaitOne(1500) -and $c.Connected){ $sw.Stop(); $ms=[int]$sw.ElapsedMilliseconds; if($null -eq $best -or $ms -lt $best){ $best=$ms } }
      $c.Close()
    }catch{}
  }
  return $best
}
function Test-FortRegions{
  $regs=@( @('NA-East (Virginia area)','us-east-1'), @('NA-Central (Ohio area)','us-east-2'), @('NA-West (Oregon area)','us-west-2'),
           @('Europe (Frankfurt area)','eu-central-1'), @('Brazil (Sao Paulo area)','sa-east-1'), @('Asia (Tokyo area)','ap-northeast-1'), @('Oceania (Sydney area)','ap-southeast-2') )
  $rows=@()
  foreach($r in $regs){ $ms=Get-TcpMs ("ec2.{0}.amazonaws.com" -f $r[1]) 3; $rows += [pscustomobject]@{Name=$r[0];Ms=$ms}; [Windows.Forms.Application]::DoEvents() }
  $o=@('Connection time to cloud data centers near each Fortnite region (lower is better):','')
  foreach($r in ($rows | Sort-Object @{e={ if($null -eq $_.Ms){99999}else{$_.Ms} }})){
    if($null -eq $r.Ms){ $o += ("{0,-28} no reply" -f $r.Name) } else { $o += ("{0,-28} {1,5} ms" -f $r.Name,$r.Ms) }
  }
  $o += ''
  $o += 'This is only an APPROXIMATE guide: Epic does not publish its server addresses, so this tests nearby cloud data centers, not Fortnite itself. The real numbers are in Fortnite: Settings > Game > Matchmaking Region (it shows ping per region). Use that list to choose. This test only reads information and changes nothing.'
  $o -join "`r`n"
}

# ---------- Game Tools: GPU choice, frame-time recorder, reports, potato re-apply ----------
$gpuKey  = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$gpuFile = "$env:APPDATA\OptimizeV1-gpu.csv"
$potFile = "$env:APPDATA\OptimizeV1-potato.txt"
$frameBefore = "$env:APPDATA\OptimizeV1-frames-before.json"
$frameAfter  = "$env:APPDATA\OptimizeV1-frames-after.json"

# --- force a game onto the high-performance graphics card (a normal Windows setting; fully undoable) ---
function Set-GpuPref($exe){
  $exe = "$exe".Trim('"',' ')
  if(-not $exe){ return 'No program was chosen.' }
  if($exe -notmatch '\.exe$'){ return 'Pick a program file that ends in .exe.' }
  if(-not (Test-Path -LiteralPath $exe)){ return "That file was not found: $exe" }
  if(-not (Test-Path $gpuKey)){ New-Item -Path $gpuKey -Force | Out-Null }
  $old=$null; try{ $old=(Get-ItemProperty -Path $gpuKey -Name $exe -ErrorAction Stop).$exe }catch{}
  $rows=@(); if(Test-Path $gpuFile){ $rows=@(Import-Csv $gpuFile) }
  if(-not ($rows | Where-Object{ $_.p -eq $exe })){
    $rows += [pscustomobject]@{ p=$exe; o=$(if($null -eq $old){'__none__'}else{"$old"}) }
    $rows | Export-Csv $gpuFile -NoTypeInformation
  }
  Set-ItemProperty -Path $gpuKey -Name $exe -Value 'GpuPreference=2;' -Type String -ErrorAction Stop
  $chk=$null; try{ $chk=(Get-ItemProperty -Path $gpuKey -Name $exe -ErrorAction Stop).$exe }catch{}
  Write-Log ('GPU preference set to High performance for ' + $exe)
  if("$chk" -like '*GpuPreference=2*'){ return "Done. Windows will now run this game on your high-performance graphics card:`r`n$exe`r`nRestart the game for it to take effect. Undo any time with 'Undo GPU settings'." }
  return 'Windows did not keep the setting. Nothing is harmed. Try again or set it by hand in Settings > System > Display > Graphics.'
}
function Restore-GpuPref{
  if(-not (Test-Path $gpuFile)){ return 'There are no GPU settings from this app to undo.' }
  $n=0
  foreach($r in @(Import-Csv $gpuFile)){
    try{
      if($r.o -eq '__none__'){ Remove-ItemProperty -Path $gpuKey -Name $r.p -ErrorAction SilentlyContinue }
      else { Set-ItemProperty -Path $gpuKey -Name $r.p -Value $r.o -Type String -ErrorAction Stop }
      $n++
    }catch{}
  }
  Remove-Item $gpuFile -Force -ErrorAction SilentlyContinue
  Write-Log "Undid GPU settings ($n)"
  return "Undid the GPU setting for $n program(s). They are back to how they were."
}
function Find-FortniteExe{
  try{ $pr=@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue)[0]; if($pr -and $pr.Path){ return $pr.Path } }catch{}
  foreach($c in @("$env:ProgramFiles\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe","${env:ProgramFiles(x86)}\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe")){
    if($c -and (Test-Path -LiteralPath $c)){ return $c }
  }
  return $null
}

# --- frame-time maths (works on PresentMon 1.x and 2.x CSV files) ---
function Measure-Frames($csv){
  $rows=@(Import-Csv $csv)
  if(-not $rows.Count){ return $null }
  $names=@($rows[0].PSObject.Properties.Name)
  $col = @('MsBetweenPresents','msBetweenPresents','FrameTime','frameTime') | Where-Object{ $names -contains $_ } | Select-Object -First 1
  if(-not $col){ return $null }
  $ms=@($rows | ForEach-Object{ $v=0.0; if([double]::TryParse("$($_.$col)",[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v) -and $v -gt 0){ $v } })
  if($ms.Count -lt 30){ return $null }
  $total=($ms | Measure-Object -Sum).Sum
  $sorted=@($ms | Sort-Object -Descending)
  $n1=[math]::Max(1,[int][math]::Floor($sorted.Count*0.01)); $n01=[math]::Max(1,[int][math]::Floor($sorted.Count*0.001))
  $worst1=($sorted | Select-Object -First $n1 | Measure-Object -Average).Average
  $worst01=($sorted | Select-Object -First $n01 | Measure-Object -Average).Average
  $mid=$sorted[[int][math]::Floor($sorted.Count/2)]
  [pscustomobject]@{
    When=(Get-Date).ToString('yyyy-MM-dd HH:mm'); Frames=$ms.Count; Seconds=[math]::Round($total/1000,1)
    AvgFps=[math]::Round(1000*$ms.Count/$total,1); Low1=[math]::Round(1000/$worst1,1); Low01=[math]::Round(1000/$worst01,1)
    Stutters=@($ms | Where-Object{ $_ -gt (2*$mid) -and $_ -gt 25 }).Count
  }
}
function Record-Frames($pmExe,$proc,$secs,$outJson){
  $pmExe="$pmExe".Trim('"',' ')
  if(-not (Test-Path -LiteralPath $pmExe)){ return 'PresentMon was not found. Download the free PresentMon console program, then use Browse to point at it.' }
  $pn=($proc -replace '\.exe$','')
  if(-not @(Get-Process -Name $pn -ErrorAction SilentlyContinue).Count){ return "The game is not running ($proc). Start your game and get into a match or practice first, then click Record." }
  $secs=[int]$secs; if($secs -lt 15){ $secs=15 }; if($secs -gt 300){ $secs=300 }
  $csv=Join-Path $env:TEMP 'OptimizeV1-frames.csv'; Remove-Item $csv -Force -ErrorAction SilentlyContinue
  $help=''; try{ $help=(& $pmExe --help 2>&1 | Out-String) }catch{}
  if($help -match '--process_name'){ $al=@('--process_name',"$pn.exe",'--output_file',"`"$csv`"",'--timed',"$secs",'--terminate_after_timed','--stop_existing_session') }
  else { $al=@('-process_name',"$pn.exe",'-output_file',"`"$csv`"",'-timed',"$secs",'-terminate_after_timed','-stop_existing_session') }
  $p=Start-Process -FilePath $pmExe -ArgumentList $al -PassThru -WindowStyle Hidden
  $t0=Get-Date
  while(-not $p.HasExited -and ((Get-Date)-$t0).TotalSeconds -lt ($secs+20)){ Start-Sleep -Milliseconds 300; [Windows.Forms.Application]::DoEvents() }
  if(-not $p.HasExited){ try{ $p.Kill() }catch{} }
  if(-not (Test-Path $csv)){ return 'PresentMon did not produce a file. It needs to run as administrator (this app does) and a version that matches your Windows. Nothing was changed.' }
  $r=Measure-Frames $csv
  if(-not $r){ return 'The recording had too few frames to measure. Make sure the game was on screen and running during the recording.' }
  $r | ConvertTo-Json | Set-Content $outJson
  try{
    $lab = if($outJson -match "before"){"BEFORE"}elseif($outJson -match "after"){"AFTER"}else{"record"}
    [pscustomobject]@{When=$r.When;Label=$lab;Frames=$r.Frames;Seconds=$r.Seconds;AvgFps=$r.AvgFps;Low1=$r.Low1;Low01=$r.Low01;Stutters=$r.Stutters} | Export-Csv (Join-Path $env:APPDATA 'OptimizeV1-frame-history.csv') -Append -NoTypeInformation
  }catch{}
  return ("Saved. {0} frames over {1} s`r`nAverage: {2} FPS`r`n1% low: {3} FPS`r`n0.1% low: {4} FPS`r`nStutters (frames over twice the normal time): {5}" -f $r.Frames,$r.Seconds,$r.AvgFps,$r.Low1,$r.Low01,$r.Stutters)
}
function Compare-Frames{
  if(-not (Test-Path $frameBefore)){ return "No BEFORE recording yet. Record one first (before applying tweaks), apply your tweaks, then record AFTER." }
  if(-not (Test-Path $frameAfter)){ return 'No AFTER recording yet. Apply your tweaks, play the same kind of match, then click Record AFTER.' }
  $b=Get-Content $frameBefore -Raw | ConvertFrom-Json; $a=Get-Content $frameAfter -Raw | ConvertFrom-Json
  function RowF($lab,$bv,$av,$higherBetter){
    $d=[math]::Round($av-$bv,1)
    $note = if($d -eq 0){'same'}elseif(($d -gt 0) -eq $higherBetter){"better by $([math]::Abs($d))"}else{"worse by $([math]::Abs($d))"}
    return ("{0,-26} {1,10} {2,10}   {3}" -f $lab,$bv,$av,$note)
  }
  $o=@("BEFORE: $($b.When)     AFTER: $($a.When)",("{0,-26} {1,10} {2,10}" -f '','Before','After'))
  $o+=RowF 'Average FPS' $b.AvgFps $a.AvgFps $true
  $o+=RowF '1% low FPS (stutter)' $b.Low1 $a.Low1 $true
  $o+=RowF '0.1% low FPS' $b.Low01 $a.Low01 $true
  $o+=RowF 'Stutters' $b.Stutters $a.Stutters $false
  $o+=''
  $o+='Different maps and fights give different numbers. For a fair test, record the same thing both times (for example the same practice map for the same length of time). Differences of 1 to 3 FPS are noise.'
  $o -join "`r`n"
}

# --- reports (read-only) ---
function Get-BootReport{
  try{
    $ev=@(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational'; Id=100} -MaxEvents 5 -ErrorAction Stop)
  }catch{ return "Windows has no boot-time records on this PC (or the log is turned off), so there is nothing to show." }
  function EvData($e){ $h=@{}; try{ ([xml]$e.ToXml()).Event.EventData.Data | ForEach-Object{ $h[$_.Name]=$_.'#text' } }catch{}; $h }
  $o=@('Recent startups (Windows measures these itself):','')
  foreach($e in $ev){ $d=EvData $e; if($d['BootTime']){ $o += ("{0:yyyy-MM-dd HH:mm}   {1} seconds to start" -f $e.TimeCreated,[math]::Round([double]$d['BootTime']/1000,1)) } }
  try{
    $apps=@(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational'; Id=101} -MaxEvents 40 -ErrorAction Stop)
    $rows=@($apps | ForEach-Object{ $d=EvData $_; if($d['Name']){ [pscustomobject]@{Name=$d['Name'];Sec=[math]::Round([double]$d['TotalTime']/1000,1)} } } | Sort-Object Sec -Descending | Group-Object Name | ForEach-Object{ $_.Group[0] } | Select-Object -First 8)
    if($rows.Count){ $o+=''; $o+='Startup items that slowed Windows down the most:'; foreach($r in $rows){ $o += ("  {0,-40} +{1} s" -f $r.Name,$r.Sec) }; $o+=''; $o+='Turn these off on the Startup page if you do not need them at boot.' }
  }catch{}
  $o -join "`r`n"
}
function Get-GpuMonitor{
  $smi=$null
  try{ $c=Get-Command nvidia-smi -ErrorAction Stop; $smi=$c.Source }catch{}
  if(-not $smi){ foreach($c in @("$env:SystemRoot\System32\nvidia-smi.exe","$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")){ if(Test-Path $c){ $smi=$c; break } } }
  if(-not $smi){ return 'This reads NVIDIA graphics cards only, and the NVIDIA tool (nvidia-smi) was not found. Nothing to show on this PC.' }
  $out=''
  foreach($fld in 'clocks_throttle_reasons.active','clocks_event_reasons.active'){
    try{ $out=(& $smi "--query-gpu=name,temperature.gpu,utilization.gpu,clocks.gr,clocks.max.gr,power.draw,power.limit,$fld" --format=csv,noheader,nounits 2>&1 | Out-String).Trim(); if($out -and $out -notmatch 'not a valid|Invalid|Unable'){ break } }catch{}
  }
  if(-not $out -or $out -match 'not a valid|Invalid|Unable|failed'){ return "Could not read the card: $out" }
  $p=@($out.Split(',') | ForEach-Object{ $_.Trim() })
  if($p.Count -lt 8){ return "Unexpected answer from the NVIDIA tool:`r`n$out" }
  $mask=0; try{ $mask=[Convert]::ToInt64(($p[7] -replace '^0x',''),16) }catch{}
  $why=@(); if($mask -band 0x4){$why+='power limit'}; if($mask -band 0x8){$why+='hardware slowdown'}; if($mask -band 0x20){$why+='heat (software)'}; if($mask -band 0x40){$why+='heat (hardware)'}; if($mask -band 0x80){$why+='power brake'}
  $o=@("Card: $($p[0])","Temperature: $($p[1]) C","Usage: $($p[2]) %","Clock: $($p[3]) of $($p[4]) MHz","Power: $($p[5]) W of $($p[6]) W")
  if($why.Count){ $o+=("Slowed down right now by: " + ($why -join ', ')) } else { $o+='Not being slowed down by heat or power right now.' }
  $o+=''; $o+='Click again while you are in a game for a useful reading (an idle card shows low usage and clocks, which is normal). Around 80 C or lower is fine for most cards.'
  $o -join "`r`n"
}
function Save-PcReport{
  $lines=@('PC TWEAKER REPORT',('Made: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm')),'This file only lists settings and hardware. It has no passwords or personal files.','')
  try{ $os=Get-CimInstance Win32_OperatingSystem; $lines+="Windows: $($os.Caption) $($os.Version)" }catch{}
  try{ $cpu=@(Get-CimInstance Win32_Processor)[0]; $lines+="CPU: $($cpu.Name.Trim()) ($($cpu.NumberOfCores) cores)" }catch{}
  try{ $pf=Get-PCProfile; $lines+="RAM: $($pf.RamGB) GB"; $lines+=("Laptop: " + $pf.Laptop) }catch{}
  try{ foreach($g in @(Get-CimInstance Win32_VideoController)){ $lines+="Graphics: $($g.Name) (driver $($g.DriverVersion))" } }catch{}
  $lines+=''; $lines+='HEALTH CHECK'; try{ $lines+=@((Get-HealthCheck) -split "`r`n") }catch{ $lines+='(could not run)' }
  $lines+=''; $lines+='TWEAKS THAT ARE ON'
  $on=@(); for($k=0;$k -lt $T.Count;$k++){ if($script:ap[$k] -eq $true){ $on += ('  ' + $T[$k].n) } }
  if($on.Count){ $lines+=$on } else { $lines+='  (none)' }
  $lines+=''; $lines+='WHAT THIS APP CHANGED'; try{ $lines+=@((Get-ChangeSummary) -split "`r`n") }catch{ $lines+='(could not read)' }
  try{
    if(Get-FnGame){
      $lv=0; if(Test-Path $fnAutoFile){ try{ $lv=[int](Get-Content $fnAutoFile | Select-Object -First 1) }catch{} }
      $lines+=''; $lines+='FORTNITE SETTINGS FILE'; $lines+=@((Get-FnView $lv) -split "`r`n")
      $lines+=''; $lines+='FORTNITE READINESS'; $lines+=@((Get-FnReady) -split "`r`n")
    }
  }catch{ $lines+='(Fortnite section could not be read)' }
  try{ $lines+=''; $lines+='GPU READING'; $lines+=@((Get-GpuMonitor) -split "`r`n") }catch{}
  $lines+=''; $lines+='RECENT LOG'; try{ if(Test-Path $logFile){ $lines+=@(Get-Content $logFile -Tail 30) } }catch{}
  $dk=[Environment]::GetFolderPath('Desktop'); if(-not $dk -or -not (Test-Path $dk)){ $dk=$env:TEMP }
  $dest=Join-Path $dk 'PC-Tweaker-report.txt'
  $lines | Set-Content -Path $dest -Encoding UTF8
  return "Saved: $dest`r`nYou can send that file to a friend or to me when something looks wrong."
}

# --- potato: remember what was lowered, notice when a game update puts it back ---
function Add-PotatoRec($g,$level){
  $rows=@(); if(Test-Path $potFile){ $rows=@(Get-Content $potFile | Where-Object{ $_ -and -not $_.StartsWith($g.Path + '|') }) }
  $rows += ($g.Path + '|' + $g.Type + '|' + $level)
  $rows | Set-Content $potFile
}
function Remove-PotatoRec($path){
  if(-not (Test-Path $potFile)){ return }
  $rows=@(Get-Content $potFile | Where-Object{ $_ -and -not $_.StartsWith($path + '|') })
  if($rows.Count){ $rows | Set-Content $potFile } else { Remove-Item $potFile -Force -ErrorAction SilentlyContinue }
}
function Get-PotatoReset{
  $bad=@()
  if(-not (Test-Path $potFile)){ return $bad }
  foreach($ln in @(Get-Content $potFile)){
    $p=$ln.Split('|'); if($p.Count -lt 3 -or -not (Test-Path -LiteralPath $p[0])){ continue }
    $txt=@(Get-Content -LiteralPath $p[0])
    $reset=$false
    # Fortnite's Performance mode holds some scalability values at 1, so only 2 or higher counts as "put back"
    if($p[1] -eq 'ue'){ foreach($x in $txt){ if($x -match $UE -and $x -notmatch '=[01]\s*$'){ $reset=$true; break } } }
    elseif($p[1] -eq 'cs2'){ foreach($x in $txt){ if($x -match '^\s*"setting\.shaderquality"\s+"(\d+)"' -and $Matches[1] -ne '0'){ $reset=$true; break } } }
    if($reset){ $bad += [pscustomobject]@{Path=$p[0];Type=$p[1];Level=[int]$p[2]} }
  }
  return $bad
}
function Reapply-Potato{
  $bad=@(Get-PotatoReset)
  if(-not $bad.Count){ return 'Nothing to re-apply: the games you lowered still have their low settings (or you have not used Apply potato yet).' }
  $n=0; foreach($g in $bad){ try{ Set-Potato $g $g.Level; $n++ }catch{} }
  Write-Log "Re-applied potato to $n game file(s)"
  return "Put the low graphics settings back on $n game file(s). Close the game first next time so it does not overwrite them again."
}
function Update-PotatoNotice{
  try{
    $bad=@(Get-PotatoReset)
    if($script:navBtns -and $script:navBtns['Games']){ $script:navBtns['Games'].Text = $(if($bad.Count){'   My games  (!)'}else{'   My games'}) }
    if($script:subBtns -and $script:subBtns['Potato']){ $script:subBtns['Potato'].Text = $(if($bad.Count){'Low graphics  (!)'}else{'Low graphics'}) }
    if($bad.Count -and $ps){ $ps.Text = "A game (or its update) put its graphics settings back ($($bad.Count) file). Open Game Tools and click 'Re-apply potato', or Scan then Apply potato here. Close the game first." }
  }catch{}
}

# ---------- GUI ----------
# Make the window sharp on high-DPI screens instead of letting Windows blur-stretch it.
# Layout sizes below are in 96-DPI pixels; $script:dpi is the screen scale (1.0 = 100%).
$script:dpi = 1.0
try{
  if(-not ('Win.Dpi' -as [type])){ Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -Name Dpi -Namespace Win }
  [void][Win.Dpi]::SetProcessDPIAware()
  $gfx=[Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $script:dpi=[math]::Max(1.0,[math]::Round($gfx.DpiX/96.0,2)); $gfx.Dispose()
}catch{ $script:dpi=1.0 }
function Scale-Px($v){ return [int][math]::Round($v*$script:dpi) }
# The app icon travels inside this script as base64: the launcher extracts the script into
# ProgramData with no .ico file beside it, so it cannot read one off disk. Built by make-icon.ps1;
# only the 16-64 px frames are here, which is all a title bar and a tray slot ever ask for.
$script:AppIcon = $null
try {
  $iconB64 = @'
AAABAAcAEBAAAAEAIABoBAAAdgAAABQUAAABACAAuAYAAN4EAAAYGAAAAQAgAIgJAACWCwAAICAAAAEAIACoEAAAHhUAACgoAAABACAAaBoAAMYlAAAwMAAAAQAgAKglAAAuQAAAQEAAAAEAIAAoQgAA1mUAACgA
AAAQAAAAIAAAAAEAIAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+rRxI/68fQAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+pRdY/6kZ//6tGvf/tB8YAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/qETt/+l
F///qRn//68fEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/58PEP6dEff/ohT//qUWvwAAAAAAAAAA/9/fCPjv7Jb37+ql9+/nIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP+X
DyD/mg///54S//6iFIcAAAAAAAAAAPXs6HD37ur/9+7q//ju6sr/398IAAAAAAAAAAAAAAAAAAAAAAAAAAD/nwAI/5cM//+aD//+nhGfAAAAAAAAAAD16+hQ9+7q//fu6v/37en/9+7qx/jr6ygAAAAAAAAAAAAA
AAAAAAAAAAAAAP6SCvf/lwz//pkOzwAAAAAAAAAAAAAAAPfv60D17Oin9u7q9/fu6v/27ur39u7peP+/LxAAAAAAAAAAAAAAAAD+jgiP/5MK//+XDP/+mg5oAAAAAAAAAAAAAAAAAAAAAPjr6yj37urH9+7q//fu
6v/62Z74/78qGAAAAAAAAAAA/4oAGP6PCPf/kwr//5cM//+aD2AAAAAAAAAAAAAAAAAAAAAA/6sbQPnNgPf37eT/+9iZ//67JkgAAAAAAAAAAAAAAAD/jAVg/48I//+TCv//lwz//poP1/6eEof+oRSv/qQW1/+p
Gf//rRv//7Ae//61IZ8AAAAAAAAAAAAAAAAAAAAAAAAAAP+MBWD/jwj//5MK//+XDP//mg///54S//+iFP//pRf//6kZ//6tG58AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/o0EOP6PCJf+kgnn/5cM//+a
D//+nRH3/qEUn/+kFTAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACgAAAAUAAAAKAAAAAEAIAAAAAAAQAYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAD+qRho/6wb//6vHaf/vx8IAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/58PEP6mFvf/qRn//6wb//+vHyAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+nxNo/6MV//+mF//+qRj3/68fEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAP6dEb//oBP//6MV//6lF7cAAAAAAAAAAAAAAAD06ekY9+3pgPju6pf37+cgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/5oP//+dEf//oBP//qEWaAAAAAAAAAAAAAAAAPfu
66f37ur/9+7q//bt6d0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+lw3n/5oP//+dEf//nxJgAAAAAAAAAAAAAAAA9+7q4vfu6v/37ur/9+7q//Xs6ajv7+8QAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAP6UC9//lw3//5oP//+dEXgAAAAAAAAAAAAAAAD37emA9+7q//fu6v/37uv/9+7q//fu6uf07elIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/pAJ1/+VC///lw3//pkOzwAAAAAAAAAAAAAAAAAA
AAD07+kw9e7pavfu6uf37ur/9+7q//fu6v/27uqf7+/vEAAAAAAAAAAAAAAAAAAAAAD+jQZw/5EJ//+VC///lw3//5kPUAAAAAAAAAAAAAAAAAAAAAAAAAAA7+/vEPbu6p/37ur/9+7q//fu6v/35tL+/r8xfAAA
AAAAAAAAAAAAAP9/AAj+jgbn/5EJ//+VC//+lwzv/5sPQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPbeuV/36dj89+7q//fu6v/8wEbyAAAAAAAAAAAAAAAAAAAAAP6KBHD/jgf//5EJ//+VC//+lg33/psOj/+f
EygAAAAAAAAAAP+qFRj/qRmA/qwa5/6zKv/7zn7/+8xz//65I48AAAAAAAAAAAAAAAAAAAAAAAAAAP6LBYf/jgf//5EJ//+VC///lw3//5oP//+dEf//oBP//6MV//+mF///qRn//6wb//+vHf/+sh63/78fCAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAP+MBWD+jgf3/5EJ//+VC///lw3//5oP//+dEf//oBP//6MV//+mF///qRn//qwat/+fHwgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP+KBTD+jQaX/pAI5/+V
C///lw3//5oP//+dEf//oBP//qMUr/6mFUgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/pEJOP+TC0D/lwtA/5sPQP+fDyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoAAAAGAAAADAAAAABACAAAAAAAAAJAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/6waYP+tG4D/sh8oAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+pRdY/6kZ//+sGv/+rRvv/68fEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD+oxbX/6YY//+pGf//rBr//q0bOAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAP+fEyj/ohT//6QW//+mGP//qRn//6oVGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP+dEYD/nxP//6IU//+k
Fv/+phi/AAAAAAAAAAAAAAAAAAAAAPjr6yj37uuP+O7ql/Xs6DgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP6aDr//nRH//58T//+iFP/+pBZoAAAAAAAAAAAAAAAA9OnpGPfu
6uj37ur/9+7q//bu6vj07+kwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP6YDb//mg///50R//+fE///oxNAAAAAAAAAAAAAAAAA9+zpYPfu6v/37ur/9+7q//fu6v/37urEAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP6VCqf/mA3//5oP//+dEf/+nxRYAAAAAAAAAAAAAAAA9evoUPfu6v/37ur/9+7q//fu6v/37ur/9+7qx/jr6ygAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAP6SCpf/lgv//5gN//+aD//+nBFoAAAAAAAAAAAAAAAA/9/fCPbu6r/37ur/9+7q//fu6v/37ur/9+7q//bu6vf27ul4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP+QCHj/kwr//5YL//+Y
Df/+mQ7PAAAAAAAAAAAAAAAAAAAAAAAAAAD37+tA9u3qWPft6cn37ur/9+7q//fu6v/37ur/9+7qx/jr6ygAAAAAAAAAAAAAAAAAAAAAAAAAAP+KChj+kAn3/5MK//+WC///mA3//5kPUAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAD27ul49u7q9/fu6v/37ur/9+7q//ft5P/7x1LS/78vEAAAAAAAAAAAAAAAAAAAAAD+jgeP/5AJ//+TCv//lgv//pgM7/+aDzAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA+OvrKPfs
5cv37ur/9+7q//fu6v/72Zr//ronaAAAAAAAAAAAAAAAAAAAAAD/igAY/o4H9/+QCf//kwr//5YL//6XDff+mA5IAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/6wZKP6tHM/7zX7/9+3k//ft5P/8yGH//7gmUAAA
AAAAAAAAAAAAAAAAAAAAAAAA/4wEeP+OB///kAn//5MK//+WC///mA3//poP1/6dD3D/nxNA/6MTQP6iF1j+pRe3/6kZ//+sGv//rhz//7Ae//64M//+tSG3AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP6K
BHD/jgf//5AJ//+TCv//lgv//5gN//+aD///nRH//58T//+iFP//pBb//6YY//+pGf//rBr//64c//6wHrf/vx8IAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/jAVg/o4H9/+QCf//kwr//5YL//+Y
Df//mg///50R//+fE///ohT//6QW//+mGP//qRn//qwat/+fHwgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/o0EOP6OBp/+kAjv/5MK//+WC///mA3//5oP//+dEf//nxP//6IU//6k
Fr/+pRdYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/fwAI/pAIWP6SCqf+lgq//pgNp/+ZD4D/nRGA/58TKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAKAAAACAAAABAAAAAAQAgAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFc/NyBWQjlQVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVB
OYBVQTmAVUE5gFVBOYBVQTmAVUE5gFZCOVhVPzowAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFI/OShQPjbXUD0280QzLfA1KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/QTEs8U07NPBSPzflVj87OAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABSPzZ5Tjw07SQaGP8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/yAXFf9LOTLvUj42kgAAAAAAAAAAAAAAAAAAAAAAAAAAU0E3ZUIyLPEaExH/GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgS
D/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/87LSj4Uj42kgAAAAAAAAAAAAAAAFU/NRhRPjbsHBYT/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkT
EP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP9LOjLvVj87OAAAAAAAAAAAUD02tTAjH/8bExH/GxMR/xsTEf8sIBT/XUEa/yMY
Ev8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/yQaF/9SPzflAAAAAAAAAABUQTn2HxcV/xwUEv8cFBL/LSAV/9yT
HP//qxr/yYog/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/MyYi/0w6M/9JNzH/JBoX/xwUEv8cFBL/HBQS/1A+NvNXPzcgVz83IFA+NvMdFRL/HRUS/x0V
Ev+aZRz//6cY//+pGf//qxr/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv9AMSv/TDoz/0w6M/89Lyn/HRUS/x0VEv8dFRL/RzUv8FZCOVBWQjlQRzYv8B4W
E/8eFhP/JhsU/+6YGP//pBb//6cY/9WPHv8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/zUoI/9MOjP/TDoz/0w6M/8kGhf/HhYT/x4WE/87LCf7VUE5eFVC
OmBEMizzIBcU/yAXFP9ZOxn//6AT//+iFf//pBb/cEsd/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/JBoX/0w6M/9MOjP/TDoz/zYoJP8gFxT/IBcU/zss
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
Ne9XQztAAAAAAFNBOes4KST/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/VUA4+E8/PxAAAAAAUT82jEU0LvM0JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/z8wKvpRPje4AAAAAAAAAABfPz8IU0A42jwsJ/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYo
I/82KCP/Nigj/zYoI/85KiX/UkA351U/NRgAAAAAAAAAAAAAAABVPzowU0A37T4uKf83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcp
JP83KST/Nykk/zcpJP83KST/Oism/1A9Nu9UQjlVAAAAAAAAAAAAAAAAAAAAAAAAAABSPzkoVEE310k2MfQ+Lin/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/PS0o/0Q0LfpTQDjqVEM4SAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAU0E3gFNAON5WQjr/UT4271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9
Nu9RPTbvUT0271E9Nu9RPTbvUT0271VCOftUQDjlUz83pE8/PxAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABWPzs4V0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdD
O0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAXz8/CAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACgAAAAoAAAAUAAAAAEAIAAAAAAAABkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABVPzUYV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXPzcgAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVT81GFI9NaFTQDjxUj849Uk4Mu9JODLvSTgy70k4Mu9JODLvSTgy70k4Mu9JODLvSTgy70k4Mu9JODLvSTgy70k4
Mu9JODLvSTgy70k4Mu9JODLvSTgy70k4Mu9JODLvUD0281RAN/ZSPjerUj85KAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAU0E3ZVE9NuwwJCD/HBQS/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8aExH/LiMf/048NO1RPzeAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AABfPz8IUDw2wUAwK/AbFBL/FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8ZEhH/Oisn9FA+NtdPPz8QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUD42pDImIfsYEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgS
D/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8pIBv/Uj43zwAAAAAAAAAAAAAAAAAAAAAAAAAAV0M7QEo4Mu8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkT
EP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/xkTEP8ZExD/GRMQ/z8wKvJUQTptAAAAAAAAAAAAAAAAXz8/CFI+
N+ciGRX/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoT
EP8aExD/GhMQ/xoTEP8cFBH/UD0171c/NyAAAAAAAAAAAFVCOmg/Lyn1GxQR/xsUEf8bFBH/GxQR/xsUEf+LXx3/mWof/003GP8bFBH/GxQR/xsUEf8bFBH/GxQR/xsUEf8bFBH/GxQR/xsUEf8bFBH/GxQR/xsU
Ef8bFBH/GxQR/xsUEf8bFBH/GxQR/xsUEf8eFxP/Myci/zMnIv8iGBX/GxQR/xsUEf8bFBH/GxQR/zMnIv9SPzehAAAAAAAAAABSPjfPKyAc/xwUEv8cFBL/HBQS/xwUEv+udB3//6kZ//+rGv/0pRz/LSEV/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/QDEr/0w6M/9MOjP/RzYv/x0VE/8cFBL/HBQS/xwUEv8hGBX/U0A58QAAAAAAAAAAUkA46yQa
F/8dFRL/HRUS/x0VEv9GMRb//6UX//+nGP//qRn//6sa/z8sFv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/0c2L/9MOjP/TDoz/0w6
M/8vIx7/HRUS/x0VEv8dFRL/HRUS/1RAOPhPPz8QAAAAAFZCOv8eFhP/HhYT/x4WE/8eFhP/qG4c//+kFv//pRf//6cY//mmGv8vIhb/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4W
E/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/9EMy3/TDoz/0w6M/9MOjP/QjIs/x4WE/8eFhP/HhYT/x4WE/9QPjfzVz83IAAAAABWQjr/HxcU/x8XFP8fFxT/HxcU//SZFf//ohX//6QW//+lF/+ocR//HxcU/x8X
FP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/MCQf/0w6M/9MOjP/TDoz/0w6M/8mHBn/HxcU/x8XFP8fFxT/UD4381c/NyAAAAAAVkI6/yAY
Ff8gGBX/IBgV/1A1Gf//nxL//6AT//+iFf//pBb/QS0Y/yAYFf8gGBX/IBgV/yAYFf8gGBX/IBgV/yAYFf8gGBX/IBgV/yAYFf8gGBX/IBgV/yAYFf8gGBX/IBgV/yAYFf8gGBX/IBgV/yEZFv9JODH/TDoz/0w6
M/9MOjP/MiYh/yAYFf8gGBX/IBgV/1E+N/NXPzcgAAAAAFZCOv8hGBX/IRgV/yEYFf+NWRr//50R//+fEv//oBP/6JUY/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/oJeU//fu6v/37ur/u7Ku/yge
G/8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/PjAq/0w6M/9MOjP/TDoz/zgqJf8hGBX/IRgV/yEYFf9RPjfzVz83IAAAAABWQjr/IhkW/yIZFv8iGRb/m2EZ//+bEP//nRH//58S/7x5Gv8iGRb/IhkW/yIZ
Fv8iGRb/IhkW/yIZFv8iGRb/cmlm//fu6v/37ur/9+7q//fu6v+akY7/IhkW/yIZFv8iGRb/IhkW/yIZFv8iGRb/IhkW/zosJ/9MOjP/TDoz/0w6M/8+Lyn/IhkW/yIZFv8iGRb/UT4381c/NyAAAAAAVkI6/yMa
Fv8jGhb/IxoW/5thGf//mQ7//5sQ//+dEf+2dBr/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/66lov/37ur/9+7q//fu6v/37ur/8Ofi/0U7OP8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv83KST/TDoz/0w6
M/9MOjP/QjMs/yMaFv8jGhb/IxoW/1E+N/NXPzcgAAAAAFZCOv8kGhf/JBoX/yQaF/+iZBj//5cN//+ZDv//mxD/w3sZ/yQaF/8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/+OhID/9+7q//fu6v/37ur/9+7q//fu
6//w6OT/h356/yQaF/8kGhf/JBoX/yQaF/8kGhf/OSsm/0w6M/9MOjP/TDoz/z8wKv8kGhf/JBoX/yQaF/9RPjfzVz83IAAAAABWQjr/JRsY/yUbGP8lGxj/h1QZ//+WDP//lw3//5kO/+6RFP8lGxj/JRsY/yUb
GP8lGxj/JRsY/yUbGP8lGxj/Migl/9bNyf/37ur/9+7q//fu6v/37ur/9+7q//fu6v/JwLz/OS4s/yUbGP8lGxj/JRsY/z8vKf9MOjP/TDoz/0w6M/87LSj/JRsY/yUbGP8lGxj/UT4381c/NyAAAAAAVkI6/yYc
Gf8mHBn/JhwZ/107Gv//lAv//5YM//+XDf//mQ7/PSob/yYcGf8mHBn/JhwZ/yYcGf8mHBn/JhwZ/yYcGf8tIh//Z11a/3Ztaf+zq6j/9+7q//fu6v/37ur/9+7q/+rh3f91amj/JhwZ/yYcGf9INzD/TDoz/0w6
M/9MOjP/Nikk/yYcGf8mHBn/JhwZ/1E+N/NXPzcgAAAAAFZCOv8nHRr/Jx0a/ycdGv83Jhr/+Y8M//+UC///lgz//5cN/4hWG/8nHRr/Jx0a/ycdGv8nHRr/Jx0a/ycdGv8nHRr/Jx0a/ycdGv8nHRr/Jx0a/3Vr
aP/q4d3/9+7q//fu6v/37ur/9+7q/72zr/9DODT/TDoz/0w6M/9MOjP/TDoz/zAlIP8nHRr/Jx0a/ycdGv9RPjfzVz83IAAAAABWQjr/KB0a/ygdGv8oHRr/KB0a/71wFP//kgr//5QL//+WDP/ihxL/MCIa/ygd
Gv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/OzAu/72zr//37ur/9+7q//fu6v/37ur/7OLe/6+Wdf9dRzL/TDoz/0Y2L/8oHRr/KB0a/ygdGv8oHRr/UT4381c/NyAAAAAAVkI6/yke
G/8pHhv/KR4b/ykeG/97Sxv//5AJ//+SCv//lAv//5YM/51iGv8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/d2xp/+vh3f/37ur/9+7q//fu6v/37ur//Mhd/25S
MP84KiX/KR4b/ykeG/8pHhv/KR4b/1E+N/NXPzcgAAAAAFZCOv8qHxv/Kh8b/yofG/8qHxv/MiMb/9x+EP//kAn//5IK//+UC//5kw7/bUUc/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yof
G/8qHxv/Kh8b/yofG/89Mi7/xbmw//fu6v/37ur/9+7q//vQev+wgiv/LSEd/yofG/8qHxv/Kh8b/yofG/9RPjfzVz83IAAAAABWQjr/KyAc/ysgHP8rIBz/KyAc/ysgHP9gPRv//48I//+QCf//kgr//5QL//mT
Dv91Shz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/UDkd/+KeIf/8yGv/+eG+//nivv/+vjz/f10m/ysgHP8rIBz/KyAc/ysgHP8rIBz/UUA381c/NyAAAAAAVkI6/ywh
Hf8sIR3/LCEd/ywhHf8sIR3/LCEd/6RhFv//jwj//5AJ//+SCv//lAv//5YM/7FtGf87Kx3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8zJR3/kWQh//SmHP//rhz//7Ae//+yH///syD/0JUl/zMm
Hf8sIR3/LCEd/ywhHf8sIR3/LCEd/1FAN/NXPzcgAAAAAFZCOv8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/t2oU//+PCP//kAn//5IK//+UC///lgz/9JIP/7FuGf9oRR7/LSEd/y0hHf8tIR3/LSEd/1s/
IP+SYSD/6Jkb//+pGf//qxr//60b//+uHP//sB7/6KMh/z0sH/8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf9RQDfzVz83IAAAAABWQjr/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/zYmHv/EcRL//48I//+Q
Cf//kgr//5QL//+WDP//lw3//5kO//+bEP//nRH//58S//+gE///ohX//6QW//+lF///pxj//6kZ//+rGv//rRv/15Qg/0MyH/8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/UkA381c/NyAAAAAAVkI6/y8i
Hv8vIh7/LyIe/y8iHv8vIh7/LyIe/y8iHv8vIh7/LyIe/5haGP/5jQr//5AJ//+SCv//lAv//5YM//+XDf//mQ7//5sQ//+dEf//nxL//6AT//+iFf//pBb//6UX//+nGP//qRn/uH0g/zcoH/8vIh7/LyIe/y8i
Hv8vIh7/LyIe/y8iHv8vIh7/LyIe/1JAN/NXPzcgAAAAAFZCOv8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//Yj4c/8RyFP//kAn//5IK//+UC///lgz//5cN//+ZDv//mxD//50R//+f
Ev//oBP//6IV//+kFv/XjR3/aUkh/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/9SQDfzVz83IAAAAABVQjj7MiUh/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEk
IP8xJCD/TjMf/6tmF//cgRH//5QL//+WDP//lw3//5kO//+bEP//nRH/7pUV/7JzHf9qSCH/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/UkA481c/NyAAAAAAU0E56zco
JP8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/0EuIf9qRR//akYf/2pGH/9qRiD/OCoi/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIl
If8yJSH/MiUh/zIlIf8yJSH/MiUh/1VCOftfPz8IAAAAAFNAOKtAMSv/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zgqJf9UQDjlAAAAAAAAAABUQzhITjo17zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv9HNS/3VEE5fAAAAAAAAAAAAAAAAFNA
OMc+MCn/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/86LCf/U0A34V8/PwgAAAAAAAAAAAAAAABVPzUYVD847DgpJf82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYo
I/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/UT0171Y/OzgAAAAAAAAAAAAAAAAAAAAAAAAAAFNBOmVNOjTwOSom/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcp
JP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP84KiX/STgw9VNAN5IAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAU0E6ZVQ/OOxAMCr/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP8/Lin/Uj827VNBN4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABVPzUYU0A4x1E9Nu9FNC7/QTAr/zorJ/85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/OSol/zkqJf86Kyb/QTAr/0MzLP9MOjLxVEE311I/OSgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABXQztAU0A5oVRBOc9WQTn2VkI6/1ZC
Ov9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VUI5+1RBOc9TPzi1VkI5WAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoAAAAMAAAAGAA
AAABACAAAAAAAAAkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAABVPzUYVUI6YFM/OLVUQTfXVkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZCOv9WQjr/VkI6/1ZC
Ov9WQjr/U0A43lNAOL5VQjpoVz83IAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAXz8/CFE/N4BRPTbsQDAp8ywhHf8kGhj/FhAO/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/IhkW/yogHP89Lij1UD0281E+NppVPzUYAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABXPzcgUD012jkrJvQaExH/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/zElIftPPTTnVj87OAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFU/OjBOPTXqIxoX/xcRD/8XEQ//FxEP/xcR
D/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8dFRP/Sjky61FBNE4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVT81GE89NuceFhP/GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgS
D/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GhMR/0o5MutWPzs4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUT421ycc
Gf8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkS
EP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/x8WE/9PPTbnVT81GAAAAAAAAAAAAAAAAAAAAABUQTldQzMs7hoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoT
EP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8zJyH7UT44mgAA
AAAAAAAAAAAAAAAAAABSQDjrIxkW/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/1Y8Gf9NNRj/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsT
Ef8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/JBoY/ycdGv8cFBL/GxMR/xsTEf8bExH/GxMR/xsTEf8dFBL/UT438VU/NRgAAAAAAAAAAFU/OjBOPDTwHBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/mmge//+r
Gv//rBv/tX0h/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8uIh7/TDoz/0w6M/8/MCr/HRUT/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/QjEs81VCOmAAAAAAAAAAAFVBOXg6Kyf7HBQS/xwUEv8cFBL/HBQS/xwUEv99Uxz//6cY//+pGf//qxr//6wb/31WHv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/yIYFv9MOjP/TDoz/0w6M/9MOjP/PC0n/xwUEv8cFBL/HBQS/xwUEv8cFBL/MCQg/1A9NrUAAAAAAAAAAFM+N6syJiL/HRUT/x0V
E/8dFRP/HRUT/x0VE//cjxr//6YX//+nGP//qRn//6sa/4tgH/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/ygd
Gv9MOjP/TDoz/0w6M/9MOjP/Szky/yEYFv8dFRP/HRUT/x0VE/8dFRP/Kh4c/1E+NtcAAAAAAAAAAFI9N8cuIx7/HhYT/x4WE/8eFhP/HhYT/29KGv//oxX//6QW//+mF///pxj//6kZ/084Gf8eFhP/HhYT/x4W
E/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x8XFP9LOTL/TDoz/0w6M/9MOjP/TDoz/zQnIv8eFhP/HhYT/x4WE/8eFhP/JRsY/1JA
OOsAAAAAAAAAAFJAN88tIR3/HxYT/x8WE/8fFhP/HxYT/8J9Gv//ohT//6MV//+kFv//phf/z4od/x8WE/8fFhP/HxYT/x8WE/8fFhP/HxYT/x8WE/8fFhP/HxYT/x8WE/8fFhP/HxYT/x8WE/8fFhP/HxYT/x8W
E/8fFhP/HxYT/x8WE/8fFhP/HxYT/x8WE/86Kyb/TDoz/0w6M/9MOjP/TDoz/0c2L/8fFhP/HxYT/x8WE/8fFhP/JhsY/1NAOOsAAAAAAAAAAFJAN88uIh7/IBcU/yAXFP8gFxT/IBcU//SYFP//oBP//6IU//+j
Ff//pBb/d1Ac/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8oHhr/TDoz/0w6M/9MOjP/TDoz/0w6
M/8qHxv/IBcU/yAXFP8gFxT/JxwY/1NAOOsAAAAAAAAAAFJAN88vIx//IRgV/yEYFf8hGBX/UTUZ//+dEf//nxL//6AT//+iFP//oxX/MiIX/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/zwz
L/+FfXn/jIN//0M5N/8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/RDQt/0w6M/9MOjP/TDoz/0w6M/8wJCD/IRgV/yEYFf8hGBX/KB0Z/1NAOOsAAAAAAAAAAFJAN88vJB//IhkV/yIZ
Ff8iGRX/jVka//+cEP//nRH//58S//+gE//cjhj/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/V09L//Do5P/37ur/9+7q//fu6v9/dnL/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZ
Ff8iGRX/Pi8o/0w6M/9MOjP/TDoz/0w6M/82KCP/IhkV/yIZFf8iGRX/KR4Z/1NAOOsAAAAAAAAAAFJAOM8vJB//IhkW/yIZFv8iGRb/m2EZ//+aD///nBD//50R//+fEv+2dRv/IhkW/yIZFv8iGRb/IhkW/yIZ
Fv8iGRb/IhkW/yIZFv8pHxz/49rW//fu6v/37ur/9+7q//fu6v/x6OT/RDo4/yIZFv8iGRb/IhkW/yIZFv8iGRb/IhkW/yIZFv8iGRb/OCsl/0w6M/9MOjP/TDoz/0w6M/87LCf/IhkW/yIZFv8iGRb/KR4a/1NA
OOsAAAAAAAAAAFJAOM8wJB//IxoW/yMaFv8jGhb/m2EZ//+ZDv//mg///5wQ//+dEf+2dBr/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv9KQj7/9+7q//fu6v/37ur/9+7q//fu6v/37ur/oJeT/yMa
Fv8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/NCci/0w6M/9MOjP/TDoz/0w6M/9BMSv/IxoW/yMaFv8jGhb/Kh8a/1NAOOsAAAAAAAAAAFJAOM8xJCD/JBoX/yQaF/8kGhf/nGAY//+XDf//mQ7//5oP//+c
EP+2cxr/JBoX/yQaF/8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/8+NTH/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+3q/7yyrv84Liv/JBoX/yQaF/8kGhf/JBoX/yQaF/8kGhf/NSgj/0w6M/9MOjP/TDoz/0w6
M/8+Lyn/JBoX/yQaF/8kGhf/Kh8b/1NAOOsAAAAAAAAAAFJAOM8xJSD/JBsX/yQbF/8kGxf/jlcZ//+WDP//lw3//5kO//+aD//Dehj/JBsX/yQbF/8kGxf/JBsX/yQbF/8kGxf/JBsX/yQbF/8kGxf/wrq2//fu
6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/q4dz/X1ZT/yQbF/8kGxf/JBsX/yQbF/8kGxf/PC0n/0w6M/9MOjP/TDoz/0w6M/85LCb/JBsX/yQbF/8kGxf/KiAb/1NAOOsAAAAAAAAAAFJAOM8yJSH/JRsY/yUb
GP8lGxj/akIZ//+VC///lgz//5cN//+ZDv/iihT/JRsY/yUbGP8lGxj/JRsY/yUbGP8lGxj/JRsY/yUbGP8lGxj/Migl/8K6tv/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q/6ifm/8yKCX/JRsY/yUb
GP8lGxj/QTIs/0w6M/9MOjP/TDoz/0w6M/81KCP/JRsY/yUbGP8lGxj/KyAc/1NAOOsAAAAAAAAAAFNAOM8yJiL/JhwZ/yYcGf8mHBn/PSka//+TCv//lQv//5YM//+XDf//mQ7/Ri4a/yYcGf8mHBn/JhwZ/yYc
Gf8mHBn/JhwZ/yYcGf8mHBn/JhwZ/yYcGf8zKSb/OS8t/1RKR//Wzcn/9+7q//fu6v/37ur/9+7q//fu6v/k29b/YFdU/yYcGf8nHRr/STgw/0w6M/9MOjP/TDoz/0w6M/8wJCD/JhwZ/yYcGf8mHBn/LCAd/1NA
OOsAAAAAAAAAAFNAOM8zJyL/Jx0a/ycdGv8nHRr/Jx0a/+6JDf//kwr//5UL//+WDP//lw3/nGIa/ycdGv8nHRr/Jx0a/ycdGv8nHRr/Jx0a/ycdGv8nHRr/Jx0a/ycdGv8nHRr/Jx0a/ycdGv8uIyD/lYyI//fu
6v/37ur/9+7q//fu6v/37ur/9+7q/6mgnP9ANDD/TDoz/0w6M/9MOjP/TDoz/0w6M/8qHx3/Jx0a/ycdGv8nHRr/LSEe/1NAOOsAAAAAAAAAAFNAOM80JyL/KB0a/ygdGv8oHRr/KB0a/51dGP//kgn//5MK//+V
C///lgz/7o4R/zcnGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/1VLR//Wzsn/9+7q//fu6v/37ur/9+7q//fu6v/m3dj/mIFk/2JLMv9MOjP/TDoz/0Ex
K/8oHRr/KB0a/ygdGv8oHRr/LiEe/1NAOOsAAAAAAAAAAFNAOM81JyP/KR4b/ykeG/8pHhv/KR4b/0gvG///kAn//5IJ//+TCv//lQv//5YM/7BtGf8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/yke
G/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8wJCH/nZOQ//fu6v/37ur/9+7q//fu6v/37ur/9+7q//jGXf9/XzD/TDoz/zQnI/8pHhv/KR4b/ykeG/8pHhv/LyIf/1NAOOsAAAAAAAAAAFNAOM81KCP/Kh8b/yof
G/8qHxv/Kh8b/yofG//DchP//5AJ//+SCf//kwr//5UL//+WDP9tRRz/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/2NZVf/k29f/9+7q//fu
6v/37ur/9+7q//nkxf/urif/Tjsv/yofG/8qHxv/Kh8b/yofG/8qHxv/MCMf/1NBOOsAAAAAAAAAAFNAOM82KST/KyAc/ysgHP8rIBz/KyAc/ysgHP9QNBz/+Y0K//+QCf//kgn//5MK//+VC//0kQ7/WDod/ysg
HP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP9FNyr/79Ce//fu6v/37ur/9+7q//ran///uST/Uj0m/ysgHP8rIBz/KyAc/ysgHP8rIBz/MSQf/1NB
OOsAAAAAAAAAAFNAOM82KST/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/o2EX//+PCP//kAn//5IJ//+TCv//lQv/9JEO/3tPHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysg
HP8rIBz/KyAc/1A5Hf/ooB///7Ae//zDWP/71pj/+9OM//+3KP/Kkyb/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/MSQf/1NBOOsAAAAAAAAAAFNAOM83KiX/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/NCUd/9x9
D///jwj//5AJ//+SCf//kwr//5UL//+WDP+3cBj/Qi4c/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8zJR3/kWQh//SlHP//rRz//68d//+wHv//sh///7Mg/+6pI/9DMh//LCEd/ywh
Hf8sIR3/LCEd/ywhHf8sIR3/MSUg/1NBOOsAAAAAAAAAAFNAOM84KiX/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/LSEd/0MtHf/oggz//48I//+QCf//kgn//5MK//+VC///lgz/+ZQP/6trGv9hQR7/LSEd/y0h
Hf8tIR3/LSEd/y0hHf8tIR3/SjQe/5JiIP/omRv//6kZ//+rGv//rBv//60c//+vHf//sB7/+a4g/2NIJP8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/MiUg/1NBOOsAAAAAAAAAAFNAOM84KiX/LSIe/y0i
Hv8tIh7/LSIe/y0iHv8tIh7/LSIe/y0iHv9LMh3/6IIM//+PCP//kAn//5IJ//+TCv//lQv//5YM//+XDf//mQ7//5oP/9CCGP/Qgxn/0IQa/9CFGv/djxn//6MV//+kFv//phf//6cY//+pGf//qxr//6wb//+t
HP/0qB7/b08j/y0iHv8tIh7/LSIe/y0iHv8tIh7/LSIe/y0iHv8tIh7/MiYh/1NBOOsAAAAAAAAAAFNAOM84KiX/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/RC4e/8p0Ev//jwj//5AJ//+S
Cf//kwr//5UL//+WDP//lw3//5kO//+aD///nBD//50R//+fEv//oBP//6IU//+jFf//pBb//6YX//+nGP//qRn//6sa/+ieHv9bQCH/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/MyYh/1NB
OOsAAAAAAAAAAFNAOM85Kyb/LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/+YWhj/+Y0K//+QCf//kgn//5MK//+VC///lgz//5cN//+ZDv//mg///5wQ//+dEf//nxL//6AT//+i
FP//oxX//6QW//+mF///pxj/xIMf/z8uIf8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//NCci/1NBOesAAAAAAAAAAFNAOM86LCf/MCQg/zAkIP8wJCD/MCQg/zAkIP8wJCD/MCQg/zAk
IP8wJCD/MCQg/zAkIP8wJCD/Ry8g/6xmGP/5jgv//5IJ//+TCv//lQv//5YM//+XDf//mQ7//5oP//+cEP//nRH//58S//+gE///ohT//6MV/9yPG/9oSSH/MCQg/zAkIP8wJCD/MCQg/zAkIP8wJCD/MCQg/zAk
IP8wJCD/MCQg/zAkIP8wJCD/NScj/1NBOesAAAAAAAAAAFM/OL49Lij/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP9GLyD/nl4Z/9B7E///kwr//5UL//+W
DP//lw3//5kO//+aD///nBD//50R/+iSFv+rbx3/Wz0g/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/Nicj/1NBOesAAAAAAAAAAFNAOZZCMiv/MiUg/zIl
IP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/ZEEe/2pFH/92TR3/nGEZ/31RHf9qRyD/Py0f/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIl
IP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/Oy0n/1NAOM8AAAAAAAAAAFVCOmBKNzHzMyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/QzIs/1NA
OZYAAAAAAAAAAFU/NRhUQDn1MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/TTo071RDOEgAAAAAAAAAAAAAAABTPzi+PzAp/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/zQnIv83KST/U0A57V8/PwgAAAAAAAAAAAAAAABVPzowUT428DUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/9LOTHwU0E6ZQAAAAAAAAAAAAAAAAAAAAAAAAAAUj84nUUz
LfY2KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYo
I/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/z4vKf9UQTjPAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFRBOM8/MCr/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcp
JP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Oy0n/1M/N+RPPz8QAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAE8/PxBUQTjPRjQu9zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP9AMCr6UkA33lc/NyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAU0A3klE+N/BCMiv/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/Py8q/1E9
Nu9TPzjBTz8/EAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFU/OjBTQDi+VUE4+Ew6MvFHNi//RDMt/0EwK/9BMCv/QTAr/0EwK/9BMCv/QTAr/0EwK/9BMCv/QTAr/0Ew
K/9BMCv/QTAr/0EwK/9BMCv/QTAr/0EwK/9BMCv/QTAr/0EwK/9BMCv/QTAr/0EwK/9DMyz/RzYv/0o4MfVUQDn1VEE311dDO0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAATz8/EFZCOVhVQTmAUj43q1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+N89RPjfPUT43z1E+
N89QPTa1VUE5gFVCOmhVPzUYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKAAAAEAAAACAAAAAAQAgAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAFU/OjBXQztAVkI5UFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVB
OYBVQTmAVUE5gFVBOYBVQTmAVUE5gFVBOYBVQTmAVUE5gFZCOVhXQztAVj87OAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABWPzs4UT44llJAOOtNOzTwSTgy70QzLfA1KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/9BMSzxSTgy70o5Mu9TQDjxUj43q1RDOEgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFU/OjBQPTfHSzky7zImIf8eFhP/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/HBQS/y4jH/9HNTDvUT833lRDOEgAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE89NpZNOzTwKB4a/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQ
Dv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/xYQDv8WEA7/FhAO/yIZFv9HNTDvTjw2uF8/
PwgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAXz8/CE48Nrg1KCPyFxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8XEQ//FxEP/ywhHvpQPTbTTz8/EAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAXz8/CE48NMYsIR76FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcR
D/8XEQ//FxEP/xcRD/8XEQ//FxEP/xcRD/8XEQ//JRsZ/089NtdPPz8QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFA9NacxJiH2GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgS
D/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgS
D/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8YEg//GBIP/xgSD/8oHhr/UDw2y18/PwgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE49NYU7LSjwGRIQ/xkSEP8ZEhD/GRIQ/xkS
EP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkS
EP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/xkSEP8ZEhD/GRIQ/y4jH/pSPTauAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFU/NRhRPjfxHBQR/xoT
EP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoT
EP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/Sjgy71dDO0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AABRPjiaMych+xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoT
EP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/xoTEP8aExD/GhMQ/yUbGP9SPzfeAAAAAAAA
AAAAAAAAAAAAAAAAAABVPzUYUT438R0UEv8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/z4qFf9dQRr/PisW/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsT
Ef8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/HxYU/ycdGv8iGBX/GxMR/xsTEf8bExH/GxMR/xsTEf8bExH/GxMR/xsT
Ef8bExH/Sjgy71dDO0AAAAAAAAAAAAAAAAAAAAAAVUI6YEIxLPMcFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/5NjHv/5pxv//6sa//+sG//JiiD/LSEV/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/NCcj/0w6M/9MOjP/TDoz/zssJ/8dFRP/HBQS/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/HBQS/zQnI/9SPzehAAAAAAAAAAAAAAAAAAAAAFI9N8csIR3/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/2VFGv//qBj//6kZ//+qGv//qxr//6wb/6dzIP8cFBL/HBQS/xwU
Ev8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8cFBL/KyAc/0w6M/9MOjP/TDoz/0w6
M/9MOjP/NCcj/xwUEv8cFBL/HBQS/xwUEv8cFBL/HBQS/xwUEv8jGRf/UkA46wAAAAAAAAAAAAAAAAAAAABTQDnxIhkV/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv/ckBv//6cY//+oGP//qRn//6oa//+r
Gv/uoR3/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/zwt
J/9MOjP/TDoz/0w6M/9MOjP/TDoz/0s5Mv8eFhP/HRUS/x0VEv8dFRL/HRUS/x0VEv8dFRL/HRUS/1A+NvNXPzcgAAAAAAAAAAAAAAAAVkI6/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/9mRBr//6QW//+l
F///pxj//6gY//+pGf//qhr/9KMb/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0V
E/8dFRP/HRUT/x0VE/88LSj/TDoz/0w6M/9MOjP/TDoz/0w6M/9MOjP/MCQg/x0VE/8dFRP/HRUT/x0VE/8dFRP/HRUT/x0VE/9MOjPvVj87OAAAAAAAAAAAVz83IFA+N/MeFhP/HhYT/x4WE/8eFhP/HhYT/x4W
E/8eFhP/wn4b//+jFv//pBb//6UX//+nGP//qBj//6kZ/7yAH/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4W
E/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/MSUg/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/0QzLf8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/RzYv8FZCOVAAAAAAAAAAAFdDO0BLOTLvHhYT/x4W
E/8eFhP/HhYT/x4WE/8eFhP/RzEX//+hFP//ohX//6MW//+kFv//pRf//6cY//+oGP9POBn/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4W
E/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/yEZFf9LOTL/TDoz/0w6M/9MOjP/TDoz/0w6M/9MOjP/KB4a/x4WE/8eFhP/HhYT/x4WE/8eFhP/HhYT/0IyLPNVQjpgAAAAAAAA
AABXQztASzkz7x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/4xbG///oBP//6EU//+iFf//oxb//6QW//+lF//Jhh3/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8X
FP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8XFP8fFxT/Oism/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/z0uKP8fFxT/HxcU/x8XFP8fFxT/HxcU/x8X
FP9DMizzVUI6YAAAAAAAAAAAV0M7QEs5M+8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP/CfBn//58T//+gE///oRT//6IV//+jFv//pBb/cEsc/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAX
FP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/yAXFP8gFxT/IBcU/ygeGv9MOjP/TDoz/0w6M/9MOjP/TDoz/0w6M/9JNzH/IBcU/yAX
FP8gFxT/IBcU/yAXFP8gFxT/RDIs81VCOmAAAAAAAAAAAFdDO0BLOjPvIRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/6JAV//+eEv//nxP//6AT//+hFP//ohX/+aAX/ykdFv8hGBX/IRgV/yEYFf8hGBX/IRgV/yEY
Ff8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/KB4b/1dOS/9XTkv/LiUj/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/QjIt/0w6M/9MOjP/TDoz/0w6
M/9MOjP/TDoz/yQaF/8hGBX/IRgV/yEYFf8hGBX/IRgV/0QzLPNVQjpgAAAAAAAAAABXQztASzoz7yEYFf8hGBX/IRgV/yEYFf8hGBX/OicX//+cEP//nRH//54S//+fE///oBP//6EU/9WKGv8hGBX/IRgV/yEY
Ff8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/hX15//Do5P/37ur/9+7q//fu6v+TiYb/KB4b/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/yEYFf8hGBX/IRgV/zos
J/9MOjP/TDoz/0w6M/9MOjP/TDoz/0w6M/8pHhv/IRgV/yEYFf8hGBX/IRgV/yEYFf9EMyzzVUI6YAAAAAAAAAAAV0M7QEs6M+8iGRX/IhkV/yIZFf8iGRX/IhkV/2E/Gv//mw///5wQ//+dEf//nhL//58T//+g
E/+obhz/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/eHBr//fu6v/37ur/9+7q//fu6v/37ur/9+7q/6eemv8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZFf8iGRX/IhkV/yIZ
Ff8iGRX/IhkV/yIZFf82KCP/TDoz/0w6M/9MOjP/TDoz/0w6M/9MOjP/MCQg/yIZFf8iGRX/IhkV/yIZFf8iGRX/RDMs81VCOmAAAAAAAAAAAFdDO0BLOjPvIhkW/yIZFv8iGRb/IhkW/yIZFv9hPxr//5kP//+b
D///nBD//50R//+eEv//nxP/f1Qc/yIZFv8iGRb/IhkW/yIZFv8iGRb/IhkW/yIZFv8iGRb/IhkW/yIZFv8iGRb/KR8c//Do5P/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/RDo4/yIZFv8iGRb/IhkW/yIZ
Fv8iGRb/IhkW/yIZFv8iGRb/IhkW/yIZFv8iGRb/MCQg/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/zYoJP8iGRb/IhkW/yIZFv8iGRb/IhkW/0QzLfNVQjpgAAAAAAAAAABXQztASzoz7yMaFv8jGhb/IxoW/yMa
Fv8jGhb/Yj8Z//+YDv//mQ///5sP//+cEP//nRH//54S/4BUHP8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/1hPS//37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q/5mQ
jP8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/yMaFv8jGhb/IxoW/yogHP9MOjP/TDoz/0w6M/9MOjP/TDoz/0w6M/87LSf/IxoW/yMaFv8jGhb/IxoW/yMaFv9FNC3zVUI6YAAAAAAAAAAAV0M7QEw6
M+8kGhf/JBoX/yQaF/8kGhf/JBoX/2I/Gf//lw3//5gO//+ZD///mw///5wQ//+dEf+AUxz/JBoX/yQaF/8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/9mXFn/9+7q//fu6v/37ur/9+7q//fu
6v/37ur/9+7q//fu6v/37ur/lIqH/ysgHf8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/8kGhf/JBoX/yQaF/8rIB3/TDoz/0w6M/9MOjP/TDoz/0w6M/9MOjP/Pi4p/yQaF/8kGhf/JBoX/yQaF/8kGhf/RTQt81VC
OmAAAAAAAAAAAFdDO0BMOjPvJBsX/yQbF/8kGxf/JBsX/yQbF/9iPxn//5YM//+XDf//mA7//5kP//+bD///nBD/lWAb/yQbF/8kGxf/JBsX/yQbF/8kGxf/JBsX/yQbF/8kGxf/JBsX/yQbF/8kGxf/MSgl//fu
6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/Wzcn/UklF/yQbF/8kGxf/JBsX/yQbF/8kGxf/JBsX/yQbF/8kGxf/MSUg/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/zgqJf8kGxf/JBsX/yQb
F/8kGxf/JBsX/0U0LfNVQjpgAAAAAAAAAABXQztATDo07yUbGP8lGxj/JRsY/yUbGP8lGxj/VDca//+VC///lgz//5cN//+YDv//mQ///5sP/712Gf8lGxj/JRsY/yUbGP8lGxj/JRsY/yUbGP8lGxj/JRsY/yUb
GP8lGxj/JRsY/yUbGP+imJX/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//Do5P+Ifnv/JRsY/yUbGP8lGxj/JRsY/yUbGP8lGxj/JRsY/zYoI/9MOjP/TDoz/0w6M/9MOjP/TDoz/0w6
M/80JyL/JRsY/yUbGP8lGxj/JRsY/yUbGP9FNC7zVUI6YAAAAAAAAAAAV0M7QEw6NO8lGxj/JRsY/yUbGP8lGxj/JRsY/y0gGP//lAv//5UL//+WDP//lw3//5gO//+ZD//ciBX/JRsY/yUbGP8lGxj/JRsY/yUb
GP8lGxj/JRsY/yUbGP8lGxj/JRsY/yUbGP8lGxj/LCEe/7yzr//37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q/8nAvP9GPDn/JRsY/yUbGP8lGxj/JRsY/yUbGP87LSj/TDoz/0w6
M/9MOjP/TDoz/0w6M/9MOjP/LiIe/yUbGP8lGxj/JRsY/yUbGP8lGxj/RTQu81VCOmAAAAAAAAAAAFdDO0BMOjTvJhwZ/yYcGf8mHBn/JhwZ/yYcGf8mHBn/7ooO//+UC///lQv//5YM//+XDf//mA7/+ZYR/y4h
Gf8mHBn/JhwZ/yYcGf8mHBn/JhwZ/yYcGf8mHBn/JhwZ/yYcGf8mHBn/JhwZ/yYcGf8mHBn/WlFO/4+Fgf+PhYH/nZOQ/+rh3f/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/8Ojk/4h/e/8mHBn/JhwZ/yYc
Gf8mHBn/QzMs/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/ykeHP8mHBn/JhwZ/yYcGf8mHBn/JhwZ/0U0LvNVQjpgAAAAAAAAAABXQztATDo07yccGf8nHBn/JxwZ/yccGf8nHBn/JxwZ/8p3Ev//kwr//5QL//+V
C///lgz//5cN//+YDv96Thv/JxwZ/yccGf8nHBn/JxwZ/yccGf8nHBn/JxwZ/yccGf8nHBn/JxwZ/yccGf8nHBn/JxwZ/yccGf8nHBn/JxwZ/yccGf86Ly3/vbOv//fu6v/37ur/9+7q//fu6v/37ur/9+7q//fu
6v/37ur/ysC8/0g9Ov8nHBn/LB8c/0w6M/9MOjP/TDoz/0w6M/9MOjP/TDoz/0s5Mv8nHBn/JxwZ/yccGf8nHBn/JxwZ/yccGf9FNC7zVUI6YAAAAAAAAAAAV0M7QE07NO8oHRr/KB0a/ygdGv8oHRr/KB0a/ygd
Gv+dXhj//5IJ//+TCv//lAv//5UL//+WDP//lw3/0H8W/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv92a2j/6+Hd//fu
6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/w6OT/iX98/zstJ/9MOjP/TDoz/0w6M/9MOjP/TDoz/0w6M/9CMiz/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/RjQv81VCOmAAAAAAAAAAAFdDO0BNOzTvKB0a/ygd
Gv8oHRr/KB0a/ygdGv8oHRr/Ry4a//+RCf//kgn//5MK//+UC///lQv//5YM//+XDf9HLxv/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/ygd
Gv8oHRr/KB0a/zswLv+9s6//9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//fu6v/RxsL/Z1ZQ/0w6M/9MOjP/TDoz/0w6M/9MOjP/MyYi/ygdGv8oHRr/KB0a/ygdGv8oHRr/KB0a/0Y0L/NVQjpgAAAAAAAA
AABXQztATTs07ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/ykeGv/KdhL//5EJ//+SCf//kwr//5QL//+VC///lgz/w3cW/ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/yke
Gv8pHhr/KR4a/ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/3dsaP/r4d3/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//ft5P/1yHD/pnss/1I+Mv9MOjP/STgw/ykeGv8pHhr/KR4a/ykeGv8pHhr/KR4a/yke
Gv9HNC/zVUI6YAAAAAAAAAAAV0M7QE07NO8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/e0sb//+QCP//kQn//5IJ//+TCv//lAv//5UL//+WDP9sRRz/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/yke
G/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/KR4b/ykeG/8pHhv/PDEu/8rBvf/37ur/9+7q//fu6v/37ur/9+7q//fu6v/37ur/9+7q//7CRP+wgiv/TDoz/zosJ/8pHhv/KR4b/yke
G/8pHhv/KR4b/ykeG/8pHhv/RzQv81VCOmAAAAAAAAAAAFdDO0BNOzTvKh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/zIjG//uhwz//5AI//+RCf//kgn//5MK//+UC///lQv/6IoR/0kxHP8qHxv/Kh8b/yof
G/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/ioB8//Do5P/37ur/9+7q//fu6v/37ur/9+7q//fu6v/8zG//+bYm/1dC
Mv8tIR3/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/0c1L/NVQjpgAAAAAAAAAABXQztATTs07yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/dEca//+PCP//kAj//5EJ//+SCf//kwr//5QL//+V
C//oihH/OSgb/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/9KPzz/7Ni+//fu6v/37ur/9+7q//fu
6v/37ur//Mhi//+5Jf9ZQyv/Kh8b/yofG/8qHxv/Kh8b/yofG/8qHxv/Kh8b/yofG/9HNS/zVUI6YAAAAAAAAAAAV0M7QE07NO8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP/KdBL//48I//+Q
CP//kQn//5IJ//+TCv//lAv//5UL/9yEE/86KRz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8zJR3/t4Aj//+w
Hv/7zn7/9+3k//fu6v/37ur/+t6y//+4Kf/urCb/Nige/ysgHP8rIBz/KyAc/ysgHP8rIBz/KyAc/ysgHP8rIBz/RzYv81VCOmAAAAAAAAAAAFdDO0BNOzXvLCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywh
Hf8sIR3/UTUc//mMCf//jwj//5AI//+RCf//kgn//5MK//+UC///lQv/7o0Q/25HHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywh
Hf88LB//0I8g//+uHf//rx3//7Ae//63Mv/7zHj//MRa//+1If//tiL/iWMk/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/0c2L/NVQjpgAAAAAAAAAABXQztATTs17ywhHf8sIR3/LCEd/ywh
Hf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf+XWRj//44H//+PCP//kAj//5EJ//+SCf//kwr//5QL//+VC///lgz/pGYa/zsrHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywh
Hf8sIR3/LCEd/zMlHf+RYyH/9KQb//+sG///rRz//64d//+vHf//sB7//7If//+zIP//tCH/sn8m/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf8sIR3/LCEd/ywhHf9HNi/zVUI6YAAAAAAAAAAAV0M7QE47
Ne8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/LSEd/55dF///jgf//48I//+QCP//kQn//5IJ//+TCv//lAv//5UL//+WDP/0kg//q2sa/0syHf8tIR3/LSEd/y0hHf8tIR3/LSEd/y0h
Hf8tIR3/LSEd/y0hHf8tIR3/Qy8e/4peIf/omhv//6kZ//+qGv//qxr//6wb//+tHP//rh3//68d//+wHv//sh//0ZMk/zUnHv8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/LSEd/y0hHf8tIR3/RzYv81VC
OmAAAAAAAAAAAFdDO0BOOzXvLSIe/y0iHv8tIh7/LSIe/y0iHv8tIh7/LSIe/y0iHv8tIh7/LSIe/y0iHv8tIh7/t2oU//+OB///jwj//5AI//+RCf//kgn//5MK//+UC///lQv//5YM//+XDf//mA7/4okV/7dz
Gf+EVh7/aEUe/2hGH/9oRh//aEYf/4laH/+eaB//3I4b//+kFv//pRf//6cY//+oGP//qRn//6oa//+rGv//rBv//60c//+uHf//rx3/6KEg/zwtH/8tIh7/LSIe/y0iHv8tIh7/LSIe/y0iHv8tIh7/LSIe/y0i
Hv8tIh7/LSIe/0c2L/NVQjpgAAAAAAAAAABXQztATjs17y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv+3ahT//44H//+PCP//kAj//5EJ//+SCf//kwr//5QL//+V
C///lgz//5cN//+YDv//mQ///5sP//+cEP//nRH//54S//+fE///oBP//6EU//+iFf//oxb//6QW//+lF///pxj//6gY//+pGf//qhr//6sa//+sG///rRz/1pMh/z0tH/8uIh7/LiIe/y4iHv8uIh7/LiIe/y4i
Hv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv9INi/zVUI6YAAAAAAAAAAAV0M7QE47Ne8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/4pSGf/5jAn//48I//+Q
CP//kQn//5IJ//+TCv//lAv//5UL//+WDP//lw3//5gO//+ZD///mw///5wQ//+dEf//nhL//58T//+gE///oRT//6IV//+jFv//pBb//6UX//+nGP//qBj//6kZ//+qGv//qxr/uH8i/zYnH/8uIh7/LiIe/y4i
Hv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/LiIe/y4iHv8uIh7/SDYv81VCOmAAAAAAAAAAAFdDO0BOOzXvLyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8j
H/8vIx//VDce/+KADf//jwj//5AI//+RCf//kgn//5MK//+UC///lQv//5YM//+XDf//mA7//5kP//+bD///nBD//50R//+eEv//nxP//6AT//+hFP//ohX//6MW//+kFv//pRf//6cY//+oGP/0ohr/kWMg/y8j
H/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/y8jH/8vIx//LyMf/0g3MPNVQjpgAAAAAAAAAABXQztATjs17zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAj
H/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/82Jx//n14Y//SKC///kAj//5EJ//+SCf//kwr//5QL//+VC///lgz//5cN//+YDv//mQ///5sP//+cEP//nRH//54S//+fE///oBP//6EU//+iFf//oxb//6QW//+l
F/+scyH/RTIf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/8wIx//MCMf/zAjH/9JNzDzVUI6YAAAAAAAAAAAVT86MFA+NvAxJCD/MSQg/zEkIP8xJCD/MSQg/zEk
IP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8+LB//klga/+6IDP//kQn//5IJ//+TCv//lAv//5UL//+WDP//lw3//5gO//+ZD///mw///5wQ//+dEf//nhL//58T//+g
E///oRT/+Z8W/718Hf9WPCH/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/STcx81VCOmAAAAAAAAAAAFU/NRhUQDn1MSQg/zEk
IP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/hVEb/7JqF//ihBD//5MK//+UC///lQv//5YM//+XDf//mA7//5kP//+b
D///nBD//50R//SYFP+4dh3/flQh/zcoIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/zEkIP8xJCD/MSQg/0w6NO9UQzhIAAAAAAAA
AAAAAAAAVkI6/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/0EuIP93TBz/n2Eb/59i
G/+fYhv/n2Mc/59jHP+HViD/akcg/0cyIf8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIlIP8yJSD/MiUg/zIl
IP9QPjbwVT86MAAAAAAAAAAAAAAAAFRAOOU3KSX/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIl
If8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIlIf8yJSH/MiUh/zIl
If8yJSH/MiUh/zIlIf8yJSH/VUA4+E8/PxAAAAAAAAAAAAAAAABTQDirQDEr/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/Oywn/1NAN9cAAAAAAAAAAAAAAAAAAAAAVEM4SE06NO8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMm
If8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/zMmIf8zJiH/MyYh/0QzLftUPziEAAAAAAAAAAAAAAAAAAAAAF8/PwhTQDntNykk/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQn
Iv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv80JyL/NCci/zQnIv9SPzfxUj85KAAAAAAAAAAAAAAAAAAAAAAAAAAAVUE5dEg2MfQ1KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/9CMiz6Uz83pAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAF8/PwhTQDntOCol/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUo
I/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/81KCP/NSgj/zUoI/82KST/U0A58VU/NRgAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAVj87OFA9Nus3KST/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYo
I/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/Nigj/zYoI/82KCP/TDky7VFAN2oAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABUQTldTTkz7jcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcp
JP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/Nykk/zcpJP83KST/RTQu8lM+
OJYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFRBNnlNOTPuOSol/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP84KST/STcw8FM/OLEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVEE5XVE9Nus8LCb/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgpJP84KST/OCkk/zgp
JP84KST/OCkk/zgpJP87Kyb/TTkz7lI/N4UAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABWPzs4VEE560o4MfI8LCf/OSol/zkqJf85KiX/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/OSol/zorJ/9HNS/3U0A46lRBOV0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABUQTptVEE58VE9
Nu9GNS7/Py8q/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkqJf85KiX/OSol/zkq
Jf85KiX/OSol/zkqJf85KiX/OSol/zkqJf8+Lin/RDMt/006NPBVQTnyVD84iE8/PxAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAABXQztAVEA5llRBN9dWQjr/VkI6/1M/OPFRPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9
Nu9RPTbvUT0271E9Nu9RPTbvUT0271E9Nu9RPTbvUj838FZCOv9WQjr/U0A43lRAOKtWQjlQXz8/CAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABSPzkoV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdD
O0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFdDO0BXQztAV0M7QFU/OjAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==
'@
  $script:AppIcon = New-Object Drawing.Icon((New-Object IO.MemoryStream(,[Convert]::FromBase64String(($iconB64 -replace '\s','')))))
} catch { $script:AppIcon = $null }   # a bad blob must never stop the app opening
$f = New-Object Windows.Forms.Form
$f.Icon = $script:AppIcon
$f.Text="MK Tweaks v$($script:AppVersion)"; $f.Size=(New-Object Drawing.Size (Scale-Px 980),(Scale-Px 700)); $f.MinimumSize=(New-Object Drawing.Size (Scale-Px 880),(Scale-Px 620)); $f.StartPosition='CenterScreen'
$navP = New-Object Windows.Forms.Panel; $navP.Dock='Left'; $navP.Width=(Scale-Px 214)
$hostP = New-Object Windows.Forms.Panel; $hostP.Dock='Fill'
$t1 = New-Object Windows.Forms.Panel; $t1.Dock='Fill'; $t1.AutoScroll=$true; $t1.Visible=$false; $t1.Text='Tweaks'
$t2 = New-Object Windows.Forms.Panel; $t2.Dock='Fill'; $t2.AutoScroll=$true; $t2.Visible=$false; $t2.Text='Potato'
$t3 = New-Object Windows.Forms.Panel; $t3.Dock='Fill'; $t3.AutoScroll=$true; $t3.Visible=$false; $t3.Text='Services'
$t4 = New-Object Windows.Forms.Panel; $t4.Dock='Fill'; $t4.AutoScroll=$true; $t4.Visible=$false; $t4.Text='Close Apps'
$t5 = New-Object Windows.Forms.Panel; $t5.Dock='Fill'; $t5.AutoScroll=$true; $t5.Visible=$false; $t5.Text='Startup'
$t6 = New-Object Windows.Forms.Panel; $t6.Dock='Fill'; $t6.AutoScroll=$true; $t6.Visible=$false; $t6.Text='Network'
$t9 = New-Object Windows.Forms.Panel; $t9.Dock='Fill'; $t9.AutoScroll=$true; $t9.Visible=$false; $t9.Text='Game Boost'
$t10 = New-Object Windows.Forms.Panel; $t10.Dock='Fill'; $t10.AutoScroll=$true; $t10.Visible=$false; $t10.Text='Game Tools'
$t7 = New-Object Windows.Forms.Panel; $t7.Dock='Fill'; $t7.AutoScroll=$true; $t7.Visible=$false; $t7.Text='Maintenance'
$t8 = New-Object Windows.Forms.Panel; $t8.Dock='Fill'; $t8.AutoScroll=$true; $t8.Visible=$false; $t8.Text='System Info'
$t11 = New-Object Windows.Forms.Panel; $t11.Dock='Fill'; $t11.AutoScroll=$true; $t11.Visible=$false; $t11.Text='Fortnite'
$t12 = New-Object Windows.Forms.Panel; $t12.Dock='Fill'; $t12.AutoScroll=$true; $t12.Visible=$false; $t12.Text='Settings'
$t13 = New-Object Windows.Forms.Panel; $t13.Dock='Fill'; $t13.AutoScroll=$true; $t13.Visible=$false; $t13.Text='Health'
$t14 = New-Object Windows.Forms.Panel; $t14.Dock='Fill'; $t14.AutoScroll=$true; $t14.Visible=$false; $t14.Text='Devices'
$t16 = New-Object Windows.Forms.Panel; $t16.Dock='Fill'; $t16.AutoScroll=$true; $t16.Visible=$false; $t16.Text='Apps'
$t15 = New-Object Windows.Forms.Panel; $t15.Dock='Fill'; $t15.AutoScroll=$true; $t15.Visible=$false; $t15.Text='Controller'

# ----- Tab 1: Tweaks -----
$sbL = New-Object Windows.Forms.Label; $sbL.Text='Search:'; $sbL.Location='10,10'; $sbL.Size='50,20'
$sb = New-Object Windows.Forms.TextBox; $sb.Location='62,7'; $sb.Size='150,24'
$flt = New-Object Windows.Forms.ComboBox; $flt.DropDownStyle='DropDownList'; $flt.Location='218,7'; $flt.Size='130,24'
foreach($x in 'Show all','Active now ([ON])','Has a warning','Needs restart','Safe only [SAFE]','Privacy and cleanup','Danger only [DANGER]'){ [void]$flt.Items.Add($x) }
$flt.SelectedIndex=0
$prs = New-Object Windows.Forms.ComboBox; $prs.DropDownStyle='DropDownList'; $prs.Location='356,7'; $prs.Size='165,24'
foreach($x in 'Safe recommended','Competitive gaming','Recommended for this PC','Old default (all non-optional)','Story mode (max game graphics)'){ [void]$prs.Items.Add($x) }
$prs.SelectedIndex=0
$prb = New-Object Windows.Forms.Button; $prb.Text='Use preset'; $prb.Location='526,5'; $prb.Size='134,28'
$script:cardOk = $false
try{
  Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Windows.Forms;
public class CardGrid : Panel {
  public List<string> Texts = new List<string>();
  public List<bool> Checks = new List<bool>();
  public bool CheckOnClick = true;
  public int CardH = 138, MinW = 290, Gap = 12, Pad = 14;
  int sel = -1;
  public event ItemCheckEventHandler ItemCheck;
  public event EventHandler SelectedIndexChanged;
  public Action<Control,Graphics,Rectangle,int,bool,bool> PaintCard;
  public CardGrid(){ AutoScroll = true; DoubleBuffered = true; ResizeRedraw = true; SetStyle(ControlStyles.Selectable, true); TabStop = true; }
  int Cols(){ int w = ClientSize.Width - 2*Pad; return Math.Max(1, (w + Gap) / (MinW + Gap)); }
  int CardW(){ int c = Cols(); return (ClientSize.Width - 2*Pad - (c-1)*Gap) / c; }
  public Rectangle CardRect(int i){ int c = Cols(); int cw = CardW(); int r = i / c, k = i % c; return new Rectangle(Pad + k*(cw+Gap), Pad + r*(CardH+Gap) + AutoScrollPosition.Y, cw, CardH); }
  public static Rectangle SwitchRect(Rectangle c){ return new Rectangle(c.Right - 62, c.Bottom - 40, 46, 26); }
  void Relayout(){ int rows = (Checks.Count + Cols() - 1) / Cols(); AutoScrollMinSize = new Size(0, rows == 0 ? 0 : Pad*2 + rows*(CardH+Gap) - Gap); Invalidate(); }
  public int Count { get { return Checks.Count; } }
  public int SelectedIndex {
    get { return sel; }
    set { if(value != sel){ sel = value; if(sel >= 0) EnsureVisible(sel); Invalidate(); if(SelectedIndexChanged != null) SelectedIndexChanged(this, EventArgs.Empty); } }
  }
  void EnsureVisible(int i){
    int c = Cols(); int top = Pad + (i / c) * (CardH + Gap); int bottom = top + CardH; int cur = -AutoScrollPosition.Y;
    if(top - Pad < cur) AutoScrollPosition = new Point(0, Math.Max(0, top - Pad));
    else if(bottom + Pad > cur + ClientSize.Height) AutoScrollPosition = new Point(0, bottom + Pad - ClientSize.Height);
  }
  public void BeginUpdate(){ SuspendLayout(); }
  public void EndUpdate(){ ResumeLayout(); Relayout(); }
  public void ClearCards(){ Texts.Clear(); Checks.Clear(); sel = -1; AutoScrollPosition = new Point(0, 0); }
  public void AddCard(string t, bool c){ Texts.Add(t); Checks.Add(c); }
  public bool GetItemChecked(int i){ return i >= 0 && i < Checks.Count && Checks[i]; }
  int HitTest(Point p){
    int c = Cols(); int cw = CardW(); if(cw <= 0) return -1;
    int x = p.X - Pad; int y = p.Y - AutoScrollPosition.Y - Pad; if(x < 0 || y < 0) return -1;
    int k = x / (cw + Gap); int r = y / (CardH + Gap); if(k >= c) return -1;
    if(x - k*(cw+Gap) > cw || y - r*(CardH+Gap) > CardH) return -1;
    int i = r*c + k; return i < Checks.Count ? i : -1;
  }
  protected override void OnResize(EventArgs e){ base.OnResize(e); Relayout(); }
  protected override void OnScroll(ScrollEventArgs se){ base.OnScroll(se); Invalidate(); }
  protected override void OnMouseWheel(MouseEventArgs e){ base.OnMouseWheel(e); Invalidate(); }
  protected override void OnPaint(PaintEventArgs e){
    base.OnPaint(e);
    if(PaintCard == null) return;
    for(int i = 0; i < Checks.Count; i++){
      Rectangle r = CardRect(i);
      if(r.Bottom < 0 || r.Top > ClientSize.Height) continue;
      PaintCard(this, e.Graphics, r, i, Checks[i], i == sel);
    }
  }
  protected override void OnMouseDown(MouseEventArgs e){
    base.OnMouseDown(e); Focus();
    int i = HitTest(e.Location); if(i < 0 || e.Button != MouseButtons.Left) return;
    Rectangle sw = SwitchRect(CardRect(i)); sw.Inflate(10, 8);
    if(CheckOnClick && sw.Contains(e.Location)){
      bool nv = !Checks[i];
      if(ItemCheck != null) ItemCheck(this, new ItemCheckEventArgs(i, nv ? CheckState.Checked : CheckState.Unchecked, Checks[i] ? CheckState.Checked : CheckState.Unchecked));
      Checks[i] = nv;
    }
    if(i == sel) Invalidate(); else SelectedIndex = i;
    Invalidate();
  }
}
"@
  $script:cardOk = $true
}catch{ $script:cardOk = $false }
if($script:cardOk){ $l = New-Object CardGrid; $l.Tag = 'vis' } else { $l = New-Object Windows.Forms.CheckedListBox; $l.Location='10,40'; $l.Size='650,362'; $l.CheckOnClick=$true }
$a = New-Object Windows.Forms.Button; $a.Text='Apply selected'; $a.Location='10,308'; $a.Size='210,36'
$ud = New-Object Windows.Forms.Button; $ud.Text='Undo highlighted tweak'; $ud.Location='225,308'; $ud.Size='210,36'
$u = New-Object Windows.Forms.Button; $u.Text='Undo all changes'; $u.Location='440,308'; $u.Size='220,36'
$pc = New-Object Windows.Forms.ComboBox; $pc.DropDownStyle='DropDownList'; $pc.Location='10,354'; $pc.Size='100,28'
[void]$pc.Items.Add('Gaming'); [void]$pc.Items.Add('Normal'); $pc.SelectedIndex=0
$psave = New-Object Windows.Forms.Button; $psave.Text='Save my selection'; $psave.Location='115,352'; $psave.Size='130,30'
$pload = New-Object Windows.Forms.Button; $pload.Text='Load selection'; $pload.Location='250,352'; $pload.Size='110,30'
$rp = New-Object Windows.Forms.Button; $rp.Text='Create restore point'; $rp.Location='365,352'; $rp.Size='150,30'
$rd = New-Object Windows.Forms.Button; $rd.Text='Refresh desktop'; $rd.Location='520,352'; $rd.Size='140,30'
$exb = New-Object Windows.Forms.Button; $exb.Text='Export selection'; $exb.Location='10,388'; $exb.Size='150,30'
$imb = New-Object Windows.Forms.Button; $imb.Text='Import selection'; $imb.Location='165,388'; $imb.Size='150,30'
$logb = New-Object Windows.Forms.Button; $logb.Text='Open log'; $logb.Location='320,388'; $logb.Size='120,30'
$prv = New-Object Windows.Forms.Button; $prv.Text='Preview changes'; $prv.Location='445,388'; $prv.Size='215,30'
$advCb = New-Object Windows.Forms.CheckBox; $advCb.Location='10,424'; $advCb.Size='650,24'; $advCb.Text='Show advanced tweaks'
$s = New-Object Windows.Forms.Label; $s.Location='10,452'; $s.Size='650,68'
$s.Text='Switch on = change made. Switch off = taken back. Click a card to read about it. Be careful with anything not marked Safe.'

# ===== TWEAKS LOGIC =====
$logFile = "$env:APPDATA\OptimizeV1-log.txt"
$pend = "$env:APPDATA\OptimizeV1-pending.txt"
function Write-Log($m){ try{ Add-Content -Path $logFile -Value ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$m) }catch{} }
$apf = "$env:APPDATA\OptimizeV1-applied.txt"
function Get-AppliedList{ try{ if(Test-Path $apf){ return @(Get-Content $apf) } }catch{}; return @() }
function Add-Applied($nm){ try{ $cur=@(Get-AppliedList); if($cur -notcontains $nm){ ($cur + $nm) | Set-Content $apf } }catch{} }
function Remove-Applied($nm){ try{ $cur=@(Get-AppliedList | Where-Object{ $_ -ne $nm }); if($cur.Count){ $cur | Set-Content $apf } elseif(Test-Path $apf){ Remove-Item $apf -Force } }catch{} }
function Save-Pending($names){
  try{
    $old=@(); if(Test-Path $pend){ $old=@(Get-Content $pend | Select-Object -Skip 1) }
    $all=@($old + $names | Select-Object -Unique)
    (@((Get-Date).ToString('o')) + $all) | Set-Content $pend
  }catch{}
}
function Get-Pending{
  try{
    if(-not(Test-Path $pend)){ return @() }
    $ln=@(Get-Content $pend)
    $stamp=[datetime]::Parse($ln[0],[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)
    $boot=(Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    if($boot -gt $stamp){ Remove-Item $pend -Force -ErrorAction SilentlyContinue; return @() }
    return @($ln | Select-Object -Skip 1)
  }catch{ return @() }
}
# SAFE = no known downside. CAUTION = has a warning. ADVANCED = little proven benefit, or can change how Windows behaves. PERMANENT = cannot be undone.
function Get-Risk($tw){
  if($tw.dg){ return 'DANGER' }
  if($tw.bin -or $tw.temp){ return 'PERMANENT' }
  if($tw.dns){ return 'SAFE' }   # one-time and harmless: websites just look up addresses again
  if($tw.n -match 'little proven benefit|Memory integrity|Nagle|fullscreen optimizations|Hardware GPU|hibernation|OneDrive|background apps|Edge running|Force-close|automatic maintenance|Fast Startup|error reporting'){ return 'ADVANCED' }
  if($tw.w){ return 'CAUTION' }
  return 'SAFE'
}
function Test-SafeTweak($tw){ return (((Get-Risk $tw) -eq 'SAFE') -and (-not $tw.off)) }
$script:ck = New-Object bool[] $T.Count
for($k=0;$k -lt $T.Count;$k++){ $script:ck[$k] = [bool](Test-SafeTweak $T[$k]) }   # starts on the 'Safe recommended' preset
$script:ap = New-Object object[] $T.Count
$script:rec = New-Object bool[] $T.Count
$script:pendNames = @()
$script:vis = @()
$script:building = $false

$script:riskTab = @{ speed=$null; boost=$null }
$script:chips = @{}
function Get-ChipIdx($key){ if($key -eq 'boost'){ return @($script:gbIdx) } else { return @(0..($T.Count-1)) } }
function Set-ChipLook($key){
  try{
    $idx = Get-ChipIdx $key
    $cnt = @{ SAFE=0; CAUTION=0; ADVANCED=0; DANGER=0 }
    foreach($q in $idx){ $r2 = Get-Risk $T[$q]; if($cnt.ContainsKey($r2)){ $cnt[$r2]++ } }
    foreach($b in $script:chips[$key]){
      $nn = ("$($b.Tag)" -split '\|')[1]
      $sel = if($nn -eq 'All'){ -not $script:riskTab[$key] } else { $script:riskTab[$key] -eq $nn.ToUpper() }
      $n = if($nn -eq 'All'){ $idx.Count } else { $cnt[$nn.ToUpper()] }
      $b.Text = "$nn  $n"
      $b.FlatStyle='Flat'; $b.FlatAppearance.BorderSize=0
      $b.BackColor = if($sel){ [Drawing.Color]::FromArgb(0,132,255) } else { [Drawing.Color]::FromArgb(24,27,38) }
      $b.ForeColor = if($sel){ [Drawing.Color]::White } else { [Drawing.Color]::FromArgb(170,178,198) }
    }
  }catch{}
}
function New-ChipBar($key,$x,$y,$w){
  $bar = New-Object Windows.Forms.Panel; $bar.Location=(New-Object Drawing.Point $x,$y); $bar.Size=(New-Object Drawing.Size $w,38)
  $btns=@(); $bx=0
  foreach($nm in 'All','Safe','Caution','Advanced','Danger'){
    $b=New-Object Windows.Forms.Button; $b.Text=$nm; $b.Tag="$key|$nm"; $b.Size=(New-Object Drawing.Size 112,30); $b.Location=(New-Object Drawing.Point $bx,4); $bx+=118
    $b.Add_Click({ param($s2,$e2) $parts=("$($s2.Tag)" -split '\|'); $script:riskTab[$parts[0]] = if($parts[1] -eq 'All'){ $null } else { $parts[1].ToUpper() }; if($parts[0] -eq 'speed'){ Rebuild-List } else { Rebuild-Boost } })
    $bar.Controls.Add($b); $btns += $b
  }
  $script:chips[$key]=$btns
  return $bar
}
function Get-Short($tw){ ($tw.n -replace '^[A-Z]+: ','') }function Get-Tag($tw){ switch($tw.r){ 'now' {'[No restart]'} 'refresh' {'[Refresh desktop]'} default {'[Restart needed]'} } }
function Get-Text($kk){
  $on = if($script:ap[$kk] -eq $true){ if($script:pendNames -contains (Get-Short $T[$kk])){'[ON, restart pending] '}else{'[ON] '} }elseif($script:ap[$kk] -eq $false){'[off] '}elseif($script:rec[$kk]){'[applied earlier] '}else{''}
  $rk = '[' + (Get-Risk $T[$kk]) + '] '
  return ($on + $rk + (Get-Tag $T[$kk]) + ' ' + $T[$kk].n)
}
function Get-Desc($kk){
  $d = $T[$kk].d; if(-not $d){ $d='No description yet.' }
  if($T[$kk].w){ $d += '   WARNING: ' + $T[$kk].w } else { $d += '   No known risks.' }
  # Show what Apply would change right now (first two registry values)
  try{
    $items=$T[$kk].i; if($items -and ($items[0] -isnot [array])){ $items=,$items }
    $n=0; $parts=@()
    foreach($x in $items){
      if($n -ge 2){ $parts += '...'; break }
      $cur = Get-Old $x[0] $x[1]; if($cur -eq '<none>'){ $cur='not set' }
      $parts += ((Split-Path $x[0] -Leaf) + '\' + $x[1] + ': ' + $cur + ' -> ' + $x[2]); $n++
    }
    if($parts.Count){ $d += '   NOW: ' + ($parts -join ';  ') }
  }catch{}
  return $d
}
function Test-Cat($k){
  $n="$($T[$k].n)"
  $g = $n -match '^(GAMING|POTATO):|Game Mode|Game DVR|Game Bar|GPU|fullscreen'
  $net = $n -match '^NETWORK:|Ethernet|Nagle|Wi-?Fi|DNS'
  $priv = $n -match '^(PRIVACY|CLEANUP):|tips|ads|telemetry|background apps'
  $inp = $n -match '^INPUT:|mouse|keyboard|USB|Sticky'
  switch($script:cat){
    'Gaming' { return $g }
    'Network' { return $net }
    'Privacy and debloat' { return $priv }
    'Input and devices' { return $inp }
    'Advanced' { return (@('ADVANCED','DANGER') -contains (Get-Risk $T[$k])) }
    'General' { return (-not ($g -or $net -or $priv -or $inp)) }
    default { return $true }
  }
}
function Rebuild-List{
  $script:building=$true
  try{
    $q=$sb.Text.Trim(); $fl=$flt.SelectedIndex
    $keep=-1; if($l.SelectedIndex -ge 0 -and $l.SelectedIndex -lt $script:vis.Count){ $keep=$script:vis[$l.SelectedIndex] }
    $l.BeginUpdate(); if($script:cardOk){ $l.ClearCards() } else { $l.Items.Clear() }; $script:vis=@(); $hidAdv=0
    for($k=0;$k -lt $T.Count;$k++){
      $txt = Get-Text $k
      if($q){ if(($txt.IndexOf($q,[StringComparison]::OrdinalIgnoreCase) -lt 0) -and (("$($T[$k].d)").IndexOf($q,[StringComparison]::OrdinalIgnoreCase) -lt 0)){ continue } }
      if($fl -eq 1 -and $script:ap[$k] -ne $true){ continue }
      if($fl -eq 2 -and -not $T[$k].w){ continue }
      if($fl -eq 3 -and $T[$k].r -ne 'restart'){ continue }
      if($fl -eq 4 -and (Get-Risk $T[$k]) -ne 'SAFE'){ continue }
      if($fl -eq 5 -and $T[$k].n -notmatch '^(PRIVACY|CLEANUP):'){ continue }
      if($fl -eq 6 -and (Get-Risk $T[$k]) -ne 'DANGER'){ continue }
      if($script:cat -and -not (Test-Cat $k)){ continue }
      if($script:riskTab.speed -and (Get-Risk $T[$k]) -ne $script:riskTab.speed){ continue }
      # Advanced tweaks stay hidden unless you ask for them, they are checked, or they are already on (so you can still undo them)
      if(-not $advCb.Checked -and -not $script:riskTab.speed -and (@('ADVANCED','DANGER') -contains (Get-Risk $T[$k])) -and -not $script:ck[$k] -and $script:ap[$k] -ne $true){ $hidAdv++; continue }
      if($script:cardOk){ $l.AddCard($txt,[bool]$script:ck[$k]) } else { [void]$l.Items.Add($txt,[bool]$script:ck[$k]) }; $script:vis += $k
    }
    if($keep -ge 0){ $pos=[array]::IndexOf($script:vis,$keep); if($pos -ge 0){ $l.SelectedIndex=$pos } }
    $l.EndUpdate()
    $advCb.Text = if($hidAdv){ "Show advanced tweaks ($hidAdv hidden: little proven benefit, or they change how Windows behaves)" } else { 'Show advanced tweaks (little proven benefit, or they change how Windows behaves)' }
  } finally { $script:building=$false }
  try{ Set-ChipLook 'speed' }catch{}
  try{ Rebuild-Boost }catch{}
  try{ Rebuild-FnNet }catch{}
}
function Refresh-Status{
  $script:pendNames = @(Get-Pending)
  $recorded = @(Get-AppliedList)
  for($k=0;$k -lt $T.Count;$k++){
    $script:ap[$k] = Test-Applied $T[$k]
    $script:rec[$k] = $false
    if($null -ne $script:ap[$k]){ $script:ck[$k] = [bool]$script:ap[$k] }
    elseif($recorded -contains $T[$k].n){ $script:rec[$k] = $true; $script:ck[$k] = $true }
  }
  Rebuild-List
}
function Do-Preset($name){
  if($name -like 'Story mode*'){
    Show-Page $gP; Show-Sub $gP $t17
    return 'Story mode: pick your game in the list, close it, then press HIGH graphics.'
  }
  $comp = 'GPU scheduling','power throttling','Lower latency for windowed'
  $pf=$null; $why=''
  if($name -eq 'Recommended for this PC'){
    try{ $pf=Get-PCProfile }catch{ $pf=$null }
    $powerish = 'POWER:','High Performance power plan','Ultimate Performance','USB devices never sleep','power throttling','Wi-Fi adapter','PCIe link','Hardware GPU scheduling','Higher CPU/GPU priority'
    $bits=@(); if($pf){ if($pf.Laptop){$bits+='laptop'}; if($pf.Weak){$bits+='lower-end PC'}; if($pf.RamGB){$bits+="$($pf.RamGB) GB RAM"} }
    $why = if($bits.Count){ ' Detected: ' + ($bits -join ', ') + '.' } else { ' Could not detect the PC type, so only safe tweaks were picked.' }
  }
  for($k=0;$k -lt $T.Count;$k++){
    $tw=$T[$k]; $safe = (Test-SafeTweak $tw)
    $c = switch($name){
      'Safe recommended' { $safe }
      'Competitive gaming' { $safe -or (@($comp | Where-Object{ $tw.n -like "*$_*" }).Count -gt 0) }
      'Recommended for this PC' {
        $isPower = (@($powerish | Where-Object{ $tw.n -like "*$_*" }).Count -gt 0)
        if(-not $pf){ $safe }
        elseif($pf.Laptop){ $safe -and (-not $isPower) }
        elseif($pf.Weak){ $safe }
        else { $safe -or (@($comp | Where-Object{ $tw.n -like "*$_*" }).Count -gt 0) }
      }
      default { -not $tw.off }
    }
    $script:ck[$k] = [bool]$c
  }
  Rebuild-List
  $cnt=@($script:ck | Where-Object{ $_ }).Count
  return "Preset '$name' selected ($cnt checked).$why Click Apply selected to use it. Nothing has changed on your PC yet."
}
# Read-only: lists exactly what Apply would do for the checked tweaks. Changes nothing.
function Get-Preview{
  $L=@(); $n=0; $same=0
  for($k=0;$k -lt $T.Count;$k++){
    if(-not $script:ck[$k]){ continue }
    if($null -ne $script:only -and $script:only -notcontains $k){ continue }
    $tw=$T[$k]
    if($script:ap[$k] -eq $true){ $same++; continue }
    $n++
    $L += ('[' + (Get-Risk $tw) + '] ' + (Get-Short $tw) + '   ' + (Get-Tag $tw))
    if($tw.power){ $L += '    Power plan: switch to High Performance' }
    if($tw.ultimate){ $L += '    Power plan: add and switch to Ultimate Performance' }
    if($tw.wifi){ $L += '    Wi-Fi adapter: turn off "allow the computer to turn off this device"' }
    if($tw.pcie){ $L += '    Power plan: PCIe link power saving off while plugged in' }
    if($tw.ethlat){ foreach($x in @(Get-EthLatencyProps | Where-Object{ $_.DisplayValue -eq 'Enabled' })){ $L += ('    Network card ' + $x.Adapter + '  ' + $x.DisplayName + ':  Enabled  ->  Disabled') } }
    if($tw.qos){ $L += '    Windows QoS policy: tag FortniteClient-Win64-Shipping.exe packets as DSCP 46' }
    if($tw.usbpwr){ $nU=@(Get-UsbPowerItems | Where-Object{ $_.Enable }).Count; $L += ('    USB/HID power management: turn "allow the computer to turn off this device" OFF for ' + $nU + ' device entr' + $(if($nU -eq 1){'y'}else{'ies'}) + ' that have it on') }
    if($tw.eee){ foreach($x in @(Get-EthPowerProps | Where-Object{ $_.DisplayValue -eq 'Enabled' })){ $L += ('    Network card ' + $x.Adapter + '  ' + $x.DisplayName + ':  ' + $x.DisplayValue + '  ->  Disabled') } }
    if($tw.hiber){ $L += '    Hibernation: off (deletes hiberfil.sys)' }
    if($tw.tasks){ $L += '    Scheduled tasks: disable 5 telemetry tasks' }
    if($tw.temp){ $L += '    Delete temp files older than 24 hours (cannot be undone)' }
    if($tw.dns){ $L += '    Flush the DNS cache' }
    if($tw.bin){ $L += '    Empty the Recycle Bin (cannot be undone)' }
    $items=$tw.i; if($items -and ($items[0] -isnot [array])){ $items=,$items }
    foreach($x in $items){
      $cur = Get-Old $x[0] $x[1]; if($cur -eq '<none>'){ $cur = '(not set)' }
      $L += ('    ' + ($x[0] -replace '^HKLM:\\','HKLM\' -replace '^HKCU:\\','HKCU\') + '  ' + $x[1] + ':  ' + $cur + '  ->  ' + $x[2])
    }
    if($tw.w){ $L += '    WARNING: ' + $tw.w }
    $L += ''
  }
  if(-not $n){ return "Nothing to change.`r`n" + $(if($same){ "$same checked tweak(s) are already on." } else { 'No tweaks are checked.' }) }
  $head = "$n tweak(s) would change. $same already on (skipped). Nothing has been changed yet.`r`n`r`n"
  return ($head + ($L -join "`r`n"))
}
function Show-Preview($text){
  $pf = New-Object Windows.Forms.Form; $pf.Text='Preview: what Apply will change'; $pf.Size='860,560'; $pf.StartPosition='CenterParent'; $pf.Icon=$script:AppIcon
  $tb = New-Object Windows.Forms.TextBox; $tb.Multiline=$true; $tb.ReadOnly=$true; $tb.ScrollBars='Both'; $tb.WordWrap=$false; $tb.Dock='Fill'
  $tb.Font = New-Object Drawing.Font('Consolas',9); $tb.Text=$text; $tb.Select(0,0)
  $pf.Controls.Add($tb); [void]$pf.ShowDialog(); $pf.Dispose()
}
function Get-ApplyWarnings{
  $out=@()
  for($k=0;$k -lt $T.Count;$k++){ if($script:ck[$k] -and ($null -eq $script:only -or $script:only -contains $k) -and ($script:ap[$k] -ne $true) -and $T[$k].w){ $out += ('- ' + (Get-Short $T[$k]) + ': ' + $T[$k].w) } }
  return $out
}
function Do-Apply{
  $script:fail=0; $needRestart=@(); $needRefresh=$false; $done=0; $skip=0; $any=0; $tried=@()
  for($k=0;$k -lt $T.Count;$k++){
    if($script:ck[$k] -and ($null -eq $script:only -or $script:only -contains $k)){
      $any++
      if($script:ap[$k] -eq $true){ $skip++; continue }
      try{
        Apply $T[$k]; $done++; $tried += $k
        Write-Log ('Applied: ' + $T[$k].n)
        if(-not ($T[$k].dns -or $T[$k].bin -or $T[$k].temp)){ Add-Applied $T[$k].n }
        if($T[$k].r -eq 'restart'){ $needRestart += (Get-Short $T[$k]) } elseif($T[$k].r -eq 'refresh'){ $needRefresh=$true }
      }catch{ $script:fail++; $tried += $k }
    }
  }
  if($needRefresh){ Update-UserParams }
  if($needRestart.Count){ Save-Pending $needRestart }
  Refresh-Status
  # ---- verify: read every tweak back from Windows; try once more for any that did not stick ----
  $bad = @($tried | Where-Object{ $script:ap[$_] -eq $false })
  if($bad.Count){
    foreach($k in $bad){ try{ Apply $T[$k]; Write-Log ('Retried: ' + $T[$k].n) }catch{} }
    if($needRefresh){ Update-UserParams }
    Refresh-Status
    $bad = @($tried | Where-Object{ $script:ap[$_] -eq $false })
  }
  $okN  = @($tried | Where-Object{ $script:ap[$_] -eq $true }).Count
  $unkN = @($tried | Where-Object{ $null -eq $script:ap[$_] }).Count
  $unkNames = @($tried | Where-Object{ $null -eq $script:ap[$_] } | ForEach-Object{ Get-Short $T[$_] })
  foreach($k in $bad){ Write-Log ('Did not stick: ' + $T[$k].n); Remove-Applied $T[$k].n }
  Write-Log ("Verified after apply: $okN confirmed on, $($bad.Count) did not stick, $unkN cannot be read back")
  if(-not $any){ return 'Nothing is checked.' }
  if(-not $tried.Count){ return "Everything checked is already on ($skip confirmed). Nothing needed to change. You can close the app." }
  $msg = "Applied $($tried.Count) tweak(s) and checked them: $okN confirmed ON in Windows."
  if($skip){ $msg += " $skip more were already on." }
  if($unkN){ $msg += " $unkN could not be double-checked: " + ($unkNames -join '; ') + ". Windows gives this app no way to read those settings back (or they are one-time actions like flushing DNS), so they are not confirmed, but they were applied and nothing failed. Undo all changes still reverses the ones that can be undone." }
  if($bad.Count){
    $msg += " DID NOT STICK ($($bad.Count)), even after a second try: " + (($bad | ForEach-Object{ Get-Short $T[$_] }) -join '; ') + '. Windows blocked them or something put them back. The rest are fine.'
  } else { $msg += ' Nothing failed.' }
  if($needRestart.Count){ $msg += " RESTART NEEDED to finish: $($needRestart -join '; ')." }
  elseif($needRefresh){ $msg += ' Click Refresh desktop to finish the appearance changes.' }
  if(-not $bad.Count){ $msg += ' You can close the app now.' }
  return $msg
}
# Tweaks this app applied before that are now OFF again (Windows or an update put them back)
function Get-LostTweaks{
  $names=@(); $recd=@(Get-AppliedList)
  for($k=0;$k -lt $T.Count;$k++){
    if(($recd -contains $T[$k].n) -and ($script:ap[$k] -eq $false)){ $names += (Get-Short $T[$k]); $script:ck[$k] = $true }
  }
  return $names
}
function Do-UndoOne($kk){
  $tw=$T[$kk]
  $r = Restore-One $tw
  if(-not $r){ return ("Nothing to undo for '" + (Get-Short $tw) + "': this app has no saved original value for it (it was never applied here, or it was already on before).") }
  Write-Log ('Undid: ' + $tw.n)
  Remove-Applied $tw.n
  $m = "Undid: " + (Get-Short $tw) + '.'
  if($tw.r -eq 'restart'){ Save-Pending @('Undo: ' + (Get-Short $tw)); $m += ' Restart your PC to finish.' }
  elseif($tw.r -eq 'refresh'){ $m += ' Click Refresh desktop (or sign out) to finish.' }
  Refresh-Status
  return $m
}
function Do-UndoAll{
  $rst=@()
  if(Test-Path $bk){
    $rows=@(Import-Csv $bk)
    foreach($tw in $T){ if($tw.r -eq 'restart' -and @(Get-UndoRows $tw $rows).Count){ $rst += ('Undo: ' + (Get-Short $tw)) } }
  }
  $m = Restore
  try{ if(Test-Path $gpuFile){ $null = Restore-GpuPref } }catch{}
  Write-Log 'Undid all changes'
  try{ if(Test-Path $apf){ Remove-Item $apf -Force } }catch{}
  if($rst.Count){ Save-Pending $rst }
  Refresh-Status
  return ($m + ' Click Refresh desktop, or restart if a restart-needed tweak was applied, to finish reversing.')
}
function Export-Selection($path){
  $names=@(); for($k=0;$k -lt $T.Count;$k++){ if($script:ck[$k]){ $names += $T[$k].n } }
  $names | Set-Content $path
  return $names.Count
}
function Import-Selection($path){
  $saved=@(Get-Content $path); $n=0
  for($k=0;$k -lt $T.Count;$k++){ $on=($saved -contains $T[$k].n); $script:ck[$k]=[bool]$on; if($on){ $n++ } }
  Rebuild-List
  return $n
}
# ===== END TWEAKS LOGIC =====

Rebuild-List
$script:swKk=-1; $script:swOn=$false
$swT = New-Object Windows.Forms.Timer; $swT.Interval=40
$swT.Add_Tick({
  $swT.Stop(); $kk=$script:swKk
  try{
    if($kk -lt 0){ return }
    if($script:swOn){
      $script:ck[$kk]=$true; $script:only=@($kk)
      try{ if(Confirm-ApplyFlow $s){ $s.Text = Invoke-Busy "Turning it on..." { Do-Apply } } else { $script:ck[$kk]=$false } } finally { $script:only=$null }
    } else {
      $script:ck[$kk]=$false
      $s.Text = Do-UndoOne $kk
    }
    Refresh-Status
  }catch{ $s.Text='Could not change it: ' + $_.Exception.Message; try{ Refresh-Status }catch{} }
  finally{ $script:swKk=-1 }
})
$l.Add_ItemCheck({ param($sender,$e) if($script:building -or $script:swKk -ge 0){ return }; $script:swKk=$script:vis[$e.Index]; $script:swOn=("$($e.NewValue)" -eq 'Checked'); $swT.Start() })
function Get-Impact($tw){
  $n = "$($tw.n)"
  if($n -match '^(SERVICES|PRIVACY|CLEANUP):'){ return 1 }
  if($n -match 'priority|timer|scheduling|latency|throttl|USB|Ethernet|Nagle|mouse|power plan|Game Mode|GPU|queue|Multiplane|Fast Startup'){ return 3 }
  if($n -match 'tips|ads|animation|transparency|search|hibernation|shutdown|Sticky|startup app'){ return 1 }
  return 2
}
if($script:cardOk){
  $script:cfTitle = New-Object Drawing.Font('Segoe UI Semibold',10)
  $script:cfBody  = New-Object Drawing.Font('Segoe UI',9)
  $script:cfTag   = New-Object Drawing.Font('Segoe UI Semibold',8.5)
  $l.PaintCard = [Action[Windows.Forms.Control,Drawing.Graphics,Drawing.Rectangle,int,bool,bool]]{
    param($ctl,$g,$r,$i,$on,$sel)
    try{
      $visArr = @((Get-Variable -Name ([string]$ctl.Tag) -Scope Script).Value)
      if($i -ge $visArr.Count){ return }
      $k=$visArr[$i]; $tw=$T[$k]
      $fg=[Drawing.Color]::FromArgb(238,240,247); $mut=[Drawing.Color]::FromArgb(150,158,180)
      $g.SmoothingMode='AntiAlias'
      $rr = {
        param($rect,$rad)
        $gp = New-Object Drawing.Drawing2D.GraphicsPath; $dd=$rad*2
        $gp.AddArc($rect.X,$rect.Y,$dd,$dd,180,90); $gp.AddArc($rect.Right-$dd,$rect.Y,$dd,$dd,270,90); $gp.AddArc($rect.Right-$dd,$rect.Bottom-$dd,$dd,$dd,0,90); $gp.AddArc($rect.X,$rect.Bottom-$dd,$dd,$dd,90,90); $gp.CloseFigure()
        return $gp
      }
      $path = & $rr (New-Object Drawing.Rectangle(($r.X),($r.Y),($r.Width-1),($r.Height-1))) 7
      $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(7,7,10))),$path)
      $pen = if($sel){ New-Object Drawing.Pen ([Drawing.Color]::FromArgb(0,132,255)),1.6 } else { New-Object Drawing.Pen ([Drawing.Color]::FromArgb(34,36,48)),1 }
      $g.DrawPath($pen,$path)
      $tf = [Windows.Forms.TextFormatFlags]::EndEllipsis -bor [Windows.Forms.TextFormatFlags]::NoPrefix -bor [Windows.Forms.TextFormatFlags]::Left -bor [Windows.Forms.TextFormatFlags]::NoPadding
      $df = $tf -bor [Windows.Forms.TextFormatFlags]::WordBreak
      # top-right badge
      $badge=''; $bc=$mut
      if($script:ap[$k] -eq $true){ $badge = if($script:pendNames -contains (Get-Short $tw)){ 'Restart' } else { 'ON' }; $bc=[Drawing.Color]::FromArgb(60,205,130) }
      elseif($tw.r -eq 'restart'){ $badge='Restart' }
      $bw = 0
      if($badge){ $bw = [Windows.Forms.TextRenderer]::MeasureText($g,$badge,$script:cfTag).Width; [Windows.Forms.TextRenderer]::DrawText($g,$badge,$script:cfTag,(New-Object Drawing.Rectangle(($r.Right-$bw-18),($r.Y+14),($bw+6),18)),$bc,$tf) }
      $nm = Get-Short $tw; $titW = $r.Width-40-$bw
      $tH = [Windows.Forms.TextRenderer]::MeasureText($g,$nm,$script:cfTitle,(New-Object Drawing.Size($titW,0)),([Windows.Forms.TextFormatFlags]::WordBreak -bor [Windows.Forms.TextFormatFlags]::NoPadding -bor [Windows.Forms.TextFormatFlags]::NoPrefix)).Height
      $tLines = if($tH -gt 24){ 2 } else { 1 }
      [Windows.Forms.TextRenderer]::DrawText($g,$nm,$script:cfTitle,(New-Object Drawing.Rectangle(($r.X+16),($r.Y+13),$titW,(18*$tLines+2))),$fg,$df)
      $dy = 13 + 18*$tLines + 7
      [Windows.Forms.TextRenderer]::DrawText($g,"$($tw.d)",$script:cfBody,(New-Object Drawing.Rectangle(($r.X+16),($r.Y+$dy),($r.Width-32),31)),$mut,$df)
      # bottom row: dot + risk, impact bars + word
      $risk = Get-Risk $tw
      $rc = switch($risk){ 'SAFE' {[Drawing.Color]::FromArgb(60,205,130)} 'CAUTION' {[Drawing.Color]::FromArgb(240,190,60)} 'ADVANCED' {[Drawing.Color]::FromArgb(240,150,60)} default {[Drawing.Color]::FromArgb(240,85,85)} }
      $sr = [CardGrid]::SwitchRect($r)
      $cy = $sr.Y + 11
      $g.FillEllipse((New-Object Drawing.SolidBrush $rc),($r.X+16),($cy-4),8,8)
      $label = ($risk.Substring(0,1) + $risk.Substring(1).ToLower())
      $lw = [Windows.Forms.TextRenderer]::MeasureText($g,$label,$script:cfTag).Width - 4
      [Windows.Forms.TextRenderer]::DrawText($g,$label,$script:cfTag,(New-Object Drawing.Rectangle(($r.X+29),($cy-9),($lw+8),18)),$fg,$tf)
      $imp = Get-Impact $tw
      $bx = $r.X + 29 + $lw + 16
      $barOn = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(176,150,245)); $barOff = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(58,56,84))
      for($q=0;$q -lt 3;$q++){ $hh=8+$q*4; $br = if($q -lt $imp){ $barOn } else { $barOff }; $g.FillRectangle($br,($bx+$q*6),($cy+8-$hh),3,$hh) }
      $iw = switch($imp){ 3 {'High'} 2 {'Medium'} default {'Low'} }
      [Windows.Forms.TextRenderer]::DrawText($g,$iw,$script:cfTag,(New-Object Drawing.Rectangle(($bx+22),($cy-9),64,18)),$fg,$tf)
      # square-ish switch
      $swp = & $rr $sr 6
      $swC = if($on){ [Drawing.Color]::FromArgb(0,132,255) } else { [Drawing.Color]::FromArgb(40,42,56) }
      $g.FillPath((New-Object Drawing.SolidBrush $swC),$swp)
      $g.DrawPath((New-Object Drawing.Pen ([Drawing.Color]::FromArgb(62,66,86)),1),$swp)
      $kx = if($on){ $sr.Right-19 } else { $sr.X+3 }
      $kp = & $rr (New-Object Drawing.Rectangle($kx,($sr.Y+3),16,($sr.Height-6))) 4
      $kc = if($on){ [Drawing.Color]::White } else { [Drawing.Color]::FromArgb(150,150,168) }
      $g.FillPath((New-Object Drawing.SolidBrush $kc),$kp)
    }catch{}
  }
}
$stripL = New-Object Windows.Forms.Label; $stripL.Dock='Right'; $stripL.Width=260; $stripL.TextAlign='MiddleRight'; $stripL.Font=New-Object Drawing.Font('Segoe UI',9)
$script:stripCpu = $null
try{ $script:stripCpu = New-Object Diagnostics.PerformanceCounter('Processor','% Processor Time','_Total'); [void]$script:stripCpu.NextValue() }catch{}
$script:stripMem = $null
try{ $script:stripMem = New-Object Diagnostics.PerformanceCounter('Memory','Available MBytes'); [void]$script:stripMem.NextValue() }catch{}
$script:stripRamTotal = 0; try{ $script:stripRamTotal = [math]::Round(((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory)/1GB,1) }catch{}
$script:gpuTick=0; $script:gpuText=''
function Update-Strip{
  try{
    $cpu = if($script:stripCpu){ [int]$script:stripCpu.NextValue() } else { 0 }
    $free = 0; if($script:stripMem){ $free = $script:stripMem.NextValue()/1024 }
    $used = [math]::Round($script:stripRamTotal - $free,1)
    $on = 0; for($q=0;$q -lt $T.Count;$q++){ if($script:ap[$q] -eq $true){ $on++ } }
    if($script:gpuTick % 4 -eq 0){
      try{ $smi="$env:SystemRoot\System32\nvidia-smi.exe"; if(Test-Path $smi){ $v=(& $smi --query-gpu=temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1) -split ','; if($v.Count -ge 2){ $script:gpuText="    GPU $($v[1].Trim())%  $([math]::Round([double]$v[0].Trim())) C" } } }catch{}
    }
    $script:gpuTick++
    $stripL.Text = ("CPU $cpu%" + $script:gpuText + "    Memory $used / $($script:stripRamTotal) GB    $on tweaks on")
  }catch{}
}
$script:stripTimer = New-Object Windows.Forms.Timer; $script:stripTimer.Interval = 2500
$script:stripTimer.Add_Tick({ if($t1.Visible){ Update-Strip } })
$script:stripTimer.Start()
$l.Add_SelectedIndexChanged({ if($script:building){ return }; $ix=$l.SelectedIndex; if($ix -ge 0 -and $ix -lt $script:vis.Count){ $s.Text = Get-Desc $script:vis[$ix] } })
$sb.Add_TextChanged({ Rebuild-List })
$flt.Add_SelectedIndexChanged({ Rebuild-List })
$prb.Add_Click({
  $msg = Do-Preset $prs.Text
  if($prs.Text -like 'Story mode*'){ $s.Text=$msg; return }
  try{ if(Confirm-ApplyFlow $s){ $s.Text = Invoke-Busy "Turning on the preset..." { Do-Apply } } }finally{ try{ Refresh-Status }catch{} }
})
# ---- the big warning: you have to scroll to the end of it, tick the box and wait ----
function Show-BigWarning($title,$body,$yes){
  $w=New-Object Windows.Forms.Form; $w.Text='Read all of this first'; $w.ClientSize='640,520'; $w.StartPosition='CenterParent'; $w.FormBorderStyle='FixedDialog'; $w.MaximizeBox=$false; $w.MinimizeBox=$false
  $w.BackColor=[Drawing.Color]::FromArgb(20,8,10); $w.ForeColor=[Drawing.Color]::White; try{ $w.Icon=$script:AppIcon }catch{}
  $head=New-Object Windows.Forms.Label; $head.Dock='Top'; $head.Height=56; $head.TextAlign='MiddleCenter'; $head.Text='DANGER - THIS CAN BREAK YOUR PC'; $head.Font=New-Object Drawing.Font('Segoe UI',17,[Drawing.FontStyle]::Bold); $head.BackColor=[Drawing.Color]::FromArgb(170,20,30)
  $scroll=New-Object Windows.Forms.Panel; $scroll.Dock='Fill'; $scroll.AutoScroll=$true
  $text=New-Object Windows.Forms.Label; $text.Location='20,14'; $text.MaximumSize='585,0'; $text.AutoSize=$true; $text.Font=New-Object Drawing.Font('Segoe UI',11.5)
  $text.Text = $title + "`n`n" + $body + "`n`n`n" +
    "WHAT CAN GO WRONG`n`n" +
    "- Windows features can stop working, and some only show it days later (printing, search, updates, Bluetooth, Xbox sign in, game anti-cheat).`n`n" +
    "- A game or app may refuse to start.`n`n" +
    "- Some changes need a restart before you notice anything, and another restart after undoing them.`n`n`n" +
    "BEFORE YOU CONTINUE`n`n" +
    "1. Create a restore point (button at the bottom of the Home page).`n`n" +
    "2. Turn on ONE dangerous tweak at a time, restart, and check everything you use.`n`n" +
    "3. If something breaks, flip the switch back off, or use Undo all changes, or roll back to the restore point.`n`n`n" +
    "This is your PC and your choice. MK Tweaks is free and comes with no warranty."
  $ck=New-Object Windows.Forms.CheckBox; $ck.AutoSize=$true; $ck.Font=New-Object Drawing.Font('Segoe UI Semibold',11.5); $ck.Text='I read all of it and I accept the risk'
  $scroll.Controls.Add($text); $scroll.Controls.Add($ck); $ck.Location=(New-Object Drawing.Point 20,($text.PreferredHeight + 40))
  $foot=New-Object Windows.Forms.Panel; $foot.Dock='Bottom'; $foot.Height=56
  $no=New-Object Windows.Forms.Button; $no.Text='No, take me back'; $no.Location='20,10'; $no.Size='290,36'; $no.DialogResult='Cancel'
  $go=New-Object Windows.Forms.Button; $go.Location='330,10'; $go.Size='290,36'; $go.Enabled=$false; $go.DialogResult='OK'
  foreach($bt in $no,$go){ $bt.FlatStyle='Flat'; $bt.BackColor=[Drawing.Color]::FromArgb(70,30,36) }
  $foot.Controls.Add($no); $foot.Controls.Add($go)
  $w.Controls.Add($scroll); $w.Controls.Add($foot); $w.Controls.Add($head); $w.CancelButton=$no
  $script:warnLeft=10; $script:warnEnd=$false; $go.Text="Wait 10 seconds"; $w.ActiveControl=$no
  $w.Add_Shown({ $scroll.AutoScrollPosition=(New-Object Drawing.Point 0,0) })
  $tm=New-Object Windows.Forms.Timer; $tm.Interval=250; $script:warnTicks=0
  $tm.Add_Tick({
    $script:warnTicks++; if($script:warnTicks % 4 -eq 0 -and $script:warnLeft -gt 0){ $script:warnLeft-- }
    $v=$scroll.VerticalScroll; if((-not $v.Visible) -or ($v.Value + $v.LargeChange -ge $v.Maximum - 8)){ $script:warnEnd=$true }
    $ck.Enabled=$script:warnEnd
    $go.Text = if(-not $script:warnEnd){ 'Scroll to the end first' } elseif($script:warnLeft -gt 0){ "Wait $($script:warnLeft) seconds" } else { $yes }
    $go.Enabled = ($script:warnEnd -and $ck.Checked -and $script:warnLeft -le 0)
  })
  $ck.Enabled=$false
  $tm.Start()
  $res=$w.ShowDialog(); $tm.Stop(); $tm.Dispose(); $w.Dispose()
  return ($res -eq 'OK')
}
function Confirm-ApplyFlow($lbl){
  for($q=0;$q -lt $T.Count;$q++){
    if($script:ck[$q] -and ($null -eq $script:only -or $script:only -contains $q) -and $script:ap[$q] -ne $true -and (Get-Risk $T[$q]) -eq 'DANGER'){
      if(-not (Show-BigWarning (Get-Short $T[$q]) ("$($T[$q].d)`n`n$($T[$q].w)") 'Turn it on')){ $lbl.Text='Cancelled. Nothing was changed.'; return $false }
    }
  }
  $wl = @(Get-ApplyWarnings)
  if($wl.Count){
    $ok=[Windows.Forms.MessageBox]::Show("These checked tweaks have a warning:`n`n"+($wl -join "`n`n")+"`n`nApply anyway?",'Check these first','YesNo','Warning')
    if($ok -ne 'Yes'){ $lbl.Text='Cancelled. Uncheck the ones you do not want.'; return $false }
  }
  if(-not $script:rpAsked){
    $script:rpAsked=$true
    $rq=[Windows.Forms.MessageBox]::Show("Create a Windows restore point first? It is a safety net you can roll back to from Windows (search 'Create a restore point').`n`nYes = create one now (takes a few seconds). No = skip. Cancel = do not apply anything.`n`nNote: Windows allows one automatic restore point per 24 hours and it must be switched on for drive C: in System Protection. If it cannot be made, this app tells you and carries on only if you choose.",'Restore point (recommended)','YesNoCancel','Question')
    if($rq -eq 'Cancel'){ $script:rpAsked=$false; $lbl.Text='Cancelled. Nothing was changed.'; return $false }
    if($rq -eq 'Yes'){
      try{
        $lbl.Text='Creating restore point...'; [Windows.Forms.Application]::DoEvents()
        Checkpoint-Computer -Description 'MK Tweaks before changes' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Log 'Restore point created.'
      }catch{
        $go=[Windows.Forms.MessageBox]::Show("Could not create a restore point: "+$_.Exception.Message+"`n`nContinue applying the tweaks anyway? (They can still be undone with this app.)",'Restore point','YesNo','Warning')
        if($go -ne 'Yes'){ $script:rpAsked=$false; $lbl.Text='Cancelled. Nothing was changed.'; return $false }
      }
    }
  }
  return $true
}
$a.Add_Click({
  if(-not (Confirm-ApplyFlow $s)){ return }
  $s.Text = Invoke-Busy "Applying tweaks..." { Do-Apply }
})
$ud.Add_Click({
  $ix=$l.SelectedIndex
  if($ix -lt 0 -or $ix -ge $script:vis.Count){ $s.Text='Click a tweak in the list first (so it is highlighted), then click this button.'; return }
  $kk=$script:vis[$ix]
  $ok=[Windows.Forms.MessageBox]::Show("Undo this one tweak?`n`n"+(Get-Short $T[$kk]),'Undo highlighted tweak','YesNo','Question')
  if($ok -ne 'Yes'){ $s.Text='Cancelled.'; return }
  $s.Text = Do-UndoOne $kk
})
$u.Add_Click({ $s.Text = Do-UndoAll })
$rd.Add_Click({
  $ans=[Windows.Forms.MessageBox]::Show("This restarts the taskbar and desktop for a few seconds. Open File Explorer windows will close, so finish any file copies first. Continue?",'Refresh desktop','YesNo','Question')
  if($ans -ne 'Yes'){ $s.Text='Cancelled.'; return }
  Update-UserParams; Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
  $s.Text='Desktop refreshed.'
})
$psave.Add_Click({
  try{
    $cnt = Export-Selection "$env:APPDATA\OptimizeV1-profile-$($pc.Text).txt"
    $s.Text="Saved your current selection ($cnt checked) as '$($pc.Text)'."
  }catch{ $s.Text='Could not save: '+$_.Exception.Message }
})
$pload.Add_Click({
  $file="$env:APPDATA\OptimizeV1-profile-$($pc.Text).txt"
  if(-not(Test-Path $file)){ $s.Text="No saved '$($pc.Text)' selection yet. Check the tweaks you want and click Save my selection."; return }
  $cnt = Import-Selection $file
  $s.Text="Loaded '$($pc.Text)' ($cnt checked). Click Apply selected to use it."
})
$exb.Add_Click({
  $dlg = New-Object Windows.Forms.SaveFileDialog; $dlg.Filter='Text file (*.txt)|*.txt'; $dlg.FileName='OptimizeV1-selection.txt'
  if($dlg.ShowDialog() -eq 'OK'){
    try{ $cnt = Export-Selection $dlg.FileName; $s.Text="Exported your selection ($cnt checked) to $($dlg.FileName)." }catch{ $s.Text='Could not export: '+$_.Exception.Message }
  }
})
$imb.Add_Click({
  $dlg = New-Object Windows.Forms.OpenFileDialog; $dlg.Filter='Text file (*.txt)|*.txt'
  if($dlg.ShowDialog() -eq 'OK'){
    try{ $cnt = Import-Selection $dlg.FileName; $s.Text="Imported a selection ($cnt matching tweaks checked). Click Apply selected to use it." }catch{ $s.Text='Could not import: '+$_.Exception.Message }
  }
})
$logb.Add_Click({
  if(Test-Path $logFile){ Start-Process notepad.exe $logFile } else { $s.Text='No log yet. It is created the first time you apply or undo something.' }
})
$rp.Add_Click({ $s.Text='Creating restore point... this takes up to a minute.'; [Windows.Forms.Application]::DoEvents(); $s.Text = Invoke-Busy "Creating restore point..." { New-RestorePoint } })
$prv.Add_Click({ try{ Show-Preview (Get-Preview) }catch{ $s.Text='Could not build the preview: '+$_.Exception.Message } })
$advCb.Add_CheckedChanged({ if(-not $script:building){ Rebuild-List } })
$topBar = New-Object Windows.Forms.Panel; $topBar.Dock='Top'; $topBar.Height=44
$botBar = New-Object Windows.Forms.Panel; $botBar.Dock='Bottom'; $botBar.Height=202
$chipBar = New-Object Windows.Forms.Panel; $chipBar.Dock='Top'; $chipBar.Height=40; $chipBar.Controls.Add((New-ChipBar 'speed' 12 0 640))
$sbL.Location='12,12'; $sbL.Size='56,20'; $sb.Location='70,9'; $sb.Size='150,24'; $flt.Location='228,9'; $flt.Size='140,24'; $prs.Location='376,9'; $prs.Size='160,24'; $prb.Location='544,7'; $prb.Size='110,28'
$topBar.Height=72; $prb.Text='Turn on preset'; $prb.Size='120,28'
$stripL.Dock='None'; $stripL.Location='12,44'; $stripL.Size='650,22'; $stripL.TextAlign='MiddleLeft'
$topBar.Controls.AddRange(@($sbL,$sb,$flt,$prs,$prb,$stripL))
try{ Update-Strip }catch{}
$a.Location='12,8'; $a.Size='200,36'; $ud.Location='218,8'; $ud.Size='200,36'; $u.Location='424,8'; $u.Size='200,36'; $prv.Location='630,8'; $prv.Size='200,36'
$pc.Location='12,58'; $pc.Size='100,28'; $psave.Location='118,56'; $psave.Size='130,30'; $pload.Location='254,56'; $pload.Size='110,30'; $rp.Location='370,56'; $rp.Size='150,30'; $rd.Location='526,56'; $rd.Size='140,30'
$exb.Location='12,94'; $exb.Size='150,30'; $imb.Location='168,94'; $imb.Size='150,30'; $logb.Location='324,94'; $logb.Size='120,30'
$advCb.Location='12,130'; $advCb.Size='900,24'
$s.Dock='Bottom'; $s.Height=44
$botBar.Controls.AddRange(@($a,$ud,$u,$prv,$pc,$psave,$pload,$rp,$rd,$exb,$imb,$logb,$advCb,$s))
if($script:cardOk){ $l.Dock='Fill'; $t1.AutoScroll=$false
  foreach($h in @($a,$ud,$prv,$pc,$psave,$pload,$exb,$imb,$advCb)){ $botBar.Controls.Remove($h) }
  $botBar.Height=104; $u.Location='12,8'; $u.Size='160,34'; $rp.Location='180,8'; $rp.Size='180,34'; $rd.Location='368,8'; $rd.Size='180,34'; $logb.Location='556,8'; $logb.Size='110,34'
  $s.Height=56
  $botBar.Height=146
  $df=New-Object Windows.Forms.Button; $df.Text='Windows Defender (very risky) - read the warning, then change it in Windows Security'; $df.Location='12,48'; $df.Size='654,34'
  $df.Add_Click({
    $why='Windows Defender is the antivirus protecting this PC. With it off, a single bad download can steal your game accounts, passwords and files, or lock your PC for ransom.`n`nTurning it off gains little or nothing in most games. MK Tweaks will not switch it off for you. This button only opens Windows Security, where the choice and the switch are yours.'
    if(Show-BigWarning 'Windows Defender' $why 'Open Windows Security'){ try{ Start-Process 'windowsdefender://threatsettings' }catch{ $s.Text='Open Start and search for Windows Security.' } }
  })
  $botBar.Controls.Add($df)
  $advCb.Checked=$true
}
$t1.Controls.AddRange(@($l,$chipBar,$topBar,$botBar))

# ----- Tab 2: Potato Graphics -----
$info = New-Object Windows.Forms.Label; $info.Location='10,10'; $info.Size='650,45'
$info.Text='Lowers game graphics from outside the game by editing its settings file. It does not change your resolution or FPS limit. Close the game first. A backup is saved next to each file. Fortnite: close it and the Epic launcher first, then click Scan. Fortnite may reset some settings when it starts, so apply again if it does.'
$gl = New-Object Windows.Forms.CheckedListBox; $gl.Location='10,60'; $gl.Size='650,270'; $gl.CheckOnClick=$true
$b1 = New-Object Windows.Forms.Button; $b1.Text='Scan for games'; $b1.Location='10,340'; $b1.Size='205,40'
$b2 = New-Object Windows.Forms.Button; $b2.Text='Apply potato'; $b2.Location='225,340'; $b2.Size='205,40'
$b3 = New-Object Windows.Forms.Button; $b3.Text='Restore games'; $b3.Location='440,340'; $b3.Size='220,40'
$lvlL = New-Object Windows.Forms.Label; $lvlL.Text='Potato level:'; $lvlL.Location='10,396'; $lvlL.Size='90,22'
$lvl = New-Object Windows.Forms.ComboBox; $lvl.DropDownStyle='DropDownList'; $lvl.Location='105,392'; $lvl.Size='555,28'
[void]$lvl.Items.Add('Potato - lowest quality settings'); [void]$lvl.Items.Add('Lowest possible - also smallest view distance, no clouds or screen effects'); [void]$lvl.Items.Add('EXTREME - everything above, plus 3D resolution 75% (Fortnite/Unreal; blurrier but smoother)'); [void]$lvl.Items.Add('ABSOLUTE MINIMUM - 3D resolution 50% (Fortnite/Unreal; very blurry. Other games are already at their floor)'); [void]$lvl.Items.Add('TEST - 3D resolution 40% (Fortnite/Unreal; the game may put it back to 50 if its menu stops at 50)'); $lvl.SelectedIndex=0
$b4 = New-Object Windows.Forms.Button; $b4.Text='FORTNITE PROFILE (file edit)'; $b4.Location='10,426'; $b4.Size='250,32'
$b5 = New-Object Windows.Forms.Button; $b5.Text='Fortnite checklist'; $b5.Location='265,426'; $b5.Size='195,32'
$b6 = New-Object Windows.Forms.Button; $b6.Text='CoD / CS2 checklist'; $b6.Location='465,426'; $b6.Size='195,32'
$ps = New-Object Windows.Forms.Label; $ps.Location='10,538'; $ps.Size='650,40'
$gfH = New-Object Windows.Forms.Label; $gfH.Text='Frame rate cap'; $gfH.Location='10,462'; $gfH.Size='650,20'
$gfH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$gfL = New-Object Windows.Forms.Label; $gfL.Text='Cap:'; $gfL.Location='10,488'; $gfL.Size='40,22'
$gfT = New-Object Windows.Forms.TextBox; $gfT.Location='52,485'; $gfT.Size='64,24'
$gfB1 = New-Object Windows.Forms.Button; $gfB1.Text='Read'; $gfB1.Location='124,484'; $gfB1.Size='110,26'
$gfB2 = New-Object Windows.Forms.Button; $gfB2.Text='Save'; $gfB2.Location='240,484'; $gfB2.Size='110,26'
$gfN = New-Object Windows.Forms.Label; $gfN.Text='Click a game in the list first. 0 = uncapped, or 1-1000. Minecraft, Roblox and Unreal Engine games only.'; $gfN.Location='10,514'; $gfN.Size='650,18'
# The checkbox list index lines up with $script:games, the same way Apply potato uses it.
function Get-SelGame{
  if(-not $gl -or -not $script:games){ return $null }
  $ix = $gl.SelectedIndex
  if($ix -lt 0 -or $ix -ge $script:games.Count){ return $null }
  return $script:games[$ix]
}
function Show-GameFps{
  $g = Get-SelGame
  if(-not $g){ $gfT.Text=''; return $null }
  $v = Get-GameFps $g
  $gfT.Text = if($null -eq $v){ '' } else { $v }
  return $g
}
$gl.Add_SelectedIndexChanged({ try{ [void](Show-GameFps) }catch{} })
$gfB1.Add_Click({
  try{
    $g = Get-SelGame
    if(-not $g){ $ps.Text='Click a game in the list first, so it is highlighted.'; return }
    $v = Get-GameFps $g
    $gfT.Text = if($null -eq $v){ '' } else { $v }
    $ps.Text = if($null -eq $v){ "$($g.Name): no frame rate cap the app knows how to read. Minecraft, Roblox and Unreal Engine games are supported." } else { "$($g.Name): cap is $v right now." }
  }catch{ $ps.Text='Could not read it: '+$_.Exception.Message }
})
$gfB2.Add_Click({
  try{
    $g = Get-SelGame
    if(-not $g){ $ps.Text='Click a game in the list first, so it is highlighted.'; return }
    $m = Set-GameFps $g $gfT.Text
    $v = Get-GameFps $g; if($null -ne $v){ $gfT.Text=$v }
    $ps.Text = $m
  }catch{ $ps.Text=$_.Exception.Message }
})
$b1.Add_Click({
  $ps.Text='Scanning...'; [Windows.Forms.Application]::DoEvents()
  $script:games = @(Invoke-Busy "Scanning for games..." { Find-Games }); $gl.Items.Clear()
  foreach($g in $script:games){ [void]$gl.Items.Add($g.Name,$true) }
  $ps.Text = if($script:games.Count){ "Found $($script:games.Count) game config(s)." } else { 'No supported games found.' }
})
$b2.Add_Click({
  $n=0
  for($k=0;$k -lt $script:games.Count;$k++){
    if($gl.GetItemChecked($k)){ try{ Set-Potato $script:games[$k] $lvl.SelectedIndex; $n++ }catch{ $ps.Text="Could not edit $($script:games[$k].Name). Close the game and try again." } }
  }
  $ps.Text="Potato mode applied to $n game(s). Launch the game to check. Some games reset settings; if so, apply again."
})
$b3.Add_Click({
  $n=0
  for($k=0;$k -lt $script:games.Count;$k++){
    $p=$script:games[$k].Path
    if($gl.GetItemChecked($k) -and (Test-Path "$p.pctweaker.bak")){ Copy-Item "$p.pctweaker.bak" $p -Force; $n++; try{ Remove-PotatoRec $p }catch{} }
  }
  $ps.Text="Restored $n game(s)."
})
$b4.Add_Click({
  try{
    $script:games = @(Find-Games); $gl.Items.Clear()
    foreach($g in $script:games){ [void]$gl.Items.Add($g.Name,($g.Name -like 'FortniteGame*')) }
    $fn = @($script:games | Where-Object{ $_.Name -like 'FortniteGame*' })
    if(-not $fn.Count){ $ps.Text='Fortnite settings file not found. Start Fortnite once, close it and the Epic launcher, then try again.'; return }
    $ans=[Windows.Forms.MessageBox]::Show("This will:`n- lower Fortnite graphics by editing its settings file (a backup is saved; resolution and FPS limit are not changed)`n- check the 'Competitive gaming' tweaks on the Tweaks tab (nothing is applied until you click Apply there)`n`nFortnite and the Epic launcher must be closed. Continue?",'Fortnite profile','YesNo','Question')
    if($ans -ne 'Yes'){ $ps.Text='Cancelled.'; return }
    foreach($g in $fn){
      try{ Set-Potato $g $lvl.SelectedIndex; Write-Log ('Fortnite profile: potato edit on ' + $g.Path) }
      catch{ $ps.Text=$_.Exception.Message; return }
    }
    $prs.SelectedIndex = [array]::IndexOf(@($prs.Items),'Competitive gaming')
    $m2 = Do-Preset 'Competitive gaming'
    $ps.Text='Fortnite settings lowered. Now go to the Tweaks tab: the Competitive gaming tweaks are checked. Click Apply selected there. Fortnite may reset some settings when it starts; apply again if so.'
  }catch{ $ps.Text='Could not finish: '+$_.Exception.Message+' Close Fortnite and the Epic launcher and try again.' }
})
$b5.Add_Click({
  $txt = "FORTNITE: settings to change INSIDE the game (the app cannot change these from outside).`n" +
    "Names can differ a little between Fortnite updates. Settings > Video.`n`n" +
    "1. Rendering Mode: Performance. Biggest FPS gain, but the game looks plainer. Restart Fortnite after changing it.`n" +
    "2. Shadows: Off.`n" +
    "3. Global Illumination (Lumen): Off.`n" +
    "4. Nanite Virtualized Geometry: Off.`n" +
    "5. Hardware Ray Tracing: Off.`n" +
    "6. Effects: Low.   Post Processing: Low.   View Distance: Near or Medium.`n" +
    "7. Textures: Medium or High is fine on a card with 6 GB or more of memory.`n" +
    "8. Motion Blur: Off.   V-Sync: Off.   (the Fortnite profile button already sets these in the file)`n" +
    "9. NVIDIA Reflex Low Latency: On + Boost (NVIDIA cards).`n" +
    "10. Frame Generation (DLSS 3 / FSR 3): Off. It can feel laggy even when the FPS number is higher.`n" +
    "11. DLSS or upscaling: only if you need more FPS. Quality or Balanced.`n`n" +
    "Tip: after changing settings, play one match and check how it feels before changing more.`n" +
    "Your resolution and FPS limit are not touched by this app."
  [void][Windows.Forms.MessageBox]::Show($txt,'Fortnite in-game checklist','OK','Information')
})
$b6.Add_Click({
  $txt = "CALL OF DUTY / WARZONE: set these INSIDE the game (the app cannot safely edit its settings file, so it does not).`n" +
    "Settings > Graphics. Names differ a little by version.`n`n" +
    "1. Display Mode: Fullscreen Exclusive.   V-Sync: Off.   Your FPS limit: leave as you have it.`n" +
    "2. NVIDIA Reflex Low Latency: On + Boost.`n" +
    "3. Quality tab: Texture Resolution Low or Normal, Texture Filter Anisotropic Low, Particle Quality Low, Bullet Impacts Off, Tessellation Off, Shadow Map Resolution Low, Cache Spot/Sun Shadows On.`n" +
    "4. Ambient Occlusion Off, Screen Space Reflections Off, Depth of Field Off, World Motion Blur Off, Weapon Motion Blur Off, Film Grain 0.`n" +
    "5. Ray Tracing Off. Upscaling: only if you need more FPS. Frame Generation Off.`n" +
    "6. First launch after a driver update compiles shaders. Let it finish.`n`n" +
    "COUNTER-STRIKE 2: the Potato tab can edit it. Close CS2 first, click Scan for games, check Counter-Strike 2, click Apply potato. It only changes shader quality, ambient occlusion, texture filtering, MSAA, CMAA, particle shadows and V-Sync to their lowest. Resolution, refresh rate and fullscreen are not touched. Restore games undoes it. If Steam Cloud puts old settings back, apply again.`n" +
    "In CS2 also: Launch option -novid is optional and harmless. Do not copy random autoexec files you cannot read."
  [void][Windows.Forms.MessageBox]::Show($txt,'CoD / Warzone / CS2','OK','Information')
})
$t2.Controls.AddRange(@($info,$gl,$b1,$b2,$b3,$b4,$b5,$b6,$lvlL,$lvl,$gfH,$gfL,$gfT,$gfB1,$gfB2,$gfN,$ps))

# ----- Tab 3: Services -----
$sl = New-Object Windows.Forms.CheckedListBox; $sl.Location='10,10'; $sl.Size='650,330'; $sl.CheckOnClick=$true
# Plain-English explanation for each service: @(name shown, what it does, what happens if you switch it off, advice)
$SvcInfo=@{
 'DiagTrack'=@('Windows data collection','Sends usage and crash data about your PC to Microsoft in the background.','Nothing you will notice. Windows just stops reporting.','Safe to switch off.')
 'dmwappushservice'=@('Windows data collection helper','A helper for the data collection above (phone-style push messages).','Nothing you will notice.','Safe to switch off.')
 'WerSvc'=@('Crash report sender','When a program crashes, it packages a report to send to Microsoft.','Crashes are no longer reported. Programs still run normally.','Safe to switch off.')
 'MapsBroker'=@('Offline maps downloader','Downloads maps for the Windows Maps app.','Only the Maps app is affected. Most people never use it.','Safe to switch off.')
 'lfsvc'=@('Location service','Lets apps ask where you are (weather, maps, find my device).','Apps cannot read your location. Weather/maps may ask you to type it.','Safe to switch off if you do not use location.')
 'Fax'=@('Fax','Lets Windows send and receive faxes with a fax modem.','Nothing. Almost nobody has a fax modem.','Safe to switch off.')
 'RetailDemo'=@('Store demo mode','Only used when a PC is a shop display model.','Nothing.','Safe to switch off.')
 'SysMain'=@('Program preloader (Superfetch)','Learns which apps you use and loads them into memory ahead of time.','Apps may open a little slower on a hard drive. On an SSD you will not notice.','Leave on if you use a hard drive. Optional on SSD.')
 'WSearch'=@('File search indexer','Keeps an index of your files so the Windows search box finds them quickly.','Searching for files gets slower, and Start-menu search may be slower.','Optional. Leave on if you search for files a lot.')
 'Spooler'=@('Printing','Sends documents to your printer.','You cannot print.','Leave on if you own a printer.')
 'XblGameSave'=@('Xbox cloud game saves','Syncs saves for Xbox and Microsoft Store games.','Those games lose cloud saves. Fortnite from Epic is not affected.','Optional. Leave on for Xbox/Store games.')
 'XblAuthManager'=@('Xbox sign-in','Signs you in to Xbox services.','Xbox and Microsoft Store games cannot sign in.','Optional. Leave on for Xbox/Store games.')
 'XboxNetApiSvc'=@('Xbox network helper','Helps Xbox and Store games with online play.','Those games may not connect online.','Optional. Leave on for Xbox/Store games.')
 'Mystic_Light_Service'=@('MSI RGB lights','Controls the lights on your MSI motherboard. Its helper (LEDKeeper2) can leak memory.','Your RGB lights stop changing colour.','Switch off only if you do not need the lights.')
}
function Get-SvcTitle($x){ if($SvcInfo.ContainsKey($x[0])){ return $SvcInfo[$x[0]][0] } else { return $x[1] } }
# The list is a fixed catalogue, so show what each service is doing RIGHT NOW (otherwise a stopped service looks the same as a running one).
function Get-SvcNow($name){ $sv=Get-Service $name -ErrorAction SilentlyContinue; if(-not $sv){ return 'not on this PC' }; return ('' + $sv.Status + ', ' + $sv.StartType) }
function Update-SvcList{
  $keep=@(); for($k=0;$k -lt $sl.Items.Count;$k++){ $keep += $sl.GetItemChecked($k) }
  $sl.BeginUpdate(); $sl.Items.Clear()
  for($k=0;$k -lt $SV.Count;$k++){ $x=$SV[$k]; $c=$x[2]; if($keep.Count -eq $SV.Count){ $c=$keep[$k] }; [void]$sl.Items.Add("$(Get-SvcTitle $x)   ($($x[0]))   [now: $(Get-SvcNow $x[0])]",$c) }
  $sl.EndUpdate()
}
Update-SvcList
$sb1 = New-Object Windows.Forms.Button; $sb1.Text='Disable selected'; $sb1.Location='10,350'; $sb1.Size='320,40'
$sb2 = New-Object Windows.Forms.Button; $sb2.Text='Restore services'; $sb2.Location='340,350'; $sb2.Size='320,40'
$ss = New-Object Windows.Forms.Label; $ss.Location='10,400'; $ss.Size='650,80'
$ss.Text='Click a service to see what it does and what happens if you switch it off. Ticked ones are safe to stop. Unticked ones can break something, so they are off by default.'
$sb1.Add_Click({
  $picked=@(); for($k=0;$k -lt $SV.Count;$k++){ if($sl.GetItemChecked($k)){ $picked += $SV[$k][0]; Disable-Svc $SV[$k][0] } }
  Start-Sleep -Milliseconds 700
  $off=@(); $still=@(); $skip=@()
  foreach($nm in $picked){ $sv=Get-Service $nm -ErrorAction SilentlyContinue; if(-not $sv){ $skip += $nm } elseif($sv.Status -eq 'Stopped'){ $off += $nm } else { $still += $nm } }
  $m=@(); if($picked.Count -eq 0){ $m += 'Nothing was checked.' }
  if($off.Count){ $m += ('Stopped and set to Disabled: ' + ($off -join ', ') + '.') }
  if($still.Count){ $m += ('Set to Disabled but still running right now: ' + ($still -join ', ') + '. Windows would not stop it while it is in use. It will stay off after a restart.') }
  if($skip.Count){ $m += ('Not on this PC (nothing to do): ' + ($skip -join ', ') + '.') }
  $ss.Text = ($m -join ' ')
  Update-SvcList
})
$sb2.Add_Click({ $ss.Text = Restore-Svc; Start-Sleep -Milliseconds 700; Update-SvcList })
$sl.Add_SelectedIndexChanged({
  $k=$sl.SelectedIndex; if($k -lt 0 -or $k -ge $SV.Count){ return }
  $nm=$SV[$k][0]
  if($SvcInfo.ContainsKey($nm)){ $i=$SvcInfo[$nm]; $ss.Text = ($i[0] + ' (' + $nm + ')' + "`r`nWhat it does: " + $i[1] + "`r`nIf you switch it off: " + $i[2] + "`r`n" + $i[3]) } else { $ss.Text = $SV[$k][1] }
})
$t3.Controls.AddRange(@($sl,$sb1,$sb2,$ss))
$t3.Add_VisibleChanged({ if($t3.Visible){ try{ Update-SvcList }catch{} } })

# ----- Tab 4: Close Apps -----
$pi = New-Object Windows.Forms.Label; $pi.Location='10,10'; $pi.Size='650,45'
$pi.Text="1. Click Show my apps.   2. Check the apps you want gone.   3. Click Close checked apps.`nSave your work first. Games are never checked for you."
$pl = New-Object Windows.Forms.CheckedListBox; $pl.Location='10,60'; $pl.Size='650,225'; $pl.CheckOnClick=$true
$pb1 = New-Object Windows.Forms.Button; $pb1.Text='1. Show my apps'; $pb1.Location='10,295'; $pb1.Size='205,36'
$pb2 = New-Object Windows.Forms.Button; $pb2.Text='3. Close checked apps'; $pb2.Location='225,295'; $pb2.Size='435,36'
$pb4 = New-Object Windows.Forms.Button; $pb4.Text='Speed up one app'; $pb4.Location='10,337'; $pb4.Size='205,36'
$pb5 = New-Object Windows.Forms.Button; $pb5.Text='Set it back'; $pb5.Location='225,337'; $pb5.Size='205,36'
$pb6 = New-Object Windows.Forms.Button; $pb6.Text='Get ready to play'; $pb6.Location='440,337'; $pb6.Size='220,36'
$pb7 = New-Object Windows.Forms.Button; $pb7.Text='Turn off extras (pop-ups over your game, light apps)'; $pb7.Location='10,379'; $pb7.Size='650,36'
$ps2 = New-Object Windows.Forms.Label; $ps2.Location='10,423'; $ps2.Size='650,110'
$ps2.Text='Speed up one app: click its name (leave the box empty), then press the button. It goes back to normal when you close that app.'
$script:procs=@()
$script:gm = 'off'
$gmT = New-Object Windows.Forms.Timer; $gmT.Interval = 5000
$gmT.Add_Tick({
  try{
    $isUp = (@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count -gt 0)
    if($script:gm -eq 'waiting' -and $isUp){ $script:gm='playing' }
    elseif($script:gm -eq 'playing' -and -not $isUp){
      $script:gm='off'; $gmT.Stop()
      $rr = Restore-One (@($T | Where-Object{ $_.power })[0])
      Write-Log 'Game Mode ended: Fortnite closed, power plan switched back'
      Refresh-Status
      $ps2.Text = 'Fortnite closed. Power plan switched back to what it was before Game Mode.'
    }
  }catch{}
})
$pb1.Add_Click({
  $script:procs=@(Get-Procs); $pl.Items.Clear()
  foreach($x in $script:procs){
    $sug = $SAFE -contains $x.Name
    $hh = if($x.Handles -gt 20000){ '   (acting up: restart this one)' } else { '' }
    [void]$pl.Items.Add("$($x.Name)   -   $($x.MB) MB$(if($sug){'   (safe to close)'})$hh",$sug)
  }
  $ps2.Text="The biggest apps are at the top. The safe ones are already checked. Uncheck any you want to keep."
})
$pb2.Add_Click({
  $chk=@(); for($k=0;$k -lt $script:procs.Count;$k++){ if($pl.GetItemChecked($k)){ $chk+=$script:procs[$k].Name } }
  if(-not $chk.Count){ $ps2.Text='Nothing is checked.'; return }
  $ans=[Windows.Forms.MessageBox]::Show("Close these apps? Unsaved work in them will be lost.`n`n"+($chk -join ', '),'Confirm','YesNo','Warning')
  if($ans -ne 'Yes'){ $ps2.Text='Cancelled. Nothing was closed.'; return }
  foreach($nm in $chk){ if(Test-Killable $nm){ Stop-Process -Name $nm -Force -ErrorAction SilentlyContinue } }
  $ps2.Text="Closed $($chk.Count) app(s). Click Refresh to update."
})
$pb4.Add_Click({
  $i=$pl.SelectedIndex
  if($i -lt 0 -or $i -ge $script:procs.Count){ $ps2.Text='Click an app in the list first so it is highlighted, then click Boost.'; return }
  $nm=$script:procs[$i].Name
  foreach($pr2 in @(Get-Process -Name $nm -ErrorAction SilentlyContinue)){ try{ $pr2.PriorityClass='High' }catch{} }
  $ps2.Text="$nm now runs at High priority. It goes back to normal when the app closes."
})
$pb5.Add_Click({
  $i=$pl.SelectedIndex
  if($i -lt 0 -or $i -ge $script:procs.Count){ $ps2.Text='Click an app in the list first so it is highlighted.'; return }
  $nm=$script:procs[$i].Name
  foreach($pr2 in @(Get-Process -Name $nm -ErrorAction SilentlyContinue)){ try{ $pr2.PriorityClass='Normal' }catch{} }
  $ps2.Text="$nm is back to normal priority."
})
$pb6.Add_Click({
  try{
    $cand=@(Get-Procs | Where-Object{ $SAFE -contains $_.Name })
    $names = if($cand.Count){ ($cand.Name -join ', ') } else { 'none running' }
    $ans=[Windows.Forms.MessageBox]::Show("Game Mode will:`n- close these apps: $names`n- switch to the High Performance power plan`n`nUnsaved work in the closed apps will be lost. Continue?",'Game Mode','YesNo','Warning')
    if($ans -ne 'Yes'){ $ps2.Text='Cancelled. Nothing was changed.'; return }
    foreach($x in $cand){ Stop-Process -Name $x.Name -Force -ErrorAction SilentlyContinue }
    Apply (@($T | Where-Object{ $_.power })[0])
    Write-Log 'Game Mode started'
    $script:gm = if(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count -gt 0){ 'playing' } else { 'waiting' }
    $gmT.Start()
    $ps2.Text="Game Mode is on. Closed $($cand.Count) app(s). Power plan set to High Performance. When Fortnite closes, the power plan switches back by itself (keep this app open). Or use Undo all changes on the Tweaks tab."
  }catch{ $ps2.Text='Game Mode could not finish: '+$_.Exception.Message }
})
# ---------- Purge overlays: also stop non-essential background services until the next restart ----------
# Start types are NOT changed, so everything comes back after a restart. Nothing here is security, graphics, audio, network, input or update-critical.
$script:BgTrimSvc = @('MSI_Center_Service','MSI_Case_Service','Mystic_Light_Service','LightKeeperService','ClickToRunSvc','CDPSvc','CDPUserSvc_*','SysMain','InventorySvc','WdiServiceHost','WdiSystemHost','DPS','PcaSvc','WpcMonSvc','PhoneSvc','whesvc','WSAIFabricSvc','DusmSvc','DoSvc','fdPHost','lmhosts','HvHost','DisplayEnhancementService','TrkWks','WSearch','NcdAutoSetup','WlanSvc','UdkUserSvc_*','LicenseManager','InstallService','ShellHWDetection','EapHost','cbdhsvc_*','GamingServices','GamingServicesNet','AppXSvc','BTAGService','BthAvctpSvc','StorSvc','DeviceAssociationService','DtsHPXV2Apo4Service','BITS','UsoSvc','LanmanServer','WpnService','WpnUserService_*','Spooler')
$script:BgTrimProc = @('MSI.CentralServer','MSI.TerminalServer','MSI.True Color','LEDKeeper2','CrossDeviceService','CrossDeviceResume','CC_Engine_x64')
function Get-BgTrimRunning{
  $out=@(); foreach($p in $script:BgTrimSvc){ foreach($s in @(Get-Service -Name $p -ErrorAction SilentlyContinue)){ if($s.Status -eq 'Running' -and -not ($out | Where-Object{ $_.Name -eq $s.Name })){ $out += $s } } }
  return $out
}
$pb7.Add_Click({
  try{
    $tg=@(Get-OverlayTargets)
    $osv=@(Get-OverlayServices)
    $bg=@(Get-BgTrimRunning)
    if(-not $tg.Count -and -not $osv.Count -and -not $bg.Count){ $ps2.Text='No overlay, RGB or vendor monitoring apps are running right now, and none start by themselves as a service. Nothing to do.'; return }
    $lines = ($tg | ForEach-Object{ "   - $($_.Name)" }) -join "`n"
    if(-not $tg.Count){ $lines = '   - nothing right now' }
    $msg = "1. THESE APPS WILL CLOSE:`n$lines`n`n"
    if($osv.Count){ $msg += "2. THESE WILL STOP STARTING BY THEMSELVES:`n" + (($osv | ForEach-Object{ "   - $($_.Display)" }) -join "`n") + "`n`n" }
    if($bg.Count){ $msg += "3. $($bg.Count) EXTRA WINDOWS HELPERS WILL PAUSE until you restart. While paused, things like printing and update checks do not work.`n`n" }
    $msg += "STAYS ON: antivirus, graphics, sound, internet, controller, Epic.`n`nNothing is deleted. Save your work first.`n`nDo it?"
    $ans=[Windows.Forms.MessageBox]::Show($msg,'Turn off extras','YesNo','Question')
    if($ans -ne 'Yes'){ $ps2.Text='Cancelled. Nothing was closed.'; return }
    $n=0
    foreach($x in $tg){
      if(-not (Test-Killable $x.Name)){ continue }
      Stop-Process -Name $x.Name -Force -ErrorAction SilentlyContinue; $n++
    }
    $ns=0
    foreach($x in $osv){ Disable-Svc $x.Name 'Manual'; $ns++ }
    $nb=0
    foreach($s in $bg){ try{ Stop-Service -Name $s.Name -Force -ErrorAction Stop; $nb++ }catch{} }
    foreach($pn in $script:BgTrimProc){ Get-Process -Name $pn -ErrorAction SilentlyContinue | ForEach-Object{ try{ Stop-Process -Id $_.Id -Force -ErrorAction Stop; $n++ }catch{} } }
    Write-Log "Purge overlays: closed $n app(s), set $ns service(s) to Manual, stopped $nb background service(s) until restart"
    $ps2.Text="Closed $n overlay app(s)$(if($nb){', and stopped '+$nb+' background services until your next restart'})$(if($ns){' and set '+$ns+' service(s) to Manual (Services tab, Restore services undoes it)'}). This app never closes Radeon Software or the NVIDIA driver. For a permanent fix: Epic launcher Settings, untick Enable In-Game Overlay. Discord, Settings, Game Overlay off and Hardware Acceleration off. Windows Settings, Gaming, Game Bar off. Radeon Software, Alt+R, turn the overlay off."
  }catch{ $ps2.Text='Purge could not finish: '+$_.Exception.Message }
})
$t4.Controls.AddRange(@($pi,$pl,$pb1,$pb2,$pb4,$pb5,$pb6,$pb7,$ps2))

# ----- Tab 5: Startup -----
$xl = New-Object Windows.Forms.CheckedListBox; $xl.Location='10,10'; $xl.Size='650,330'; $xl.CheckOnClick=$true
$xb0 = New-Object Windows.Forms.Button; $xb0.Text='Refresh'; $xb0.Location='10,350'; $xb0.Size='205,40'
$xb1 = New-Object Windows.Forms.Button; $xb1.Text='Disable'; $xb1.Location='225,350'; $xb1.Size='205,40'
$xb2 = New-Object Windows.Forms.Button; $xb2.Text='Enable'; $xb2.Location='440,350'; $xb2.Size='220,40'
$xs = New-Object Windows.Forms.Label; $xs.Location='10,400'; $xs.Size='650,80'
$xs.Text='Check apps that launch at boot, then disable them. You can turn them back on any time. Do not disable drivers, audio, mouse or antivirus entries.'
$script:st=@()
$xb0.Add_Click({
  $script:st=@(Get-Startup); $xl.Items.Clear()
  foreach($e in $script:st){ [void]$xl.Items.Add("$($e.Name) [$($e.Hive)] - $(if($e.Off){'Disabled'}else{'Enabled'})",$false) }
  $xs.Text="Found $($script:st.Count) startup app(s)."
})
$xb1.Add_Click({
  for($k=0;$k -lt $script:st.Count;$k++){ if($xl.GetItemChecked($k)){ Set-Startup $script:st[$k] $false } }
  $xs.Text='Disabled. Click Refresh to see the update.'
})
$xb2.Add_Click({
  for($k=0;$k -lt $script:st.Count;$k++){ if($xl.GetItemChecked($k)){ Set-Startup $script:st[$k] $true } }
  $xs.Text='Enabled. Click Refresh to see the update.'
})
$t5.Controls.AddRange(@($xl,$xb0,$xb1,$xb2,$xs))

# ----- Tab 6: Network -----
$nl = New-Object Windows.Forms.Label; $nl.Location='10,12'; $nl.Size='650,20'; $nl.Text='Ping test (type a server IP or website):'
$hx = New-Object Windows.Forms.TextBox; $hx.Location='10,38'; $hx.Size='400,25'; $hx.Text='1.1.1.1'
$pt = New-Object Windows.Forms.Button; $pt.Text='Run ping test'; $pt.Location='420,34'; $pt.Size='240,30'
$res = New-Object Windows.Forms.Label; $res.Location='10,70'; $res.Size='650,50'
$dn = New-Object Windows.Forms.Label; $dn.Location='10,124'; $dn.Size='650,30'
$dn.Text='DNS speeds up website lookups and game logins. It does not lower in-game ping much.'
$d1 = New-Object Windows.Forms.Button; $d1.Text='Cloudflare DNS'; $d1.Location='10,152'; $d1.Size='205,36'
$d2 = New-Object Windows.Forms.Button; $d2.Text='Google DNS'; $d2.Location='225,152'; $d2.Size='205,36'
$d3 = New-Object Windows.Forms.Button; $d3.Text='Reset to automatic'; $d3.Location='440,152'; $d3.Size='220,36'
$ns = New-Object Windows.Forms.Label; $ns.Location='10,192'; $ns.Size='650,25'
$dtest = New-Object Windows.Forms.Button; $dtest.Text='Compare DNS speeds'; $dtest.Location='10,220'; $dtest.Size='320,36'
$pingAll = New-Object Windows.Forms.Button; $pingAll.Text='Ping several servers'; $pingAll.Location='340,220'; $pingAll.Size='320,36'
$renewBtn = New-Object Windows.Forms.Button; $renewBtn.Text='Renew IP address'; $renewBtn.Location='10,260'; $renewBtn.Size='320,36'
$resetBtn = New-Object Windows.Forms.Button; $resetBtn.Text='Reset network stack (restart needed)'; $resetBtn.Location='340,260'; $resetBtn.Size='320,36'
$regBtn = New-Object Windows.Forms.Button; $regBtn.Text='Test Fortnite regions (approximate)'; $regBtn.Location='10,298'; $regBtn.Size='650,30'
$nres = New-Object Windows.Forms.TextBox; $nres.Multiline=$true; $nres.ReadOnly=$true; $nres.ScrollBars='Vertical'; $nres.Location='10,486'; $nres.Size='650,92'
$pt.Add_Click({
  $res.Text='Testing...'; [Windows.Forms.Application]::DoEvents()
  $png = New-Object Net.NetworkInformation.Ping; $ms=@(); $lost=0
  for($i=0;$i -lt 10;$i++){
    try{ $r=$png.Send($hx.Text.Trim(),1000); if($r.Status -eq 'Success'){ $ms+=$r.RoundtripTime } else { $lost++ } }catch{ $lost++ }
    [Windows.Forms.Application]::DoEvents()
  }
  if($ms.Count){
    $m = $ms | Measure-Object -Average -Minimum -Maximum
    $res.Text = "Average: $([math]::Round($m.Average)) ms`nBest: $($m.Minimum) ms`nWorst: $($m.Maximum) ms`nLost: $lost of 10"
  } else { $res.Text='No reply. Check the address or your connection.' }
})
$d1.Add_Click({ Set-Dns @('1.1.1.1','1.0.0.1'); $ns.Text='Cloudflare DNS set.' })
$d2.Add_Click({ Set-Dns @('8.8.8.8','8.8.4.4'); $ns.Text='Google DNS set.' })
$d3.Add_Click({ Set-Dns $null; $ns.Text='DNS reset to automatic.' })
$dtest.Add_Click({
  $nres.Text='Testing DNS servers... this takes about 20 seconds. You can keep using the app.'
  if(-not (Start-Async 'Comparing DNS servers...' @('Test-DnsSpeed') 'Test-DnsSpeed' { param($o,$e) $nres.Text = $(if($e){'Could not run the test: '+$e}else{$o}) })){ $nres.Text='Another test is still running. Wait for it to finish.' }
})
$pingAll.Add_Click({
  $nres.Text='Pinging... this takes about 20 seconds. You can keep using the app.'
  if(-not (Start-Async 'Pinging servers...' @('Test-PingMany') 'Test-PingMany' { param($o,$e) $nres.Text = $(if($e){'Could not run the test: '+$e}else{$o}) })){ $nres.Text='Another test is still running. Wait for it to finish.' }
})
$renewBtn.Add_Click({
  try{
    $nres.Text='Renewing your IP address. Your connection drops for a few seconds...'; [Windows.Forms.Application]::DoEvents()
    ipconfig /release | Out-Null; ipconfig /renew | Out-Null
    $nres.Text='Done. Your connection should be back. If it is not, wait 10 seconds or restart the PC.'
  }catch{ $nres.Text='Could not renew: '+$_.Exception.Message }
})
$resetBtn.Add_Click({
  $ans=[Windows.Forms.MessageBox]::Show('This resets Windows networking settings to defaults. It fixes odd connection problems but removes custom DNS and proxy settings. You must restart afterwards. Continue?','Reset network stack','YesNo','Warning')
  if($ans -ne 'Yes'){ $nres.Text='Cancelled. Nothing was changed.'; return }
  try{ netsh winsock reset | Out-Null; netsh int ip reset | Out-Null; $nres.Text='Network stack reset. Restart your PC to finish.' }catch{ $nres.Text='Could not reset: '+$_.Exception.Message }
})
$regBtn.Add_Click({
  $nres.Text='Testing... this takes about 20 seconds. You can keep using the app.'
  if(-not (Start-Async 'Testing Fortnite regions...' @('Get-TcpMs','Test-FortRegions') 'Test-FortRegions' { param($o,$e) $nres.Text = $(if($e){'Could not run the test: '+$e}else{$o}) })){ $nres.Text='Another test is still running. Wait for it to finish.' }
})
# --- more network tools ---
# Bufferbloat: how much does ping rise when your connection is busy? A big rise means the router queues packets (game lag during downloads).
function Test-Bufferbloat{
  $tg='1.1.1.1'; $png=New-Object Net.NetworkInformation.Ping
  function Get-Pings($sec){ $r=New-Object Collections.Generic.List[double]; $e=(Get-Date).AddSeconds($sec); while((Get-Date) -lt $e){ try{ $x=$png.Send($tg,1000); if($x.Status -eq 'Success'){ $r.Add([double]$x.RoundtripTime) } else { $r.Add(1000) } }catch{ $r.Add(1000) }; Start-Sleep -Milliseconds 120 }; return $r }
  function Sum($r){ $s=@($r | Sort-Object); if(-not $s.Count){ return $null }; [pscustomobject]@{Avg=[math]::Round(($s|Measure-Object -Average).Average);P95=$s[[math]::Min($s.Count-1,[int]($s.Count*0.95))];Max=$s[-1];N=$s.Count} }
  function Start-Load($mode,$sync){
    $ps=[powershell]::Create()
    [void]$ps.AddScript({ param($mode,$sync)
      $wc=New-Object Net.WebClient
      while(-not $sync.Stop -and $sync.Bytes -lt $sync.Cap){
        try{
          if($mode -eq 'down'){ $b=$wc.DownloadData('https://speed.cloudflare.com/__down?bytes=8000000'); $sync.Bytes+=$b.Length }
          else{ $buf=New-Object byte[] 1500000; [void]$wc.UploadData('https://speed.cloudflare.com/__up','POST',$buf); $sync.Bytes+=$buf.Length }
        }catch{ Start-Sleep -Milliseconds 300 }
      }
    }).AddArgument($mode).AddArgument($sync)
    return @{PS=$ps;H=$ps.BeginInvoke()}
  }
  $L=@('Bufferbloat check. Pings 1.1.1.1 while your connection is idle, then while it is busy downloading, then uploading.','')
  $idle=Sum (Get-Pings 5)
  if(-not $idle -or $idle.Avg -ge 1000){ return 'Could not reach 1.1.1.1. Check your connection and try again.' }
  $L+=("Idle:        average {0} ms, 95% under {1} ms, worst {2} ms" -f $idle.Avg,$idle.P95,$idle.Max)
  $res=@{}
  foreach($m in 'down','up'){
    $sync=[hashtable]::Synchronized(@{Stop=$false;Bytes=[long]0;Cap=$(if($m -eq 'down'){400MB}else{80MB})})
    $jobs=@(); 1..4 | % { $jobs += Start-Load $m $sync }
    Start-Sleep -Milliseconds 1500
    $t0=Get-Date; $p=Sum (Get-Pings 7); $secs=((Get-Date)-$t0).TotalSeconds
    $sync.Stop=$true; foreach($j in $jobs){ try{ [void]$j.H.AsyncWaitHandle.WaitOne(4000); $j.PS.Dispose() }catch{} }
    $mbps=[math]::Round(($sync.Bytes*8/1e6)/($secs+1.5),0)
    $res[$m]=$p
    $label=$(if($m -eq 'down'){'Downloading'}else{'Uploading  '})
    if($p){ $L+=("{0}: average {1} ms, 95% under {2} ms, worst {3} ms   (about {4} Mbit/s used)" -f $label,$p.Avg,$p.P95,$p.Max,$mbps) } else { $L+="$label no replies" }
    Start-Sleep -Seconds 2
  }
  $worst=0; foreach($k in $res.Keys){ if($res[$k]){ $d=$res[$k].P95-$idle.P95; if($d -gt $worst){ $worst=$d } } }
  $L+=''
  if($worst -le 15){ $L+="RESULT: good. Ping rises only about $worst ms when the connection is busy." }
  elseif($worst -le 50){ $L+="RESULT: some bufferbloat. Ping rises about $worst ms under load. Downloads, streaming or uploads on your network can add lag in games." }
  else{ $L+="RESULT: heavy bufferbloat. Ping rises about $worst ms when the connection is busy. That is a classic cause of game lag when anything else uses the internet. Fix: turn on Smart Queue / SQM / QoS on your router, or lower its speed limit to about 90% of your real speed." }
  $L+='This used a short burst of data to Cloudflare''s public speed-test servers (a few hundred MB at most).'
  return ($L -join "`r`n")
}
# MTU: the largest packet that crosses your connection without being split. 1500 is normal, PPPoE links use 1492.
function Test-MtuCheck{
  $tg='1.1.1.1'; $best=0
  foreach($sz in 1472,1464,1452,1430,1400,1372){
    $o=(ping -n 1 -f -l $sz -w 1000 $tg 2>&1 | Out-String)
    if($o -match 'TTL='){ $best=$sz; break }
  }
  if(-not $best){ return 'No reply at any size. Either 1.1.1.1 is unreachable right now, or your network blocks the test.' }
  $mtu=$best+28; $L=@("Largest packet that crosses without splitting: $best bytes of data, so MTU about $mtu.")
  if($mtu -ge 1500){ $L+='RESULT: normal (1500). Nothing to change.' }
  elseif($mtu -ge 1492){ $L+='RESULT: 1492 is normal for some DSL or fiber links (PPPoE). Nothing to change.' }
  else{ $L+="RESULT: lower than usual ($mtu). Packets may be getting split, which can add delay. Ask your provider, or check the MTU setting on your router." }
  return ($L -join "`r`n")
}
# Shared by the Network page and the Fortnite page. $out is the text box to write results into.
function Start-Bufferbloat($out){
  $out.Text='Testing... about 40 seconds. Your connection will be busy for a moment, so other downloads may slow. You can keep using the app.'
  $cb={ param($o,$e) $out.Text = $(if($e){'Could not run the test: '+$e}else{$o}) }.GetNewClosure()
  if(-not (Start-Async 'Bufferbloat check...' @('Test-Bufferbloat') 'Test-Bufferbloat' $cb)){ $out.Text='Another test is still running. Wait for it to finish.' }
}
function Start-MtuCheck($out){ try{ $out.Text = Invoke-Busy 'Checking MTU...' { Test-MtuCheck } }catch{ $out.Text='Could not run the check: '+$_.Exception.Message } }
function Show-RouterChecklist{
  $txt = "ROUTER AND CONNECTION CHECKLIST (things to change on the router or at home, not in this app).`n" +
    "Menu names differ by router brand. Change one thing at a time and play a match to check.`n`n" +
    "1. Use a wired Ethernet cable from the PC to the router. You already do. Try another cable or another router port if you see loss.`n" +
    "2. Restart the modem and router now and then (unplug both for 30 seconds). Do this if the Bufferbloat or Health checks look worse than before.`n" +
    "3. Turn on Smart Queue / SQM / QoS if your router has it (look for 'Smart Queue', 'SQM', 'Adaptive QoS', 'Game boost'). Set the speeds to about 90% of your real speed. This is the main fix for lag that appears when anything else uses the internet.`n" +
    "4. Update the router firmware, and read the notes first.`n" +
    "5. Put the router in a place with good airflow. Overheating routers drop packets.`n" +
    "6. If the modem and router are separate boxes, make sure the router is in router mode and the modem in bridge mode (not both routing: 'double NAT' can hurt).`n" +
    "7. If you use your provider's modem, check its signal levels page. Ask your provider if the levels are out of range, or if the line shows errors.`n" +
    "8. Pause big downloads, cloud backups, clip uploads and streaming on other devices while you play. Also pause Windows or console updates.`n" +
    "9. If your provider shows jitter or loss to its first hop (the Health page's network monitor shows this), contact them with the numbers and times.`n`n" +
    "Do not forward ports for Fortnite or turn off the router's firewall. Fortnite does not need either."
  [void][Windows.Forms.MessageBox]::Show($txt,'Router and connection checklist','OK','Information')
}
function Start-FastestDns($out){
  $out.Text='Comparing DNS servers... about 20 seconds. You can keep using the app.'
  $cb={ param($o,$e)
    if($e){ $out.Text='Could not run the test: '+$e; return }
    $out.Text=$o
    $map=[ordered]@{ 'Cloudflare 1.1.1.1'=@('1.1.1.1','1.0.0.1'); 'Google 8.8.8.8'=@('8.8.8.8','8.8.4.4'); 'Quad9 9.9.9.9'=@('9.9.9.9','149.112.112.112'); 'OpenDNS 208.67.222.222'=@('208.67.222.222','208.67.220.220') }
    $cur=$null; $best=$null; $bestMs=9999
    foreach($ln in ($o -split "`r?`n")){
      if($ln -match '^(.+?):\s*(\d+) ms'){ $nm=$Matches[1]; $ms=[int]$Matches[2]; if($nm -eq 'Your current DNS'){ $cur=$ms } elseif($map.Contains($nm) -and $ms -lt $bestMs){ $best=$nm; $bestMs=$ms } }
    }
    if(-not $best){ $out.Text += "`r`n`r`nNo server answered, so nothing was changed."; return }
    if($null -ne $cur -and ($cur - $bestMs) -lt 3){ $out.Text += "`r`n`r`nYour current DNS is already about as fast as the best ($best, $bestMs ms). Nothing was changed."; return }
    $a=[Windows.Forms.MessageBox]::Show("Fastest: $best ($bestMs ms) compared with your current DNS ($(if($null -ne $cur){"$cur ms"}else{'unknown'})).`n`nSwitch your wired and Wi-Fi adapters to $best? You can go back with 'Reset to automatic' on the Network page.",'Use the fastest DNS','YesNo','Question')
    if($a -ne 'Yes'){ $out.Text += "`r`n`r`nCancelled. Nothing was changed."; return }
    try{ Set-Dns $map[$best]; Write-Log "DNS set to $best"; $ns.Text="$best DNS set."; $out.Text += "`r`n`r`nDNS changed to $best. Use 'Reset to automatic' on the Network page to undo." }catch{ $out.Text += "`r`n`r`nCould not change DNS: "+$_.Exception.Message }
  }.GetNewClosure()
  if(-not (Start-Async 'Comparing DNS servers...' @('Test-DnsSpeed') 'Test-DnsSpeed' $cb)){ $out.Text='Another test is still running. Wait for it to finish.' }
}
$bbBtn = New-Object Windows.Forms.Button; $bbBtn.Text='Bufferbloat check'; $bbBtn.Location='10,336'; $bbBtn.Size='205,32'
$mtuBtn = New-Object Windows.Forms.Button; $mtuBtn.Text='MTU check'; $mtuBtn.Location='225,336'; $mtuBtn.Size='205,32'
$rtBtn = New-Object Windows.Forms.Button; $rtBtn.Text='Router checklist'; $rtBtn.Location='440,336'; $rtBtn.Size='220,32'
$dfBtn = New-Object Windows.Forms.Button; $dfBtn.Text='Use the fastest DNS (tests first, asks before changing)'; $dfBtn.Location='10,374'; $dfBtn.Size='650,30'
$bbBtn.Add_Click({ Start-Bufferbloat $nres })
$mtuBtn.Add_Click({ Start-MtuCheck $nres })
$rtBtn.Add_Click({ Show-RouterChecklist })
$dfBtn.Add_Click({ Start-FastestDns $nres })
$wlBtn = New-Object Windows.Forms.Button; $wlBtn.Text='Where is the lag? (your router, your provider or the internet)'; $wlBtn.Location='10,412'; $wlBtn.Size='650,32'
$dscpBtn = New-Object Windows.Forms.Button; $dscpBtn.Text='Remove the old Fortnite priority tag (left over from an earlier tweak)'; $dscpBtn.Location='10,450'; $dscpBtn.Size='650,30'
$wlBtn.Add_Click({ Start-WhereLag $nres })
$dscpBtn.Add_Click({
  try{
    if(-not (Get-NetQosPolicy -Name $qosName -ErrorAction SilentlyContinue)){ $nres.Text='The old Fortnite priority tag is not on this PC. Nothing to remove.'; return }
    $a=[Windows.Forms.MessageBox]::Show("Remove the Windows rule that tags Fortnite's network packets as high priority (DSCP 46)?`n`nIt had no proven benefit on a home connection, and some providers handle tagged traffic badly. Afterwards Fortnite is treated like every other game. Nothing else is changed. Restart Fortnite afterwards.",'Remove priority tag','YesNo','Question')
    if($a -ne 'Yes'){ $nres.Text='Cancelled. Nothing was changed.'; return }
    $nres.Text = Remove-OldDscp
  }catch{ $nres.Text='Could not remove it: '+$_.Exception.Message }
})
$t6.Controls.AddRange(@($nl,$hx,$pt,$res,$dn,$d1,$d2,$d3,$ns,$dtest,$pingAll,$renewBtn,$resetBtn,$regBtn,$bbBtn,$mtuBtn,$rtBtn,$dfBtn,$wlBtn,$dscpBtn,$nres))

# ----- Tab 7: Maintenance -----
$mi = New-Object Windows.Forms.Label; $mi.Location='10,10'; $mi.Size='650,60'
$mi.Text='Built-in Windows maintenance. TRIM and the file check use tools Windows already has. The clean-up buttons delete only caches and crash dumps, never your files.'
$mb1 = New-Object Windows.Forms.Button; $mb1.Text='Run TRIM on SSDs'; $mb1.Location='10,80'; $mb1.Size='320,40'
$mb2 = New-Object Windows.Forms.Button; $mb2.Text='Check Windows files (SFC)'; $mb2.Location='340,80'; $mb2.Size='320,40'
$mb3 = New-Object Windows.Forms.Button; $mb3.Text='Clear shader cache'; $mb3.Location='10,130'; $mb3.Size='320,40'
$mb4 = New-Object Windows.Forms.Button; $mb4.Text='Clear crash dumps and thumbnails'; $mb4.Location='340,130'; $mb4.Size='320,40'
$mb5 = New-Object Windows.Forms.Button; $mb5.Text='Defragment hard drives (never SSDs)'; $mb5.Location='10,180'; $mb5.Size='320,40'
$mb6 = New-Object Windows.Forms.Button; $mb6.Text='Repair Windows image (DISM)'; $mb6.Location='340,180'; $mb6.Size='320,40'
$mb7 = New-Object Windows.Forms.Button; $mb7.Text='NVIDIA driver settings checklist'; $mb7.Location='10,230'; $mb7.Size='320,40'
$mt = New-Object Windows.Forms.TextBox; $mt.Multiline=$true; $mt.ReadOnly=$true; $mt.ScrollBars='Vertical'; $mt.Location='10,280'; $mt.Size='650,210'
$mb1.Add_Click({
  $mt.Text='Running TRIM... you can keep using the app.'
  if(-not (Start-Async 'Running TRIM...' @('Invoke-Trim') 'Invoke-Trim' { param($o,$e) $mt.Text = $(if($e){'Could not run TRIM: '+$e}else{$o}) })){ $mt.Text='Another task is still running. Wait for it to finish.' }
})
$mb2.Add_Click({
  Start-Process cmd.exe -ArgumentList '/k','sfc /scannow'
  $mt.Text='A window opened and is checking your Windows files. It takes 10 to 20 minutes. You can keep using the PC. Close that window when it finishes.'
})
$mb6.Add_Click({
  $ans=[Windows.Forms.MessageBox]::Show("This runs the Windows repair tool (DISM). It only fixes damaged Windows files and needs internet. It can take 10 to 30 minutes and may look stuck for a while; let it finish. Continue?",'Repair Windows image','YesNo','Question')
  if($ans -ne 'Yes'){ $mt.Text='Cancelled.'; return }
  Start-Process cmd.exe -ArgumentList '/k','DISM /Online /Cleanup-Image /RestoreHealth'
  $mt.Text='A window opened and is repairing the Windows image. Do not close it until it says the operation completed. If it finishes, run "Check Windows files (SFC)" once more.'
})
$mb7.Add_Click({
  $mt.Text = "NVIDIA settings to check yourself (this app changes nothing here). Open the NVIDIA Control Panel or NVIDIA app > Manage 3D settings. Names differ a little between versions, and the gains are small.`r`n`r`n" +
   "1. Power management mode: Prefer maximum performance (uses a bit more power, fine on a desktop).`r`n" +
   "2. Low Latency Mode: Off or On. Do not use Ultra with a game that has NVIDIA Reflex. In Fortnite use Reflex On + Boost instead.`r`n" +
   "3. Shader Cache Size: Driver Default (or Unlimited).`r`n" +
   "4. Texture filtering - Quality: High performance (a small gain, slightly softer textures).`r`n" +
   "5. Vertical sync: Off, or Use the 3D application setting.`r`n" +
   "6. Monitor Technology: G-SYNC Compatible only if your monitor supports it and you want it.`r`n`r`n" +
   "LOWER-QUALITY DRIVER OPTIONS (a little extra FPS, a plainer picture; same screen, Manage 3D settings):`r`n" +
   "7. Anisotropic filtering: Application-controlled, or Off.`r`n" +
   "8. Antialiasing - FXAA: Off.   Antialiasing - Mode: Application-controlled or Off.   Antialiasing - Transparency: Off.`r`n" +
   "9. Ambient Occlusion: Off.`r`n" +
   "10. Image Sharpening: Off.   DSR factors: Off.`r`n" +
   "11. Texture filtering - Trilinear optimization: On.`r`n" +
   "Gains are small on a fast card like yours. Set them for Fortnite only (Program Settings tab) if you want to keep other games looking normal.`r`n`r`n" +
   "HOW TO UNDO (only your own changes):`r`n" +
   "- BEFORE you change anything, take a screenshot (Win + Shift + S) of each page of Manage 3D settings, so you can see your old values.`r`n" +
   "- To undo, change back ONLY the settings you changed here, using your screenshots. This keeps any settings you had set yourself earlier.`r`n" +
   "- Do NOT click Restore unless you want everything back to NVIDIA's defaults. Restore also erases settings you made yourself before.`r`n" +
   "- Change one or two settings at a time and play a match, so you know which one helped or hurt.`r`n`r`n" +
   "Also: install the newest driver from nvidia.com. Your resolution and FPS limit are not touched."
})
$mb3.Add_Click({
  if(Test-Path "$env:LOCALAPPDATA\FortniteGame"){
    $ans=[Windows.Forms.MessageBox]::Show("Fortnite is installed on this PC. Fortnite rebuilds its shaders after every update, and deleting the shader cache forces it to rebuild them while you play. That causes stutter.`n`nOnly clear it if a game is crashing or showing graphics glitches. Clear it anyway?",'Clear shader cache','YesNo','Warning')
    if($ans -ne 'Yes'){ $mt.Text='Cancelled. Nothing was cleared.'; return }
  }
  $mt.Text = Invoke-Busy "Clearing shader cache..." { Clear-Shaders }
})
$mb4.Add_Click({ $mt.Text = Invoke-Busy "Cleaning up..." { Clear-Junk } })
$mb5.Add_Click({
  try{
    $hdd=@(); $skip=@()
    foreach($vol in @(Get-Volume | Where-Object{ $_.DriveType -eq 'Fixed' -and $_.DriveLetter })){
      $mtype = "$((Get-Partition -DriveLetter $vol.DriveLetter -ErrorAction SilentlyContinue | Get-Disk | Get-PhysicalDisk -ErrorAction SilentlyContinue).MediaType)"
      if($mtype -eq 'HDD'){ $hdd += $vol.DriveLetter } else { $skip += "$($vol.DriveLetter): ($mtype)" }
    }
    if(-not $hdd.Count){ $mt.Text="No hard drives found, so nothing was defragmented. Skipped: $($skip -join ', '). SSDs never need defragmenting; use Run TRIM instead."; return }
    foreach($dl in $hdd){ Start-Process powershell.exe -ArgumentList '-NoExit','-Command',"Optimize-Volume -DriveLetter $dl -Defrag -Verbose" }
    $mt.Text="Started defragmenting: $($hdd -join ', '). A window shows progress and can take a long time. You can keep using the PC. Skipped: $(if($skip.Count){$skip -join ', '}else{'none'})."
  }catch{ $mt.Text='Could not start: '+$_.Exception.Message }
})
$t7.Controls.AddRange(@($mi,$mb1,$mb2,$mb3,$mb4,$mb5,$mb6,$mb7,$mt))

# ----- Tab: Discord, Epic, NVIDIA -----
$apOut = New-Object Windows.Forms.Label; $apOut.Location='10,374'; $apOut.Size='650,110'; $apOut.Text='Every button asks first before deleting anything. Your sign-ins, chats and game files are left alone.'
function New-AppButton($text,$x,$y,[scriptblock]$do){
  $b=New-Object Windows.Forms.Button; $b.Text=$text; $b.Location="$x,$y"; $b.Size='320,36'
  $b.Tag=$do; $b.Add_Click({ param($sd,$e) try{ $apOut.Text = (& $sd.Tag) }catch{ $apOut.Text='Could not finish: '+$_.Exception.Message } })
  [void]$t16.Controls.Add($b)
}
function New-AppHead($text,$y){ $l=New-Object Windows.Forms.Label; $l.Text=$text; $l.Location="10,$y"; $l.Size='650,22'; $l.Font=New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold); [void]$t16.Controls.Add($l) }
New-AppButton 'Get apps ready for Fortnite' 10 328 { Set-GameReady }
New-AppButton 'Undo game ready' 340 328 { Undo-GameReady }
New-AppButton 'Check for overlays' 340 184 { Get-OverlayReport }
New-AppHead 'Discord' 8
New-AppButton 'Clean Discord cache and old logs' 10 34 { Do-AppClean 'discord' 'Discord' @('Discord') 'You stay signed in. Pictures load again the next time you see them.' }
New-AppButton 'Start with Windows: on / off' 340 34 { Switch-AppStartup '^Discord' 'Discord' }
New-AppButton 'Hardware acceleration: on / off' 10 74 { Switch-DiscordAccel }
New-AppHead 'Epic Games and Fortnite' 118
New-AppButton 'Clean Epic launcher logs and crashes' 10 144 { Do-AppClean 'epic' 'the Epic Games Launcher' @('EpicGamesLauncher','FortniteClient-Win64-Shipping') 'You stay signed in.' }
New-AppButton 'Start with Windows: on / off' 340 144 { Switch-AppStartup 'Epic' 'Epic Games Launcher' }
New-AppButton 'Clean Fortnite crash reports and old logs' 10 184 { Do-AppClean 'fortnite' 'Fortnite' @('FortniteClient-Win64-Shipping') 'Your settings and replays are not touched. If Epic support asked for a crash report, keep it.' }
New-AppHead 'NVIDIA' 228
New-AppButton 'Clean downloaded driver installers' 10 254 { Do-AppClean 'nvidia' 'NVIDIA installer' $null 'The installed driver stays. NVIDIA downloads again if it needs one.' }
New-AppButton 'Open NVIDIA Control Panel' 340 254 { Start-Process explorer.exe 'shell:AppsFolder\NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIACorp.NVIDIAControlPanel'; 'Opening NVIDIA Control Panel...' }
$apLow = New-Object Windows.Forms.CheckBox; $apLow.Location='10,298'; $apLow.Size='650,24'
$apLow.Text='While Fortnite runs, give Discord and the Epic launcher lower priority (keep MK Tweaks in the tray)'
$apLow.Checked = ((Get-Content "$env:APPDATA\PCTweaker-lowprio.txt" -ErrorAction SilentlyContinue) -eq '1')
$apLow.Add_CheckedChanged({ Set-Content "$env:APPDATA\PCTweaker-lowprio.txt" $(if($apLow.Checked){'1'}else{'0'}); if(-not $apLow.Checked){ Set-AppsPriority 'Normal' } })
$t16.Controls.AddRange(@($apLow,$apOut))
# Automatic Game Mode sits at the top; everything above is moved down to make room.
foreach($c in @($t16.Controls)){ $c.Top += 128 }
New-AppHead 'Automatic Game Mode' 8
$script:autoBoxes=@()
function New-AutoBox($text,$key,$x,$y,$w){
  $c=New-Object Windows.Forms.CheckBox; $c.Text=$text; $c.Tag=$key; $c.Location="$x,$y"; $c.Size="$w,24"
  $c.Checked = ((Get-AutoSet) -contains $key)
  $c.Add_CheckedChanged({ Set-Content "$env:APPDATA\PCTweaker-automode.txt" @($script:autoBoxes | Where-Object{ $_.Checked } | ForEach-Object{ $_.Tag }) })
  $script:autoBoxes+=$c; [void]$t16.Controls.Add($c)
}
New-AutoBox 'When Fortnite starts, turn Game Mode on by itself; undo it when Fortnite closes (keep MK Tweaks in the tray)' 'on' 10 34 650
$apCl=New-Object Windows.Forms.Label; $apCl.Text='Also close these while you play, and reopen them after:'; $apCl.Location='10,66'; $apCl.Size='650,20'; [void]$t16.Controls.Add($apCl)
New-AutoBox 'OneDrive' 'close|OneDrive' 10 90 110
New-AutoBox 'Edge' 'close|msedge' 130 90 80
New-AutoBox 'Chrome' 'close|chrome' 220 90 95
New-AutoBox 'Firefox' 'close|firefox' 325 90 95
New-AutoBox 'Phone Link' 'close|PhoneExperienceHost' 430 90 120

# ----- Tab: Game Boost (the tweaks that matter most for games) -----
$script:only=$null; $script:gbIdx=@(); $script:gbVis=@(); $script:gbBuilding=$false
$boostNames='Enable Game Mode','Game DVR','Game Bar capture','High Performance power plan','Ultimate Performance','Hardware GPU scheduling','power throttling','USB devices never sleep','mouse acceleration','Mouse pointer speed','Faster keyboard','Lower latency for windowed','fullscreen optimizations','Higher CPU/GPU priority','System response','Disable background apps','Disable toast popups','auto-maintenance','Xbox button','Memory integrity','faster Windows timer','Multiplane Overlay','Ethernet power saving','USB and HID devices never power down'
for($k=0;$k -lt $T.Count;$k++){ foreach($bn in $boostNames){ if($T[$k].n -like "*$bn*"){ $script:gbIdx += $k; break } } }
$gbi = New-Object Windows.Forms.Label; $gbi.Location='10,114'; $gbi.Size='650,40'
$gbi.Text='Tick what you want, then click Apply. Click a tweak to read what it does below the list. [SAFE] = no known downside; any other tag = read the warning first.'
if($script:cardOk){ $gbl = New-Object CardGrid; $gbl.Tag='gbVis'; $gbl.PaintCard=$l.PaintCard; $gbl.Location='10,198'; $gbl.Size='650,250' } else { $gbl = New-Object Windows.Forms.CheckedListBox; $gbl.Location='10,159'; $gbl.Size='650,185'; $gbl.CheckOnClick=$true }
$gbChips = New-ChipBar 'boost' 10 156 650
$gba = New-Object Windows.Forms.Button; $gba.Text='Apply selected boosts'; $gba.Location='10,538'; $gba.Size='320,36'
$gbu = New-Object Windows.Forms.Button; $gbu.Text='Undo highlighted tweak'; $gbu.Location='340,538'; $gbu.Size='320,36'
$gbs1 = New-Object Windows.Forms.Button; $gbs1.Text='Check all safe ones'; $gbs1.Location='10,580'; $gbs1.Size='320,32'
$gbs2 = New-Object Windows.Forms.Button; $gbs2.Text='Uncheck all'; $gbs2.Location='340,580'; $gbs2.Size='320,32'
$gbs = New-Object Windows.Forms.Label; $gbs.Location='10,454'; $gbs.Size='650,76'; $gbs.Text='Click any tweak above to read what it does, and what the risk is.'
function Rebuild-Boost{
  if(-not $gbl){ return }
  $script:gbBuilding=$true
  try{
    $keep=-1; if($gbl.SelectedIndex -ge 0 -and $gbl.SelectedIndex -lt $script:gbVis.Count){ $keep=$script:gbVis[$gbl.SelectedIndex] }
    $gbl.BeginUpdate(); if($script:cardOk){ $gbl.ClearCards() } else { $gbl.Items.Clear() }; $script:gbVis=@()
    foreach($k in $script:gbIdx){ if($script:riskTab.boost -and (Get-Risk $T[$k]) -ne $script:riskTab.boost){ continue }; if($script:cardOk){ $gbl.AddCard((Get-Text $k),[bool]$script:ck[$k]) } else { [void]$gbl.Items.Add((Get-Text $k),[bool]$script:ck[$k]) }; $script:gbVis += $k }
    try{ Set-ChipLook 'boost' }catch{}
    if($keep -ge 0){ $pos=[array]::IndexOf($script:gbVis,$keep); if($pos -ge 0){ $gbl.SelectedIndex=$pos } }
    $gbl.EndUpdate()
  } finally { $script:gbBuilding=$false }
}
$gbl.Add_ItemCheck({ param($sender,$e) if($script:gbBuilding){ return }; $kk=$script:gbVis[$e.Index]; $script:ck[$kk] = ("$($e.NewValue)" -eq 'Checked') })
$gbl.Add_SelectedIndexChanged({ if($script:gbBuilding){ return }; $ix=$gbl.SelectedIndex; if($ix -ge 0 -and $ix -lt $script:gbVis.Count){ $gbs.Text = Get-Desc $script:gbVis[$ix] } })
$gba.Add_Click({
  $script:only=@($script:gbIdx)
  try{
    if(-not (Confirm-ApplyFlow $gbs)){ return }
    $gbs.Text = Invoke-Busy "Applying tweaks..." { Do-Apply }
  } finally { $script:only=$null }
})
$gbu.Add_Click({
  $ix=$gbl.SelectedIndex
  if($ix -lt 0 -or $ix -ge $script:gbVis.Count){ $gbs.Text='Click a tweak in the list first (so it is highlighted), then click this button.'; return }
  $kk=$script:gbVis[$ix]
  $ok=[Windows.Forms.MessageBox]::Show("Undo this one tweak?`n`n"+(Get-Short $T[$kk]),'Undo highlighted tweak','YesNo','Question')
  if($ok -ne 'Yes'){ $gbs.Text='Cancelled.'; return }
  $gbs.Text = Do-UndoOne $kk
})
$gbs1.Add_Click({ foreach($k in $script:gbIdx){ $script:ck[$k] = [bool](-not $T[$k].w -and -not $T[$k].off) }; Rebuild-Boost; $gbs.Text='Checked every boost that has no warning. Nothing is changed until you click Apply.' })
$gbs2.Add_Click({ foreach($k in $script:gbIdx){ $script:ck[$k]=$false }; Rebuild-Boost; $gbs.Text='Everything unchecked.' })
$t9.Controls.AddRange(@($gbi,$gbChips,$gbl,$gba,$gbu,$gbs1,$gbs2,$gbs))

# ----- Tab: Game Tools -----
$gtH1 = New-Object Windows.Forms.Label; $gtH1.Location='10,10'; $gtH1.Size='650,36'
$gtH1.Text='1. Run a game on your real graphics card. Many laptops and PCs with two graphics chips run games on the weak one by accident. This is a normal Windows setting and can be undone.'
$gtG1 = New-Object Windows.Forms.Button; $gtG1.Text='Fortnite: use high-performance GPU'; $gtG1.Location='10,50'; $gtG1.Size='250,34'
$gtG2 = New-Object Windows.Forms.Button; $gtG2.Text='Pick another game (.exe)...'; $gtG2.Location='265,50'; $gtG2.Size='200,34'
$gtG3 = New-Object Windows.Forms.Button; $gtG3.Text='Undo GPU settings'; $gtG3.Location='470,50'; $gtG3.Size='190,34'
$gtH2 = New-Object Windows.Forms.Label; $gtH2.Location='10,96'; $gtH2.Size='650,36'
$gtH2.Text='2. Frame-time recorder: measures your real FPS and stutter during a match, before and after tweaks. It needs the free PresentMon console program (download it once yourself, then point to it here).'
$gtPm = New-Object Windows.Forms.TextBox; $gtPm.Location='10,138'; $gtPm.Size='470,25'
$gtBr = New-Object Windows.Forms.Button; $gtBr.Text='Browse for PresentMon...'; $gtBr.Location='490,134'; $gtBr.Size='170,30'
$gtPl = New-Object Windows.Forms.Label; $gtPl.Text='Game program:'; $gtPl.Location='10,176'; $gtPl.Size='95,22'
$gtPp = New-Object Windows.Forms.TextBox; $gtPp.Location='105,172'; $gtPp.Size='300,25'; $gtPp.Text='FortniteClient-Win64-Shipping.exe'
$gtSl = New-Object Windows.Forms.Label; $gtSl.Text='Seconds:'; $gtSl.Location='420,176'; $gtSl.Size='60,22'
$gtSs = New-Object Windows.Forms.TextBox; $gtSs.Location='485,172'; $gtSs.Size='60,25'; $gtSs.Text='60'
$gtR1 = New-Object Windows.Forms.Button; $gtR1.Text='Record BEFORE'; $gtR1.Location='10,206'; $gtR1.Size='205,34'
$gtR2 = New-Object Windows.Forms.Button; $gtR2.Text='Record AFTER'; $gtR2.Location='225,206'; $gtR2.Size='205,34'
$gtR3 = New-Object Windows.Forms.Button; $gtR3.Text='Compare'; $gtR3.Location='440,206'; $gtR3.Size='220,34'
$gtH3 = New-Object Windows.Forms.Label; $gtH3.Location='10,252'; $gtH3.Size='650,22'
$gtH3.Text='3. Reports and fixes (they only read information, except Re-apply potato):'
$gtB1 = New-Object Windows.Forms.Button; $gtB1.Text='Boot time report'; $gtB1.Location='10,280'; $gtB1.Size='160,34'
$gtB2 = New-Object Windows.Forms.Button; $gtB2.Text='GPU monitor (NVIDIA)'; $gtB2.Location='176,280'; $gtB2.Size='160,34'
$gtB3 = New-Object Windows.Forms.Button; $gtB3.Text='Save PC report'; $gtB3.Location='342,280'; $gtB3.Size='150,34'
$gtB4 = New-Object Windows.Forms.Button; $gtB4.Text='Re-apply potato'; $gtB4.Location='498,280'; $gtB4.Size='162,34'
$gtOut = New-Object Windows.Forms.TextBox; $gtOut.Multiline=$true; $gtOut.ReadOnly=$true; $gtOut.ScrollBars='Vertical'; $gtOut.Location='10,324'; $gtOut.Size='650,170'
$gtG1.Add_Click({
  try{
    $ex=Find-FortniteExe
    if(-not $ex){ $gtOut.Text='Could not find Fortnite automatically. Use "Pick another game (.exe)" and choose FortniteClient-Win64-Shipping.exe (usually in Epic Games\Fortnite\FortniteGame\Binaries\Win64).'; return }
    $gtOut.Text = Set-GpuPref $ex
  }catch{ $gtOut.Text='Could not set it: '+$_.Exception.Message }
})
$gtG2.Add_Click({
  try{
    $dlg=New-Object Windows.Forms.OpenFileDialog; $dlg.Filter='Programs (*.exe)|*.exe'; $dlg.Title='Choose the game program (.exe)'
    if($dlg.ShowDialog() -eq 'OK'){ $gtOut.Text = Set-GpuPref $dlg.FileName } else { $gtOut.Text='Cancelled. Nothing was changed.' }
  }catch{ $gtOut.Text='Could not set it: '+$_.Exception.Message }
})
$gtG3.Add_Click({ try{ $gtOut.Text = Restore-GpuPref }catch{ $gtOut.Text='Could not undo: '+$_.Exception.Message } })
$gtBr.Add_Click({
  try{
    $dlg=New-Object Windows.Forms.OpenFileDialog; $dlg.Filter='PresentMon (*.exe)|*.exe'; $dlg.Title='Choose the PresentMon console program'
    if($dlg.ShowDialog() -eq 'OK'){ $gtPm.Text=$dlg.FileName }
  }catch{}
})
$gtR1.Add_Click({ try{ $gtOut.Text="Recording $($gtSs.Text) seconds... play normally. Do not close this window."; [Windows.Forms.Application]::DoEvents(); $gtOut.Text = Invoke-Busy "Recording frame times..." { Record-Frames $gtPm.Text $gtPp.Text $gtSs.Text $frameBefore } }catch{ $gtOut.Text='Could not record: '+$_.Exception.Message } })
$gtR2.Add_Click({ try{ $gtOut.Text="Recording $($gtSs.Text) seconds... play the same way as before. Do not close this window."; [Windows.Forms.Application]::DoEvents(); $gtOut.Text = Invoke-Busy "Recording frame times..." { Record-Frames $gtPm.Text $gtPp.Text $gtSs.Text $frameAfter } }catch{ $gtOut.Text='Could not record: '+$_.Exception.Message } })
$gtR3.Add_Click({ try{ $gtOut.Text = Compare-Frames }catch{ $gtOut.Text='Could not compare: '+$_.Exception.Message } })
$gtB1.Add_Click({ try{ $gtOut.Text='Reading Windows startup records...'; [Windows.Forms.Application]::DoEvents(); $gtOut.Text = Invoke-Busy "Reading boot records..." { Get-BootReport } }catch{ $gtOut.Text='Could not read it: '+$_.Exception.Message } })
$gtB2.Add_Click({ try{ $gtOut.Text = Get-GpuMonitor }catch{ $gtOut.Text='Could not read it: '+$_.Exception.Message } })
$gtB3.Add_Click({ try{ $gtOut.Text='Making the report...'; [Windows.Forms.Application]::DoEvents(); $gtOut.Text = Invoke-Busy "Making the report..." { Save-PcReport } }catch{ $gtOut.Text='Could not save it: '+$_.Exception.Message } })
$gtB4.Add_Click({ try{ $gtOut.Text = Reapply-Potato; Update-PotatoNotice }catch{ $gtOut.Text='Could not re-apply: '+$_.Exception.Message } })
# ----- Fortnite resolution (stretched) -----
# Fortnite only keeps a resolution its display driver actually reports; anything else is thrown
# away and the file rewritten on the next launch. So the list is built from real display modes
# rather than from a hard-coded set of "pro" resolutions that may not exist on this monitor.
$script:fnCfgPath = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"

function Get-DisplayModes{
  $seen=@{}
  try{
    foreach($r in (Get-CimInstance -ClassName CIM_VideoControllerResolution -ErrorAction Stop)){
      $w=[int]$r.HorizontalResolution; $h=[int]$r.VerticalResolution
      if($w -gt 0 -and $h -gt 0){ $seen["$w" + 'x' + "$h"]=@($w,$h) }
    }
  }catch{}
  $rows=@()
  foreach($k in $seen.Keys){
    $w=$seen[$k][0]; $h=$seen[$k][1]
    $ar=[math]::Round($w/[double]$h,3)
    $tag = if([math]::Abs($ar-1.778) -lt 0.02){ '16:9 native' }
           elseif([math]::Abs($ar-1.333) -lt 0.02){ '4:3 stretched' }
           elseif([math]::Abs($ar-1.6) -lt 0.02){ '16:10' }
           elseif($ar -lt 1.77){ 'stretched' }
           else { "$ar" }
    $rows += [pscustomobject]@{ W=$w; H=$h; Text=("{0}x{1}   ({2})" -f $w,$h,$tag) }
  }
  return @($rows | Sort-Object -Property @{Expression='H';Descending=$true},@{Expression='W';Descending=$true})
}

function Get-FnRes{
  if(-not (Test-Path $script:fnCfgPath)){ return $null }
  try{
    $raw=[IO.File]::ReadAllText($script:fnCfgPath)
    $x=[regex]::Match($raw,'(?m)^ResolutionSizeX=(\d+)')
    $y=[regex]::Match($raw,'(?m)^ResolutionSizeY=(\d+)')
    if($x.Success -and $y.Success){ return @([int]$x.Groups[1].Value,[int]$y.Groups[1].Value) }
  }catch{}
  return $null
}

function Set-FnRes($w,$h){
  if(@(Get-Process -Name 'FortniteClient-Win64-Shipping','FortniteLauncher' -ErrorAction SilentlyContinue).Count){
    return 'Fortnite is running, and it rewrites this file when it closes - the change would be lost. Close the game first.'
  }
  if(-not (Test-Path $script:fnCfgPath)){ return 'Fortnite settings file not found. Run Fortnite once first.' }
  $w=[int]$w; $h=[int]$h
  if($w -lt 640 -or $h -lt 480 -or $w -gt 7680 -or $h -gt 4320){ return 'That resolution is outside anything a display accepts.' }
  $modes=Get-DisplayModes
  $known=@($modes | Where-Object { $_.W -eq $w -and $_.H -eq $h }).Count -gt 0
  Backup-File $script:fnCfgPath
  $wasRO=(Get-Item -LiteralPath $script:fnCfgPath).IsReadOnly
  if($wasRO){ Set-ItemProperty -LiteralPath $script:fnCfgPath -Name IsReadOnly -Value $false }
  $old=Get-FnRes
  try{
    $raw=[IO.File]::ReadAllText($script:fnCfgPath)
    # value-only replacements, so line endings and the rest of the file are untouched
    foreach($pair in @(@('ResolutionSizeX',$w),@('ResolutionSizeY',$h),
                       @('LastUserConfirmedResolutionSizeX',$w),@('LastUserConfirmedResolutionSizeY',$h))){
      $raw=[regex]::Replace($raw,('(?m)^(' + $pair[0] + '=)\d+'),('${1}' + $pair[1]),1)
    }
    # No BOM: the game's parser does not expect one.
    [IO.File]::WriteAllText($script:fnCfgPath,$raw,(New-Object Text.UTF8Encoding($false)))
  } finally { if($wasRO){ Set-ItemProperty -LiteralPath $script:fnCfgPath -Name IsReadOnly -Value $true } }
  $was = if($old){ "$($old[0])x$($old[1])" } else { 'unknown' }
  Write-Log ("Fortnite resolution: $was -> ${w}x${h}")
  $msg = "Fortnite resolution $was -> ${w}x${h}. Start Fortnite and check Settings > Video."
  if(-not $known){ $msg += " NOTE: your display does not report ${w}x${h}, so Fortnite will probably discard it. Create it as a custom resolution in the NVIDIA app first." }
  elseif($w/[double]$h -lt 1.77){ $msg += ' For it to fill the screen rather than show black bars, set GPU scaling to Full-screen in the NVIDIA app.' }
  return $msg
}

$grH = New-Object Windows.Forms.Label; $grH.Location='10,502'; $grH.Size='650,20'
$grH.Text='Fortnite resolution (stretched play)'
$grL = New-Object Windows.Forms.Label; $grL.Text='Resolution:'; $grL.Location='10,530'; $grL.Size='72,22'
$grC = New-Object Windows.Forms.ComboBox; $grC.DropDownStyle='DropDown'; $grC.Location='84,526'; $grC.Size='210,26'
$grB1 = New-Object Windows.Forms.Button; $grB1.Text='Read current'; $grB1.Location='302,525'; $grB1.Size='120,28'
$grB2 = New-Object Windows.Forms.Button; $grB2.Text='Save'; $grB2.Location='428,525'; $grB2.Size='110,28'
$grB3 = New-Object Windows.Forms.Button; $grB3.Text='Back to native'; $grB3.Location='544,525'; $grB3.Size='116,28'
$grN = New-Object Windows.Forms.Label; $grN.Location='10,558'; $grN.Size='650,32'
$grN.Text='Only resolutions your monitor actually reports will stick - the rest are listed for reference. Close Fortnite before saving, then set GPU scaling to Full-screen in the NVIDIA app so a 4:3 mode stretches instead of showing bars.'

function Fill-ResBox{
  $grC.Items.Clear()
  foreach($m in (Get-DisplayModes)){ [void]$grC.Items.Add($m.Text) }
  $cur=Get-FnRes
  if($cur){
    $want="$($cur[0])x$($cur[1])"
    $hit=@($grC.Items | Where-Object { $_ -like ($want + '*') })
    if($hit.Count){ $grC.SelectedItem=$hit[0] } else { $grC.Text=$want }
  }
}

$grB1.Add_Click({
  try{
    Fill-ResBox
    $cur=Get-FnRes
    if($cur){ $gtOut.Text = "Fortnite is currently set to $($cur[0])x$($cur[1]).`r`n`r`nYour display reports " + (@(Get-DisplayModes).Count) + " modes; the drop-down lists them all, widest first." }
    else { $gtOut.Text='Could not read a resolution from Fortnite settings.' }
  }catch{ $gtOut.Text='Could not read it: '+$_.Exception.Message }
})

$grB3.Add_Click({
  try{
    $b=[Windows.Forms.Screen]::PrimaryScreen.Bounds
    $ans=[Windows.Forms.MessageBox]::Show("Put Fortnite back to $($b.Width)x$($b.Height)?`n`nThis is your main screen's normal resolution, so the stretch goes away.",'Back to native','YesNo','Question')
    if($ans -ne 'Yes'){ $gtOut.Text='Cancelled. Nothing was changed.'; return }
    $gtOut.Text = Set-FnRes $b.Width $b.Height
    Fill-ResBox
  }catch{ $gtOut.Text='Could not change it: '+$_.Exception.Message }
})
$grB2.Add_Click({
  try{
    $t=[string]$grC.Text
    $m=[regex]::Match($t,'^\s*(\d+)\s*[xX]\s*(\d+)')
    if(-not $m.Success){ $gtOut.Text='Pick a resolution from the list, or type one like 1440x1080.'; return }
    $w=[int]$m.Groups[1].Value; $h=[int]$m.Groups[2].Value
    $ans=[Windows.Forms.MessageBox]::Show("Set Fortnite's resolution to ${w}x${h}?`n`nYour current settings file is backed up first, and you can set it back from Fortnite's own video settings at any time.",'Fortnite resolution','YesNo','Question')
    if($ans -ne 'Yes'){ $gtOut.Text='Cancelled. Nothing was changed.'; return }
    $gtOut.Text = Set-FnRes $w $h
  }catch{ $gtOut.Text='Could not save it: '+$_.Exception.Message }
})

$t10.Controls.AddRange(@($gtH1,$gtG1,$gtG2,$gtG3,$gtH2,$gtPm,$gtBr,$gtPl,$gtPp,$gtSl,$gtSs,$gtR1,$gtR2,$gtR3,$gtH3,$gtB1,$gtB2,$gtB3,$gtB4,$gtOut,$grH,$grL,$grC,$grB1,$grB2,$grB3,$grN))

# ----- Tab: Fortnite (settings viewer, auto re-apply, readiness check) -----
$fnIni = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"
$fnAutoFile = "$env:APPDATA\OptimizeV1-fnauto.txt"
function Get-FnGame{ if(Test-Path -LiteralPath $fnIni){ return [pscustomobject]@{Name='FortniteGame (Unreal Engine)';Path=$fnIni;Type='ue'} }; return $null }
function Get-FnVal($txt,$key){ foreach($ln in $txt){ if($ln -match ('^' + [regex]::Escape($key) + '=(.*)$')){ return $Matches[1].Trim() } }; return $null }
# One row per setting we care about. Flag = the file holds something higher than the level you picked.
function Get-FnRows($level){
  $g=Get-FnGame; if(-not $g){ return @() }
  $txt=@(Get-Content -LiteralPath $g.Path)
  $tq = if($level -ge 4){ 40.0 } elseif($level -ge 3){ 50.0 } elseif($level -ge 2){ 75.0 } else { $null }
  $rx=0; $ry=0; $v=Get-FnVal $txt 'ResolutionSizeX'; if($v){ $rx=[int]$v }; $v=Get-FnVal $txt 'ResolutionSizeY'; if($v){ $ry=[int]$v }
  $rows=@()
  foreach($q in @(@('3D resolution (sg.ResolutionQuality)','sg.ResolutionQuality'),@('3D resolution, no upscaler','NeverUpscaledResolutionQuality'),@('3D resolution, with upscaler','PotentiallyUpscaledResolutionQuality'))){
    $val=Get-FnVal $txt $q[1]; $fl=$false; if($tq -and $null -ne $val){ try{ $fl=([double]$val -gt $tq + 0.01) }catch{} }
    $rows += [pscustomobject]@{Label=$q[0];Key=$q[1];Value=$val;Flag=$fl;Target=$(if($tq){"$tq or lower"}else{''})}
  }
  foreach($d in @(@('Render width (pixels)','DesiredScreenWidth',$rx),@('Render height (pixels)','DesiredScreenHeight',$ry))){
    $val=Get-FnVal $txt $d[1]; $fl=$false; $tg=''
    if($tq -and $d[2] -gt 0 -and $null -ne $val){ $t2v=[int][math]::Round($d[2]*$tq/100); $tg="$t2v or lower"; try{ $fl=([double]$val -gt $t2v) }catch{} }
    $rows += [pscustomobject]@{Label=$d[0];Key=$d[1];Value=$val;Flag=$fl;Target=$tg}
  }
  foreach($z in 'ViewDistance','Shadow','AntiAliasing','Texture','Effects','PostProcess','Foliage','Shading','GlobalIllumination','Reflection','Landscape'){
    $key="sg.${z}Quality"; $val=Get-FnVal $txt $key; $fl=$false
    if($null -ne $val){ try{ $fl=([double]$val -gt 1) }catch{} }
    $rows += [pscustomobject]@{Label="$z quality";Key=$key;Value=$val;Flag=$fl;Target='0 (Fortnite may hold 1)'}
  }
  foreach($b in @(@('V-Sync','bUseVSync'),@('Motion blur','bMotionBlur'),@('Grass','bShowGrass'),@('HUD parallax','bAllowUIParallax'),@('Nanite','bUseNanite'))){
    $val=Get-FnVal $txt $b[1]; $fl=($null -ne $val -and $val -ne 'False')
    if($b[1] -eq 'bUseNanite'){ $fl=$false }   # we never touch Nanite, just show it
    $rows += [pscustomobject]@{Label=$b[0];Key=$b[1];Value=$val;Flag=$fl;Target='False'}
  }
  return $rows
}
function Get-FnDrift($level){ return @(Get-FnRows $level | Where-Object{ $_.Flag }) }
function Get-FnView($level){
  $g=Get-FnGame; if(-not $g){ return 'Fortnite settings file not found. Start Fortnite once, close it and the Epic launcher, then click Refresh.' }
  $txt=@(Get-Content -LiteralPath $g.Path)
  $L=@()
  $L+="File: $($g.Path)"
  $L+="Last saved: $((Get-Item -LiteralPath $g.Path).LastWriteTime)"
  $L+="Fortnite running now: $(if(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count){'YES - close it before applying'}else{'no'})"
  $L+=''
  $fl=Get-FnVal $txt 'PreferredFeatureLevel'
  $L+=('Rendering mode        : ' + $(if($fl -match 'es31'){'Performance mode (fastest)'}elseif($fl){"$fl (not Performance mode: switch in-game, Settings > Video)"}else{'not found'}))
  $L+=('Anti-aliasing/upscaler: ' + (Get-FnVal $txt 'FortAntiAliasingMethod') + '   DLSS quality value: ' + (Get-FnVal $txt 'DLSSQuality'))
  $L+=('DLSS frame generation : ' + (Get-FnVal $txt 'bEnableDLSSFrameGeneration'))
  $L+=('Low latency (Reflex)  : ' + (Get-FnVal $txt 'LowInputLatencyModeIsEnabled'))
  $L+=('FPS limit             : ' + (Get-FnVal $txt 'FrameRateLimit') + '   Screen: ' + (Get-FnVal $txt 'ResolutionSizeX') + 'x' + (Get-FnVal $txt 'ResolutionSizeY'))
  $L+=''
  $L+="Settings compared with the level you picked above ('<-- put back' = higher than your level):"
  $rows=@(Get-FnRows $level)
  foreach($r in $rows){ $L += ('  {0,-34} {1,-12} {2}' -f $r.Label,$(if($null -eq $r.Value){'(not in file)'}else{$r.Value}),$(if($r.Flag){'<-- put back'}else{''})) }
  $bad=@($rows | Where-Object{ $_.Flag }).Count
  $L+=''
  $L+= $(if($bad){ "$bad setting(s) are higher than your level: Fortnite or an update put them back. Close Fortnite and click Apply now." }else{ 'Everything matches your level.' })
  return ($L -join "`r`n")
}
function Get-FnReady{
  $L=@(); $ok='[OK]    '; $ck='[CHECK] '; $in='[INFO]  '
  try{
    $cpu=(Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
    $mem=@(Get-CimInstance Win32_PhysicalMemory)
    if($mem.Count){
      $run=($mem|Measure-Object ConfiguredClockSpeed -Maximum).Maximum; $rated=($mem|Measure-Object Speed -Maximum).Maximum
      if($cpu -match 'Ryzen' -and $run -gt 6400){ $L+=$ck+"RAM runs at $run MHz. On Ryzen 7000 that is usually the slower 1:2 mode. In Ryzen Master (RAM page) U Clock Mode should be ON; DDR5-6000 in 1:1 mode is often smoother for Fortnite." }
      else{ $L+=$ok+"RAM runs at $run MHz (rated $rated MHz)." }
    }
  }catch{}
  try{
    $gps=@(Get-CimInstance Win32_VideoController | Where-Object{ $_.Name -notmatch 'Basic|Remote|Virtual' })
    foreach($gp in $gps){
      if($gp.CurrentRefreshRate){
        if($gp.CurrentRefreshRate -le 60){ $L+=$ck+"Display is at $($gp.CurrentRefreshRate) Hz. Set a higher refresh rate in Settings > System > Display > Advanced display." } else { $L+=$ok+"Display refresh rate: $($gp.CurrentRefreshRate) Hz ($($gp.Name))." }
      }
      if($gp.DriverDate -and $gp.Name -match 'NVIDIA|GeForce|Radeon RX'){
        $age=[int]((Get-Date)-$gp.DriverDate).TotalDays
        if($age -gt 180){ $L+=$ck+"Graphics driver for $($gp.Name) is $age days old. Check the maker's website for an update." } else { $L+=$ok+"Graphics driver for $($gp.Name) is recent ($age days old)." }
      }
    }
    if($gps.Count -gt 1){ $L+=$in+"Two graphics adapters found ($(($gps.Name) -join ' + ')). Use Games > Game Tools > 'Fortnite: use high-performance GPU' so the game never runs on the weaker one." }
  }catch{}
  try{
    $hw=(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).HwSchMode
    if($hw -eq 2){ $L+=$ok+'Hardware GPU scheduling is on.' } else { $L+=$in+'Hardware GPU scheduling is off. Turn it on if you use frame generation (Tweaks tab).' }
    $gm=(Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -ErrorAction SilentlyContinue).AutoGameModeEnabled
    if($gm -eq 0){ $L+=$ck+'Windows Game Mode is off. Turn it on (Tweaks tab).' } else { $L+=$ok+'Windows Game Mode is on.' }
    $pl=(powercfg /getactivescheme | Out-String)
    if($pl -match 'High|Ultimate'){ $L+=$ok+'Power plan: '+(($pl -replace '.*\((.*)\).*','$1').Trim()) } else { $L+=$ck+'Power plan is not High or Ultimate Performance: '+(($pl -replace '.*\((.*)\).*','$1').Trim()) }
  }catch{}
  try{
    $dg=Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard -ErrorAction SilentlyContinue
    if($dg -and (@($dg.SecurityServicesRunning) -contains 2)){ $L+=$in+'Memory integrity (VBS) is on. It can cost a few percent FPS. See the Tweaks tab for the security trade-off.' }
  }catch{}
  try{
    $ups=@(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Up' })
    $wired=@($ups | Where-Object{ $_.InterfaceDescription -notmatch 'Wi-?Fi|Wireless|802\.11|WLAN|Bluetooth' })
    if($wired.Count){ $L+=$ok+"Wired network: $($wired[0].Name) at $($wired[0].LinkSpeed)." } elseif($ups.Count){ $L+=$ck+'You are on Wi-Fi. A wired connection gives steadier ping in Fortnite.' }
    $eth=@(Get-EthPowerProps | Where-Object{ $_.DisplayValue -eq 'Enabled' })
    if($eth.Count){ $L+=$ck+"Network card power saving is on ($(($eth.DisplayName) -join ', ')). The Tweaks tab has 'Ethernet power saving off'." }
  }catch{}
  try{
    $inst=$null
    foreach($m in @(Get-ChildItem "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests" -Filter *.item -ErrorAction SilentlyContinue)){
      try{ $j=Get-Content $m.FullName -Raw | ConvertFrom-Json; if($j.AppName -eq 'Fortnite'){ $inst=$j.InstallLocation } }catch{}
    }
    if($inst){
      $dl=$inst.Substring(0,1)
      $mt="$((Get-Partition -DriveLetter $dl -ErrorAction Stop | Get-Disk | Get-PhysicalDisk).MediaType)"
      if($mt -eq 'SSD'){ $L+=$ok+"Fortnite is installed on an SSD ($inst)." } else { $L+=$ck+"Fortnite is on a $mt drive ($inst). An SSD loads and streams much faster." }
    }
  }catch{}
  try{
    $g=Get-FnGame
    if($g){
      $txt=@(Get-Content -LiteralPath $g.Path)
      if((Get-FnVal $txt 'PreferredFeatureLevel') -match 'es31'){ $L+=$ok+'Fortnite is in Performance rendering mode.' } else { $L+=$ck+'Fortnite is not in Performance rendering mode. Switch it in-game: Settings > Video > Rendering Mode.' }
      if((Get-FnVal $txt 'bEnableDLSSFrameGeneration') -eq 'True'){ $L+=$ck+'DLSS frame generation is on. It can feel laggy even when the FPS number is higher.' }
      if((Get-FnVal $txt 'bUseVSync') -eq 'True'){ $L+=$ck+'V-Sync is on. Turn it off for lower input delay.' }
      if((Get-FnVal $txt 'LowInputLatencyModeIsEnabled') -ne 'True'){ $L+=$ck+'NVIDIA Reflex / low latency mode is off in the file. Turn on Reflex in-game if you have an NVIDIA card.' }
    }
  }catch{}
  try{
    $mb=[math]::Round((@(Get-Process -ErrorAction SilentlyContinue | Where-Object{ $_.ProcessName -match '^(EpicWebHelper|EOSOverlayRenderer|EpicGamesLauncher)' } | Measure-Object WorkingSet64 -Sum).Sum)/1MB)
    if($mb -gt 300){ $L+=$in+"Epic launcher helpers are using about $mb MB. You can close them from the Close Apps tab (they are not ticked automatically)." }
  }catch{}
  $L+=$in+"Do not use 'Clear shader cache' for Fortnite: it rebuilds shaders after every update and causes stutter."
  $L+=$in+'Memory-speed tip: record Fortnite with the Frame-time recorder before and after any BIOS or tweak change, so you see what really helped.'
  return ($L -join "`r`n")
}
$fnH =New-Object Windows.Forms.Label; $fnH.Location='10,10'; $fnH.Size='650,36'
$fnH.Text='Shows what is in Fortnite''s settings file right now and keeps your low settings in place. Close Fortnite and the Epic launcher before applying.'
$fnLvlL = New-Object Windows.Forms.Label; $fnLvlL.Text='Level:'; $fnLvlL.Location='10,54'; $fnLvlL.Size='55,22'
$fnLvl = New-Object Windows.Forms.ComboBox; $fnLvl.DropDownStyle='DropDownList'; $fnLvl.Location='65,50'; $fnLvl.Size='595,28'
foreach($x in $lvl.Items){ [void]$fnLvl.Items.Add($x) }
$fnLvl.SelectedIndex=3
$fnView = New-Object Windows.Forms.TextBox; $fnView.Multiline=$true; $fnView.ReadOnly=$true; $fnView.ScrollBars='Vertical'; $fnView.WordWrap=$false; $fnView.Location='10,86'; $fnView.Size='650,130'
$fnView.Font = New-Object Drawing.Font('Consolas',9)
$fnB1 = New-Object Windows.Forms.Button; $fnB1.Text='Refresh view'; $fnB1.Location='10,224'; $fnB1.Size='205,34'
$fnB2 = New-Object Windows.Forms.Button; $fnB2.Text='Apply now'; $fnB2.Location='225,224'; $fnB2.Size='205,34'
$fnB3 = New-Object Windows.Forms.Button; $fnB3.Text='Readiness check'; $fnB3.Location='440,224'; $fnB3.Size='220,34'
$fnB4 = New-Object Windows.Forms.Button; $fnB4.Text='PS5 checklist'; $fnB4.Location='440,422'; $fnB4.Size='220,30'
$fnAuto = New-Object Windows.Forms.CheckBox; $fnAuto.Location='10,264'; $fnAuto.Size='440,24'
$fnSR = New-Object Windows.Forms.Button; $fnSR.Text='Last session report'; $fnSR.Location='455,262'; $fnSR.Size='205,28'
$fnAuto.Text='Put this level back automatically after Fortnite closes (keep this app open)'
$fnS = New-Object Windows.Forms.Label; $fnS.Location='10,616'; $fnS.Size='650,36'
$script:fnInit=$true
try{ if(Test-Path $fnAutoFile){ $sv=[int](Get-Content $fnAutoFile | Select-Object -First 1); if($sv -ge 0 -and $sv -lt $fnLvl.Items.Count){ $fnLvl.SelectedIndex=$sv; $fnAuto.Checked=$true } } }catch{}
$script:fnInit=$false
$fnB1.Add_Click({ try{ $fnView.Text = Get-FnView $fnLvl.SelectedIndex }catch{ $fnView.Text='Could not read the file: '+$_.Exception.Message } })
$fnLvl.Add_SelectedIndexChanged({
  if($script:fnInit){ return }
  try{ if($fnAuto.Checked){ [string]$fnLvl.SelectedIndex | Set-Content $fnAutoFile }; $fnView.Text = Get-FnView $fnLvl.SelectedIndex }catch{}
})
$fnB2.Add_Click({
  try{
    $g=Get-FnGame; if(-not $g){ $fnS.Text='Fortnite settings file not found. Start Fortnite once, close it, then try again.'; return }
    Set-Potato $g $fnLvl.SelectedIndex
    Write-Log ('Fortnite viewer: applied level ' + $fnLvl.SelectedIndex)
    $fnView.Text = Get-FnView $fnLvl.SelectedIndex
    $fnS.Text='Applied. Start Fortnite and check Settings > Video. A backup of your original file is next to it (.pctweaker.bak).'
  }catch{ $fnS.Text=$_.Exception.Message }
})
$fnB3.Add_Click({ $fnView.Text = Invoke-Busy 'Checking your PC for Fortnite...' { Get-FnReady }; $fnS.Text='Readiness check finished. Read-only: nothing was changed.' })
$fnAuto.Add_CheckedChanged({
  if($script:fnInit){ return }
  try{
    if($fnAuto.Checked){ [string]$fnLvl.SelectedIndex | Set-Content $fnAutoFile; Write-Log ('Auto re-apply on, level ' + $fnLvl.SelectedIndex); $fnS.Text='On. When Fortnite closes, this app checks the file and puts your level back if the game changed it. Keep this app open while you play.' }
    else{ if(Test-Path $fnAutoFile){ Remove-Item $fnAutoFile -Force }; Write-Log 'Auto re-apply off'; $fnS.Text='Auto re-apply is off.' }
  }catch{ $fnS.Text='Could not save that choice: '+$_.Exception.Message }
})
# Watches for Fortnite closing. Waits a few seconds so the game finishes writing, then re-applies only if it changed things.
# --- session recorder: while Fortnite runs, ping your router and 1.1.1.1 once a second; when it closes, read Fortnite's own log
#     (hitches, game server, match times) and write a short report. Uses almost no CPU. ---
$sessFile = "$env:APPDATA\OptimizeV1-last-session.txt"
$script:sess=$null; $script:sessDone=$null
function Start-SessionRec{
  if($script:sess -or $script:nmSync){ return }
  $gw=''; try{ $gw=Get-DefaultGateway }catch{}
  if(-not $gw -or $gw -eq '0.0.0.0'){ $gw='1.1.1.1' }
  $sync=[hashtable]::Synchronized(@{Run=$true;Names=@('router','1.1.1.1');Samples=@((New-Object Collections.ArrayList),(New-Object Collections.ArrayList));Sent=[long[]](0,0);Lost=[long[]](0,0);Events=(New-Object Collections.ArrayList)})
  $ps=[powershell]::Create()
  [void]$ps.AddScript({
    param($sync,$gw)
    $png=New-Object Net.NetworkInformation.Ping; $targets=@($gw,'1.1.1.1')
    $hist=@((New-Object Collections.Generic.List[double]),(New-Object Collections.Generic.List[double]))
    while($sync.Run){
      $t0=Get-Date
      for($i=0;$i -lt 2;$i++){
        $rtt=-1; try{ $r=$png.Send($targets[$i],800); if($r.Status -eq 'Success'){ $rtt=[double]$r.RoundtripTime } }catch{}
        $sync.Sent[$i]++
        if($rtt -lt 0){ $sync.Lost[$i]++; [void]$sync.Events.Add([pscustomobject]@{T=(Get-Date);Who=$sync.Names[$i];Msg='packet lost'}) }
        else{
          [void]$sync.Samples[$i].Add($rtt); if($sync.Samples[$i].Count -gt 20000){ $sync.Samples[$i].RemoveAt(0) }
          $h=$hist[$i]; $h.Add($rtt); if($h.Count -gt 30){ $h.RemoveAt(0) }
          $c=$h.ToArray(); [Array]::Sort($c); $base=$c[[int]($h.Count/2)]
          if($h.Count -ge 5 -and $rtt -gt [math]::Max(60,$base*3)){ [void]$sync.Events.Add([pscustomobject]@{T=(Get-Date);Who=$sync.Names[$i];Msg=("spike {0} ms (normal about {1} ms)" -f $rtt,$base)}) }
        }
      }
      $left=1000-((Get-Date)-$t0).TotalMilliseconds; if($left -gt 50){ Start-Sleep -Milliseconds ([int]$left) }
    }
  }).AddArgument($sync).AddArgument($gw)
  $script:sess=@{Sync=$sync;PS=$ps;H=$ps.BeginInvoke();Start=(Get-Date)}
  Write-Log 'Session recorder started (Fortnite is running)'
}
function Stop-SessionRec{
  $s=$script:sess; if(-not $s){ return }
  $s.Sync.Run=$false; $s.End=(Get-Date)
  try{ [void]$s.H.AsyncWaitHandle.WaitOne(2500); $s.PS.Dispose() }catch{}
  $script:sess=$null; $script:sessDone=$s
}
# Reads Fortnite's own log between two local times: hitches, game servers joined, and when you were in a match.
function Get-FnLogStats($from,$to,$logPath=$null){
  $log = if($logPath){ $logPath } else { "$env:LOCALAPPDATA\FortniteGame\Saved\Logs\FortniteGame.log" }
  $res=@{Hitches=@();Servers=@();Matches=@()}
  if(-not (Test-Path $log)){ return $res }
  $join=$null
  foreach($ln in (Get-Content $log -Tail 150000)){
    if($ln -notmatch '^\[(\d{4})\.(\d\d)\.(\d\d)-(\d\d)\.(\d\d)\.(\d\d):\d+\]'){ continue }
    $t=[datetime]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3],[int]$Matches[4],[int]$Matches[5],[int]$Matches[6],[DateTimeKind]::Utc).ToLocalTime()
    if($t -lt $from.AddSeconds(-30) -or $t -gt $to.AddSeconds(30)){ continue }
    if($ln -match 'LogFortHitches: HITCHHUNTER: Hitch in (\w+) of ([\d.]+) ms'){ $res.Hitches += [pscustomobject]@{T=$t;Ms=[double]$Matches[2]} }
    elseif($ln -match 'UPendingNetGame::SendInitialJoin.*RemoteAddr: ([\d.]+):(\d+)'){ $res.Servers += [pscustomobject]@{T=$t;Addr="$($Matches[1]):$($Matches[2])"}; $join=$t }
    elseif($ln -match 'LogNet: Browse: /Game/Maps/Frontend' -and $join){ $res.Matches += [pscustomobject]@{From=$join;To=$t}; $join=$null }
  }
  if($join){ $res.Matches += [pscustomobject]@{From=$join;To=$to} }
  return $res
}
function Build-SessionReport($s){
  $L=@(); $dur=[int](($s.End-$s.Start).TotalMinutes)
  $L+="FORTNITE SESSION REPORT"; $L+="From $($s.Start.ToString('yyyy-MM-dd HH:mm:ss')) to $($s.End.ToString('HH:mm:ss')) (about $dur min)"; $L+=''
  $lg=Get-FnLogStats $s.Start $s.End
  $L+='GAME SERVERS JOINED'
  if($lg.Servers.Count){ foreach($g in ($lg.Servers | Group-Object Addr)){ $L+=("  {0}  x{1}, first at {2}" -f $g.Name,$g.Count,$g.Group[0].T.ToString('HH:mm:ss')) }; $L+='  (look the address up on a site like ipinfo.io to see which cloud and city it is in)' } else { $L+='  none found in the log' }
  $L+=''; $L+='MATCHES / MODES'
  if($lg.Matches.Count){ $i=1; foreach($m in $lg.Matches){ $L+=("  #{0}: {1} to {2} ({3:N1} min)" -f $i,$m.From.ToString('HH:mm:ss'),$m.To.ToString('HH:mm:ss'),($m.To-$m.From).TotalMinutes); $i++ } } else { $L+='  none detected' }
  $inM={ param($t) foreach($m in $lg.Matches){ if($t -ge $m.From -and $t -le $m.To){ return $true } }; return $false }
  $L+=''; $L+='GAME HITCHES (Fortnite measured a slow frame)'
  $hm=@($lg.Hitches | Where-Object{ (& $inM $_.T) -and $_.Ms -ge 50 }); $ho=@($lg.Hitches | Where-Object{ -not (& $inM $_.T) })
  $L+=("  During matches: {0} (worst {1} ms)   |   at loading screens/menus: {2}" -f $hm.Count,$(if($hm.Count){[int](($hm|Measure-Object Ms -Max).Maximum)}else{0}),$ho.Count)
  foreach($h in ($hm | Sort-Object Ms -Descending | Select-Object -First 5)){ $L+=("    {0}  {1} ms" -f $h.T.ToString('HH:mm:ss'),[int]$h.Ms) }
  # Hitches per HOUR is misleading: it rises with how many matches get played, not with how bad
  # things are. Measured across 14 of this PC's sessions, the per-match figure is the stable one.
  $mc=$lg.Matches.Count
  if($mc -gt 0){
    $L+=''; $L+='STUTTER PER MATCH'
    $L+=("  {0} in-match hitch(es) over {1} match(es) = {2} per match" -f $hm.Count,$mc,[math]::Round($hm.Count/$mc,1))
    $L+='  For comparison on this PC: about 6 per match in the first half hour of play,'
    $L+='  rising to about 13 per match once Fortnite has been open two hours or more.'
    if($dur -ge 60){ $L+=("  This session ran {0} min. Closing and reopening Fortnite every 45-60 min keeps it near the low end." -f $dur) }
  }
  $L+=''; $L+='NETWORK (1 ping per second while Fortnite ran)'
  for($i=0;$i -lt 2;$i++){
    $sm=@($s.Sync.Samples[$i].ToArray() | Sort-Object); $sent=$s.Sync.Sent[$i]; $lost=$s.Sync.Lost[$i]
    if($sm.Count){ $L+=("  {0,-8} avg {1} ms, 95% under {2} ms, worst {3} ms, lost {4} of {5} ({6}%)" -f $s.Sync.Names[$i],[int](($sm|Measure-Object -Average).Average),[int]$sm[[math]::Min($sm.Count-1,[int]($sm.Count*0.95))],[int]$sm[-1],$lost,$sent,$(if($sent){[math]::Round(100.0*$lost/$sent,1)}else{0})) } else { $L+="  $($s.Sync.Names[$i]): no replies" }
  }
  $ev=@($s.Sync.Events.ToArray() | Sort-Object T)
  $L+=("  Spikes and lost packets: {0}" -f $ev.Count)
  foreach($e in ($ev | Select-Object -First 12)){ $L+=("    {0}  {1}: {2}" -f $e.T.ToString('HH:mm:ss'),$e.Who,$e.Msg) }
  if($ev.Count -gt 12){ $L+="    ... and $($ev.Count-12) more" }
  $evM=@($ev | Where-Object{ & $inM $_.T })
  $L+=''; $L+='WHAT IT MEANS'
  $r=0; if($s.Sync.Sent[0]){ $r=[math]::Round(100.0*$s.Sync.Lost[0]/$s.Sync.Sent[0],1) }
  if($r -gt 0.5){ $L+="  Your router lost $r% of pings: check the cable, port, or router." } else { $L+='  Your connection to the router was clean.' }
  if($evM.Count -gt 5){ $L+="  $($evM.Count) network spikes or losses happened during matches. If you felt lag, the internet side is the likely cause." } elseif($hm.Count -gt 5){ $L+="  Several in-match hitches ($($hm.Count)) but few network problems: the game or PC hitched more than the network did." } else { $L+='  Few problems were recorded. If it still felt laggy, compare with another mode or time of day.' }
  $L+='  The numbers are a guide: they cannot see the controller, mouse or monitor delay.'
  ($L -join "`r`n") | Set-Content $sessFile
  Write-Log ("Session report saved: {0} match(es), {1} in-match hitch(es), {2} network event(s)" -f $lg.Matches.Count,$hm.Count,$ev.Count)
  $sum = "{0} min, {1} in-match hitch(es), {2} network spike(s)/loss(es)." -f $dur,$hm.Count,$ev.Count
  try{ if($trayIcon.Visible){ $trayIcon.ShowBalloonTip(5000,'Fortnite session report',$sum + ' Open Games > Fortnite > Last session report.',[Windows.Forms.ToolTipIcon]::Info) } }catch{}
  return $sum
}
$script:fnWasUp=$false; $script:fnPendingAt=$null; $script:fnUpSince=$null; $script:fnNudges=0
$fnT = New-Object Windows.Forms.Timer; $fnT.Interval=5000
$fnT.Add_Tick({
  try{
    $up=(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count -gt 0)
    if($script:fnWasUp -and -not $up){ $script:fnPendingAt=(Get-Date).AddSeconds(6); try{ Stop-SessionRec }catch{} }
    if(-not $script:fnWasUp -and $up -and ((Get-Setting 'session') -ne '0')){ try{ Start-SessionRec }catch{} }
    # Stutter per match climbs the longer Fortnite stays open, so offer a restart rather than
    # letting a long session quietly get worse. Only nudges while the tray icon is showing.
    if(-not $script:fnWasUp -and $up){ $script:fnUpSince=(Get-Date); $script:fnNudges=0 }
    if(-not $up){ $script:fnUpSince=$null; $script:fnNudges=0 }
    if($up -and $script:fnUpSince -and ((Get-Setting 'playnudge') -ne '0')){
      $mins=((Get-Date)-$script:fnUpSince).TotalMinutes
      if($mins -ge (50 + 45*$script:fnNudges)){
        $script:fnNudges++
        try{ if($trayIcon.Visible){ $trayIcon.ShowBalloonTip(7000,('Fortnite has been open ' + [int]$mins + ' min'),'Stutter per match roughly doubles over a long session. Closing and reopening Fortnite puts it back near the low end.',[Windows.Forms.ToolTipIcon]::Info) } }catch{}
        Write-Log ('Play-time reminder shown at ' + [int]$mins + ' min')
      }
    }
    if((Get-Content "$env:APPDATA\PCTweaker-lowprio.txt" -ErrorAction SilentlyContinue) -eq '1'){ if($up){ Set-AppsPriority 'BelowNormal' } elseif($script:fnWasUp){ Set-AppsPriority 'Normal' } }
    try{
      $autoFile="$env:APPDATA\PCTweaker-automode-active.txt"
      if($up -and (-not (Test-Path -LiteralPath $autoFile)) -and ((Get-AutoSet) -contains 'on')){ Start-AutoGame }
      elseif((-not $up) -and (Test-Path -LiteralPath $autoFile)){ Stop-AutoGame }
    }catch{ Write-Log ('Automatic Game Mode failed: ' + $_.Exception.Message) }
    $script:fnWasUp=$up
    if($script:sessDone -and $script:fnPendingAt -and -not $up -and (Get-Date) -ge $script:fnPendingAt){ $d=$script:sessDone; $script:sessDone=$null; try{ [void](Build-SessionReport $d) }catch{ Write-Log ('Session report failed: ' + $_.Exception.Message) } }
    if($script:fnPendingAt -and -not $up -and (Get-Date) -ge $script:fnPendingAt){
      $script:fnPendingAt=$null
      if(Test-Path $fnAutoFile){
        $lv=[int](Get-Content $fnAutoFile | Select-Object -First 1); $g=Get-FnGame
        if($g){
          $n=@(Get-FnDrift $lv).Count
          if($n){
            Set-Potato $g $lv; Write-Log "Auto re-apply: Fortnite closed with $n setting(s) put back, level $lv applied again"
            $fnS.Text='Fortnite closed and had put '+$n+' setting(s) back. Your level was applied again at '+(Get-Date -Format 'HH:mm')+'.'
            try{ if($trayIcon.Visible -and -not $f.Visible){ $trayIcon.ShowBalloonTip(4000,'MK Tweaks','Fortnite put '+$n+' graphics setting(s) back. Your low settings are applied again.',[Windows.Forms.ToolTipIcon]::Info) } }catch{}
          }
          else{ $fnS.Text='Fortnite closed. Your settings were still in place ('+(Get-Date -Format 'HH:mm')+').' }
          try{ if($t11.Visible){ $fnView.Text = Get-FnView $lv } }catch{}
        }
      }
    }
  }catch{ $fnS.Text='Auto re-apply could not finish: '+$_.Exception.Message }
})
$fnT.Start()
$fnB4.Add_Click({
  $txt = "PS5: settings to change ON THE CONSOLE (this app cannot change a PlayStation from your PC).`n" +
    "Menu names can differ a little between system-software updates. Change one or two things at a time and play a match to check.`n`n" +
    "FORTNITE (in the game): Settings > Video`n" +
    "1. Frame rate mode: Performance (up to 120 FPS). This is the biggest change on PS5 and needs a 120 Hz display.`n" +
    "2. Turn off motion blur and any ray tracing or quality-mode options.`n`n" +
    "PS5 SYSTEM: Settings > Screen and Video > Video Output`n" +
    "3. Enable 120 Hz Output: Automatic. Needs an HDMI 2.1 TV or monitor and the Ultra High Speed cable that came with the console.`n" +
    "4. Variable Refresh Rate: Automatic, if your screen supports VRR.`n" +
    "5. Resolution: Automatic.`n`n" +
    "YOUR TV OR MONITOR`n" +
    "6. Turn on Game Mode (or Auto Low Latency Mode) and turn off motion smoothing or any picture 'enhancement'. This lowers input delay more than most console settings.`n" +
    "7. Use the HDMI port that supports 4K 120 Hz and set its input mode to Enhanced or HDMI 2.1.`n`n" +
    "CONTROLLER: Settings > Accessories > Controllers`n" +
    "8. Try Communication Method: Use USB Cable for the lowest delay. Wireless is fine, but wired is steadier.`n" +
    "9. Adaptive trigger and vibration strength can be lowered if you want less force, but this does not change FPS.`n`n" +
    "NETWORK`n" +
    "10. Use a wired Ethernet cable if you can. Settings > Network > Connection Status > Test Internet Connection should show a good NAT type (Type 2 is normal).`n" +
    "11. Optional: Settings > Network > Set Up Internet Connection > Custom, then set DNS to Manual (for example 1.1.1.1 and 1.0.0.1). It can speed up lookups but rarely changes in-game ping.`n`n" +
    "KEEP THE CONSOLE HEALTHY`n" +
    "12. Install Fortnite on the console's internal SSD. Keep the system software and the game updated.`n" +
    "13. If games stutter or feel off, start the PS5 in Safe Mode (hold the power button until the second beep) and choose Rebuild Database. It does not delete your data.`n" +
    "14. Give the console space for airflow so it does not throttle in a long session."
  [void][Windows.Forms.MessageBox]::Show($txt,'PS5 checklist','OK','Information')
})
# --- Frame rate limits: lobby and in-game, so you can experiment ---
# Both keys live in GameUserSettings.ini, the file Fortnite writes itself. No file inside the
# Fortnite install is read or written. Fortnite rewrites this ini when it exits, so a save made
# while it is running would be thrown away - Save refuses then, the same way the level Apply does.
function Get-FnFps{
  $o=[pscustomobject]@{Found=$false;Running=$false;Lobby=$null;Game=$null}
  $o.Running=[bool]@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count
  if(-not (Test-Path -LiteralPath $fnIni)){ return $o }
  $o.Found=$true
  $txt=@(Get-Content -LiteralPath $fnIni)
  $o.Lobby=Get-FnVal $txt 'FrontendFrameRateLimit'
  $o.Game =Get-FnVal $txt 'FrameRateLimit'
  return $o
}
# 0 is Unreal's 'uncapped'. Anything else has to be a real frame rate, 1 to 1000. NaN means 'typed junk'.
function Read-FpsBox($s){
  if([string]::IsNullOrWhiteSpace($s)){ return $null }
  $d=0.0
  if(-not [double]::TryParse($s.Trim(),[ref]$d)){ return [double]::NaN }
  if($d -eq 0){ return 0.0 }
  if($d -lt 1 -or $d -gt 1000){ return [double]::NaN }
  return $d
}
function Write-FnFps($lobbyRaw,$gameRaw){
  $st=Get-FnFps
  if(-not $st.Found){ return 'Fortnite settings file not found. Start Fortnite once, close it, then try again.' }
  if($st.Running){ return 'Fortnite is open, and it rewrites this file when it closes - your change would be lost. Close Fortnite fully, then click Save.' }
  $lv=Read-FpsBox $lobbyRaw; $gv=Read-FpsBox $gameRaw
  if($null -ne $lv -and [double]::IsNaN($lv)){ return 'Lobby limit: type 0 for uncapped, or a number from 1 to 1000.' }
  if($null -ne $gv -and [double]::IsNaN($gv)){ return 'In-game limit: type 0 for uncapped, or a number from 1 to 1000.' }
  if($null -eq $lv -and $null -eq $gv){ return 'Type a number in at least one box first.' }
  Backup-File $fnIni
  $wasRO=(Get-Item -LiteralPath $fnIni).IsReadOnly
  if($wasRO){ Set-ItemProperty -LiteralPath $fnIni -Name IsReadOnly -Value $false }
  $done=@(); $miss=@()
  try{
    $txt=@(Get-Content -LiteralPath $fnIni)
    if($null -ne $lv){
      if(@($txt | Where-Object{ $_ -match '^FrontendFrameRateLimit=' }).Count){
        $n=[string][int]$lv
        $txt=@($txt | ForEach-Object{ if($_ -match '^FrontendFrameRateLimit='){ "FrontendFrameRateLimit=$n" } else { $_ } })
        $done+="lobby $($st.Lobby) -> $n"
      } else { $miss+='FrontendFrameRateLimit' }
    }
    if($null -ne $gv){
      # Fortnite stores the in-game cap as a 6-decimal float, so write it back in the same shape.
      if(@($txt | Where-Object{ $_ -match '^FrameRateLimit=' }).Count){
        $n=([double]$gv).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
        $txt=@($txt | ForEach-Object{ if($_ -match '^FrameRateLimit='){ "FrameRateLimit=$n" } else { $_ } })
        $done+="in-game $($st.Game) -> $n"
      } else { $miss+='FrameRateLimit' }
    }
    if(-not $done.Count){ return 'Nothing written. These keys are not in the file: ' + ($miss -join ', ') }
    [IO.File]::WriteAllLines($fnIni,[string[]]$txt)
  } finally { if($wasRO){ Set-ItemProperty -LiteralPath $fnIni -Name IsReadOnly -Value $true } }
  Write-Log ('Fortnite frame rate limits: ' + ($done -join '; '))
  $m='Saved: ' + ($done -join ', ') + '. Start Fortnite to try it.'
  if($miss.Count){ $m += ' Skipped, not in the file: ' + ($miss -join ', ') + '.' }
  return $m
}
# Puts both limits back to whatever the untouched .pctweaker.bak holds.
function Restore-FnFps{
  $b="$fnIni.pctweaker.bak"
  if(-not (Test-Path -LiteralPath $b)){ return 'There is no original backup yet, so there is nothing to put back.' }
  $o=@(Get-Content -LiteralPath $b)
  $l=Get-FnVal $o 'FrontendFrameRateLimit'; $g=Get-FnVal $o 'FrameRateLimit'
  if($null -eq $l -and $null -eq $g){ return 'The backup does not hold either limit.' }
  return (Write-FnFps $l $g)
}
$fpH = New-Object Windows.Forms.Label; $fpH.Text='Frame rate limits'; $fpH.Location='10,292'; $fpH.Size='650,20'
$fpH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$fpL1 = New-Object Windows.Forms.Label; $fpL1.Text='Lobby:'; $fpL1.Location='10,318'; $fpL1.Size='52,22'
$fpT1 = New-Object Windows.Forms.TextBox; $fpT1.Location='64,315'; $fpT1.Size='64,24'
$fpL2 = New-Object Windows.Forms.Label; $fpL2.Text='In-game:'; $fpL2.Location='138,318'; $fpL2.Size='62,22'
$fpT2 = New-Object Windows.Forms.TextBox; $fpT2.Location='202,315'; $fpT2.Size='64,24'
$fpB1 = New-Object Windows.Forms.Button; $fpB1.Text='Read'; $fpB1.Location='276,314'; $fpB1.Size='92,26'
$fpB2 = New-Object Windows.Forms.Button; $fpB2.Text='Save'; $fpB2.Location='374,314'; $fpB2.Size='92,26'
$fpB3 = New-Object Windows.Forms.Button; $fpB3.Text='Put back'; $fpB3.Location='472,314'; $fpB3.Size='92,26'
$fpN = New-Object Windows.Forms.Label; $fpN.Text='0 = uncapped, or 1-1000. Only GameUserSettings.ini is touched. Close Fortnite before saving.'; $fpN.Location='10,342'; $fpN.Size='650,18'
function Sync-FpsBoxes{ $st=Get-FnFps; if($st.Found){ $fpT1.Text=[string]$st.Lobby; $fpT2.Text=[string]$st.Game }; return $st }
$fpB1.Add_Click({
  try{
    $st=Sync-FpsBoxes
    if(-not $st.Found){ $fnS.Text='Fortnite settings file not found.'; return }
    $fnS.Text='Lobby limit ' + $st.Lobby + ', in-game limit ' + $st.Game + '.' + $(if($st.Running){' Fortnite is open: close it before saving.'}else{''})
  }catch{ $fnS.Text='Could not read the file: '+$_.Exception.Message }
})
$fpB2.Add_Click({
  try{ $m = Write-FnFps $fpT1.Text $fpT2.Text; [void](Sync-FpsBoxes); $fnS.Text=$m }
  catch{ $fnS.Text=$_.Exception.Message }
})
$fpB3.Add_Click({
  $ok=[Windows.Forms.MessageBox]::Show('Put both frame rate limits back to the values in your original backup?','Put back','YesNo','Question')
  if($ok -ne 'Yes'){ $fnS.Text='Cancelled.'; return }
  try{ $m = Restore-FnFps; [void](Sync-FpsBoxes); $fnS.Text=$m }
  catch{ $fnS.Text=$_.Exception.Message }
})
try{ [void](Sync-FpsBoxes) }catch{}
# --- Fortnite network section: the same tools as Maintenance > Network, plus the two Fortnite network tweaks ---
$fnNetH = New-Object Windows.Forms.Label; $fnNetH.Text='Network for Fortnite'; $fnNetH.Location='10,362'; $fnNetH.Size='650,20'
$fnNetH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$fnBB = New-Object Windows.Forms.Button; $fnBB.Text='Bufferbloat check'; $fnBB.Location='10,386'; $fnBB.Size='205,30'
$fnMtu = New-Object Windows.Forms.Button; $fnMtu.Text='MTU check'; $fnMtu.Location='225,386'; $fnMtu.Size='205,30'
$fnRt = New-Object Windows.Forms.Button; $fnRt.Text='Router checklist'; $fnRt.Location='440,386'; $fnRt.Size='220,30'
$fnDf = New-Object Windows.Forms.Button; $fnDf.Text='Fastest DNS (tests first)'; $fnDf.Location='10,422'; $fnDf.Size='205,30'
$fnMp = New-Object Windows.Forms.Button; $fnMp.Text='Where did my matches land?'; $fnMp.Location='225,422'; $fnMp.Size='205,30'
$fnNtH = New-Object Windows.Forms.Label; $fnNtH.Text='Fortnite network tweaks (off by default; Preview shows exactly what changes):'; $fnNtH.Location='10,458'; $fnNtH.Size='650,18'
$fnNetL = New-Object Windows.Forms.CheckedListBox; $fnNetL.Location='10,476'; $fnNetL.Size='650,44'; $fnNetL.CheckOnClick=$true
$fnNA = New-Object Windows.Forms.Button; $fnNA.Text='Apply checked'; $fnNA.Location='10,524'; $fnNA.Size='205,28'
$fnNU = New-Object Windows.Forms.Button; $fnNU.Text='Undo highlighted'; $fnNU.Location='225,524'; $fnNU.Size='205,28'
$fnNP = New-Object Windows.Forms.Button; $fnNP.Text='Preview changes'; $fnNP.Location='440,524'; $fnNP.Size='220,28'
$script:fnNetIdx=@(); $script:fnNetVis=@(); $script:fnNetBuilding=$false
for($k=0;$k -lt $T.Count;$k++){ if($T[$k].qos -or $T[$k].ethlat){ $script:fnNetIdx += $k } }
function Rebuild-FnNet{
  if(-not $fnNetL){ return }
  $script:fnNetBuilding=$true
  try{
    $keep=-1; if($fnNetL.SelectedIndex -ge 0 -and $fnNetL.SelectedIndex -lt $script:fnNetVis.Count){ $keep=$script:fnNetVis[$fnNetL.SelectedIndex] }
    $fnNetL.BeginUpdate(); $fnNetL.Items.Clear(); $script:fnNetVis=@()
    foreach($k in $script:fnNetIdx){ [void]$fnNetL.Items.Add((Get-Text $k),[bool]$script:ck[$k]); $script:fnNetVis += $k }
    if($keep -ge 0){ $pos=[array]::IndexOf($script:fnNetVis,$keep); if($pos -ge 0){ $fnNetL.SelectedIndex=$pos } }
    $fnNetL.EndUpdate()
  } finally { $script:fnNetBuilding=$false }
}
$fnNetL.Add_ItemCheck({ param($sender,$e) if($script:fnNetBuilding){ return }; $kk=$script:fnNetVis[$e.Index]; $script:ck[$kk] = ("$($e.NewValue)" -eq 'Checked') })
$fnNetL.Add_SelectedIndexChanged({ if($script:fnNetBuilding){ return }; $ix=$fnNetL.SelectedIndex; if($ix -ge 0 -and $ix -lt $script:fnNetVis.Count){ $fnS.Text = Get-Desc $script:fnNetVis[$ix] } })
$fnSR.Add_Click({ try{ if(Test-Path $sessFile){ $fnView.Text = (Get-Content $sessFile -Raw) } else { $fnView.Text = "No session report yet.`r`n`r`nA report is made automatically when Fortnite closes, as long as this app is open (tray is fine) and 'Record a session report' is ticked on the Settings page." } }catch{ $fnView.Text='Could not read the report: '+$_.Exception.Message } })
$fnBB.Add_Click({ Start-Bufferbloat $fnView })
$fnMp.Add_Click({ Start-MatchPlacement $fnView })
$fnMtu.Add_Click({ Start-MtuCheck $fnView })
$fnRt.Add_Click({ Show-RouterChecklist })
$fnDf.Add_Click({ Start-FastestDns $fnView })
$fnNA.Add_Click({
  $script:only=@($script:fnNetIdx)
  try{
    if(-not (Confirm-ApplyFlow $fnS)){ return }
    $fnS.Text = Invoke-Busy 'Applying tweaks...' { Do-Apply }
  } finally { $script:only=$null }
})
$fnNU.Add_Click({
  $ix=$fnNetL.SelectedIndex
  if($ix -lt 0 -or $ix -ge $script:fnNetVis.Count){ $fnS.Text='Click a tweak in the list first (so it is highlighted), then click this button.'; return }
  $kk=$script:fnNetVis[$ix]
  $ok=[Windows.Forms.MessageBox]::Show("Undo this one tweak?`n`n"+(Get-Short $T[$kk]),'Undo highlighted tweak','YesNo','Question')
  if($ok -ne 'Yes'){ $fnS.Text='Cancelled.'; return }
  $fnS.Text = Do-UndoOne $kk
})
$fnNP.Add_Click({
  $script:only=@($script:fnNetIdx)
  try{ Show-Preview (Get-Preview) }catch{ $fnS.Text='Could not build the preview: '+$_.Exception.Message } finally { $script:only=$null }
})
# ----- Edit GameUserSettings.ini by hand -----
# The view box at the top of this page is shared with the readiness check, the session report and
# the network tools, so it cannot become an editor. This is a separate window instead.
# It lists every Fortnite settings file on this PC with a verdict, and only lets you WRITE to the
# one the game itself writes from its own menus. Nothing inside the Fortnite install is ever
# opened. Fortnite rewrites its settings when it exits, so Save refuses while the game is running.
#
# Two views. The table is the readable one: one row per setting, sorted into columns, with a
# filter. The raw text box is still there behind a checkbox. The RAW TEXT IS ALWAYS THE SOURCE OF
# TRUTH - the table is a projection of it, and editing a row rewrites exactly one line of it - so
# Save, the diff, the validator and the backups all keep working on the real file content.

# Section-qualified so [A]Foo and [B]Foo never collide.
function Get-FnIniMap($lines){
  $map=[ordered]@{}; $sec=''
  foreach($ln in $lines){
    $t=([string]$ln).Trim()
    if($t -match '^\[(.+)\]$'){ $sec=$Matches[1]; continue }
    if($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')){ continue }
    $i=$t.IndexOf('=')
    if($i -lt 1){ continue }
    $k='[' + $sec + ']' + $t.Substring(0,$i)
    # Fortnite repeats some keys as arrays (DownloadedLinkCodes x26, RecentSelections x12,
    # UserMixCurrentValues x12). One slot per key would collapse those and the diff would
    # silently ignore any edit to them, so later occurrences get their own slot.
    if($map.Contains($k)){ $c=2; while($map.Contains($k + '#' + $c)){ $c++ }; $k = $k + '#' + $c }
    $map[$k]=$t.Substring($i+1)
  }
  return $map
}

# A line is legal if it is blank, a [Section], a ; or # comment, or has a key before an '='.
function Test-FnIniText($text){
  $bad=@(); $keys=0; $secs=0
  $lines=$text -split "`r?`n"
  for($i=0; $i -lt $lines.Count; $i++){
    $t=$lines[$i].Trim()
    if($t -eq ''){ continue }
    if($t -match '^\[.+\]$'){ $secs++; continue }
    if($t.StartsWith(';') -or $t.StartsWith('#')){ continue }
    if($t.IndexOf('=') -lt 1){ if($bad.Count -lt 12){ $bad += ('  line {0}: {1}' -f ($i+1), $lines[$i]) }; continue }
    $keys++
  }
  return [pscustomobject]@{ Bad=$bad; Keys=$keys; Sections=$secs; Lines=$lines.Count }
}

# One row per setting, carrying the line number it came from so an edit can go straight back.
function Get-FnGridRows($text){
  $rows=@(); $sec=''
  $lines=$text -split "`r`n"
  for($i=0; $i -lt $lines.Count; $i++){
    $t=$lines[$i].Trim()
    if($t -match '^\[(.+)\]$'){ $sec=$Matches[1]; continue }
    if($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')){ continue }
    $e=$t.IndexOf('=')
    if($e -lt 1){ continue }
    $rows += [pscustomobject]@{ Line=$i; Section=$sec; Key=$t.Substring(0,$e); Value=$t.Substring($e+1) }
  }
  return @($rows)
}

function New-FnFileRow($p,$verdict,$why,$kind){
  if($kind -ne 'note' -and -not (Test-Path -LiteralPath $p)){ return $null }
  $sz = 0
  try{ if($kind -ne 'note'){ $sz=(Get-Item -LiteralPath $p).Length } }catch{}
  return [pscustomobject]@{ Path=$p; Name=(Split-Path $p -Leaf); Size=$sz; Verdict=$verdict; Why=$why; Kind=$kind }
}

# Kind: 'edit' = loaded and writable, 'read' = loaded read-only, 'binary'/'note' = description only.
# Only 'edit' rows can ever be saved.
function Get-FnFiles{
  $cf = "$env:LOCALAPPDATA\FortniteGame\Saved\Config"
  $wc = Join-Path $cf 'WindowsClient'
  $ue = "$env:LOCALAPPDATA\UnrealEditorFortnite\Saved\Config\WindowsEditor"
  $rows = @()
  $rows += New-FnFileRow (Join-Path $wc 'GameUserSettings.ini') 'SAFE TO EDIT' 'Fortnite''s own settings file, in your user profile - not in the game install. The game writes it itself every time you change an option, and everything in it is reachable from the in-game menus. This is the one the resolution and frame-cap controls on this page already use.' 'edit'
  $rows += New-FnFileRow (Join-Path $wc 'Engine.ini') 'READ-ONLY HERE' 'Engine config. Fortnite fills it with engine content paths and little else - open it and look. The reason it is famous is people ADD rendering cvars to it to strip fog, grass or textures beyond what the menus allow. That is a competitive-advantage edit, Fortnite resets most of it anyway, and this app will not write to it.' 'read'
  $rows += New-FnFileRow (Join-Path $cf 'ClientSettings.Sav') 'CANNOT BE CHANGED' 'Binary save file, and Fortnite serves these settings from your Epic account rather than from disk. We tested it: an edit stayed in the file while the game went on showing its own value. Controller deadzone and sensitivity live here, so the in-game menu is the only way to change them.' 'binary'
  $rows += New-FnFileRow (Join-Path $wc 'DriverCache.txt') 'NOTHING IN IT' 'A two-byte marker Fortnite uses to notice GPU driver changes. It regenerates it. There is nothing to set.' 'read'
  $rows += New-FnFileRow (Join-Path $ue 'GameUserSettings.ini') 'DIFFERENT APP' 'This belongs to Unreal Editor for Fortnite, the creative tool - not Battle Royale. Editing it changes the editor only and does nothing for your game.' 'read'
  $rows += New-FnFileRow 'C:\Program Files\Epic Games\Fortnite' 'NEVER - OFF LIMITS' 'The game install: .pak content, the shipping exe, EasyAntiCheat. Changing anything in here is modifying the game itself, which is the thing that actually gets accounts banned. This app never reads or writes a single file in this folder, and neither should you.' 'note'
  return @($rows | Where-Object { $_ })
}

function Show-FnEditor{
  $rows = Get-FnFiles
  if(-not $rows.Count){
    [void][Windows.Forms.MessageBox]::Show("No Fortnite settings files found yet.`n`nStart Fortnite once, close it, then try again.",'Nothing to show','OK','Information')
    return
  }
  # Epic's own bookkeeping. These are the lines that make the file unreadable - one of them is
  # over 100,000 characters - and none of them is a setting you would ever want to change.
  $bulkKeys = @('RowIdToOfferSeenLevel','LastSelectedChildActivityMap','NamedTimes','RecentSelections',
                'DownloadedLinkCodes','UserMixCurrentValues','LastSelectedPrivateMatchOptions',
                'CachedClaimableRewards','DownloadedPlaylistIds')

  $d=New-Object Windows.Forms.Form
  $d.Text='Fortnite settings files'; $d.StartPosition='CenterParent'
  $d.ClientSize=New-Object Drawing.Size(980,710); $d.MinimizeBox=$false
  $d.FormBorderStyle='Sizable'; $d.MinimumSize=New-Object Drawing.Size(760,600)

  $flL=New-Object Windows.Forms.Label; $flL.Text='File:'; $flL.Location='12,12'; $flL.Size='34,22'
  $flC=New-Object Windows.Forms.ComboBox; $flC.DropDownStyle='DropDownList'; $flC.Location='48,9'; $flC.Size='520,24'
  $cnt=New-Object Windows.Forms.Label; $cnt.Location='578,12'; $cnt.Size='390,22'
  $why=New-Object Windows.Forms.Label; $why.Location='12,40'; $why.Size='956,46'

  $ftL=New-Object Windows.Forms.Label; $ftL.Text='Filter:'; $ftL.Location='12,96'; $ftL.Size='40,22'
  $ft =New-Object Windows.Forms.TextBox; $ft.Location='54,93'; $ft.Size='250,24'
  $fdB=New-Object Windows.Forms.Button; $fdB.Text='Find next'; $fdB.Location='312,92'; $fdB.Size='96,26'
  $cbRaw =New-Object Windows.Forms.CheckBox; $cbRaw.Text='Raw text'; $cbRaw.Location='420,95'; $cbRaw.Size='90,24'
  $cbBulk=New-Object Windows.Forms.CheckBox; $cbBulk.Text='Hide huge values'; $cbBulk.Location='514,95'; $cbBulk.Size='150,24'; $cbBulk.Checked=$true

  $lv=New-Object Windows.Forms.ListView
  $lv.View='Details'; $lv.FullRowSelect=$true; $lv.HideSelection=$false; $lv.MultiSelect=$false
  $lv.Location='12,124'; $lv.Size='956,390'
  [void]$lv.Columns.Add('Setting',320)
  [void]$lv.Columns.Add('Value',470)
  [void]$lv.Columns.Add('Section',150)

  $box=New-Object Windows.Forms.TextBox
  $box.Multiline=$true; $box.ScrollBars='Both'; $box.WordWrap=$false; $box.AcceptsTab=$true
  $box.Location='12,124'; $box.Size='956,390'; $box.Visible=$false
  $box.Font=New-Object Drawing.Font('Consolas',9)

  $anchAll=[Windows.Forms.AnchorStyles]([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right -bor [Windows.Forms.AnchorStyles]::Bottom)
  $lv.Anchor=$anchAll; $box.Anchor=$anchAll

  $anchBL=[Windows.Forms.AnchorStyles]([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left)
  $anchBLR=[Windows.Forms.AnchorStyles]([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right)

  $vlL=New-Object Windows.Forms.Label; $vlL.Text='Value:'; $vlL.Location='12,524'; $vlL.Size='46,22'; $vlL.Anchor=$anchBL
  $vl =New-Object Windows.Forms.TextBox; $vl.Location='60,521'; $vl.Size='780,56'; $vl.Multiline=$true; $vl.ScrollBars='Vertical'; $vl.Anchor=$anchBLR
  $vl.Font=New-Object Drawing.Font('Consolas',9)
  $vlB=New-Object Windows.Forms.Button; $vlB.Text='Apply to file'; $vlB.Location='848,521'; $vlB.Size='120,30'
  $vlB.Anchor=[Windows.Forms.AnchorStyles]([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Right)

  $pth=New-Object Windows.Forms.Label; $pth.Location='12,584'; $pth.Size='956,20'; $pth.Anchor=$anchBLR
  $st =New-Object Windows.Forms.Label; $st.Location='12,606'; $st.Size='956,40'; $st.Anchor=$anchBLR

  $bSave=New-Object Windows.Forms.Button; $bSave.Text='Save'; $bSave.Location='12,654'; $bSave.Size='150,32'; $bSave.Anchor=$anchBL
  $bRel =New-Object Windows.Forms.Button; $bRel.Text='Reload from disk'; $bRel.Location='172,654'; $bRel.Size='170,32'; $bRel.Anchor=$anchBL
  $bRes =New-Object Windows.Forms.Button; $bRes.Text='Restore original backup'; $bRes.Location='352,654'; $bRes.Size='200,32'; $bRes.Anchor=$anchBL
  $bCls =New-Object Windows.Forms.Button; $bCls.Text='Close'; $bCls.Location='868,654'; $bCls.Size='100,32'
  $bCls.Anchor=[Windows.Forms.AnchorStyles]([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Right)

  $d.Controls.AddRange(@($flL,$flC,$cnt,$why,$ftL,$ft,$fdB,$cbRaw,$cbBulk,$lv,$box,$vlL,$vl,$vlB,$pth,$st,$bSave,$bRel,$bRes,$bCls))
  $d.CancelButton=$bCls

  foreach($r in $rows){
    # Two rows are both called GameUserSettings.ini - one is the game's, one is the editor's -
    # so say which, and show the install folder by its full path rather than as 'Fortnite'.
    $nm = $(if($r.Kind -eq 'note'){ $r.Path } elseif($r.Path -like '*UnrealEditorFortnite*'){ $r.Name + ' (Unreal Editor, not the game)' } else { $r.Name })
    $tag = $(if($r.Kind -eq 'note'){ '' } else { '  ({0:N0} KB)' -f ($r.Size/1KB) })
    [void]$flC.Items.Add(('[{0}]  {1}{2}' -f $r.Verdict,$nm,$tag))
  }

  $script:fnEdRow=$null; $script:fnGridRows=@()

  $fill={
    try{
      $lv.BeginUpdate(); $lv.Items.Clear()
      $q=$ft.Text; $hidden=0
      foreach($r in $script:fnGridRows){
        if($cbBulk.Checked -and ($r.Value.Length -gt 200 -or $bulkKeys -contains $r.Key)){ $hidden++; continue }
        if($q -and ((($r.Key + ' ' + $r.Value + ' ' + $r.Section).IndexOf($q,[StringComparison]::OrdinalIgnoreCase)) -lt 0)){ continue }
        $disp=$r.Value -replace "`t",' '
        if($disp.Length -gt 300){ $disp=$disp.Substring(0,300) + '  ...' }
        $it=New-Object Windows.Forms.ListViewItem($r.Key)
        [void]$it.SubItems.Add($disp)
        [void]$it.SubItems.Add($r.Section)
        $it.Tag=$r.Line
        [void]$lv.Items.Add($it)
      }
      $lv.EndUpdate()
      $cnt.Text=('{0} settings - showing {1}{2}' -f $script:fnGridRows.Count, $lv.Items.Count, $(if($hidden){", $hidden huge value(s) hidden"}else{''}))
    }catch{ $st.Text='Could not build the table: '+$_.Exception.Message }
  }

  $load={
    try{
      $i=$flC.SelectedIndex
      if($i -lt 0){ return }
      $r=$rows[$i]; $script:fnEdRow=$r
      $pth.Text=$r.Path
      $why.Text=$r.Verdict + ' - ' + $r.Why
      # green = the game writes it itself, amber = look but do not touch, red = off limits
      try{ $why.ForeColor = $(switch($r.Kind){ 'edit' {[Drawing.Color]::FromArgb(120,205,130)} 'note' {[Drawing.Color]::FromArgb(238,112,112)} default {[Drawing.Color]::FromArgb(232,182,92)} }) }catch{}
      $bSave.Enabled=($r.Kind -eq 'edit'); $bRes.Enabled=($r.Kind -eq 'edit')
      $vlB.Enabled=($r.Kind -eq 'edit'); $vl.ReadOnly=($r.Kind -ne 'edit')
      $box.ReadOnly=($r.Kind -ne 'edit')
      $vl.Text=''

      if($r.Kind -eq 'note' -or $r.Kind -eq 'binary'){
        $script:fnGridRows=@()
        $box.Text=$r.Why; $box.Visible=$true; $lv.Visible=$false
        $cbRaw.Enabled=$false
        $cnt.Text=$(if($r.Kind -eq 'note'){'not a file'}else{'{0:N0} KB of binary' -f ($r.Size/1KB)})
        $st.Text=$(if($r.Kind -eq 'note'){'Listed so you know where the line is. This app never touches it.'}else{'Binary, and account-backed. Showing nothing rather than letting you corrupt it.'})
        return
      }
      $cbRaw.Enabled=$true
      $raw=[IO.File]::ReadAllText($r.Path,(New-Object Text.UTF8Encoding($false)))
      $box.Text=(($raw -split "`r?`n") -join "`r`n")
      $script:fnGridRows=Get-FnGridRows $box.Text
      & $fill
      $lv.Visible=(-not $cbRaw.Checked); $box.Visible=$cbRaw.Checked
      if($r.Kind -eq 'read'){ $st.Text='Read-only. You can look, filter and copy, but this app will not write to it.'; return }
      $run=[bool]@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count
      $st.Text=$(if($run){'Fortnite is OPEN. It rewrites this file when it closes, so Save is blocked until you quit the game.'}else{'Pick a row, change the Value box, then Apply to file. Nothing reaches the disk until you press Save.'})
    }catch{ $st.Text='Could not read it: '+$_.Exception.Message; $box.Text=''; $lv.Items.Clear() }
  }

  $flC.Add_SelectedIndexChanged({ & $load })
  $ft.Add_TextChanged({ if($lv.Visible){ & $fill } })
  $cbBulk.Add_CheckedChanged({ if($lv.Visible){ & $fill } })
  $cbRaw.Add_CheckedChanged({
    $lv.Visible=(-not $cbRaw.Checked); $box.Visible=$cbRaw.Checked
    $st.Text=$(if($cbRaw.Checked){'Raw text. Every line exactly as it sits in the file - including the 117,000-character one.'}else{'Table view. One row per setting.'})
  })

  $lv.Add_SelectedIndexChanged({
    try{
      if(-not $lv.SelectedItems.Count){ return }
      $ln=[int]$lv.SelectedItems[0].Tag
      $row=@($script:fnGridRows | Where-Object { $_.Line -eq $ln })[0]
      if($row){ $vl.Text=$row.Value; $st.Text=('{0}   (line {1} of the file, {2} characters)' -f $row.Key,($ln+1),$row.Value.Length) }
    }catch{}
  })

  # Rewrites exactly one line of the raw text, which is what Save actually writes.
  $vlB.Add_Click({
    try{
      $r=$script:fnEdRow
      if(-not $r -or $r.Kind -ne 'edit'){ $st.Text='That file is not writable from here.'; return }
      if(-not $lv.SelectedItems.Count){ $st.Text='Pick a row first.'; return }
      $ln=[int]$lv.SelectedItems[0].Tag
      $row=@($script:fnGridRows | Where-Object { $_.Line -eq $ln })[0]
      if(-not $row){ $st.Text='Lost track of that row - press Reload from disk.'; return }
      if($vl.Text -eq $row.Value){ $st.Text='That is already the value.'; return }
      if($vl.Text -match "`r|`n"){ $st.Text='A setting has to stay on one line - remove the line breaks.'; return }
      $lines=$box.Text -split "`r`n"
      if($ln -ge $lines.Count){ $st.Text='Line numbers moved - press Reload from disk.'; return }
      $lines[$ln]=$row.Key + '=' + $vl.Text
      $box.Text=($lines -join "`r`n")
      $old=$row.Value
      $script:fnGridRows=Get-FnGridRows $box.Text
      & $fill
      foreach($it in $lv.Items){ if([int]$it.Tag -eq $ln){ $it.Selected=$true; $it.EnsureVisible(); break } }
      $st.Text=('Staged: {0}  {1} -> {2}.  NOT saved yet - press Save.' -f $row.Key,$old,$vl.Text)
    }catch{ $st.Text='Could not apply it: '+$_.Exception.Message }
  })

  $fdB.Add_Click({
    try{
      $q=$ft.Text
      if([string]::IsNullOrEmpty($q)){ return }
      if($lv.Visible){ $st.Text='The table is already filtered to '+$lv.Items.Count+' row(s) matching that.'; return }
      $from=$box.SelectionStart + $(if($box.SelectionLength -gt 0){1}else{0})
      $i=$box.Text.IndexOf($q,[Math]::Min($from,[Math]::Max(0,$box.Text.Length)),[StringComparison]::OrdinalIgnoreCase)
      if($i -lt 0){ $i=$box.Text.IndexOf($q,0,[StringComparison]::OrdinalIgnoreCase) }
      if($i -lt 0){ $st.Text='Not found: '+$q; return }
      $box.Select($i,$q.Length); $box.ScrollToCaret(); $box.Focus()
      $st.Text='Found at character '+$i+'.'
    }catch{ $st.Text='Find failed: '+$_.Exception.Message }
  })

  $bRel.Add_Click({ & $load })

  $bSave.Add_Click({
    try{
      $r=$script:fnEdRow
      if(-not $r -or $r.Kind -ne 'edit'){ $st.Text='That file is not writable from here.'; return }
      $target=$r.Path
      if(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count){
        $st.Text='Fortnite is open. It would overwrite this on exit. Close the game fully, then Save.'; return
      }
      $v=Test-FnIniText $box.Text
      if($v.Bad.Count){
        [void][Windows.Forms.MessageBox]::Show(("These lines are neither a [Section], a comment, nor key=value, so nothing was written:`n`n" + ($v.Bad -join "`n")),'Will not save','OK','Warning')
        $st.Text='Not saved - '+$v.Bad.Count+' malformed line(s).'; return
      }
      if($v.Sections -lt 1 -or $v.Keys -lt 1){ $st.Text='Not saved - that does not look like a settings file (no sections or no keys).'; return }

      $o=Get-FnIniMap @(Get-Content -LiteralPath $target)
      $n=Get-FnIniMap ($box.Text -split "`r?`n")
      $chg=@(); $add=@(); $rem=@()
      $sh={ param($s) if($s.Length -gt 60){ $s.Substring(0,60) + '...' } else { $s } }
      foreach($k in $n.Keys){ if($o.Contains($k)){ if($o[$k] -ne $n[$k]){ $chg += ('  {0}  {1} -> {2}' -f $k,(& $sh $o[$k]),(& $sh $n[$k])) } } else { $add += ('  {0} = {1}' -f $k,(& $sh $n[$k])) } }
      foreach($k in $o.Keys){ if(-not $n.Contains($k)){ $rem += ('  {0} (was {1})' -f $k,(& $sh $o[$k])) } }
      if(-not ($chg.Count + $add.Count + $rem.Count)){ $st.Text='Nothing to save - the text matches the file.'; return }

      $msg=@()
      if($chg.Count){ $msg += ("CHANGED ({0}):" -f $chg.Count); $msg += ($chg | Select-Object -First 15); if($chg.Count -gt 15){ $msg += ('  ...and {0} more' -f ($chg.Count-15)) }; $msg += '' }
      if($add.Count){ $msg += ("ADDED ({0}):" -f $add.Count);   $msg += ($add | Select-Object -First 10); if($add.Count -gt 10){ $msg += ('  ...and {0} more' -f ($add.Count-10)) }; $msg += '' }
      if($rem.Count){ $msg += ("REMOVED ({0}) - Fortnite falls back to its default for these:" -f $rem.Count); $msg += ($rem | Select-Object -First 10); if($rem.Count -gt 10){ $msg += ('  ...and {0} more' -f ($rem.Count-10)) }; $msg += '' }
      $msg += 'A dated backup is made first. Write these changes?'
      if([Windows.Forms.MessageBox]::Show(($msg -join "`n"),'Confirm changes','YesNo','Question') -ne 'Yes'){ $st.Text='Cancelled. Nothing was written.'; return }

      Backup-File $target
      $stamp="$target.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
      Copy-Item -LiteralPath $target -Destination $stamp -Force
      $wasRO=(Get-Item -LiteralPath $target).IsReadOnly
      if($wasRO){ Set-ItemProperty -LiteralPath $target -Name IsReadOnly -Value $false }
      try{
        [IO.File]::WriteAllText($target,(($box.Text -split "`r?`n") -join "`r`n"),(New-Object Text.UTF8Encoding($false)))
      } finally { if($wasRO){ Set-ItemProperty -LiteralPath $target -Name IsReadOnly -Value $true } }

      $back=Get-FnIniMap @(Get-Content -LiteralPath $target)
      $okAll=$true
      foreach($k in $n.Keys){ if(-not $back.Contains($k) -or $back[$k] -ne $n[$k]){ $okAll=$false; break } }
      Write-Log ('Fortnite settings file edited by hand ({0}): {1} changed, {2} added, {3} removed' -f $r.Name,$chg.Count,$add.Count,$rem.Count)
      $st.Text=$(if($okAll){'Saved and verified from disk: {0} changed, {1} added, {2} removed. Backup: {3}' -f $chg.Count,$add.Count,$rem.Count,(Split-Path $stamp -Leaf)}else{'Written, but reading it back did not match. Use Restore original backup if the game misbehaves.'})
      & $load
    }catch{ $st.Text='Could not save: '+$_.Exception.Message }
  })

  $bRes.Add_Click({
    try{
      $r=$script:fnEdRow
      if(-not $r -or $r.Kind -ne 'edit'){ $st.Text='Nothing to restore for that file.'; return }
      $b="$($r.Path).pctweaker.bak"
      if(-not (Test-Path -LiteralPath $b)){ $st.Text='There is no original backup yet - this app has not changed the file before.'; return }
      if(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count){ $st.Text='Fortnite is open. Close it first.'; return }
      if([Windows.Forms.MessageBox]::Show("Put the whole file back to the copy taken before this app first changed it?`n`nThis undoes EVERYTHING since then - frame caps, resolution, graphics levels, not just your edits here.",'Restore original','YesNo','Warning') -ne 'Yes'){ $st.Text='Cancelled.'; return }
      Copy-Item -LiteralPath $r.Path -Destination "$($r.Path).$(Get-Date -Format 'yyyyMMdd-HHmmss').bak" -Force
      Copy-Item -LiteralPath $b -Destination $r.Path -Force
      Write-Log 'Fortnite settings file restored from the original backup'
      $st.Text='Restored from the original backup.'
      & $load
    }catch{ $st.Text='Could not restore: '+$_.Exception.Message }
  })

  $bCls.Add_Click({ $d.Close() })

  try{
    $d.BackColor=$cBg; $d.ForeColor=$cText; $d.Font=New-Object Drawing.Font('Segoe UI',9)
    Set-Theme $d.Controls
    # Set-Theme knows nothing about ListView or CheckBox, and it has just flattened the verdict
    # colour back to plain text, so finish the job here.
    $lv.BackColor=$cSurf; $lv.ForeColor=$cText; $lv.BorderStyle='FixedSingle'
    # No FlatStyle here: a flat check box draws its tick in the theme colour, which is
    # invisible on this dark background. The other check boxes in the app use the system
    # renderer for the same reason.
    foreach($c in @($cbRaw,$cbBulk)){ $c.ForeColor=$cText; $c.BackColor=[Drawing.Color]::Transparent }
    $pth.ForeColor=$cDim; $cnt.ForeColor=$cDim
  }catch{}
  try{ $flC.SelectedIndex=0 }catch{}
  [void]$d.ShowDialog()
  $d.Dispose()
}

$fnEdH = New-Object Windows.Forms.Label; $fnEdH.Text='Settings files'; $fnEdH.Location='10,556'; $fnEdH.Size='650,20'
$fnEdH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$fnEd  = New-Object Windows.Forms.Button; $fnEd.Text='Fortnite settings files...'; $fnEd.Location='10,580'; $fnEd.Size='300,30'
$fnEdN = New-Object Windows.Forms.Label; $fnEdN.Location='320,580'; $fnEdN.Size='340,30'
$fnEdN.Text='Every Fortnite config file as a sorted, filterable table. Only one of them is writable.'
$fnEd.Add_Click({ try{ Show-FnEditor }catch{ $fnS.Text='Could not open the editor: '+$_.Exception.Message } })

$t11.Controls.AddRange(@($fnH,$fnLvlL,$fnLvl,$fnView,$fnB1,$fnB2,$fnB3,$fnAuto,$fnSR,$fpH,$fpL1,$fpT1,$fpL2,$fpT2,$fpB1,$fpB2,$fpB3,$fpN,$fnNetH,$fnBB,$fnMtu,$fnRt,$fnDf,$fnMp,$fnB4,$fnNtH,$fnNetL,$fnNA,$fnNU,$fnNP,$fnEdH,$fnEd,$fnEdN,$fnS))

# ----- Tab: Settings (tray, start with Windows, what changed, report) -----
$setFile = "$env:APPDATA\OptimizeV1-settings.txt"
function Get-Setting($k){ try{ if(Test-Path $setFile){ foreach($ln in Get-Content $setFile){ if($ln -match ('^' + [regex]::Escape($k) + '=(.*)$')){ return $Matches[1] } } } }catch{}; return $null }
function Set-Setting($k,$v){
  $rows=@(); try{ if(Test-Path $setFile){ $rows=@(Get-Content $setFile | Where-Object{ $_ -notmatch ('^' + [regex]::Escape($k) + '=') }) } }catch{}
  $rows += "$k=$v"; $rows | Set-Content $setFile
}
$taskName='PC Tweaker (tray)'
$instDir="$env:ProgramFiles\PC Tweaker"
# The Task Scheduler object answers in milliseconds; Get-ScheduledTask took about a second to load its module.
function Get-StartupTask{ try{ $ts=New-Object -ComObject Schedule.Service; $ts.Connect(); return $ts.GetFolder('\').GetTask($taskName) }catch{ return $null } }
# The sign-in task runs elevated, so it must run a copy that only administrators can change (not the copy in your own folders).
function Set-StartupTask($on){
  if($on){
    $src=$env:OPTIMIZEV1_EXE
    if(-not $src -or -not (Test-Path -LiteralPath $src)){ throw 'Start with Windows only works when you open MK-Tweaks.exe (the launcher), not the bare script.' }
    New-Item -ItemType Directory -Force $instDir | Out-Null
    & icacls $instDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
    $dst=Join-Path $instDir 'PC-Tweaker.exe'; Copy-Item -LiteralPath $src -Destination $dst -Force
    $act=New-ScheduledTaskAction -Execute $dst -Argument '--tray'
    $trg=New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $prn=New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
    $ss=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $taskName -Action $act -Trigger $trg -Principal $prn -Settings $ss -Force | Out-Null
  } else {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $instDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
function Get-ChangeSummary{
  $L=@()
  $rows=@(); if(Test-Path $bk){ $rows=@(Import-Csv $bk) }
  $n=0; $part=@()
  for($k=0;$k -lt $T.Count;$k++){
    $sel=@(Get-UndoRows $T[$k] $rows); if(-not $sel.Count){ continue }
    $n++
    $st = switch($script:ap[$k]){ $true {'ON now'} $false {'off now (Windows or an update put it back)'} default {'applied (Windows gives no way to double-check this one)'} }
    $part += ('  [' + $st + '] ' + (Get-Short $T[$k]) + '   (' + (Get-Risk $T[$k]) + ')')
    foreach($r in $sel){
      $o = if($r.o -eq '<none>'){ 'was not set' } else { "was $($r.o)" }
      $nm = if($r.n){ ((Split-Path "$($r.p)" -Leaf) + '\' + $r.n) } else { "$($r.p)" }
      $part += ('        ' + $nm + ':  ' + $o)
    }
  }
  $L += "TWEAKS THIS APP APPLIED ($n)"
  if($n){ $L += $part } else { $L += '  (none: this app has not changed any Windows settings, or you used Undo all)' }
  $L += ''
  $L += 'SERVICES THIS APP DISABLED'
  $sv=@(); try{ if(Test-Path $sbk){ $sv=@(Import-Csv $sbk) } }catch{}
  if($sv.Count){ foreach($r in $sv){ $L += ('  ' + $r.n + '   (was ' + $r.o + ')') } } else { $L += '  (none)' }
  $L += ''
  $L += 'DNS'
  $dn=@(); try{ if(Test-Path $dbk){ $dn=@(Import-Csv $dbk) } }catch{}
  if($dn.Count){ $L += ('  Changed on ' + $dn.Count + ' adapter(s). Reset to automatic restores what you had.') } else { $L += '  (not changed by this app)' }
  $L += ''
  $L += 'GAME FILES EDITED (backups are saved next to each file as .pctweaker.bak)'
  $gf=@(); try{ if(Test-Path $potFile){ $gf=@(Get-Content $potFile | Where-Object{ $_ }) } }catch{}
  if($gf.Count){ foreach($ln in $gf){ $p=$ln.Split('|'); $L += ('  ' + $p[0] + '   (level ' + $p[2] + ')') } } else { $L += '  (none)' }
  $L += ''
  $L += 'BACKGROUND'
  $L += ('  Fortnite auto re-apply: ' + $(if(Test-Path $fnAutoFile){ 'ON, level ' + (Get-Content $fnAutoFile | Select-Object -First 1) } else { 'off' }))
  $L += ('  Start with Windows: ' + $(if(Get-StartupTask){ 'ON' } else { 'off' }))
  $L += ('  Keep running in the tray: ' + $(if((Get-Setting 'tray') -ne '0'){ 'ON' } else { 'off' }))
  return ($L -join "`r`n")
}
$stH = New-Object Windows.Forms.Label; $stH.Location='10,10'; $stH.Size='650,22'; $stH.Text='Background and startup'
$stH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$trayCb = New-Object Windows.Forms.CheckBox; $trayCb.Location='10,36'; $trayCb.Size='650,24'
$trayCb.Text='Keep running in the system tray when I close the window (needed for Fortnite auto re-apply)'
$startCb = New-Object Windows.Forms.CheckBox; $startCb.Location='10,62'; $startCb.Size='650,24'
$startCb.Text='Start MK Tweaks with Windows, hidden in the tray (no permission prompt at sign-in)'
$sessCb = New-Object Windows.Forms.CheckBox; $sessCb.Location='10,88'; $sessCb.Size='650,24'; $sessCb.Text='Record a session report each time Fortnite runs (keep this app open; tray is fine)'
$nudgeCb = New-Object Windows.Forms.CheckBox; $nudgeCb.Location='10,114'; $nudgeCb.Size='650,24'
$nudgeCb.Text='Remind me to restart Fortnite after about an hour (stutter climbs the longer it runs)'
$nudgeCb.Checked = ((Get-Setting 'playnudge') -ne '0')
$nudgeCb.Add_CheckedChanged({ Set-Setting 'playnudge' $(if($nudgeCb.Checked){'1'}else{'0'}) })
$stNote = New-Object Windows.Forms.Label; $stNote.Location='10,140'; $stNote.Size='650,38'
$stNote.Text='Start with Windows copies MK-Tweaks.exe to Program Files and adds a sign-in task that runs it with administrator rights. Turn it off to remove both. After you update the app, turn it off and on again.'
$chH = New-Object Windows.Forms.Label; $chH.Location='10,182'; $chH.Size='650,22'; $chH.Text='What this app has changed on this PC'
$chH.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$chTxt = New-Object Windows.Forms.TextBox; $chTxt.Multiline=$true; $chTxt.ReadOnly=$true; $chTxt.ScrollBars='Vertical'; $chTxt.WordWrap=$false; $chTxt.Location='10,208'; $chTxt.Size='650,240'
$chTxt.Font = New-Object Drawing.Font('Consolas',9)
$chB = New-Object Windows.Forms.Button; $chB.Text='Refresh'; $chB.Location='10,456'; $chB.Size='205,34'
$rpB = New-Object Windows.Forms.Button; $rpB.Text='Save full report to Desktop'; $rpB.Location='225,456'; $rpB.Size='205,34'
$lgB = New-Object Windows.Forms.Button; $lgB.Text='Open log'; $lgB.Location='440,456'; $lgB.Size='220,34'
$stS = New-Object Windows.Forms.Label; $stS.Location='10,496'; $stS.Size='650,40'
$script:setInit=$true
try{ $trayCb.Checked = ((Get-Setting 'tray') -ne '0') }catch{}
try{ $startCb.Checked = [bool](Get-StartupTask) }catch{}
try{ $sessCb.Checked = ((Get-Setting 'session') -ne '0') }catch{}
$script:setInit=$false
$sessCb.Add_CheckedChanged({
  if($script:setInit){ return }
  try{ Set-Setting 'session' $(if($sessCb.Checked){'1'}else{'0'}); if(-not $sessCb.Checked){ try{ Stop-SessionRec; $script:sessDone=$null }catch{} }; $stS.Text = $(if($sessCb.Checked){'On. A short report is saved each time Fortnite closes (Games > Fortnite > Last session report).'}else{'Off. No session reports will be recorded.'}) }catch{ $stS.Text='Could not save that choice: '+$_.Exception.Message }
})
$chB.Add_Click({ try{ $chTxt.Text = Invoke-Busy 'Reading backups...' { Get-ChangeSummary } }catch{ $chTxt.Text='Could not read: '+$_.Exception.Message } })
$rpB.Add_Click({ try{ $stS.Text = Invoke-Busy 'Making the report...' { Save-PcReport } }catch{ $stS.Text='Could not save the report: '+$_.Exception.Message } })
$lgB.Add_Click({ if(Test-Path $logFile){ Start-Process notepad.exe $logFile } else { $stS.Text='No log yet. It is created the first time you apply or undo something.' } })
$trayCb.Add_CheckedChanged({
  if($script:setInit){ return }
  try{ Set-Setting 'tray' $(if($trayCb.Checked){'1'}else{'0'}); $trayIcon.Visible = ($trayCb.Checked -or $script:startedInTray); $stS.Text = $(if($trayCb.Checked){'On. Closing the window now hides it in the tray (look near the clock). Right-click the tray icon and choose Exit to quit.'}else{'Off. Closing the window quits the app.'}) }catch{ $stS.Text='Could not save that choice: '+$_.Exception.Message }
})
$startCb.Add_CheckedChanged({
  if($script:setInit){ return }
  try{
    Set-StartupTask $startCb.Checked
    if($startCb.Checked){ $script:setInit=$true; $trayCb.Checked=$true; $script:setInit=$false; Set-Setting 'tray' '1'; $trayIcon.Visible=$true; $stS.Text='On. MK Tweaks will start hidden in the tray when you sign in to Windows.' }
    else{ $stS.Text='Off. The sign-in task and the Program Files copy were removed.' }
    Write-Log ('Start with Windows ' + $(if($startCb.Checked){'on'}else{'off'}))
  }catch{
    $script:setInit=$true; $startCb.Checked = [bool](Get-StartupTask); $script:setInit=$false
    $stS.Text='Could not change it: '+$_.Exception.Message
  }
})
$t12.Controls.AddRange(@($stH,$trayCb,$startCb,$sessCb,$nudgeCb,$stNote,$chH,$chTxt,$chB,$rpB,$lgB,$stS))

# ----- Tab: Health (stability check, driver and BIOS check, network monitor, frame history). Read-only. -----
function Get-StabilityCheck{
  $since=(Get-Date).AddDays(-7); $L=@(); $issues=0
  $L+="Looking at the last 7 days (since $($since.ToString('yyyy-MM-dd')))."; $L+=''
  $wh=@(Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-WHEA-Logger';StartTime=$since} -MaxEvents 200 -ErrorAction SilentlyContinue)
  if($wh.Count){
    $issues++; $L+="[CHECK] $($wh.Count) hardware error report(s) (WHEA). After a RAM, fabric or CPU setting change these can mean the setting is not fully stable."
    foreach($x in ($wh | Select-Object -First 3)){ $L+=('         ' + $x.TimeCreated.ToString('MM-dd HH:mm') + '  id ' + $x.Id + ': ' + (($x.Message -split "`n")[0]).Trim()) }
  } else { $L+='[OK]    No hardware error reports (WHEA).' }
  $td=@(Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Display';Id=4101;StartTime=$since} -MaxEvents 100 -ErrorAction SilentlyContinue)
  if($td.Count){ $issues++; $L+="[CHECK] The graphics driver stopped responding and recovered $($td.Count) time(s). Last: $($td[0].TimeCreated.ToString('MM-dd HH:mm')). Can mean a driver bug, heat, or an unstable overclock." } else { $L+='[OK]    No graphics driver resets.' }
  $kp=@(Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Kernel-Power';Id=41;StartTime=$since} -MaxEvents 50 -ErrorAction SilentlyContinue)
  $bc=@(Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-WER-SystemErrorReporting';Id=1001;StartTime=$since} -MaxEvents 50 -ErrorAction SilentlyContinue)
  if($kp.Count -or $bc.Count){ $issues++; $L+="[CHECK] $($kp.Count) unexpected shutdown(s) and $($bc.Count) blue-screen report(s). Last unexpected shutdown: $(if($kp.Count){$kp[0].TimeCreated.ToString('MM-dd HH:mm')}else{'none'})." } else { $L+='[OK]    No unexpected shutdowns or blue screens.' }
  $ap=@(Get-WinEvent -FilterHashtable @{LogName='Application';Id=1000;StartTime=$since} -MaxEvents 300 -ErrorAction SilentlyContinue)
  if($ap.Count){
    $names=@($ap | ForEach-Object{ try{ [string]$_.Properties[0].Value }catch{ if($_.Message -match 'Faulting application name:\s*([^,\s]+)'){ $Matches[1] } } } | Where-Object{ $_ } | Group-Object | Sort-Object Count -Descending | Select-Object -First 5)
    $L+="[INFO]  $($ap.Count) program crash(es) logged. Most often: " + (($names | ForEach-Object{ "$($_.Name) x$($_.Count)" }) -join ', ')
    if(@($names | Where-Object{ $_.Name -match 'Fortnite|EpicGames' }).Count){ $issues++; $L+='         Fortnite or Epic crashed. If it happens during matches, test your RAM settings and graphics driver.' }
  } else { $L+='[OK]    No program crashes logged.' }
  $cr="$env:LOCALAPPDATA\FortniteGame\Saved\Crashes"
  if(Test-Path $cr){ $c=@(Get-ChildItem $cr -Directory -ErrorAction SilentlyContinue | Where-Object{ $_.LastWriteTime -gt $since }); if($c.Count){ $L+="[INFO]  $($c.Count) Fortnite crash report folder(s) in the last 7 days." } else { $L+='[OK]    No recent Fortnite crash reports.' } }
  $L+=''
  $L+=$(if($issues){ "RESULT: $issues thing(s) worth a look. They are clues, not proof of a fault." } else { 'RESULT: nothing stands out in the logs.' })
  $L+='This does not prove your RAM is stable. After changing memory settings, run a long memory test (for example Windows Memory Diagnostic, or TestMem5 / MemTest86 for a few hours) before trusting them.'
  return ($L -join "`r`n")
}
function Get-DriverCheck{
  $L=@(); $now=Get-Date
  try{
    $b=Get-CimInstance Win32_BIOS; $bb=Get-CimInstance Win32_BaseBoard
    $L+="Motherboard: $($bb.Manufacturer) $($bb.Product)"
    $am5 = ($bb.Product -match 'B650|X670|A620|B840|B850|X870')
    if($b.ReleaseDate){ $age=[int]($now-$b.ReleaseDate).TotalDays; $L+="BIOS: $($b.SMBIOSBIOSVersion), dated $($b.ReleaseDate.ToString('yyyy-MM-dd')) ($age days old)"; if($age -gt 365){ $L+="  -> Over a year old. Look at your motherboard maker's support page for a newer BIOS. Update only if the notes fix something you have: a failed BIOS update is the one risky thing on this page."; if($am5){ $L+='  -> Your board is an AM5 board. BIOS updates for these often carry memory-compatibility and stability fixes, which matters most when you run memory with an EXPO profile. If you do update: use a steady power source, never turn the PC off during it, and note your current BIOS settings first.' } } else { $L+='  -> Fairly recent.' } }
  }catch{ $L+='BIOS: could not read.' }
  $L+=''
  try{
    $drv=@(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | Where-Object{ $_.DriverDate })
    $chip=@($drv | Where-Object{ $_.Manufacturer -match 'Advanced Micro Devices' -and $_.DeviceClass -eq 'SYSTEM' })
    if($chip.Count){ $n=($chip | Sort-Object DriverDate -Descending)[0]; $age=[int]($now-$n.DriverDate).TotalDays; $L+="AMD chipset driver: newest part dated $($n.DriverDate.ToString('yyyy-MM-dd')) ($age days old), version $($n.DriverVersion)"; if($age -gt 365){ $L+='  -> Over a year old. The AMD chipset driver affects how Windows schedules cores and power, so it is worth updating from amd.com.' } }
    foreach($g in @($drv | Where-Object{ $_.DeviceClass -eq 'DISPLAY' -and $_.DeviceName -notmatch 'Basic|Remote' })){ $age=[int]($now-$g.DriverDate).TotalDays; $L+="Graphics: $($g.DeviceName), driver $($g.DriverVersion), $($g.DriverDate.ToString('yyyy-MM-dd')) ($age days old)"; if($age -gt 180 -and $g.DeviceName -match 'NVIDIA|GeForce|Radeon RX'){ $L+='  -> Over 6 months old. Check the maker for a newer driver.' } }
    foreach($cls in @(@('NET','Network'),@('MEDIA','Audio'))){
      $skip='Virtual|Miniport|WAN|Bluetooth|Hyper-V|TAP|VPN|Kernel Debug|Loopback|Screaming Bee|Voicemeeter|VB-Audio|Steam Streaming|Oculus|Remote|Wintun'
      $x=@($drv | Where-Object{ $_.DeviceClass -eq $cls[0] -and $_.DeviceName -notmatch $skip } | Sort-Object DeviceName -Unique | Select-Object -First 4)
      foreach($d in $x){ $age=[int]($now-$d.DriverDate).TotalDays; $L+="$($cls[1]): $($d.DeviceName), driver dated $($d.DriverDate.ToString('yyyy-MM-dd')) ($age days old)" }
    }
  }catch{ $L+='Drivers: could not read the driver list.' }
  $L+=''
  try{ $os=Get-CimInstance Win32_OperatingSystem; $L+="Windows: $($os.Caption), build $($os.BuildNumber)" }catch{}
  $L+=''; $L+='This only reads dates. It cannot tell whether a newer version exists, so use the maker sites (nvidia.com, amd.com, your motherboard maker) and read release notes first.'
  return ($L -join "`r`n")
}
function Get-FrameHistory{
  $hf=Join-Path $env:APPDATA 'OptimizeV1-frame-history.csv'
  if(-not (Test-Path $hf)){ return 'No recordings yet. On Games > Game Tools, use Record BEFORE / Record AFTER while you play. Each recording is saved here so you can see changes over time.' }
  $rows=@(Import-Csv $hf)
  $L=@("{0,-17} {1,-7} {2,7} {3,7} {4,7} {5,9}" -f 'When','Type','Avg FPS','1% low','0.1% low','Stutters')
  foreach($r in ($rows | Select-Object -Last 15)){ $L += ("{0,-17} {1,-7} {2,7} {3,7} {4,7} {5,9}" -f $r.When,$r.Label,$r.AvgFps,$r.Low1,$r.Low01,$r.Stutters) }
  $L+=''
  if($rows.Count -ge 6){
    $new=@($rows | Select-Object -Last 3); $old=@($rows | Select-Object -Skip ($rows.Count-6) -First 3)
    $d1=[math]::Round((($new | Measure-Object {[double]$_.Low1} -Average).Average)-(($old | Measure-Object {[double]$_.Low1} -Average).Average),1)
    $d2=[math]::Round((($new | Measure-Object {[double]$_.AvgFps} -Average).Average)-(($old | Measure-Object {[double]$_.AvgFps} -Average).Average),1)
    $L+="Last 3 recordings vs the 3 before: average FPS $(if($d2 -ge 0){'+'})$d2, 1% low $(if($d1 -ge 0){'+'})$d1."
  } else { $L+='Make at least 6 recordings to see a trend.' }
  $L+='Recordings from different maps or match types are not comparable. Record the same kind of match each time.'
  return ($L -join "`r`n")
}
# Read-only: which PCI devices use message-signaled interrupts (MSI), the modern low-delay way a device signals the CPU. Changes nothing.
function Get-MsiReport{
  $classes='Display','Net','USB','SCSIAdapter','HDC','MEDIA'
  $L=@('Interrupt (MSI) report. Read-only: this app does not change these settings.','MSI is how modern devices signal the CPU. Current Windows and drivers normally use it by default.','')
  $devs=@(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object{ $_.InstanceId -like 'PCI\*' -and $classes -contains $_.Class })
  $off=0; $on=0; $def=0
  foreach($d in ($devs | Sort-Object Class,FriendlyName)){
    $k="HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters\Interrupt Management"
    $msi=$null; try{ $msi=(Get-ItemProperty "$k\MessageSignaledInterruptProperties" -Name MSISupported -ErrorAction Stop).MSISupported }catch{}
    $aff=$null; try{ $aff=(Get-ItemProperty "$k\Affinity Policy" -ErrorAction Stop).DevicePolicy }catch{}
    $state = if($msi -eq 1){ $on++; 'MSI on' } elseif($msi -eq 0){ $off++; 'MSI OFF (older line-based interrupts)' } else { $def++; 'driver default' }
    $nm=[string]$d.FriendlyName; if($nm.Length -gt 44){ $nm=$nm.Substring(0,44) }
    $L += ("{0,-11} {1,-45} {2}{3}" -f $d.Class,$nm,$state,$(if($null -ne $aff){" | CPU affinity policy $aff"}else{''}))
  }
  $L+=''; $L+="Devices listed: $($devs.Count). MSI on: $on. Driver default: $def. MSI off: $off."
  $L+='"Driver default" means the device does not set it explicitly, and the driver decides. Modern graphics, network, USB and NVMe devices normally use MSI.'
  if($off){ $L+='A device with MSI OFF uses older interrupts, which can add delay. Turning it on is an advanced registry change that can cause problems if the driver does not support it, so this app only reports it.' } else { $L+='Nothing is explicitly set to the older interrupt mode. There is nothing to change here.' }
  return ($L -join "`r`n")
}
# --- live network monitor: pings once a second on a background thread, logs lag spikes and lost packets ---
$nmLog = "$env:APPDATA\OptimizeV1-network-log.txt"
$script:nmSync=$null; $script:nmPS=$null; $script:nmH=$null; $script:nmLogged=0
function Start-NetMonitor($target){
  $sync=[hashtable]::Synchronized(@{Run=$true;Target=$target;Samples=(New-Object Collections.ArrayList);Events=(New-Object Collections.ArrayList);Sent=0;Lost=0})
  $ps=[powershell]::Create()
  [void]$ps.AddScript({
    param($sync)
    $png=New-Object Net.NetworkInformation.Ping; $hist=New-Object Collections.Generic.List[double]
    while($sync.Run){
      $rtt=-1
      try{ $r=$png.Send($sync.Target,1000); if($r.Status -eq 'Success'){ $rtt=[double]$r.RoundtripTime } }catch{}
      $sync.Sent++
      if($rtt -lt 0){ $sync.Lost++; [void]$sync.Events.Add(((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  packet lost')) }
      else{
        [void]$sync.Samples.Add($rtt); if($sync.Samples.Count -gt 300){ $sync.Samples.RemoveAt(0) }
        $hist.Add($rtt); if($hist.Count -gt 30){ $hist.RemoveAt(0) }
        $base=@($hist | Sort-Object)[[int]($hist.Count/2)]
        if($hist.Count -ge 5 -and $rtt -gt [math]::Max(60,$base*3)){ [void]$sync.Events.Add(((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "  spike $rtt ms (normal about $base ms)")) }
      }
      Start-Sleep -Milliseconds ([int][math]::Max(100,1000-[math]::Max(0,$rtt)))
    }
  }).AddArgument($sync)
  $script:nmSync=$sync; $script:nmPS=$ps; $script:nmLogged=0; $script:nmH=$ps.BeginInvoke()
}
function Stop-NetMonitor{
  try{ if($script:nmSync){ $script:nmSync.Run=$false }; if($script:nmH){ [void]$script:nmH.AsyncWaitHandle.WaitOne(2500) }; if($script:nmPS){ $script:nmPS.Dispose() } }catch{}
  $script:nmSync=$null; $script:nmPS=$null; $script:nmH=$null
}
function Get-NetMonitorText{
  $s=$script:nmSync; if(-not $s){ return 'Not running.' }
  $sm=@(); try{ $sm=@($s.Samples.ToArray() | Select-Object -Last 60) }catch{}
  $L=@()
  if($sm.Count){
    $m=$sm | Measure-Object -Average -Minimum -Maximum
    $jit=0; if($sm.Count -gt 1){ $d=@(); for($i=1;$i -lt $sm.Count;$i++){ $d += [math]::Abs($sm[$i]-$sm[$i-1]) }; $jit=[math]::Round(($d | Measure-Object -Average).Average,1) }
    $L+="Target $($s.Target): average $([math]::Round($m.Average)) ms, best $($m.Minimum) ms, worst $($m.Maximum) ms, jitter $jit ms (last $($sm.Count) replies)"
  } else { $L+="Target $($s.Target): waiting for replies..." }
  $lp = if($s.Sent){ [math]::Round(100.0*$s.Lost/$s.Sent,1) } else { 0 }
  $L+="Sent $($s.Sent), lost $($s.Lost) ($lp%)"
  $ev=@(); try{ $ev=@($s.Events.ToArray()) }catch{}
  if($ev.Count){ $L+="Spikes and losses so far: $($ev.Count). Latest:"; foreach($e in ($ev | Select-Object -Last 6)){ $L+="  $e" } } else { $L+='No spikes or losses so far.' }
  return ($L -join "`r`n")
}
$hlInfo = New-Object Windows.Forms.Label; $hlInfo.Location='10,8'; $hlInfo.Size='650,34'
$hlInfo.Text='Read-only checks. Nothing here changes your PC. The network monitor only sends small ping packets.'
$hlB1 = New-Object Windows.Forms.Button; $hlB1.Text='Stability check'; $hlB1.Location='10,46'; $hlB1.Size='155,34'
$hlB2 = New-Object Windows.Forms.Button; $hlB2.Text='Driver and BIOS'; $hlB2.Location='170,46'; $hlB2.Size='155,34'
$hlB3 = New-Object Windows.Forms.Button; $hlB3.Text='Frame history'; $hlB3.Location='330,46'; $hlB3.Size='155,34'
$hlB4 = New-Object Windows.Forms.Button; $hlB4.Text='Interrupt (MSI) report'; $hlB4.Location='490,46'; $hlB4.Size='170,34'
$hlOut = New-Object Windows.Forms.TextBox; $hlOut.Multiline=$true; $hlOut.ReadOnly=$true; $hlOut.ScrollBars='Vertical'; $hlOut.WordWrap=$true; $hlOut.Location='10,88'; $hlOut.Size='650,228'
$hlOut.Font = New-Object Drawing.Font('Consolas',9)
$nmL = New-Object Windows.Forms.Label; $nmL.Text='Network monitor, ping to:'; $nmL.Location='10,326'; $nmL.Size='150,22'
$nmT = New-Object Windows.Forms.ComboBox; $nmT.DropDownStyle='DropDown'; $nmT.Location='165,323'; $nmT.Size='200,24'
try{ $gw=Get-DefaultGateway; if($gw){ [void]$nmT.Items.Add($gw) } }catch{}
foreach($x in '1.1.1.1','8.8.8.8'){ [void]$nmT.Items.Add($x) }
$nmT.SelectedIndex=0
$nmB = New-Object Windows.Forms.Button; $nmB.Text='Start monitoring'; $nmB.Location='375,320'; $nmB.Size='285,30'
$nmOut = New-Object Windows.Forms.TextBox; $nmOut.Multiline=$true; $nmOut.ReadOnly=$true; $nmOut.ScrollBars='Vertical'; $nmOut.Location='10,356'; $nmOut.Size='650,110'
$nmOut.Font = New-Object Drawing.Font('Consolas',9)
$hlS = New-Object Windows.Forms.Label; $hlS.Location='10,472'; $hlS.Size='650,34'
$hlS.Text='Tip: start the monitor before a match and stop it afterwards. Spikes are saved with the time, so you can match them to what you felt in the game.'
$hlB1.Add_Click({ try{ $hlOut.Text = Invoke-Busy 'Reading Windows event logs...' { Get-StabilityCheck } }catch{ $hlOut.Text='Could not run the check: '+$_.Exception.Message } })
$hlB2.Add_Click({ try{ $hlOut.Text = Invoke-Busy 'Reading drivers and BIOS...' { Get-DriverCheck } }catch{ $hlOut.Text='Could not run the check: '+$_.Exception.Message } })
$hlB3.Add_Click({ try{ $hlOut.Text = Get-FrameHistory }catch{ $hlOut.Text='Could not read the history: '+$_.Exception.Message } })
$hlB4.Add_Click({ try{ $hlOut.Text = Invoke-Busy 'Reading device interrupt settings...' { Get-MsiReport } }catch{ $hlOut.Text='Could not read it: '+$_.Exception.Message } })
$nmTimer = New-Object Windows.Forms.Timer; $nmTimer.Interval=1000
$nmTimer.Add_Tick({
  try{
    if($script:nmSync){
      $nmOut.Text = Get-NetMonitorText
      $ev=@($script:nmSync.Events.ToArray())
      if($ev.Count -gt $script:nmLogged){ ($ev | Select-Object -Skip $script:nmLogged) | Add-Content -Path $nmLog; $script:nmLogged=$ev.Count }
    }
  }catch{}
})
$nmB.Add_Click({
  try{
    if($script:nmSync){
      $last=Get-NetMonitorText; Stop-NetMonitor; $nmTimer.Stop(); $nmB.Text='Start monitoring'
      $nmOut.Text = "Stopped. Final reading:`r`n" + $last; $hlS.Text="Stopped. Spikes and losses are saved in $nmLog"
    } else {
      $tg=$nmT.Text.Trim(); if(-not $tg){ $hlS.Text='Type or pick an address to ping first.'; return }
      Start-NetMonitor $tg; $nmTimer.Start(); $nmB.Text='Stop monitoring'; $nmOut.Text='Starting...'
      $hlS.Text="Running. You can leave this page; it keeps going until you click Stop or close the app. Log: $nmLog"
    }
  }catch{ $hlS.Text='Could not change the monitor: '+$_.Exception.Message }
})
$f.Add_FormClosed({ try{ Stop-NetMonitor }catch{} })
$t13.Controls.AddRange(@($hlInfo,$hlB1,$hlB2,$hlB3,$hlB4,$hlOut,$nmL,$nmT,$nmB,$nmOut,$hlS))

# ----- Tab 8: System Info -----
$sysTxt = New-Object Windows.Forms.TextBox; $sysTxt.Multiline=$true; $sysTxt.ReadOnly=$true; $sysTxt.ScrollBars='Vertical'; $sysTxt.Location='10,10'; $sysTxt.Size='650,236'
$sysBtn = New-Object Windows.Forms.Button; $sysBtn.Text='Refresh info'; $sysBtn.Location='10,254'; $sysBtn.Size='155,34'
$hcB = New-Object Windows.Forms.Button; $hcB.Text='PC health check'; $hcB.Location='170,254'; $hcB.Size='155,34'
$snB = New-Object Windows.Forms.Button; $snB.Text='Save BEFORE snapshot'; $snB.Location='330,254'; $snB.Size='160,34'
$snC = New-Object Windows.Forms.Button; $snC.Text='Compare to now'; $snC.Location='495,254'; $snC.Size='165,34'
$cpuL = New-Object Windows.Forms.Label; $cpuL.Location='10,300'; $cpuL.Size='650,20'; $cpuL.Text='CPU: --'
$cpuB = New-Object Windows.Forms.ProgressBar; $cpuB.Location='10,322'; $cpuB.Size='650,18'
$ramL = New-Object Windows.Forms.Label; $ramL.Location='10,352'; $ramL.Size='650,20'; $ramL.Text='RAM: --'
$ramB = New-Object Windows.Forms.ProgressBar; $ramB.Location='10,374'; $ramB.Size='650,18'
$monL = New-Object Windows.Forms.Label; $monL.Location='10,400'; $monL.Size='650,96'; $monL.Text='Live clocks and temperatures appear here while this page is open.'
$sysBtn.Add_Click({ try{ $sysTxt.Text='Loading...'; [Windows.Forms.Application]::DoEvents(); $sysTxt.Text = Invoke-Busy "Reading system info..." { Get-SysInfo } }catch{ $sysTxt.Text='Could not read system info: '+$_.Exception.Message } })
$hcB.Add_Click({ try{ $sysTxt.Text='Checking...'; [Windows.Forms.Application]::DoEvents(); $sysTxt.Text = Invoke-Busy "Running health check..." { Get-HealthCheck } }catch{ $sysTxt.Text='Could not finish the health check: '+$_.Exception.Message } })
$snB.Add_Click({ try{ $sysTxt.Text='Taking snapshot (a few seconds)...'; [Windows.Forms.Application]::DoEvents(); $x=(Invoke-Busy "Taking snapshot..." { Save-Snapshot }); $sysTxt.Text="BEFORE snapshot saved ($($x.When)).`r`n`r`nMemory in use: $($x.RamUsedGB) GB`r`nBackground processes: $($x.Processes)`r`nCPU load: $($x.CpuPct)%`r`nPing: $(if($null -ne $x.PingMs){"$($x.PingMs) ms"}else{'no reply'})`r`nStartup apps: $($x.StartupApps)`r`nTweaks on: $($x.TweaksOn)`r`n`r`nNow apply your tweaks, then click 'Compare to now'." }catch{ $sysTxt.Text='Could not save the snapshot: '+$_.Exception.Message } })
$snC.Add_Click({ try{ $sysTxt.Text='Taking snapshot (a few seconds)...'; [Windows.Forms.Application]::DoEvents(); $sysTxt.Text = Invoke-Busy "Taking snapshot..." { Compare-Snapshot } }catch{ $sysTxt.Text='Could not compare: '+$_.Exception.Message } })
$script:pcpu=$null
$tm = New-Object Windows.Forms.Timer; $tm.Interval=2000
$tm.Add_Tick({
  try{
    if(-not $script:pcpu){ $script:pcpu = New-Object Diagnostics.PerformanceCounter('Processor','% Processor Time','_Total'); [void]$script:pcpu.NextValue() }
    $c=[int][math]::Min(100,[math]::Round($script:pcpu.NextValue())); $cpuB.Value=$c; $cpuL.Text="CPU: $c%"
    $o=Get-CimInstance Win32_OperatingSystem
    $usedGB=[math]::Round(($o.TotalVisibleMemorySize-$o.FreePhysicalMemory)/1MB,1); $totGB=[math]::Round($o.TotalVisibleMemorySize/1MB,1)
    $pct=[int][math]::Min(100,[math]::Round(100*($o.TotalVisibleMemorySize-$o.FreePhysicalMemory)/$o.TotalVisibleMemorySize))
    $ramB.Value=$pct; $ramL.Text="RAM: $usedGB of $totGB GB in use ($pct%)"
  }catch{}
  try{
    # Live clocks. Windows does not expose CPU temperature on most PCs, so only clocks are shown for the CPU.
    if(-not $script:pfc){ $pc1=(New-Object Diagnostics.PerformanceCounter('Processor Information','% Processor Performance','_Total')); $pc2=(New-Object Diagnostics.PerformanceCounter('Processor Information','Processor Frequency','_Total')); [void]$pc1.NextValue(); [void]$pc2.NextValue(); $script:pfc=@($pc1,$pc2) }
    $perf=$script:pfc[0].NextValue(); $base=$script:pfc[1].NextValue()
    $lines=@("CPU clock: about $([int]($base*$perf/100)) MHz right now (base $([int]$base) MHz)")
    if($null -eq $script:smiPath){
      $script:smiPath=''
      foreach($c in @("$env:SystemRoot\System32\nvidia-smi.exe","$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")){ if(Test-Path $c){ $script:smiPath=$c; break } }
    }
    if($script:smiPath){
      $g=(& $script:smiPath '--query-gpu=name,temperature.gpu,clocks.gr,clocks.max.gr,power.draw,utilization.gpu' '--format=csv,noheader,nounits' 2>$null | Select-Object -First 1)
      if($g){ $p=@($g.Split(',') | ForEach-Object{ $_.Trim() }); if($p.Count -ge 6){ $lines += "GPU ($($p[0])): $($p[1]) C, $($p[2]) of $($p[3]) MHz, $($p[4]) W, $($p[5])% busy" } }
    }
    $lines += 'CPU temperature is not readable by Windows on most PCs. Use a free tool such as HWiNFO while you play if you want to watch it.'
    $lines += 'Reading idle? Open this page while a game runs on a second screen to see real load.'
    $monL.Text = ($lines -join "`r`n")
  }catch{}
})
$t8.Controls.AddRange(@($sysTxt,$sysBtn,$hcB,$snB,$snC,$cpuL,$cpuB,$ramL,$ramB,$monL))

# ----- Tab: Devices (ghost device cleanup, monitor switch, CPU pinning guide) -----
# Device classes that are never removed, even by "all ghost devices". Storage and system
# buses can leave Windows in a confused state, so they stay.
$GHOSTBLOCK = 'System','Computer','Processor','SCSIAdapter','HDC','DiskDrive','Volume','VolumeSnapshot','FloppyDisk','FloppyDrive','PartitionVolume','SecurityDevices','SecurityAccelerator','SoftwareComponent'
# The targeted clean-up only touches input devices. This is the safe default.
$GHOSTINPUT = 'HIDClass','Mouse','Keyboard','XnaComposite'

function Get-GhostList($inputOnly){
  $g = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Unknown' })
  if($inputOnly){ return @($g | Where-Object{ $GHOSTINPUT -contains $_.Class }) }
  return @($g | Where-Object{ $_.Class -and $GHOSTBLOCK -notcontains $_.Class })
}

function Get-GhostReport{
  $all = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object{ $_.Status -eq 'Unknown' })
  if(-not $all.Count){ return 'No ghost devices found. Nothing to clean.' }
  $L = @()
  $L += "Ghost devices (registered but not connected): $($all.Count)"
  $L += ''
  $L += 'By type:'
  foreach($grp in @($all | Group-Object Class | Sort-Object Count -Descending)){
    $cls = if($grp.Name){ $grp.Name } else { '(no class)' }
    $mark = if($GHOSTINPUT -contains $grp.Name){ '  <- input device' } elseif($GHOSTBLOCK -contains $grp.Name){ '  <- never removed' } else { '' }
    $L += ("  {0,-5} {1}{2}" -f $grp.Count, $cls, $mark)
  }
  $inp = @(Get-GhostList $true)
  $L += ''
  $L += "Input-device ghosts (what the first button removes): $($inp.Count)"
  $vend = @{}
  foreach($d in $inp){ if($d.InstanceId -match 'VID_([0-9A-Fa-f]{4})'){ $v=$Matches[1].ToUpper(); $vend[$v] = 1 + [int]$vend[$v] } }
  if($vend.Count){
    $L += 'Top hardware IDs among them:'
    foreach($k in @($vend.Keys | Sort-Object { -$vend[$_] } | Select-Object -First 6)){ $L += ("  VID_{0}  {1} leftover registrations" -f $k,$vend[$k]) }
    $L += ''
    $L += 'A high count for one ID means that device keeps re-announcing itself as new'
    $L += 'hardware instead of holding one connection.'
  }
  $L += ''
  $L += "All removable ghosts (what the second button removes): $(@(Get-GhostList $false).Count)"
  $L += ''
  $L += 'Removing these is safe. A device that is only unplugged registers itself again'
  $L += 'the moment you plug it back in.'
  return ($L -join "`r`n")
}

function Remove-Ghosts($inputOnly){
  $list = @(Get-GhostList $inputOnly)
  if(-not $list.Count){ return 'Nothing to remove.' }
  $ok=0; $fail=0; $failed=@()
  foreach($d in $list){
    $id = $d.InstanceId
    if(-not $id){ $fail++; continue }
    try{
      $r = & pnputil.exe /remove-device "$id" 2>&1
      if($LASTEXITCODE -eq 0){ $ok++ } else { $fail++; if($failed.Count -lt 5){ $failed += "$id" } }
    }catch{ $fail++ }
  }
  Write-Log "Ghost devices removed: $ok ok, $fail could not be removed (inputOnly=$inputOnly)"
  $L = @("Removed $ok ghost device(s).")
  if($fail){
    $L += "$fail could not be removed. That is normal for some entries Windows holds open; they do no harm."
    foreach($f in $failed){ $L += "  skipped: $f" }
  }
  $L += ''
  $L += 'Click Scan again to see the new count. Plug your controller back in (or restart) and it'
  $L += 'will register once, cleanly.'
  return ($L -join "`r`n")
}

function Get-MonitorReport{
  $L=@()
  try{
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    if(-not ('PcTwkDisp' -as [type])){
      Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public class PcTwkDisp {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
    public uint dmFields; public int dmPositionX, dmPositionY;
    public uint dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public ushort dmLogPixels;
    public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public uint dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2;
    public uint dmPanningWidth, dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)]
  static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
  public static uint Hz(string dev) {
    DEVMODE dm = new DEVMODE(); dm.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettings(dev, -1, ref dm)) return 0;
    return dm.dmDisplayFrequency;
  }
}
'@ -ErrorAction Stop
    }
    $rates=@()
    foreach($s in [Windows.Forms.Screen]::AllScreens){
      $hz=[PcTwkDisp]::Hz($s.DeviceName)
      $tag = if($s.Primary){ 'PRIMARY  ' } else { 'secondary' }
      $L += ("{0} {1}  {2}x{3} @ {4} Hz" -f $tag,$s.DeviceName,$s.Bounds.Width,$s.Bounds.Height,$hz)
      if($hz -gt 0){ $rates += [int]$hz }
    }
    $rates = @($rates | Sort-Object -Unique)
    $L += ''
    if($rates.Count -le 1){
      $L += 'All screens run at the same refresh rate. Nothing to fix here.'
    } else {
      $hi=($rates | Measure-Object -Maximum).Maximum; $lo=($rates | Measure-Object -Minimum).Minimum
      $L += "Refresh rates in use: $($rates -join ' Hz, ') Hz"
      if($hi % $lo -eq 0){
        $L += "$hi divides evenly by $lo, so the timings line up. This is fine."
      } else {
        $L += "$hi Hz does not divide evenly by $lo Hz. Windows has to serve two unrelated"
        $L += 'refresh timings from one graphics card, which can cause small repeated stutters'
        $L += 'in a full-screen game on the main screen.'
        $L += ''
        $L += 'Use "Main screen only" below before you play, then "Restore all screens" after.'
        $L += 'Windows key + P does the same thing by hand.'
      }
    }
  }catch{ $L += 'Could not read the screens: '+$_.Exception.Message }
  return ($L -join "`r`n")
}

# Returns one affinity mask per L3 cache, read from Windows' own processor topology.
# On AMD chips built from several core dies, each die has its own L3, so one mask per die.
function Get-L3Masks{
  try{
    if(-not ('PcTwkTopo' -as [type])){
      Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public class PcTwkTopo {
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool GetLogicalProcessorInformationEx(int rel, IntPtr buf, ref int len);
  // RelationCache = 2. The records are variable length, so walk them using each record's Size.
  // Layout per record: 0 Relationship (int), 4 Size (int), 8 Cache.Level (byte), 40 GroupAffinity.Mask (8 bytes).
  // Offset 40 holds the mask in both the original and the Windows 11 form of CACHE_RELATIONSHIP.
  public static ulong[] L3() {
    int len = 0;
    GetLogicalProcessorInformationEx(2, IntPtr.Zero, ref len);
    if (len <= 0) return new ulong[0];
    IntPtr buf = Marshal.AllocHGlobal(len);
    try {
      if (!GetLogicalProcessorInformationEx(2, buf, ref len)) return new ulong[0];
      List<ulong> outp = new List<ulong>();
      int off = 0;
      while (off + 48 <= len) {
        int size = Marshal.ReadInt32(buf, off + 4);
        if (size <= 0) break;
        byte level = Marshal.ReadByte(buf, off + 8);
        if (level == 3) {
          ulong mask = (ulong)Marshal.ReadInt64(buf, off + 40);
          if (mask != 0 && !outp.Contains(mask)) outp.Add(mask);
        }
        off += size;
      }
      return outp.ToArray();
    } finally { Marshal.FreeHGlobal(buf); }
  }
}
'@ -ErrorAction Stop
    }
    $m = @([PcTwkTopo]::L3())
    # Sanity check: every mask must fit inside the processors this machine actually has.
    $threads = [int][Environment]::ProcessorCount
    $lim = if($threads -ge 64){ [uint64]::MaxValue } else { ([uint64]1 -shl $threads) - 1 }
    $m = @($m | Where-Object{ $_ -ne 0 -and ($_ -band (-bnot $lim)) -eq 0 })
    return @($m | Sort-Object)
  }catch{ return @() }
}

function Get-CcdGuide{
  $L=@()
  try{
    $cpu = @(Get-CimInstance Win32_Processor -ErrorAction Stop)[0]
    $cores=[int]$cpu.NumberOfCores; $threads=[int]$cpu.NumberOfLogicalProcessors
    $L += "CPU      : $($cpu.Name.Trim())"
    $L += "Cores    : $cores    Threads: $threads"
    # Windows' own topology API. Win32_CacheMemory under-reports L3 on modern chips,
    # so ask for the real per-cache processor masks instead of guessing.
    $masks = @(Get-L3Masks)
    $ccd = $masks.Count
    $L += "L3 caches: $ccd  ->  $ccd core group(s)"
    $L += ''
    if($ccd -le 1 -or $cores -lt 2){
      $L += 'This CPU has a single core group, so there is nothing to pin. Leave it alone.'
      return ($L -join "`r`n")
    }
    $L += 'When a game thread sits on one group and its render thread on the other, every'
    $L += 'hand-off crosses between the two. That costs time and makes frame times uneven.'
    $L += 'Keeping the game on one group can even them out.'
    $L += ''
    $tpg = 0; $i = 0
    foreach($m in $masks){
      $cpus=@(); for($b=0; $b -lt 64; $b++){ if(($m -band ([uint64]1 -shl $b)) -ne 0){ $cpus += $b } }
      if($i -eq 0){ $tpg = $cpus.Count }
      $rng = if($cpus.Count){ "$($cpus[0])-$($cpus[-1])" } else { '?' }
      $L += ("Group $i : CPU $rng ($($cpus.Count) threads)    affinity mask 0x{0:X}" -f $m)
      $i++
    }
    if($tpg -lt 1){ $tpg = [int]($threads / $ccd) }
    $L += ''
    $L += 'How to try it (Windows does this itself, no other program involved):'
    $L += '  1. Start the game and get into a match.'
    $L += '  2. Alt-Tab, open Task Manager, go to Details.'
    $L += '  3. Right-click the game, choose Set affinity.'
    $L += "  4. Tick only CPU 0-$($tpg-1) (Group 0), untick the rest, press OK."
    $L += '  5. Play a match and see whether the stutter changes.'
    $L += ''
    $L += 'It resets every time the game restarts, so nothing is left behind.'
    $L += ''
    $L += 'Measure it instead of guessing: use Record BEFORE on the Game Tools page, set the'
    $L += 'affinity, then Record AFTER and Compare.'
    $L += ''
    $L += 'This app does not set the affinity for you on purpose. Changing a running game from'
    $L += 'the outside is the kind of thing anti-cheat software watches, so the safe way is to'
    $L += 'do it in Task Manager yourself. The numbers above are the only part you needed.'
    $L += ''
    $L += 'The groups above are read from Windows itself, not guessed. If Group 0'
    $L += 'does not help, try Group 1.'
  }catch{ $L += 'Could not read the CPU: '+$_.Exception.Message }
  return ($L -join "`r`n")
}

$dvH1 = New-Object Windows.Forms.Label; $dvH1.Location='10,10'; $dvH1.Size='650,46'
$dvH1.Text='1. Ghost devices: things Windows still has registered that are not plugged in. A controller that reconnects a lot can leave hundreds behind, which makes Windows search a long list every time a game looks for a gamepad. Removing them is safe - real hardware registers again when you plug it in.'
$dvB1 = New-Object Windows.Forms.Button; $dvB1.Text='Scan for ghost devices'; $dvB1.Location='10,60'; $dvB1.Size='210,34'
$dvB2 = New-Object Windows.Forms.Button; $dvB2.Text='Remove input ghosts (safe)'; $dvB2.Location='226,60'; $dvB2.Size='216,34'
$dvB3 = New-Object Windows.Forms.Button; $dvB3.Text='Remove all ghosts'; $dvB3.Location='448,60'; $dvB3.Size='212,34'
$dvH2 = New-Object Windows.Forms.Label; $dvH2.Location='10,104'; $dvH2.Size='650,34'
$dvH2.Text='2. Screens: if two screens run at refresh rates that do not divide into each other, a full-screen game can stutter. Turning the second one off while you play removes that. Windows key + P puts it back.'
$dvB4 = New-Object Windows.Forms.Button; $dvB4.Text='Check my screens'; $dvB4.Location='10,142'; $dvB4.Size='210,34'
$dvB5 = New-Object Windows.Forms.Button; $dvB5.Text='Main screen only'; $dvB5.Location='226,142'; $dvB5.Size='216,34'
$dvB6 = New-Object Windows.Forms.Button; $dvB6.Text='Restore all screens'; $dvB6.Location='448,142'; $dvB6.Size='212,34'
$dvH3 = New-Object Windows.Forms.Label; $dvH3.Location='10,186'; $dvH3.Size='650,34'
$dvH3.Text='3. CPU core groups: some CPUs are built from two separate groups of cores. Keeping a game on one group can make frame times steadier. This only works out the numbers for you - you set it in Task Manager.'
$dvB7 = New-Object Windows.Forms.Button; $dvB7.Text='Show core pinning guide'; $dvB7.Location='10,224'; $dvB7.Size='210,34'
$dvOut = New-Object Windows.Forms.TextBox; $dvOut.Multiline=$true; $dvOut.ReadOnly=$true; $dvOut.ScrollBars='Vertical'; $dvOut.Location='10,268'; $dvOut.Size='650,236'
$dvOut.Font = New-Object Drawing.Font('Consolas',9)
$dvB1.Add_Click({ try{ $dvOut.Text = Invoke-Busy 'Looking for ghost devices...' { Get-GhostReport } }catch{ $dvOut.Text='Could not scan: '+$_.Exception.Message } })
$dvB2.Add_Click({
  try{
    $n=@(Get-GhostList $true).Count
    if(-not $n){ $dvOut.Text='No input ghosts found. Click Scan to see what is there.'; return }
    $ans=[Windows.Forms.MessageBox]::Show("Remove $n leftover input-device registrations?`n`nThese are mice, keyboards, gamepads and other input devices that are not plugged in. Anything real registers itself again when you plug it back in.`n`nNothing else is touched.",'Remove input ghosts','YesNo','Question')
    if($ans -ne 'Yes'){ $dvOut.Text='Cancelled. Nothing was removed.'; return }
    $dvOut.Text = Invoke-Busy 'Removing input ghosts...' { Remove-Ghosts $true }
  }catch{ $dvOut.Text='Could not remove them: '+$_.Exception.Message }
})
$dvB3.Add_Click({
  try{
    $n=@(Get-GhostList $false).Count
    if(-not $n){ $dvOut.Text='No removable ghosts found. Click Scan to see what is there.'; return }
    $ans=[Windows.Forms.MessageBox]::Show("Remove $n leftover device registrations?`n`nThis covers every type except storage and system buses, which are never touched. Anything real registers itself again when you plug it back in.`n`nIf a device had its own settings (a saved network adapter, for example), it starts fresh next time. Continue?",'Remove all ghosts','YesNo','Warning')
    if($ans -ne 'Yes'){ $dvOut.Text='Cancelled. Nothing was removed.'; return }
    $dvOut.Text = Invoke-Busy 'Removing ghost devices...' { Remove-Ghosts $false }
  }catch{ $dvOut.Text='Could not remove them: '+$_.Exception.Message }
})
$dvB4.Add_Click({ try{ $dvOut.Text = Get-MonitorReport }catch{ $dvOut.Text='Could not read the screens: '+$_.Exception.Message } })
$dvB5.Add_Click({
  try{
    if(@([Windows.Forms.Screen]::AllScreens).Count -lt 2){ $dvOut.Text='You only have one screen connected. Nothing to switch off.'; return }
    $ans=[Windows.Forms.MessageBox]::Show("Switch to the main screen only?`n`nYour other screen goes blank until you switch back. Anything open on it moves to the main screen.`n`nPress Windows key + P and choose Extend to put it back at any time, even if this app is closed.",'Main screen only','YesNo','Question')
    if($ans -ne 'Yes'){ $dvOut.Text='Cancelled. Nothing was changed.'; return }
    Start-Process -FilePath 'DisplaySwitch.exe' -ArgumentList '/internal' -WindowStyle Hidden
    Write-Log 'Switched to main screen only'
    $dvOut.Text = 'Switched to the main screen only. Click "Restore all screens" when you are done playing, or press Windows key + P and choose Extend.'
  }catch{ $dvOut.Text='Could not switch: '+$_.Exception.Message }
})
$dvB6.Add_Click({
  try{
    Start-Process -FilePath 'DisplaySwitch.exe' -ArgumentList '/extend' -WindowStyle Hidden
    Write-Log 'Restored all screens'
    $dvOut.Text = 'All screens restored. If one is still blank, press Windows key + P and choose Extend.'
  }catch{ $dvOut.Text='Could not restore: '+$_.Exception.Message }
})
$dvB7.Add_Click({ try{ $dvOut.Text = Get-CcdGuide }catch{ $dvOut.Text='Could not read the CPU: '+$_.Exception.Message } })
# ----- Stretched desktop (for Windowed Fullscreen games) -----
# Borderless games always render at the DESKTOP resolution, so the only way to stretch them is to
# stretch the desktop. ChangeDisplaySettingsEx does that; unlike the Settings app it does NOT
# revert on its own, so the Keep-it prompt below does that job and puts the old mode back if the
# screen is unreadable and nobody answers.
if(-not ('PCT.Disp' -as [type])){
  try{
    Add-Type -Namespace PCT -Name Disp -MemberDefinition @'
[StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
public struct DEVMODE {
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
  public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
  public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
  public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
  public short dmLogPixels;
  public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
  public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2;
  public int dmPanningWidth, dmPanningHeight; }
[DllImport("user32.dll", CharSet=CharSet.Unicode)]
public static extern bool EnumDisplaySettingsW(string dev, int mode, ref DEVMODE dm);
[DllImport("user32.dll", CharSet=CharSet.Unicode)]
public static extern int ChangeDisplaySettingsExW(string dev, ref DEVMODE dm, IntPtr hwnd, int flags, IntPtr param);
'@
  }catch{}
}

function Get-PrimaryName{ return [Windows.Forms.Screen]::PrimaryScreen.DeviceName }

function Get-PrimaryMode{
  $dm=New-Object PCT.Disp+DEVMODE
  $dm.dmSize=[int16][Runtime.InteropServices.Marshal]::SizeOf([type]([PCT.Disp+DEVMODE]))
  # -1 = ENUM_CURRENT_SETTINGS
  if([PCT.Disp]::EnumDisplaySettingsW((Get-PrimaryName),-1,[ref]$dm)){ return @($dm.dmPelsWidth,$dm.dmPelsHeight,$dm.dmDisplayFrequency) }
  return $null
}

function Set-PrimaryMode($w,$h){
  $dm=New-Object PCT.Disp+DEVMODE
  $dm.dmSize=[int16][Runtime.InteropServices.Marshal]::SizeOf([type]([PCT.Disp+DEVMODE]))
  if(-not [PCT.Disp]::EnumDisplaySettingsW((Get-PrimaryName),-1,[ref]$dm)){ return 'Could not read the current display mode.' }
  $dm.dmPelsWidth=[int]$w; $dm.dmPelsHeight=[int]$h
  $dm.dmFields = 0x80000 -bor 0x100000      # DM_PELSWIDTH | DM_PELSHEIGHT
  $test=[PCT.Disp]::ChangeDisplaySettingsExW((Get-PrimaryName),[ref]$dm,[IntPtr]::Zero,0x02,[IntPtr]::Zero)  # CDS_TEST
  if($test -ne 0){ return "Your display refused ${w}x${h} (code $test). Nothing was changed." }
  $r=[PCT.Disp]::ChangeDisplaySettingsExW((Get-PrimaryName),[ref]$dm,[IntPtr]::Zero,0x01,[IntPtr]::Zero)     # CDS_UPDATEREGISTRY
  if($r -ne 0){ return "The change failed (code $r). Nothing was altered." }
  return $null
}

# A Yes/No box that answers itself with No after a countdown, so an unreadable screen recovers
# without the user having to click anything they cannot see.
function Confirm-DisplayKeep($secs){
  $d=New-Object Windows.Forms.Form
  $d.Text='Keep this screen size?'; $d.FormBorderStyle='FixedDialog'; $d.StartPosition='CenterScreen'
  $d.MinimizeBox=$false; $d.MaximizeBox=$false; $d.TopMost=$true
  $d.ClientSize=New-Object Drawing.Size(420,130)
  $l=New-Object Windows.Forms.Label; $l.Location='16,16'; $l.Size='390,56'; $d.Controls.Add($l)
  $yes=New-Object Windows.Forms.Button; $yes.Text='Keep it'; $yes.Location='196,84'; $yes.Size='100,30'; $yes.DialogResult='Yes'
  $no=New-Object Windows.Forms.Button; $no.Text='Put it back'; $no.Location='302,84'; $no.Size='104,30'; $no.DialogResult='No'
  $d.Controls.Add($yes); $d.Controls.Add($no); $d.AcceptButton=$yes; $d.CancelButton=$no
  $left=$secs
  $l.Text = "If you can read this, click Keep it.`r`n`r`nOtherwise the old screen size comes back in $left seconds."
  $tmr=New-Object Windows.Forms.Timer; $tmr.Interval=1000
  $tmr.Add_Tick({
    $script:dkLeft--
    if($script:dkLeft -le 0){ $script:dkForm.DialogResult='No'; $script:dkForm.Close() }
    else { $script:dkLabel.Text = "If you can read this, click Keep it.`r`n`r`nOtherwise the old screen size comes back in $($script:dkLeft) seconds." }
  })
  $script:dkLeft=$left; $script:dkForm=$d; $script:dkLabel=$l
  $tmr.Start()
  $res=$d.ShowDialog()
  $tmr.Stop(); $tmr.Dispose(); $d.Dispose()
  return ($res -eq 'Yes')
}

function Invoke-DesktopStretch($w,$h){
  $old=Get-PrimaryMode
  if(-not $old){ return 'Could not read your current screen size, so nothing was changed.' }
  if($old[0] -eq $w -and $old[1] -eq $h){ return "Your screen is already ${w}x${h}." }
  $err=Set-PrimaryMode $w $h
  if($err){ return $err }
  if(Confirm-DisplayKeep 15){
    Write-Log ("Desktop stretched: $($old[0])x$($old[1]) -> ${w}x${h}")
    return "Desktop is now ${w}x${h}. Borderless games will fill it. Use Restore when you finish playing. If you see bars rather than a stretch, set GPU scaling to Full-screen in the NVIDIA app."
  }
  [void](Set-PrimaryMode $old[0] $old[1])
  return "Put back to $($old[0])x$($old[1])."
}

$dsH = New-Object Windows.Forms.Label; $dsH.Location='10,512'; $dsH.Size='650,20'
$dsH.Text='4. Stretched desktop (only needed for Windowed Fullscreen games)'
$dsL = New-Object Windows.Forms.Label; $dsL.Text='Stretch to:'; $dsL.Location='10,540'; $dsL.Size='72,22'
$dsC = New-Object Windows.Forms.ComboBox; $dsC.DropDownStyle='DropDownList'; $dsC.Location='84,536'; $dsC.Size='210,26'
$dsB1 = New-Object Windows.Forms.Button; $dsB1.Text='Stretch desktop'; $dsB1.Location='302,535'; $dsB1.Size='140,28'
$dsB2 = New-Object Windows.Forms.Button; $dsB2.Text='Restore'; $dsB2.Location='448,535'; $dsB2.Size='110,28'
$dsN = New-Object Windows.Forms.Label; $dsN.Location='10,566'; $dsN.Size='650,26'
$dsN.Text='A borderless game always uses the desktop size, so this stretches everything on the main screen while it is set. Restore puts it back.'

function Fill-StretchBox{
  $dsC.Items.Clear()
  $seen=@{}
  try{
    foreach($r in (Get-CimInstance CIM_VideoControllerResolution -ErrorAction Stop)){
      $w=[int]$r.HorizontalResolution; $h=[int]$r.VerticalResolution
      if($w -gt 0 -and $h -ge 720 -and ($w/[double]$h) -lt 1.7){ $seen["${w}x${h}"]=@($w,$h) }
    }
  }catch{}
  foreach($k in ($seen.Keys | Sort-Object { $seen[$_][1] } -Descending)){
    $w=$seen[$k][0]; $h=$seen[$k][1]
    [void]$dsC.Items.Add(("{0}x{1}   (keeps {2}% of the width)" -f $w,$h,[math]::Round(($w/[double]$h)/(16/9)*100,0)))
  }
  if($dsC.Items.Count){ $dsC.SelectedIndex=0 }
}

$dsB1.Add_Click({
  try{
    if(-not $dsC.SelectedItem){ $dvOut.Text='Pick a size first.'; return }
    $m=[regex]::Match([string]$dsC.SelectedItem,'^(\d+)x(\d+)')
    if(-not $m.Success){ $dvOut.Text='Could not read that size.'; return }
    $w=[int]$m.Groups[1].Value; $h=[int]$m.Groups[2].Value
    $cur=Get-PrimaryMode
    $ans=[Windows.Forms.MessageBox]::Show("Change your MAIN SCREEN from $($cur[0])x$($cur[1]) to ${w}x${h}?`n`nEverything on that screen stretches, not just the game. You get 15 seconds to confirm, and it puts itself back if you cannot read the prompt.",'Stretch desktop','YesNo','Warning')
    if($ans -ne 'Yes'){ $dvOut.Text='Cancelled. Nothing was changed.'; return }
    $dvOut.Text = Invoke-DesktopStretch $w $h
  }catch{ $dvOut.Text='Could not change the screen: '+$_.Exception.Message }
})

$dsB2.Add_Click({
  try{
    $cur=Get-PrimaryMode
    $native=[Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w=1920; $h=1080
    foreach($r in (Get-CimInstance CIM_VideoControllerResolution -ErrorAction SilentlyContinue)){
      if(($r.HorizontalResolution/[double]$r.VerticalResolution) -gt 1.7 -and $r.HorizontalResolution -gt $w){ $w=[int]$r.HorizontalResolution; $h=[int]$r.VerticalResolution }
    }
    if($cur -and $cur[0] -eq $w -and $cur[1] -eq $h){ $dvOut.Text="Your screen is already $w x $h."; return }
    $err=Set-PrimaryMode $w $h
    if($err){ $dvOut.Text=$err; return }
    Write-Log ("Desktop restored to ${w}x${h}")
    $dvOut.Text="Desktop restored to ${w}x${h}."
  }catch{ $dvOut.Text='Could not restore it: '+$_.Exception.Message }
})

$t14.Controls.AddRange(@($dvH1,$dvB1,$dvB2,$dvB3,$dvH2,$dvB4,$dvB5,$dvB6,$dvH3,$dvB7,$dvOut,$dsH,$dsL,$dsC,$dsB1,$dsB2,$dsN))

# ----- One-click Fortnite optimizer (sits on the Game Boost page) -----
# This adds no new kind of change. It runs the same tweaks, the same graphics writer and
# the same overlay list the other pages use, so Undo all changes still covers everything.
# It never touches security software, drivers, or any file inside the Fortnite install.

# $null when the screens are fine, otherwise the clashing refresh rates.
function Get-ScreenMismatch{
  try{
    if(-not ('PcTwkDisp' -as [type])){ [void](Get-MonitorReport) }   # that call defines the type
    if(-not ('PcTwkDisp' -as [type])){ return $null }
    $r=@()
    foreach($s in [Windows.Forms.Screen]::AllScreens){ $h=[PcTwkDisp]::Hz($s.DeviceName); if($h -gt 0){ $r += [int]$h } }
    $r=@($r | Sort-Object -Unique)
    if($r.Count -lt 2){ return $null }
    $hi=($r | Measure-Object -Maximum).Maximum; $lo=($r | Measure-Object -Minimum).Minimum
    if($lo -le 0 -or ($hi % $lo) -eq 0){ return $null }
    return [pscustomobject]@{ Rates=$r; Hi=$hi; Lo=$lo }
  }catch{ return $null }
}

# Tweaks this optimizer will never apply, whatever is ticked. Anything that lowers the
# security of the machine is the user's own decision on the Tweaks page, not a one-click job.
$FNOPTNEVER = '(?i)(memory integrity|\bVBS\b|defender|antivirus|firewall|smartscreen|UAC|user account control)'
# Tweaks that are actively wrong for Fortnite. Disabling fullscreen optimizations is the
# clear case: Fortnite is a DirectX 12 game and its own warning says this can make DX12
# stutter worse, so a button named "optimize for Fortnite" must never switch it on.
$FNOPTBAD = '(?i)(fullscreen optimizations)'

function Get-FnOptPlan($cautious){
  $p = [ordered]@{ Tweaks=@(); Cautious=@(); Already=@(); Skipped=@(); Never=@(); Bad=@(); Potato=$null; PotatoWhy=''; PotatoDrift=0; Overlays=@(); Screens=$null }
  foreach($k in $script:gbIdx){
    $tw=$T[$k]
    if($tw.n -match $FNOPTNEVER){ $p.Never += $tw; continue }
    if($tw.n -match $FNOPTBAD){ $p.Bad += $tw; continue }
    if($script:ap[$k] -eq $true){ $p.Already += $tw; continue }
    if($tw.w -or $tw.off){
      # Carries a warning: only included when you tick the box, and the warning is shown first.
      if($cautious){ $p.Tweaks += [pscustomobject]@{ K=$k; T=$tw }; $p.Cautious += $tw }
      else { $p.Skipped += $tw }
      continue
    }
    $p.Tweaks += [pscustomobject]@{ K=$k; T=$tw }
  }
  $g = Get-FnGame
  if(-not $g){ $p.PotatoWhy='Fortnite settings file not found, so graphics are left alone.' }
  elseif(@(Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue).Count){
    $p.PotatoWhy='Fortnite is running. Close it and run this again to include graphics.'
  } else {
    $p.Potato=$g
    $d=@(Get-FnDrift 4); $p.PotatoDrift=$d.Count
    $p.PotatoWhy = if($d.Count){ "$($d.Count) setting(s) sit above the lowest level." } else { 'Already at the lowest level, nothing to change.' }
  }
  try{ $p.Overlays = @(Get-OverlayTargets) }catch{ $p.Overlays = @() }
  $p.Screens = Get-ScreenMismatch
  return $p
}

function Get-FnOptText($p,$doScreen){
  $L=@()
  $L += 'OPTIMIZE FOR FORTNITE - exactly what this will do'
  $L += '=================================================='
  $L += ''
  $L += '1. WINDOWS TWEAKS'
  if($p.Tweaks.Count){
    $L += "   Apply $($p.Tweaks.Count) game tweak(s) that are not on yet:"
    foreach($x in $p.Tweaks){ $L += '     - ' + (Get-Short $x.T) + '  ' + (Get-Tag $x.T) }
  } else { $L += '   Nothing to do. Every game tweak this would apply is already on.' }
  if($p.Already.Count){ $L += "   Already on, left alone: $($p.Already.Count)" }
  if($p.Cautious.Count){
    $L += ''
    $L += "   READ THIS - $($p.Cautious.Count) of the above carry a warning because you ticked"
    $L += '   "Include cautious tweaks". Each warning:'
    foreach($tw in $p.Cautious){
      $L += '     * ' + (Get-Short $tw)
      $wtxt = if($tw.w){ $tw.w } else { 'Off by default: little proven benefit, or it changes how Windows behaves.' }
      foreach($chunk in @($wtxt -split '(?<=\.)\s+')){ if($chunk.Trim()){ $L += '         ' + $chunk.Trim() } }
    }
  }
  if($p.Skipped.Count){
    $L += ''
    $L += "   NOT touched ($($p.Skipped.Count)) - these carry a warning. Tick"
    $L += '   "Include cautious tweaks" to add them, or apply them one at a time below:'
    foreach($tw in $p.Skipped){ $L += '     - ' + (Get-Short $tw) }
  }
  if($p.Bad.Count){
    $L += ''
    $L += "   LEFT OFF ON PURPOSE ($($p.Bad.Count)) - wrong for this game. Fortnite runs on"
    $L += '   DirectX 12, and this can make DirectX 12 games stutter worse:'
    foreach($tw in $p.Bad){ $L += '     - ' + (Get-Short $tw) }
  }
  if($p.Never.Count){
    $L += ''
    $L += "   NEVER touched by this button ($($p.Never.Count)) - they lower the security of your PC,"
    $L += '   so they stay a deliberate choice on the Tweaks page:'
    foreach($tw in $p.Never){ $L += '     - ' + (Get-Short $tw) }
  }
  $L += ''
  $L += '2. FORTNITE GRAPHICS'
  if($p.Potato){
    if($p.PotatoDrift){ $L += "   Set every graphics setting to the lowest level. $($p.PotatoWhy)" }
    else { $L += '   ' + $p.PotatoWhy }
    $L += '   Only GameUserSettings.ini is touched - the file Fortnite writes itself.'
    $L += '   No game file is modified, so there is nothing here anti-cheat objects to.'
  } else { $L += '   ' + $p.PotatoWhy }
  $L += ''
  $L += '3. BACKGROUND APPS'
  if($p.Overlays.Count){
    $n=($p.Overlays | Measure-Object Count -Sum).Sum; $h=($p.Overlays | Measure-Object Handles -Sum).Sum
    $L += "   Close $n overlay / RGB / monitoring process(es), about $h handles:"
    foreach($o in $p.Overlays){ $L += ('     - {0}{1}' -f $o.Name,$(if($o.Count -gt 1){" x$($o.Count)"}else{''})) }
    $L += '   Not closed: Windows Defender and any security software, your graphics'
    $L += '   drivers, and the Epic Games Launcher. Unsaved work in these is lost.'
  } else { $L += '   Nothing running that needs closing.' }
  $L += ''
  $L += '4. SCREENS'
  if($p.Screens){
    $L += "   Your screens run at $($p.Screens.Rates -join ' Hz and ') Hz, which do not divide evenly."
    if($doScreen){ $L += '   Switch to the main screen only. Use "Restore all screens" or Windows key + P after.' }
    else { $L += '   Left alone. Tick the box to include this.' }
  } else { $L += '   Nothing to change.' }
  $L += ''
  $L += 'UNDO'
  $L += '   Tweaks and graphics: "Undo all changes" on the Tweaks page.'
  $L += '   Closed apps: reopen them, or restart the PC.'
  $L += '   Screens: "Restore all screens" on the Devices page, or Windows key + P.'
  $L += ''
  $L += 'This does not fix stutter caused by the game itself.'
  return ($L -join "`r`n")
}

function Invoke-FnOptimize($doScreen,$cautious){
  $plan = Get-FnOptPlan $cautious
  $L=@(); $L += 'OPTIMIZE FOR FORTNITE - what happened'; $L += '====================================='; $L += ''
  # --- 1. tweaks, through the normal apply path so undo keeps working ---
  $L += '1. WINDOWS TWEAKS'
  if($plan.Tweaks.Count){
    $saveCk=@($script:ck); $saveOnly=$script:only
    try{
      for($k=0;$k -lt $T.Count;$k++){ $script:ck[$k]=$false }
      foreach($x in $plan.Tweaks){ $script:ck[$x.K]=$true }
      $script:only=@($plan.Tweaks | ForEach-Object{ $_.K })
      $res = Do-Apply
      foreach($ln in @("$res" -split "`r?`n")){ if($ln.Trim()){ $L += '   ' + $ln.Trim() } }
    } catch { $L += '   Could not finish the tweaks: ' + $_.Exception.Message }
    finally {
      for($k=0;$k -lt $T.Count -and $k -lt $saveCk.Count;$k++){ $script:ck[$k]=$saveCk[$k] }
      $script:only=$saveOnly
    }
  } else { $L += '   Nothing to do; they were already on.' }
  # --- 2. graphics ---
  $L += ''; $L += '2. FORTNITE GRAPHICS'
  if($plan.Potato){
    try{
      if($plan.PotatoDrift){ Set-Potato $plan.Potato 4; Write-Log 'Fortnite optimizer: graphics set to lowest'; $L += "   Set to the lowest level ($($plan.PotatoDrift) setting(s) changed)." }
      else { $L += '   Already at the lowest level; left as it was.' }
    }catch{ $L += '   Could not write the settings: ' + $_.Exception.Message }
  } else { $L += '   ' + $plan.PotatoWhy }
  # --- 3. overlays ---
  $L += ''; $L += '3. BACKGROUND APPS'
  if($plan.Overlays.Count){
    $n=0
    foreach($o in $plan.Overlays){
      if(-not (Test-Killable $o.Name)){ continue }
      Stop-Process -Name $o.Name -Force -ErrorAction SilentlyContinue; $n++
    }
    Write-Log "Fortnite optimizer: closed $n overlay app(s)"
    $L += "   Closed $n app(s)."
  } else { $L += '   Nothing needed closing.' }
  # --- 4. screens ---
  $L += ''; $L += '4. SCREENS'
  if($plan.Screens -and $doScreen){
    try{
      Start-Process -FilePath 'DisplaySwitch.exe' -ArgumentList '/internal' -WindowStyle Hidden
      Write-Log 'Fortnite optimizer: switched to main screen only'
      $L += '   Switched to the main screen only. Use "Restore all screens" on the Devices page when you finish.'
    }catch{ $L += '   Could not switch the screens: ' + $_.Exception.Message }
  } elseif($plan.Screens){ $L += '   Left alone (the box was not ticked).' }
  else { $L += '   Nothing to change.' }
  $L += ''; $L += 'Done. Start Fortnite.'
  return ($L -join "`r`n")
}

$foH = New-Object Windows.Forms.Label; $foH.Location='10,10'; $foH.Size='650,30'
$foH.Text='One click: applies the game tweaks that are not on yet, drops Fortnite graphics to the lowest level, and closes overlays. Preview first - it lists every single change before anything happens.'
$foB = New-Object Windows.Forms.Button; $foB.Text='OPTIMIZE FOR FORTNITE'; $foB.Location='10,44'; $foB.Size='300,34'
$foB.Font = New-Object Drawing.Font('Segoe UI',9.75,[Drawing.FontStyle]::Bold)
$foP = New-Object Windows.Forms.Button; $foP.Text='Preview what it will do'; $foP.Location='316,44'; $foP.Size='200,34'
$foS = New-Object Windows.Forms.CheckBox; $foS.Text='Also switch to one screen'; $foS.Location='10,84'; $foS.Size='190,22'
$foC = New-Object Windows.Forms.CheckBox; $foC.Text='Include cautious tweaks (the preview shows every warning first)'; $foC.Location='206,84'; $foC.Size='454,22'
$foP.Add_Click({
  try{ Show-Preview (Get-FnOptText (Get-FnOptPlan ([bool]$foC.Checked)) ([bool]$foS.Checked)) }
  catch{ $gbs.Text='Could not build the preview: '+$_.Exception.Message }
})
$foB.Add_Click({
  try{
    $caut=[bool]$foC.Checked; $scr=[bool]$foS.Checked
    $plan = Get-FnOptPlan $caut
    if(-not $plan.Tweaks.Count -and -not $plan.Overlays.Count -and $plan.PotatoDrift -eq 0 -and -not ($plan.Screens -and $scr)){
      $gbs.Text='Nothing to do - everything this button changes is already set that way. Click Preview to see the detail.'
      return
    }
    $txt = Get-FnOptText $plan $scr
    $icon = if($caut){ 'Warning' } else { 'Question' }
    $ans=[Windows.Forms.MessageBox]::Show(($txt + "`r`n`r`nGo ahead?"),'Optimize for Fortnite','YesNo',$icon)
    if($ans -ne 'Yes'){ $gbs.Text='Cancelled. Nothing was changed.'; return }
    $out = Invoke-Busy 'Optimizing for Fortnite...' { Invoke-FnOptimize $scr $caut }
    Rebuild-Boost
    Show-Preview $out
    $gbs.Text='Done. The full list is in the window that just opened. Undo all changes on the Tweaks page reverses the tweaks and the graphics.'
  }catch{ $gbs.Text='Could not finish: '+$_.Exception.Message }
})
$t9.Controls.AddRange(@($foH,$foB,$foP,$foS,$foC))

# ---------- Controller page ----------
# Everything here reads the pad through XInput, the same way a game does, so what it shows is what
# a game sees - not what the controller's own software claims. dwPacketNumber ticks up once per
# state change, so (packets / seconds) between two samples IS the real report rate; no tight
# polling loop is needed, which is why this page costs almost nothing to leave open.
if(-not ('PCT.XInput' -as [type])){
  try{
    Add-Type -Namespace PCT -Name XInput -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct GAMEPAD {
  public ushort wButtons; public byte bLeftTrigger, bRightTrigger;
  public short sThumbLX, sThumbLY, sThumbRX, sThumbRY; }
[StructLayout(LayoutKind.Sequential)] public struct STATE { public uint dwPacketNumber; public GAMEPAD Gamepad; }
[DllImport("xinput1_4.dll")] public static extern uint XInputGetState(uint i, out STATE s);
'@
  }catch{}
}

$script:ctStats=$null
function Reset-CtStats{
  $script:ctStats=@{ LMin=0.0; LMax=0.0; RMin=0.0; RMax=0.0; LTVals=@{}; RTVals=@{}
                     Btns=0; RateNow=0; RateMax=0; LastPk=$null; LastT=$null; Slot=-1; Secs=0.0 }
}
Reset-CtStats

function Get-CtButtons($b){
  $names=[ordered]@{ 1='D-pad up'; 2='D-pad down'; 4='D-pad left'; 8='D-pad right'; 16='Start'; 32='Back'
                     64='L-stick click'; 128='R-stick click'; 256='LB'; 512='RB'; 4096='A'; 8192='B'; 16384='X'; 32768='Y' }
  $m=@(); foreach($k in $names.Keys){ if(($b -band $k) -ne 0){ $m+=$names[$k] } }
  if($m.Count){ return ($m -join ', ') }
  return 'none'
}

function Get-CtTriggerVerdict($vals){
  if($vals.Count -eq 0){ return 'not pulled yet' }
  $mid=@($vals.Keys | Where-Object { $_ -gt 0 -and $_ -lt 255 }).Count
  if($mid -eq 0){ return 'DIGITAL - only ever 0 or 255, no travel in between' }
  return "analog - $($vals.Count) different values seen"
}

function Get-CtReport{
  $s=$script:ctStats
  $o=@()
  $o += 'MK Tweaks controller check'
  $o += ('taken ' + (Get-Date).ToString('yyyy-MM-dd HH:mm'))
  $o += ''
  if($s.Slot -lt 0){ $o += 'No controller was detected.'; return ($o -join "`r`n") }
  $o += ("XInput slot            : {0}" -f $s.Slot)
  $o += ("report rate            : {0} Hz now, {1} Hz peak   (a stock Xbox pad is 125 Hz)" -f $s.RateNow,$s.RateMax)
  $o += ''
  foreach($side in @(@('left',$s.LMin,$s.LMax),@('right',$s.RMin,$s.RMax))){
    $nm=$side[0]; $mn=$side[1]; $mx=$side[2]
    if($mx -le 0){ $o += ("{0,-6} stick          : not moved yet" -f $nm); continue }
    $o += ("{0,-6} stick          : smallest movement {1} of 32767 ({2:N2}% of travel)" -f $nm,[int]$mn,($mn/32767*100))
    $o += ("{0,-6}                : furthest reached  {1} of 32767 ({2:N0}%)" -f '',[int]$mx,($mx/32767*100))
  }
  $o += ''
  $o += ("left trigger           : {0}" -f (Get-CtTriggerVerdict $s.LTVals))
  $o += ("right trigger          : {0}" -f (Get-CtTriggerVerdict $s.RTVals))
  $o += ''
  $o += ("buttons seen pressed   : {0}" -f (Get-CtButtons $s.Btns))
  return ($o -join "`r`n")
}

$ctH1 = New-Object Windows.Forms.Label; $ctH1.Location='10,8'; $ctH1.Size='650,48'
$ctH1.Text='Live view of your controller, read the same way a game reads it. Move both sticks through their full range, pull both triggers, and press the buttons you care about - the numbers underneath fill in as you go.'

$ctLive = New-Object Windows.Forms.TextBox; $ctLive.Multiline=$true; $ctLive.ReadOnly=$true
$ctLive.Location='10,60'; $ctLive.Size='650,110'; $ctLive.Font=New-Object Drawing.Font('Consolas',10)

$ctH2 = New-Object Windows.Forms.Label; $ctH2.Location='10,178'; $ctH2.Size='650,20'
$ctH2.Text='Collected since you last reset:'

$ctStatsBox = New-Object Windows.Forms.TextBox; $ctStatsBox.Multiline=$true; $ctStatsBox.ReadOnly=$true
$ctStatsBox.Location='10,200'; $ctStatsBox.Size='650,128'; $ctStatsBox.Font=New-Object Drawing.Font('Consolas',9)

$ctB1 = New-Object Windows.Forms.Button; $ctB1.Text='Reset the numbers'; $ctB1.Location='10,336'; $ctB1.Size='180,34'
$ctB2 = New-Object Windows.Forms.Button; $ctB2.Text='Copy a report'; $ctB2.Location='196,336'; $ctB2.Size='180,34'
$ctB3 = New-Object Windows.Forms.Button; $ctB3.Text='What do these mean?'; $ctB3.Location='382,336'; $ctB3.Size='200,34'

# ---------- Controller latency checklist (read-only) ----------
function Get-ControllerLatencyReport{
  $L=@('CONTROLLER LATENCY CHECKLIST (read-only: nothing is changed)',''); $anyBt=$false; $n=0
  try{
    $devs=@(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object{ $_.FriendlyName -match 'controller|gamepad|xbox|dualsense|dualshock|gamesir|game pad' -and $_.FriendlyName -notmatch 'Emulation|Virtual|HID-compliant|USB Root|Host Controller|Storage|Bluetooth Radio|Enumerator|Audio|Memory|Management|Ethernet|SATA|NVMe|Serial|Network|Display' -and $_.InstanceId -match '^(USB|HID|BTH|XUSB|ROOT\\)' })
    foreach($d in $devs){
      $n++; $how='unknown'
      if($d.InstanceId -match '^BTH' -or $d.InstanceId -match '00001124-0000-1000-8000-00805F9B34FB'){ $how='BLUETOOTH'; $anyBt=$true }
      elseif($d.InstanceId -match '^USB'){ $how='USB (cable or wireless dongle)' }
      elseif($d.InstanceId -match '^HID'){ $how='HID (check below)' }
      $L += ('  ' + $d.FriendlyName + '  [' + $d.Status + ']  connection: ' + $how)
    }
  }catch{}
  if($n -eq 0){ $L += '  No controller found right now. Plug it in (or switch it on), then run this again.' }
  $L += ''
  if($anyBt){ $L += 'NOTE: a Bluetooth controller is paired and present. If you play on it, Bluetooth adds roughly 8-30 ms and can drop packets. Use the USB cable (or the maker''s wireless dongle) for the lowest delay. Ignore this if you play on the wired one.'; $L += '' }
  try{ $sleepy=@(Get-UsbPowerItems | Where-Object{ $_.Enable }).Count; if($sleepy){ $L += ('USB power saving: ON for ' + $sleepy + ' USB/HID entries. A sleeping device can delay the first input. Fix: Speed up my PC > "INPUT: USB and HID devices never power down".') } else { $L += 'USB power saving: off for all USB/HID devices (good).' } }catch{ $L += 'USB power saving: could not read.' }
  try{ $q=(powercfg /query SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 2>$null) -join "`n"; if($q -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)'){ if([Convert]::ToInt32($Matches[1],16) -eq 0){ $L += 'USB selective suspend (plugged in): off (good).' } else { $L += 'USB selective suspend (plugged in): ON. Fix: Speed up my PC > "INPUT: USB devices never sleep".' } } }catch{}
  try{ $nx=(Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -ErrorAction Stop).UseNexusForGameBarEnabled; if($nx -eq 0){ $L += 'Xbox button opens Game Bar: off (good).' } else { $L += 'Xbox button opens Game Bar: ON. Fix: Speed up my PC > "INPUT: Xbox button no longer opens Game Bar".' } }catch{ $L += 'Xbox button opens Game Bar: not set (Windows default is on).' }
  try{ $pl=(powercfg /getactivescheme 2>$null) -join ' '; $L += ('Power plan: ' + ($pl -replace '^.*\((.*)\).*$','$1')) }catch{}
  try{ $fi=@((Get-FortInputReport) -split "`r?`n" | Where-Object{ $_ -match 'edit hold|Edit Hold' }); foreach($x in ($fi | Select-Object -First 6)){ $L += ('Fortnite: ' + $x.Trim()) } }catch{}
  $L += ''
  $L += 'What helps most, in order:'
  $L += '  1. Wired USB (or the maker''s own dongle), not Bluetooth.'
  $L += '  2. In Fortnite, Edit Hold Time to 0 (or as low as it goes) so edits start at once.'
  $L += '  3. Cap FPS a little under what you reach, so frames stay even (Gaming > Fortnite > Frame rate limits).'
  $L += '  4. Turn on NVIDIA Reflex in Fortnite (Low latency: On). It already shows as on in your settings.'
  $L += '  5. Use the controller''s own app only to check firmware and polling rate, then close it.'
  return ($L -join "`r`n")
}
$ctB4 = New-Object Windows.Forms.Button; $ctB4.Text='Fortnite input settings (read-only)'; $ctB4.Location='10,378'; $ctB4.Size='280,32'
$ctOut = New-Object Windows.Forms.TextBox; $ctOut.Multiline=$true; $ctOut.ReadOnly=$true; $ctOut.ScrollBars='Vertical'
$ctOut.Location='10,458'; $ctOut.Size='650,130'; $ctOut.Font=New-Object Drawing.Font('Consolas',9)

$ctB1.Add_Click({ Reset-CtStats; $ctOut.Text='Numbers cleared. Move the sticks and triggers again to refill them.' })
$ctB2.Add_Click({
  try{ $r=Get-CtReport; $ctOut.Text=$r; [Windows.Forms.Clipboard]::SetText($r) }
  catch{ $ctOut.Text='Could not build the report: '+$_.Exception.Message }
})
$ctB3.Add_Click({
  $e=@()
  $e += 'Report rate - how many times a second the controller tells Windows something changed. It reads 0 when'
  $e += 'you are not touching it, which is normal and is itself a good sign. A stock Xbox pad manages 125 Hz.'
  $e += ''
  $e += 'Smallest movement - the tiniest nudge the stick will report, out of 32767. A small number is good: it'
  $e += 'means the stick has no dead patch around the centre and can resolve fine aim. If this is in the'
  $e += 'thousands, the controller is throwing away small movements before Windows ever sees them.'
  $e += ''
  $e += 'Furthest reached - should get to 32767 on a full push. Short of that means you are losing range, and'
  $e += 'the stick needs calibrating. Rolling in circles can read past 32767 on the diagonals, which is fine.'
  $e += ''
  $e += 'Drift - leave the controller alone and watch the live numbers. They should sit at exactly 0. Anything'
  $e += 'else is drift, and it is what in-game deadzone settings exist to hide.'
  $e += ''
  $e += 'Triggers - DIGITAL means the trigger jumps straight from 0 to 255 with nothing in between, which is'
  $e += 'what a trigger stop or hair-trigger switch does. Fastest for shooting; no fine control for driving.'
  $e += ''
  $e += 'Buttons - press a direction on the D-pad and check only that one lights up. If a neighbour appears'
  $e += 'too, the pad is ghosting and will misfire in game.'
  $ctOut.Text = ($e -join "`r`n")
})

$ctT = New-Object Windows.Forms.Timer; $ctT.Interval=100
$ctT.Add_Tick({
  try{
    if(-not ('PCT.XInput' -as [type])){ $ctLive.Text='XInput is not available on this system.'; return }
    $st=New-Object PCT.XInput+STATE
    $slot=-1
    for($i=0;$i -lt 4;$i++){ if([PCT.XInput]::XInputGetState($i,[ref]$st) -eq 0){ $slot=$i; break } }
    $s=$script:ctStats
    if($slot -lt 0){
      $s.Slot=-1
      $ctLive.Text = "No controller detected." + "`r`n" + "Plug one in, or wake it with its home button - this page notices on its own."
      return
    }
    $g=$st.Gamepad; $s.Slot=$slot
    $now=[Diagnostics.Stopwatch]::GetTimestamp()
    if($null -eq $s.LastPk){ $s.LastPk=$st.dwPacketNumber; $s.LastT=$now }
    else{
      $dt=($now-$s.LastT)/[double][Diagnostics.Stopwatch]::Frequency
      if($dt -ge 0.25){
        $s.RateNow=[int][math]::Round(([double]($st.dwPacketNumber-$s.LastPk))/$dt,0)
        if($s.RateNow -gt $s.RateMax){ $s.RateMax=$s.RateNow }
        $s.LastPk=$st.dwPacketNumber; $s.LastT=$now; $s.Secs+=$dt
      }
    }
    $lm=[math]::Sqrt([double]$g.sThumbLX*[double]$g.sThumbLX+[double]$g.sThumbLY*[double]$g.sThumbLY)
    $rm=[math]::Sqrt([double]$g.sThumbRX*[double]$g.sThumbRX+[double]$g.sThumbRY*[double]$g.sThumbRY)
    if($lm -gt 0){ if($s.LMin -le 0 -or $lm -lt $s.LMin){ $s.LMin=$lm }; if($lm -gt $s.LMax){ $s.LMax=$lm } }
    if($rm -gt 0){ if($s.RMin -le 0 -or $rm -lt $s.RMin){ $s.RMin=$rm }; if($rm -gt $s.RMax){ $s.RMax=$rm } }
    if($g.bLeftTrigger -gt 0){ $s.LTVals[[int]$g.bLeftTrigger]=1 }
    if($g.bRightTrigger -gt 0){ $s.RTVals[[int]$g.bRightTrigger]=1 }
    $s.Btns = $s.Btns -bor [int]$g.wButtons

    $L=@()
    $L += ("slot {0}        report rate {1,5} Hz      peak {2,5} Hz" -f $slot,$s.RateNow,$s.RateMax)
    $L += ("left  stick   X {0,7}   Y {1,7}      pushed {2,6:N2}%" -f $g.sThumbLX,$g.sThumbLY,($lm/32767*100))
    $L += ("right stick   X {0,7}   Y {1,7}      pushed {2,6:N2}%" -f $g.sThumbRX,$g.sThumbRY,($rm/32767*100))
    $L += ("triggers      L {0,7}   R {1,7}      of 255" -f $g.bLeftTrigger,$g.bRightTrigger)
    $L += ("pressed now   {0}" -f (Get-CtButtons $g.wButtons))
    $ctLive.Text = ($L -join "`r`n")

    $S=@()
    if($s.LMax -gt 0){ $S += ("left  stick : smallest {0,6}  ({1,5:N2}% of travel)   furthest {2,6}  ({3,3:N0}%)" -f [int]$s.LMin,($s.LMin/32767*100),[int]$s.LMax,($s.LMax/32767*100)) }
    else{ $S += 'left  stick : not moved yet' }
    if($s.RMax -gt 0){ $S += ("right stick : smallest {0,6}  ({1,5:N2}% of travel)   furthest {2,6}  ({3,3:N0}%)" -f [int]$s.RMin,($s.RMin/32767*100),[int]$s.RMax,($s.RMax/32767*100)) }
    else{ $S += 'right stick : not moved yet' }
    $S += ("left  trigger: {0}" -f (Get-CtTriggerVerdict $s.LTVals))
    $S += ("right trigger: {0}" -f (Get-CtTriggerVerdict $s.RTVals))
    $S += ("buttons seen : {0}" -f (Get-CtButtons $s.Btns))
    $txt = ($S -join "`r`n"); if($ctStatsBox.Text -cne $txt){ $ctStatsBox.Text = $txt }
  }catch{}
})

$ctB5 = New-Object Windows.Forms.Button; $ctB5.Text='Controller delay checklist'; $ctB5.Location='302,378'; $ctB5.Size='280,32'
$ctB5.Add_Click({ try{ $ctOut.Text = Get-ControllerLatencyReport }catch{ $ctOut.Text='Could not build it: '+$_.Exception.Message } })
$ctB6 = New-Object Windows.Forms.Button; $ctB6.Text='Controller delay: apply the safe settings (one click)'; $ctB6.Location='10,418'; $ctB6.Size='572,32'
$ctB6.Add_Click({
  try{
    $want=@('INPUT: USB and HID devices never power down (per device)','INPUT: USB devices never sleep (controllers, mouse, keyboard)','Disable power throttling (keeps games at full speed)')
    $idx=@(); for($k=0;$k -lt $T.Count;$k++){ if($want -contains $T[$k].n){ $idx += $k } }
    if(-not $idx.Count){ $ctOut.Text='Could not find those settings in this version.'; return }
    $todo=@($idx | Where-Object{ $script:ap[$_] -ne $true })
    if(-not $todo.Count){ $ctOut.Text='All three controller delay settings are already on. Nothing to change.'; return }
    $list=($todo | ForEach-Object{ '- ' + $T[$_].n }) -join "`n"
    $ans=[Windows.Forms.MessageBox]::Show("Turn on these settings so your controller and its USB port never go to sleep?`n`n$list`n`nThey change Windows settings only. Your controller, buttons and binds are not touched. 'Undo all changes' reverses them. A restart finishes some of them.",'Controller delay','YesNo','Question')
    if($ans -ne 'Yes'){ $ctOut.Text='Cancelled. Nothing was changed.'; return }
    foreach($k in $todo){ $script:ck[$k]=$true }
    $script:only=@($todo)
    try{ $ctOut.Text = Do-Apply } finally { $script:only=$null }
  }catch{ $ctOut.Text='Could not apply: '+$_.Exception.Message }
})
$ctB4.Add_Click({ try{ $ctOut.Text = Get-FortInputReport }catch{ $ctOut.Text='Could not read it: '+$_.Exception.Message } })
$t15.Controls.AddRange(@($ctH1,$ctLive,$ctH2,$ctStatsBox,$ctB1,$ctB2,$ctB3,$ctB4,$ctB5,$ctB6,$ctOut))
# ---- the controller picture: your purple and gold art, lit up by what a game sees ----
$script:ctG = $null
$script:ctArtB64 = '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'
$script:ctArt = $null
try{
  $ms = New-Object IO.MemoryStream (,[Convert]::FromBase64String($script:ctArtB64))
  $script:ctArt = [Drawing.Image]::FromStream($ms)
}catch{}
$script:ctArtB64 = $null
$script:ctArtXbox=$script:ctArt; $script:ctArtPs=$null
try{ $ms5 = New-Object IO.MemoryStream (,[Convert]::FromBase64String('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')); $script:ctArtPs=[Drawing.Image]::FromStream($ms5) }catch{}
$script:ctLay=@{
  Xbox=@{ Hi=@(255,216,115); Cap=@(0x84,0x48,0xC8); Rim=@(0xB9,0x8C,0xF0); Top=@(0x7A,0x3E,0xBE)
          Dots=@(@(4096,542,299,50),@(8192,592,249,50),@(16384,491,249,50),@(32768,542,198,50),@(32,305,263,34),@(16,413,263,34))
          Bars=@(@(1,263,355,30,42),@(2,263,408,30,42),@(4,231,387,42,30),@(8,284,387,42,30),@(256,140,137,120,18),@(512,490,137,120,18))
          LT=@(160,12,72,100); RT=@(518,12,72,100); Sticks=@(@(185.5,280.5),@(473.5,393.5)) }
  PS5=@{  Hi=@(0,132,255); Cap=@(52,56,68); Rim=@(104,110,126); Top=@(30,32,40)
          Dots=@(@(4096,537,288,46),@(8192,583,242,46),@(16384,491,242,46),@(32768,537,196,46))
          Bars=@(@(1,176,220,28,40),@(2,176,270,28,40),@(4,145,251,40,28),@(8,195,251,40,28),@(256,135,125,120,22),@(512,495,125,120,22),@(32,262,188,14,34),@(16,474,188,14,34))
          LT=@(150,30,90,82); RT=@(510,30,90,82); Sticks=@(@(285,375),@(465,375)) }
}
$script:ctSkinFile=Join-Path $env:APPDATA 'MK-Tweaks-controller.txt'
$script:ctSkin='Xbox'
try{ if((Test-Path $script:ctSkinFile) -and ((Get-Content $script:ctSkinFile -TotalCount 1) -eq 'PS5')){ $script:ctSkin='PS5'; $script:ctArt=$script:ctArtPs } }catch{}
$ctPad = New-Object Windows.Forms.Panel; $ctPad.Location='85,60'; $ctPad.Size='500,420'
try{ [Windows.Forms.Panel].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic').SetValue($ctPad,$true,$null) }catch{}
$ctLive.Location='10,486'; $ctLive.Size='650,100'
$ctPad.Add_Paint({
  param($sd,$pe)
  try{
    $g=$pe.Graphics; $g.SmoothingMode='AntiAlias'; $g.InterpolationMode='HighQualityBicubic'; $g.TextRenderingHint='ClearTypeGridFit'
    $sc2=[math]::Min($sd.Width/750.0,$sd.Height/630.0)
    $g.TranslateTransform([float](($sd.Width-750*$sc2)/2),[float](($sd.Height-630*$sc2)/2)); $g.ScaleTransform([float]$sc2,[float]$sc2)
    if($script:ctArt){
      $cw=[int][math]::Ceiling(750*$sc2); $ch=[int][math]::Ceiling(630*$sc2)
      if($cw -gt 0 -and (-not $script:ctCache -or $script:ctCache.Width -ne $cw -or $script:ctCache.Height -ne $ch)){
        if($script:ctCache){ $script:ctCache.Dispose() }
        $script:ctCache = New-Object Drawing.Bitmap $cw,$ch,([Drawing.Imaging.PixelFormat]::Format32bppPArgb)
        $cg=[Drawing.Graphics]::FromImage($script:ctCache); $cg.InterpolationMode='HighQualityBicubic'; $cg.PixelOffsetMode='HighQuality'
        $cg.DrawImage($script:ctArt,0,0,$cw,$ch); $cg.Dispose()
      }
      $keep=$g.Transform; $g.ResetTransform()
      $g.DrawImageUnscaled($script:ctCache,[int](($sd.Width-750*$sc2)/2),[int](($sd.Height-630*$sc2)/2))
      $g.Transform=$keep
    }
    $gp=$script:ctG
    if($env:MK_FAKE_PAD){ $gp=[pscustomobject]@{ wButtons=(0xF000+0x0101+0x0040); bLeftTrigger=200; bRightTrigger=110; sThumbLX=-30000; sThumbLY=12000; sThumbRX=22000; sThumbRY=-26000 } }
    $on=($null -ne $gp)
    $btn = if($on){ [int]$gp.wButtons } else { 0 }
    $hl=$script:ctLay[$script:ctSkin].Hi; $cc=$script:ctLay[$script:ctSkin].Cap; $rc=$script:ctLay[$script:ctSkin].Rim; $tc=$script:ctLay[$script:ctSkin].Top
    $gold = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(208,$hl[0],$hl[1],$hl[2]))
    $rr = { param($x,$y,$w,$h,$r) $q=New-Object Drawing.Drawing2D.GraphicsPath; $d=$r*2; $q.AddArc($x,$y,$d,$d,180,90); $q.AddArc($x+$w-$d,$y,$d,$d,270,90); $q.AddArc($x+$w-$d,$y+$h-$d,$d,$d,0,90); $q.AddArc($x,$y+$h-$d,$d,$d,90,90); $q.CloseFigure(); return $q }
    # buttons: same spots the overlay uses
    $lay=$script:ctLay[$script:ctSkin]
    foreach($d in $lay.Dots){
      if(($btn -band $d[0]) -ne 0){ $g.FillEllipse($gold,$d[1],$d[2],$d[3],$d[3]) }
    }
    foreach($d in $lay.Bars){
      if(($btn -band $d[0]) -ne 0){ $g.FillPath($gold,(& $rr $d[1] $d[2] $d[3] $d[4] 9)) }
    }
    # triggers fade in with how far they are pulled
    $lt = if($on){ [int]$gp.bLeftTrigger } else { 0 }; $rt = if($on){ [int]$gp.bRightTrigger } else { 0 }
    if($lt -gt 0){ $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb([int](208*$lt/255),$hl[0],$hl[1],$hl[2]))),(& $rr $lay.LT[0] $lay.LT[1] $lay.LT[2] $lay.LT[3] 9)) }
    if($rt -gt 0){ $g.FillPath((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb([int](208*$rt/255),$hl[0],$hl[1],$hl[2]))),(& $rr $lay.RT[0] $lay.RT[1] $lay.RT[2] $lay.RT[3] 9)) }
    # sticks: the cap slides as far as the stick is pushed
    $lx= if($on){ $gp.sThumbLX/32768.0 } else { 0 }; $ly= if($on){ $gp.sThumbLY/32768.0 } else { 0 }
    $rx= if($on){ $gp.sThumbRX/32768.0 } else { 0 }; $ry= if($on){ $gp.sThumbRY/32768.0 } else { 0 }
    foreach($sk in @(@($lay.Sticks[0][0],$lay.Sticks[0][1],$lx,$ly,64),@($lay.Sticks[1][0],$lay.Sticks[1][1],$rx,$ry,128))){
      $cx=$sk[0]+24*$sk[2]; $cy=$sk[1]-24*$sk[3]; $press=(($btn -band $sk[4]) -ne 0)
      $capB = if($press){ $gold } else { New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255,$cc[0],$cc[1],$cc[2])) }
      $g.FillEllipse($capB,($cx-42),($cy-42),84,84)
      $g.DrawEllipse((New-Object Drawing.Pen ([Drawing.Color]::FromArgb(255,$rc[0],$rc[1],$rc[2])),5),($cx-40),($cy-40),80,80)
      $g.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255,$tc[0],$tc[1],$tc[2]))),($cx-24),($cy-24),48,48)
    }
    if(-not $on){
      $g.ResetTransform()
      $g.DrawString('No controller detected. Plug one in, or wake it with its home button.',(New-Object Drawing.Font('Segoe UI',9)),(New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200,206,222))),8,6)
    }
  }catch{ try{ if($env:MK_FAKE_PAD){ Add-Content (Join-Path $env:TEMP 'mk-pad-err.txt') ($_.Exception.Message + ' @' + $_.InvocationInfo.ScriptLineNumber) } }catch{} }
})
foreach($mv in @($ctH2,$ctStatsBox,$ctB1,$ctB2,$ctB3,$ctB4,$ctB5,$ctB6,$ctOut)){ $mv.Top += 416 }
$t15.Controls.AddRange(@($ctPad))
$ctPick = New-Object Windows.Forms.ComboBox; $ctPick.DropDownStyle='DropDownList'; $ctPick.Location='10,64'; $ctPick.Width=72
[void]$ctPick.Items.AddRange(@('Xbox','PS5')); $ctPick.SelectedItem=$script:ctSkin
$ctPick.Add_SelectedIndexChanged({
  try{
    $script:ctSkin="$($ctPick.SelectedItem)"
    $script:ctArt= if($script:ctSkin -eq 'PS5'){ $script:ctArtPs } else { $script:ctArtXbox }
    if($script:ctCache){ $script:ctCache.Dispose(); $script:ctCache=$null }
    $ctPad.Invalidate()
    Set-Content -Path $script:ctSkinFile -Value $script:ctSkin -Encoding ascii
  }catch{}
})
$t15.Controls.Add($ctPick); $ctPick.BringToFront()
$script:ctCache=$null; $script:ctSlot=-1; $script:ctKey=''; $script:ctWait=0
$ctFast = New-Object Windows.Forms.Timer; $ctFast.Interval=15
$ctFast.Add_Tick({
  try{
    if(-not ('PCT.XInput' -as [type])){ return }
    $st=New-Object PCT.XInput+STATE
    if($script:ctSlot -lt 0 -or [PCT.XInput]::XInputGetState($script:ctSlot,[ref]$st) -ne 0){
      $script:ctSlot=-1
      if($script:ctWait -gt 0){ $script:ctWait--; return }   # asking empty slots every frame is slow
      $script:ctWait=30
      for($i=0;$i -lt 4;$i++){ if([PCT.XInput]::XInputGetState($i,[ref]$st) -eq 0){ $script:ctSlot=$i; break } }
    }
    if($script:ctSlot -lt 0){ $g=$null; $key='none' }
    else{ $g=$st.Gamepad; $key='{0},{1},{2},{3},{4},{5},{6}' -f $g.wButtons,$g.bLeftTrigger,$g.bRightTrigger,($g.sThumbLX -shr 9),($g.sThumbLY -shr 9),($g.sThumbRX -shr 9),($g.sThumbRY -shr 9) }
    $script:ctG=$g
    if($key -ne $script:ctKey){ $script:ctKey=$key; $ctPad.Invalidate() }
  }catch{}
})
# ---- Dead zone and trigger helper: measures THIS pad at rest, then says what to set in the game (read-only) ----
function Get-DriftReport($d){
  $o=@('DEAD ZONE AND TRIGGER HELPER (read-only: nothing on your PC is changed)','')
  if($d.Moved){
    $o += 'A stick or trigger was being held during the test, so the numbers would be wrong.'
    $o += 'Put the controller down on a table, do not touch it, and run the helper again.'
    return ($o -join "`r`n")
  }
  $lp=[math]::Round($d.L/32767*100,2); $rp=[math]::Round($d.R/32767*100,2)
  $ltp=[math]::Round($d.LT/255*100,1); $rtp=[math]::Round($d.RT/255*100,1)
  $o += ('Measured at rest over ' + $d.N + ' readings:')
  $o += ('  left stick drift   : {0}% of full travel' -f $lp)
  $o += ('  right stick drift  : {0}% of full travel' -f $rp)
  $o += ('  left trigger rest  : {0} of 255 ({1}%)' -f $d.LT,$ltp)
  $o += ('  right trigger rest : {0} of 255 ({1}%)' -f $d.RT,$rtp)
  $o += ''
  $fastL=[math]::Max(2,[math]::Ceiling($lp)+1); $fastR=[math]::Max(2,[math]::Ceiling($rp)+1)
  $safeL=$fastL+3; $safeR=$fastR+3
  $fastT=[math]::Max(3,[math]::Ceiling([math]::Max($ltp,$rtp))+2); $safeT=$fastT+4
  $o += 'What to set in the game (Fortnite: Settings > Controller):'
  $o += ('  FASTEST that still ignores this pad''s drift:  left dead zone {0}%   right dead zone {1}%   trigger threshold {2}%' -f $fastL,$fastR,$fastT)
  $o += ('  COMFORTABLE (a little room as the sticks wear): left dead zone {0}%   right dead zone {1}%   trigger threshold {2}%' -f $safeL,$safeR,$safeT)
  $o += ''
  $o += 'How to read this: a lower dead zone reacts sooner but starts to drift on its own if it goes below the drift number above.'
  $o += 'Go below the FASTEST line only if you can live with the crosshair creeping when you let go.'
  if($lp -gt 8 -or $rp -gt 8){ $o += ''; $o += 'Your drift is high. That usually means a worn or dirty stick, not a setting. Blow out the stick gap, and if it stays above 8% the stick module is wearing out.' }
  $o += ''
  $o += 'Starting points if you use a stock pad you cannot tune in hardware (test each for a day and keep what feels right):'
  $o += '  Xbox pad: dead zone 5-8%, trigger threshold 5-10%'
  $o += '  PS5 DualSense: dead zone 8-12% (its sticks drift a little more), trigger threshold 5-10%'
  $o += ''
  $o += 'Why this stops at advice: Windows has no setting that changes a pad''s dead zone for every game. Tools that do it (DS4Windows, reWASD) install a driver and some anti-cheat systems flag them, so MK Tweaks leaves that to the game''s own menu.'
  return ($o -join "`r`n")
}
$ctB7 = New-Object Windows.Forms.Button; $ctB7.Text='Dead zone and trigger helper (hands off the controller for 4 seconds)'; $ctB7.Size='572,32'
$ctB7.Location = (New-Object Drawing.Point 10,($ctB6.Top+38))
$ctOut.Top += 38
$ctB7.Add_Click({
  try{
    if($null -eq $script:ctG){ $ctOut.Text='No controller detected. Plug it in (or wake it with its home button), then click this again.'; return }
    $script:drift=@{ L=0.0; R=0.0; LT=0; RT=0; N=0; Moved=$false; End=(Get-Date).AddSeconds(4) }
    $ctOut.Text='Measuring... put the controller down on a table and do not touch it for 4 seconds.'
    $ctB7.Enabled=$false
    $script:driftT = New-Object Windows.Forms.Timer; $script:driftT.Interval=20
    $script:driftT.Add_Tick({
      try{
        $g=$script:ctG; $d=$script:drift
        if($g){
          $lm=[math]::Sqrt([double]$g.sThumbLX*$g.sThumbLX+[double]$g.sThumbLY*$g.sThumbLY)
          $rm=[math]::Sqrt([double]$g.sThumbRX*$g.sThumbRX+[double]$g.sThumbRY*$g.sThumbRY)
          if($lm -gt $d.L){ $d.L=$lm }; if($rm -gt $d.R){ $d.R=$rm }
          if($g.bLeftTrigger -gt $d.LT){ $d.LT=[int]$g.bLeftTrigger }; if($g.bRightTrigger -gt $d.RT){ $d.RT=[int]$g.bRightTrigger }
          if($lm -gt 9830 -or $rm -gt 9830 -or $g.bLeftTrigger -gt 60 -or $g.bRightTrigger -gt 60 -or ([int]$g.wButtons) -ne 0){ $d.Moved=$true }
          $d.N++
        }
        if((Get-Date) -ge $d.End){
          $script:driftT.Stop(); $ctB7.Enabled=$true
          $ctOut.Text = Get-DriftReport $d
        }
      }catch{ try{ $script:driftT.Stop() }catch{}; $ctB7.Enabled=$true; $ctOut.Text='The helper could not finish: ' + $_.Exception.Message }
    })
    $script:driftT.Start()
  }catch{ $ctOut.Text='Could not start: ' + $_.Exception.Message; $ctB7.Enabled=$true }
})
$t15.Controls.Add($ctB7)

# ---------- Home page: a friendly starting point (each card opens a page, or runs a read-only test) ----------
$tHome = New-Object Windows.Forms.Panel; $tHome.Dock='Fill'; $tHome.AutoScroll=$true; $tHome.Visible=$false; $tHome.Text='Home'
$hmT = New-Object Windows.Forms.Label; $hmT.Text="New here? Start with 'Speed up my PC'. The 'Advanced' section of the menu is for people who like to tweak."; $hmT.Location='10,318'; $hmT.Size='650,22'
$script:homeCards=@()
function Invoke-HomeCard($id){
  try{
    switch($id){
      'speed'    { Show-Page $t1 }
      'fortnite' { Show-Page $gP; Show-Sub $gP $t9 }
      'lag'      { Show-Page $mP; Show-Sub $mP $t6; $wlBtn.PerformClick() }
      'matches'  { Show-Page $gP; Show-Sub $gP $t11; $fnMp.PerformClick() }
      'apps'     { Show-Page $t4 }
      'undo'     { Show-Page $t12 }
    }
  }catch{}
}
function Set-CardHover($ctl,$on){
  try{
    $c = $(if($ctl -is [Windows.Forms.Panel]){ $ctl } else { $ctl.Parent })
    if($on){ $c.BackColor=$cSurf2 }
    elseif(-not $c.ClientRectangle.Contains($c.PointToClient([Windows.Forms.Cursor]::Position))){ $c.BackColor=$cSurf }
  }catch{}
}
$hmDefs=@(
  @('speed','Speed up my PC','Turn on safe Windows tweaks for smoother games. Preview first, undo any time.'),
  @('fortnite','Get Fortnite ready','Lower graphics, set frame limits and check your settings in one click.'),
  @('lag','Why am I lagging?','A 25-second test shows whether the lag is your PC, your router or your internet provider.'),
  @('matches','Where do my matches land?','See which server each Fortnite game used, and why some games have a higher ping.'),
  @('apps','Close apps I do not need','Free up memory and CPU before you play. Games and drivers are never closed.'),
  @('undo','See what was changed','Review everything this app changed on your PC, and put things back.')
)
$hmI=0
foreach($d in $hmDefs){
  $col=$hmI % 2; $row=[int][math]::Floor($hmI/2)
  $card = New-Object Windows.Forms.Panel; $card.Location=("{0},{1}" -f (10+$col*330),(10+$row*100)); $card.Size='320,90'; $card.Tag=$d[0]; $card.Cursor=[Windows.Forms.Cursors]::Hand
  $ct = New-Object Windows.Forms.Label; $ct.Text=$d[1]; $ct.Location='16,12'; $ct.Size='290,26'; $ct.Font=New-Object Drawing.Font('Segoe UI Semibold',11); $ct.Tag=$d[0]
  $cd = New-Object Windows.Forms.Label; $cd.Text=$d[2]; $cd.Location='16,40'; $cd.Size='290,44'; $cd.Tag=$d[0]
  [void]$card.Controls.Add($ct); [void]$card.Controls.Add($cd)
  foreach($o in @($card,$ct,$cd)){
    $o.Add_Click({ param($sd,$e) Invoke-HomeCard $sd.Tag })
    $o.Add_MouseEnter({ param($sd,$e) Set-CardHover $sd $true })
    $o.Add_MouseLeave({ param($sd,$e) Set-CardHover $sd $false })
  }
  $script:homeCards += $card; $hmI++
}
$tHome.Controls.AddRange(@($script:homeCards) + @($hmT))

# ================= My games, Game booster, Remove built-in apps, BIOS guides =================
function New-ToolPage($text){ $pn=New-Object Windows.Forms.Panel; $pn.Dock='Fill'; $pn.AutoScroll=$true; $pn.Visible=$false; $pn.Text=$text; return $pn }
function New-ToolLabel($pg,$text,$x,$y,$w,$h){ $c=New-Object Windows.Forms.Label; $c.Text=$text; $c.Location="$x,$y"; $c.Size="$w,$h"; [void]$pg.Controls.Add($c); return $c }
function New-ToolButton($pg,$text,$x,$y,$w,$h){ $c=New-Object Windows.Forms.Button; $c.Text=$text; $c.Location="$x,$y"; $c.Size="$w,$h"; [void]$pg.Controls.Add($c); return $c }
function New-ToolBox($pg,$x,$y,$w,$h){ $c=New-Object Windows.Forms.TextBox; $c.Multiline=$true; $c.ReadOnly=$true; $c.ScrollBars='Vertical'; $c.Location="$x,$y"; $c.Size="$w,$h"; [void]$pg.Controls.Add($c); return $c }

# ---- My games: pick a game, then Low or High graphics ----
function Get-GameList{
  $nice=@{ 'FortniteGame'='Fortnite'; 'Marvel'='Marvel Rivals'; 'HogwartsLegacy'='Hogwarts Legacy'; 'SwGame'='Star Wars Jedi'; 'TslGame'='PUBG'; 'FPSChess'='FPS Chess' }
  $list=[ordered]@{}
  $add={ param($n,$cfg,$launch,$exe)
    if(-not $list.Contains($n)){ $list[$n]=[pscustomobject]@{Name=$n; Cfg=@(); Launch=$null; Exe=$null} }
    if($exe -and -not $list[$n].Exe){ $list[$n].Exe=$exe }
    if($cfg){ $list[$n].Cfg += $cfg }
    if($launch -and -not $list[$n].Launch){ $list[$n].Launch=$launch }
  }
  foreach($g in @(Find-Games)){
    $n=$g.Name -replace ' \((Unreal Engine|Steam)\)$',''
    if($nice[$n]){ $n=$nice[$n] }
    & $add $n $g $null
  }
  try{
    $known='^(Fortnite|Rocket League|VALORANT|Apex Legends|Overwatch|Call of Duty|Rainbow Six|Tom Clancy.s Rainbow|Roblox Player|Marvel Rivals|Grand Theft Auto V|League of Legends|Minecraft)'
    $keys='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    foreach($u in @(Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object{ "$($_.DisplayName)" -match $known })){
      $n=("$($u.DisplayName)" -replace '[^\x20-\x7E]','').Trim()
      if($n -like 'Minecraft*'){ $n='Minecraft Java' } elseif($n -like 'Roblox*'){ $n='Roblox' }
      $launch = switch($n){ 'Fortnite' {'com.epicgames.launcher://apps/Fortnite?action=launch&silent=true'} 'Rocket League' {'com.epicgames.launcher://apps/Sugar?action=launch&silent=true'} default {$null} }
      & $add $n $null $launch (("$($u.DisplayIcon)" -replace '^"|"?(,-?\d+)?$',''))
    }
  }catch{}
  try{
    $steam=(Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
    $libs=@($steam)
    $vdf=Join-Path $steam 'steamapps\libraryfolders.vdf'
    if(Test-Path $vdf){ $libs += @(Select-String -LiteralPath $vdf -Pattern '"path"\s+"([^"]+)"' | ForEach-Object{ $_.Matches[0].Groups[1].Value -replace '\\\\','\' }) }
    foreach($lib in ($libs | ForEach-Object{ $_ -replace '/','\' } | Sort-Object -Unique)){
      foreach($m in @(Get-ChildItem (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)){
        $raw=Get-Content -LiteralPath $m.FullName -Raw
        $id=[regex]::Match($raw,'"appid"\s+"(\d+)"').Groups[1].Value; $n=[regex]::Match($raw,'"name"\s+"([^"]+)"').Groups[1].Value
        if(-not $n -or $n -match 'Redistributable|Steamworks|Proton|Runtime|SDK|Dedicated Server'){ continue }
        & $add $n $null "steam://rungameid/$id"
      }
    }
  }catch{}
  return @($list.Values | Sort-Object Name)
}
# ---- pictures for the game tiles: taken from what is already on this PC ----
try{ Add-Type -Namespace MK -Name Icons -MemberDefinition '[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern uint PrivateExtractIcons(string file, int index, int cx, int cy, IntPtr[] icons, uint[] ids, uint count, uint flags); [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h);' }catch{}
$script:artCache=@{}
function Get-IconImage($file){
  try{
    if(-not $file -or -not (Test-Path -LiteralPath $file)){ return $null }
    $h=New-Object IntPtr[] 1; $ids=New-Object uint32[] 1
    if([MK.Icons]::PrivateExtractIcons($file,0,256,256,$h,$ids,1,0) -lt 1 -or $h[0] -eq [IntPtr]::Zero){ return $null }
    $ic=[Drawing.Icon]::FromHandle($h[0]); $bm=$ic.ToBitmap(); [void][MK.Icons]::DestroyIcon($h[0]); return $bm
  }catch{ return $null }
}
function Get-GameArt($g){
  if($script:artCache.ContainsKey($g.Name)){ return $script:artCache[$g.Name] }
  $img=$null
  try{
    $id = if("$($g.Launch)" -match 'rungameid/(\d+)'){ $Matches[1] } elseif($g.Name -eq 'Counter-Strike 2'){ '730' } else { $null }
    if($id){
      $steam=(Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
      $dir=Join-Path $steam "appcache\librarycache\$id"
      foreach($n in 'library_600x900.jpg','header.jpg'){
        $f=@(Get-ChildItem -LiteralPath $dir -Recurse -Filter $n -ErrorAction SilentlyContinue)[0]
        if($f){ $ms=New-Object IO.MemoryStream(,[IO.File]::ReadAllBytes($f.FullName)); $img=[Drawing.Image]::FromStream($ms); break }
      }
    }
  }catch{}
  if(-not $img){
    $exe=$g.Exe
    if($g.Name -eq 'Roblox'){ $exe=@(Get-ChildItem "$env:LOCALAPPDATA\Roblox\Versions\*\RobloxPlayerBeta.exe" -ErrorAction SilentlyContinue)[0].FullName }
    $img=Get-IconImage $exe
  }
  if(-not $img){
    # a Start menu or desktop shortcut with the same name knows the icon
    try{
      $want=$g.Name -replace '[^A-Za-z0-9]',''
      $dirs="$env:APPDATA\Microsoft\Windows\Start Menu\Programs","$env:ProgramData\Microsoft\Windows\Start Menu\Programs",([Environment]::GetFolderPath('Desktop'))
      foreach($s in @(Get-ChildItem $dirs -Recurse -Include *.lnk,*.url -ErrorAction SilentlyContinue)){
        if(-not ($s.BaseName -replace '[^A-Za-z0-9]','').StartsWith($want,[StringComparison]::OrdinalIgnoreCase)){ continue }
        if($s.Extension -eq '.url'){ $file=([regex]::Match((Get-Content -LiteralPath $s.FullName -Raw),'(?m)^IconFile=(.+?)\s*$')).Groups[1].Value }
        else{ $lk=(New-Object -ComObject WScript.Shell).CreateShortcut($s.FullName); $file=("$($lk.IconLocation)" -replace ',-?\d+$',''); if(-not $file){ $file=$lk.TargetPath } }
        $img=Get-IconImage $file; if($img){ break }
      }
    }catch{}
  }
  $script:artCache[$g.Name]=$img
  return $img
}
$script:tileFont=New-Object Drawing.Font('Segoe UI Semibold',8.5)
$script:tileBig=New-Object Drawing.Font('Segoe UI',24,[Drawing.FontStyle]::Bold)
$script:tilePaint={ param($sd,$e)
  try{
    $i=[int]$sd.Tag; if($i -ge $script:gameList.Count){ return }
    $g=$script:gameList[$i]; $gr=$e.Graphics; $gr.InterpolationMode='HighQualityBicubic'; $gr.SmoothingMode='AntiAlias'
    $gr.Clear([Drawing.Color]::FromArgb(8,8,11))
    $pic=New-Object Drawing.Rectangle 6,6,($sd.Width-12),($sd.Height-42)
    $img=Get-GameArt $g
    if($img){
      $sc=[math]::Min($pic.Width/$img.Width,$pic.Height/$img.Height); $w=[int]($img.Width*$sc); $h=[int]($img.Height*$sc)
      $gr.DrawImage($img,(New-Object Drawing.Rectangle(($pic.X+($pic.Width-$w)/2),($pic.Y+($pic.Height-$h)/2),$w,$h)))
    } else {
      $hue=0; foreach($ch in $g.Name.ToCharArray()){ $hue=($hue*31+[int]$ch) % 5 }
      $col=@([Drawing.Color]::FromArgb(64,54,120),[Drawing.Color]::FromArgb(28,84,104),[Drawing.Color]::FromArgb(110,52,72),[Drawing.Color]::FromArgb(48,92,62),[Drawing.Color]::FromArgb(116,82,34))[$hue]
      $br=New-Object Drawing.SolidBrush $col; $gr.FillRectangle($br,$pic); $br.Dispose()
      $ini=(($g.Name -split '[^A-Za-z0-9]+' | Where-Object{ $_ } | ForEach-Object{ $_.Substring(0,1).ToUpper() }) -join ''); if($ini.Length -gt 3){ $ini=$ini.Substring(0,3) }
      [Windows.Forms.TextRenderer]::DrawText($gr,$ini,$script:tileBig,$pic,[Drawing.Color]::White,([Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPrefix'))
    }
    [Windows.Forms.TextRenderer]::DrawText($gr,$g.Name,$script:tileFont,(New-Object Drawing.Rectangle(3,($sd.Height-34),($sd.Width-6),17)),[Drawing.Color]::White,([Windows.Forms.TextFormatFlags]'HorizontalCenter, EndEllipsis, NoPrefix'))
    $can=$g.Cfg.Count -gt 0
    [Windows.Forms.TextRenderer]::DrawText($gr,$(if($can){'Can edit'}else{'In-game only'}),$script:tileFont,(New-Object Drawing.Rectangle(3,($sd.Height-18),($sd.Width-6),16)),$(if($can){[Drawing.Color]::FromArgb(60,205,130)}else{[Drawing.Color]::FromArgb(140,146,166)}),([Windows.Forms.TextFormatFlags]'HorizontalCenter, NoPrefix'))
    $pen=if($i -eq $script:gameIdx){ New-Object Drawing.Pen ([Drawing.Color]::FromArgb(0,132,255)),3 } else { New-Object Drawing.Pen ([Drawing.Color]::FromArgb(40,44,60)),1 }
    $gr.DrawRectangle($pen,1,1,($sd.Width-3),($sd.Height-3)); $pen.Dispose()
  }catch{}
}
$t17 = New-ToolPage 'My games'
[void](New-ToolLabel $t17 'Pick a game. A backup is saved before anything is changed.' 10 8 650 22)
$script:gameTips=[ordered]@{
  'Fortnite'='NVIDIA Reflex: On + Boost. V-Sync off. Cap FPS a little under what you can hold. Performance rendering mode gives the most FPS.'
  'Valorant'='NVIDIA Reflex: On + Boost. V-Sync off. Fullscreen (not windowed). Turn Material, Texture and Detail quality to Low for steadier frames.'
  'Counter-Strike 2'='NVIDIA Reflex: Enabled + Boost. V-Sync off. Lower Global Shadow Quality last, it affects what you can see.'
  'Call of Duty'='NVIDIA Reflex: On + Boost. V-Sync off. Turn off film grain, motion blur and depth of field.'
  'Apex Legends'='NVIDIA Reflex: Enabled + Boost. V-Sync disabled. Model detail and effects on Low help the most.'
  'Marvel Rivals'='NVIDIA Reflex: On + Boost. V-Sync off. Effects and shadows Low. Use DLSS Quality if frames dip.'
  'Overwatch 2'='NVIDIA Reflex: Enabled + Boost. V-Sync off. Limit FPS: Custom, a little under what you can hold. Reduce Buffering on.'
  'Rainbow Six Siege'='NVIDIA Reflex: On + Boost. V-Sync off. Shading and shadows Low or Medium.'
  'Rocket League'='V-Sync off. Frame rate at or above your screen refresh. Turn off camera shake and weather effects.'
  'Roblox'='In the in-game menu set Graphics Mode to Manual and lower the slider. Set Maximum Frame Rate to your screen refresh or higher.'
  'Minecraft'='VSync off. Render distance is the biggest FPS setting. Give Java only the memory it needs (4 GB is plenty without big mods).'
  'GTA V'='V-Sync off. Lower Grass Quality and MSAA first, they cost the most.'
}
$script:gamePick=''; $script:gameList=@()
$gmList = New-Object Windows.Forms.FlowLayoutPanel; $gmList.Location='10,34'; $gmList.Size='650,272'; $gmList.AutoScroll=$true; [void]$t17.Controls.Add($gmList); $script:gameIdx=-1
$gmOut = New-ToolBox $t17 10 310 650 54
$gmLvlL = New-ToolLabel $t17 'Low level:' 10 373 80 22
$gmLvl = New-Object Windows.Forms.ComboBox; $gmLvl.DropDownStyle='DropDownList'; $gmLvl.Location='94,369'; $gmLvl.Size='566,26'; [void]$t17.Controls.Add($gmLvl)
foreach($x in $lvl.Items){ [void]$gmLvl.Items.Add($x) }; $gmLvl.SelectedIndex=0
$gmLow = New-ToolButton $t17 'LOW graphics (more FPS)' 10 399 214 36
$gmHigh = New-ToolButton $t17 'HIGH graphics (story games)' 228 399 214 36
$gmBack = New-ToolButton $t17 'Put my settings back' 446 399 214 36
$gmGpu = New-ToolButton $t17 'Use my big graphics card (pick .exe)' 10 441 322 30
$gmApply = New-ToolButton $t17 'Turn on safe Windows game settings' 338 441 322 30
$gmMore = New-ToolButton $t17 'More graphics options and FPS cap' 10 477 322 30
$gmFn = New-ToolButton $t17 'Fortnite extras (FPS limits, network)' 338 477 322 30
$script:gameSel={
  $i=$script:gameIdx; if($i -lt 0 -or $i -ge $script:gameList.Count){ return }
  $g=$script:gameList[$i]; $script:gamePick=$g.Name
  $can=($g.Cfg.Count -gt 0)
  $gmLow.Enabled=$can; $gmLvl.Enabled=$can; $gmBack.Enabled=$can
  $gmHigh.Enabled = (@($g.Cfg | Where-Object{ $_.Type -in 'ue','rbx' }).Count -gt 0)
  $gmFn.Visible = ($g.Name -eq 'Fortnite')
  $tip = $null; foreach($k in $script:gameTips.Keys){ if($g.Name -like "*$k*" -or $k -like "*$($g.Name)*"){ $tip=$script:gameTips[$k]; break } }
  $first = if($can){ "$($g.Name): settings file found, so it can be edited from here. Close the game first." } else { "$($g.Name): no settings file that is safe to edit from outside. Change its graphics inside the game." }
  $gmOut.Text = $first + $(if($tip){ "`r`n`r`n" + $tip }else{''})
}
function Fill-Games{
  $keep=$script:gamePick
  $script:gameList=@(Get-GameList)
  $gmList.SuspendLayout(); foreach($c in @($gmList.Controls)){ $gmList.Controls.Remove($c); $c.Dispose() }
  $tw=[int]($gmList.Width*0.156); $th=[int]($tw*1.34)
  for($i=0;$i -lt $script:gameList.Count;$i++){
    $tile=New-Object Windows.Forms.Panel; $tile.Size=(New-Object Drawing.Size $tw,$th); $tile.Margin=New-Object Windows.Forms.Padding 2; $tile.Tag=$i; $tile.Cursor=[Windows.Forms.Cursors]::Hand
    $tile.Add_Paint($script:tilePaint)
    $tile.Add_Click({ param($sd,$e) $script:gameIdx=[int]$sd.Tag; & $script:gameSel; foreach($c in $gmList.Controls){ $c.Invalidate() } })
    [void]$gmList.Controls.Add($tile)
  }
  $gmList.ResumeLayout()
  if($script:gameList.Count){ $script:gameIdx=[math]::Max(0,[array]::IndexOf(@($script:gameList | ForEach-Object{ $_.Name }),$keep)); & $script:gameSel }
  else{ $script:gameIdx=-1; $gmOut.Text='No games found yet. Start a game once, close it, and open this page again.'; foreach($c in $gmLow,$gmHigh,$gmBack,$gmLvl){ $c.Enabled=$false }; $gmFn.Visible=$false }
}
$gmList.Add_SizeChanged({ $tw=[int]($gmList.Width*0.156); foreach($c in $gmList.Controls){ $c.Size=(New-Object Drawing.Size $tw,([int]($tw*1.34))); $c.Invalidate() } })
$script:gameEdit={ param($level,$word)
  try{
    $g=$script:gameList[$script:gameIdx]
    if([Windows.Forms.MessageBox]::Show("Set $($g.Name) to $word graphics by editing its settings file? A backup is saved first. Close the game before you continue.",'MK Tweaks','YesNo','Question') -ne 'Yes'){ return }
    $done=0; $msg=@()
    foreach($c in $g.Cfg){ if($level -eq -1 -and $c.Type -notin 'ue','rbx'){ continue }; try{ Set-Potato $c $level; $done++ }catch{ $msg += $_.Exception.Message } }
    $gmOut.Text = if($done){ "$word graphics set for $($g.Name). Start the game to check; some games put their own settings back." + $(if($g.Name -eq 'Fortnite' -and $level -eq -1){' In Fortnite, also switch Rendering Mode to DirectX 12 in the game, because Performance mode ignores most of these.'}) } else { 'Nothing was changed. ' + ($msg -join ' ') }
  }catch{ $gmOut.Text='Could not edit it: ' + $_.Exception.Message }
}
$gmLow.Add_Click({ & $script:gameEdit $gmLvl.SelectedIndex 'LOW' })
$gmHigh.Add_Click({ & $script:gameEdit -1 'HIGH' })
$gmBack.Add_Click({
  try{
    $g=$script:gameList[$script:gameIdx]; $n=0
    foreach($c in $g.Cfg){ if(Test-Path "$($c.Path).pctweaker.bak"){ Copy-Item "$($c.Path).pctweaker.bak" $c.Path -Force; $n++; try{ Remove-PotatoRec $c.Path }catch{} } }
    $gmOut.Text = if($n){ "Put back the original settings for $($g.Name)." } else { 'There is no backup for this game yet, so nothing was changed.' }
  }catch{ $gmOut.Text='Could not restore it: ' + $_.Exception.Message }
})
$gmMore.Add_Click({ Show-Sub $gP $t2 })
$gmFn.Add_Click({ Show-Sub $gP $t11 })
$gmApply.Add_Click({
  try{
    $want=@('GAMING: Disable Game Bar capture','GAMING: Stop Sticky Keys popups','GAMING: Turn off Game DVR by policy')
    $idx=@(); for($k=0;$k -lt $T.Count;$k++){ if($want -contains $T[$k].n){ $idx += $k } }
    $todo=@($idx | Where-Object{ $script:ap[$_] -ne $true })
    if(-not $todo.Count){ $gmOut.Text='Those settings are already on. Nothing to change.'; return }
    $list=($todo | ForEach-Object{ '- ' + $T[$_].n }) -join "`n"
    if([Windows.Forms.MessageBox]::Show("Turn these on for $($script:gamePick)?`n`n$list`n`nThey are Windows settings. The game is not touched.",'MK Tweaks','YesNo','Question') -ne 'Yes'){ return }
    foreach($k in $todo){ $script:ck[$k]=$true }
    $script:only=@($todo); try{ $gmOut.Text = Do-Apply } finally { $script:only=$null }
  }catch{ $gmOut.Text='Could not apply: ' + $_.Exception.Message }
})
$gmGpu.Add_Click({
  try{
    $dlg=New-Object Windows.Forms.OpenFileDialog; $dlg.Filter='Game program (*.exe)|*.exe'; $dlg.Title="Pick the .exe for $($script:gamePick)"
    if($dlg.ShowDialog() -ne 'OK'){ return }
    $key='HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; if(-not (Test-Path $key)){ New-Item $key -Force | Out-Null }
    New-ItemProperty -Path $key -Name $dlg.FileName -Value 'GpuPreference=2;' -PropertyType String -Force | Out-Null
    $gmOut.Text = "Done. Windows will now use the high-performance graphics card for:`r`n$($dlg.FileName)`r`n`r`nTo undo: Windows Settings > System > Display > Graphics."
  }catch{ $gmOut.Text='Could not set it: ' + $_.Exception.Message }
})

# ---- Game booster: keeps chosen background apps closed while it is on ----
$t18 = New-ToolPage 'Booster'
[void](New-ToolLabel $t18 'Tick the apps you want CLOSED while you play. Ones hiding by the clock are ended too. Save your work first. Nothing is uninstalled.' 10 10 650 52)
$script:boostApps=[ordered]@{ 'Google Chrome'='chrome'; 'Microsoft Edge'='msedge'; 'Firefox'='firefox'; 'Opera'='opera'; 'Brave'='brave'; 'Microsoft Teams'='ms-teams'; 'Slack'='slack'; 'Telegram'='Telegram'; 'WhatsApp'='WhatsApp'; 'Discord'='Discord'; 'Spotify'='Spotify'; 'OBS Studio'='obs64'; 'Steam (keep for Steam games)'='steamwebhelper'; 'Battle.net'='Battle.net'; 'EA app'='EADesktop'; 'Ubisoft Connect'='upc' }
$bsList = New-Object Windows.Forms.CheckedListBox; $bsList.Location='10,68'; $bsList.Size='650,290'; $bsList.CheckOnClick=$true
foreach($a in $script:boostApps.Keys){ [void]$bsList.Items.Add($a, (@('Google Chrome','Microsoft Edge','Firefox','Opera','Brave','Microsoft Teams','Slack','Telegram','WhatsApp') -contains $a)) }
[void]$t18.Controls.Add($bsList)
$bsList.Height=170
[void](New-ToolLabel $t18 'Overlays and helpers: tick the ones to END while the booster is on. Windows or the app brings them back later.' 10 244 650 36)
$bsOver=[ordered]@{ 'NVIDIA overlay'='NVIDIA Overlay'; 'Xbox Game Bar'='GameBar','GameBarFTServer'; 'Widgets'='Widgets','WidgetService'; 'Phone Link background'='PhoneExperienceHost'; 'Copilot'='Copilot' }
$bsEnd = New-Object Windows.Forms.CheckedListBox; $bsEnd.Location='10,282'; $bsEnd.Size='650,100'; $bsEnd.CheckOnClick=$true
foreach($a in $bsOver.Keys){ [void]$bsEnd.Items.Add($a) }
[void]$t18.Controls.Add($bsEnd)
$bsBtn = New-ToolButton $t18 'Turn booster ON' 10 396 650 40
$bsOut = New-ToolLabel $t18 'Booster is off.' 10 446 650 50
$script:bsOn=$false
$bsT = New-Object Windows.Forms.Timer; $bsT.Interval=5000
$script:bsSweep={
  try{
    $n=0; $names=@()
    foreach($label in @($bsList.CheckedItems | ForEach-Object{ "$_" })){
      $all=@(Get-Process -Name $script:boostApps[$label] -ErrorAction SilentlyContinue)
      if(-not $all.Count){ continue }
      $win=@($all | Where-Object{ $_.MainWindowHandle -ne 0 })
      $hit=0
      if($win.Count){ foreach($pr in $win){ if($pr.CloseMainWindow()){ $hit++ } } }
      else{ foreach($pr in $all){ try{ Stop-Process -Id $pr.Id -Force -ErrorAction Stop; $hit++ }catch{} } }
      if($hit){ $n+=$hit; if($names -notcontains $label){ $names += $label } }
    }
    foreach($label in @($bsEnd.CheckedItems)){ foreach($pr in @(Get-Process -Name $bsOver["$label"] -ErrorAction SilentlyContinue)){ try{ Stop-Process -Id $pr.Id -Force -ErrorAction Stop; $n++; if($names -notcontains "$label"){ $names += "$label" } }catch{} } }
    if($n){ $bsOut.Text = 'Booster is ON. Last closed at ' + (Get-Date -Format 'h:mm tt') + ': ' + ($names -join ', ') }
  }catch{}
}
$bsT.Add_Tick({ & $script:bsSweep })
$bsBtn.Add_Click({
  if($script:bsOn){ $script:bsOn=$false; $bsT.Stop(); $bsBtn.Text='Turn booster ON'; $bsOut.Text='Booster is off. Open your apps again as normal.'; return }
  if([Windows.Forms.MessageBox]::Show('Close the ticked apps now, including ones hiding by the clock? Save anything you are working on in them first.','MK Tweaks booster','YesNo','Warning') -ne 'Yes'){ return }
  $script:bsOn=$true; $bsBtn.Text='Turn booster OFF'; $bsOut.Text='Booster is ON. Leave MK Tweaks running (the tray is fine).'
  & $script:bsSweep; $bsT.Start()
})

# games at the top of the Booster
foreach($c in @($t18.Controls)){ $c.Top += 70 }
[void](New-ToolLabel $t18 'Game you are about to play:' 10 14 190 22)
$bsGame = New-Object Windows.Forms.ComboBox; $bsGame.DropDownStyle='DropDownList'; $bsGame.Location='204,10'; $bsGame.Size='456,26'; [void]$t18.Controls.Add($bsGame)
$bsStart = New-Object Windows.Forms.CheckBox; $bsStart.Text='Start this game when I turn the booster on'; $bsStart.Location='204,42'; $bsStart.Size='456,24'; $bsStart.Checked=$true; [void]$t18.Controls.Add($bsStart)
function Fill-BoostGames{
  $keep="$($bsGame.SelectedItem)"
  $script:boostList=@(Get-GameList)
  $bsGame.Items.Clear(); foreach($g in $script:boostList){ [void]$bsGame.Items.Add($g.Name) }
  if($bsGame.Items.Count){ $bsGame.SelectedIndex=[math]::Max(0,$bsGame.Items.IndexOf($keep)) }
}
$bsGame.Add_SelectedIndexChanged({ $g=$script:boostList[$bsGame.SelectedIndex]; $bsStart.Enabled=[bool]$g.Launch; $bsStart.Text = if($g.Launch){'Start this game when I turn the booster on'}else{'Start this game yourself (no safe way to start it from here)'} })
$bsBtn.Add_Click({
  if($script:bsOn -and $bsStart.Checked -and $bsGame.SelectedIndex -ge 0){
    $g=$script:boostList[$bsGame.SelectedIndex]
    if($g.Launch){ try{ Start-Process $g.Launch; $bsOut.Text="Booster is ON. Starting $($g.Name)..." }catch{ $bsOut.Text="Booster is ON. Could not start $($g.Name), start it yourself." } }
  }
})
try{ Fill-BoostGames; Fill-Games }catch{}
# ---- Remove built-in apps ----
$t19 = New-ToolPage 'Remove apps'
[void](New-ToolLabel $t19 'Removes apps that came with Windows, for your account only. Nothing is ticked for you. You can get any of them back from the Microsoft Store, but data saved inside the app is lost.' 10 10 650 40)
$script:bloat=[ordered]@{ 'News'='Microsoft.BingNews'; 'Weather'='Microsoft.BingWeather'; 'Bing Search'='Microsoft.BingSearch'; 'Get Help'='Microsoft.GetHelp'; 'Tips'='Microsoft.Getstarted'; 'Solitaire'='Microsoft.MicrosoftSolitaireCollection'; 'Office hub'='Microsoft.MicrosoftOfficeHub'; 'People'='Microsoft.People'; 'Feedback Hub'='Microsoft.WindowsFeedbackHub'; 'Maps'='Microsoft.WindowsMaps'; 'Media Player'='Microsoft.ZuneMusic'; 'Movies and TV'='Microsoft.ZuneVideo'; 'Clipchamp'='Clipchamp.Clipchamp'; 'Teams'='MSTeams'; 'To Do'='Microsoft.Todos'; 'Power Automate'='Microsoft.PowerAutomateDesktop'; 'Skype'='Microsoft.SkypeApp'; 'Copilot'='Microsoft.Copilot'; 'New Outlook'='Microsoft.OutlookForWindows'; 'Phone Link'='Microsoft.YourPhone'; 'Quick Assist'='MicrosoftCorporationII.QuickAssist'; 'Family'='MicrosoftCorporationII.MicrosoftFamily'; 'Dev Home'='Microsoft.Windows.DevHome'; '3D Viewer'='Microsoft.Microsoft3DViewer'; 'Mixed Reality Portal'='Microsoft.MixedReality.Portal' }
$rmList = New-Object Windows.Forms.CheckedListBox; $rmList.Location='10,56'; $rmList.Size='650,300'; $rmList.CheckOnClick=$true; [void]$t19.Controls.Add($rmList)
$rmScan = New-ToolButton $t19 'Find which of these are installed' 10 368 322 36
$rmGo = New-ToolButton $t19 'Remove the ticked apps' 338 368 322 36
$rmOut = New-ToolBox $t19 10 414 650 90
$script:rmFill={
  $rmList.Items.Clear()
  foreach($a in $script:bloat.Keys){ if(Get-AppxPackage -Name $script:bloat[$a]){ [void]$rmList.Items.Add($a) } }
  $rmOut.Text = "$($rmList.Items.Count) of these are installed."
}
$rmScan.Add_Click({ try{ & $script:rmFill }catch{ $rmOut.Text='Could not list them: ' + $_.Exception.Message } })
$rmGo.Add_Click({
  try{
    $sel=@($rmList.CheckedItems | ForEach-Object{ "$_" })
    if(-not $sel.Count){ $rmOut.Text='Tick at least one app first.'; return }
    if([Windows.Forms.MessageBox]::Show("Remove these apps from your account?`n`n- $($sel -join "`n- ")`n`nData saved inside them is lost. You can reinstall them from the Microsoft Store.",'MK Tweaks','YesNo','Warning') -ne 'Yes'){ return }
    $res=@()
    foreach($a in $sel){ try{ Get-AppxPackage -Name $script:bloat[$a] | Remove-AppxPackage -ErrorAction Stop; $res += "Removed: $a" }catch{ $res += "Could not remove: $a" } }
    & $script:rmFill; $rmOut.Text = ($res -join "`r`n")
  }catch{ $rmOut.Text='Could not remove: ' + $_.Exception.Message }
})

# ---- BIOS guides (read only) ----
$t20 = New-ToolPage 'BIOS guides'
$biosBox = New-ToolBox $t20 10 10 650 470
$biosBox.Text = (@(
 'MK Tweaks never changes your BIOS. These are steps you do yourself, and names differ between motherboard makers.',
 'To get into the BIOS: Settings > System > Recovery > Advanced startup > Restart now > Troubleshoot > Advanced options > UEFI Firmware Settings.',
 'Before you start: take a photo of each screen before changing it. If you use BitLocker or device encryption, have your recovery key ready.',
 '',
 '1. MEMORY PROFILE (XMP on Intel, EXPO on AMD)',
 'Runs your RAM at its rated speed. Usually the biggest free gain. If the PC fails to start or crashes, turn it off again.',
 '',
 '2. RESIZABLE BAR (also "Above 4G Decoding" and "Re-Size BAR Support")',
 'Lets the processor reach all of the graphics card memory. Helps some games, does little in others. Needs a recent graphics card and UEFI boot.',
 '',
 '3. C-STATES',
 'Turning them off keeps the processor from napping. The gain is tiny, and the PC runs hotter and uses more power. Most people should leave them on.',
 '',
 'Do not change voltages unless you know exactly what they do. A wrong value can damage hardware.') -join "`r`n")
$biosBox.Select(0,0)
# ---- high graphics for story games, and per-game buttons on My games ----
$bHigh = New-Object Windows.Forms.Button; $bHigh.Text='Apply HIGH graphics to the ticked games (for story games)'; $bHigh.Size='650,34'
$bHigh.Location = (New-Object Drawing.Point 10,([int](($t2.Controls | Measure-Object Bottom -Maximum).Maximum) + 20))
$t2.Controls.Add($bHigh)
$bHigh.Add_Click({
  try{
    $ok=0; $msg=@()
    for($k=0;$k -lt $script:games.Count;$k++){ if($gl.GetItemChecked($k)){ try{ Set-Potato $script:games[$k] -1; $ok++ }catch{ $msg += $_.Exception.Message } } }
    if(-not $script:games){ $ps.Text='Click Scan for games first, then tick your story game.' }
    else{ $ps.Text = "High graphics applied to $ok game(s). " + ($msg -join ' ') }
  }catch{ $ps.Text='Could not finish: ' + $_.Exception.Message }
})
function Get-BiosState{
  $L=@('WHAT THIS PC SHOWS RIGHT NOW')
  try{
    $m=@(Get-CimInstance Win32_PhysicalMemory)[0]; $run=[int]$m.ConfiguredClockSpeed; $base=[int]$m.Speed
    $low = if($m.SMBIOSMemoryType -eq 34){5600}else{2666}
    $L += if($run -gt $base){ "Memory profile (XMP/EXPO): ON - running at $run, above the standard $base." } elseif($run -lt $base -or $run -le $low){ "Memory profile (XMP/EXPO): looks OFF - running at $run. Check the speed printed on your RAM." } else { "Memory profile (XMP/EXPO): probably ON - running at $run." }
  }catch{ $L += 'Memory profile: could not read it.' }
  try{
    $smi="$env:SystemRoot\System32\nvidia-smi.exe"; $bar=0
    if(Test-Path $smi){ $x=(& $smi -q -d MEMORY 2>$null | Out-String); $bar=[int][regex]::Match($x,'BAR1 Memory Usage\s+Total\s+:\s+(\d+)').Groups[1].Value }
    $L += if($bar -gt 512){ 'Resizable BAR: ON' } elseif($bar -gt 0){ 'Resizable BAR: OFF' } else { 'Resizable BAR: cannot tell on this graphics card (check GPU-Z or your driver app).' }
  }catch{ $L += 'Resizable BAR: could not read it.' }
  try{ $sb=(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled; $L += if($sb -eq 1){'Secure Boot: ON'}else{'Secure Boot: OFF (Fortnite tournaments need it)'} }catch{ $L += 'Secure Boot: could not read it.' }
  try{ $v=(Get-CimInstance Win32_ComputerSystem).HypervisorPresent -or (@(Get-CimInstance Win32_Processor)[0].VirtualizationFirmwareEnabled); $L += if($v){'CPU virtualization: ON'}else{'CPU virtualization: OFF'} }catch{ $L += 'CPU virtualization: could not read it.' }
  $L += 'C-States: Windows cannot tell. Look in the BIOS.'
  return ($L -join "`r`n")
}
$script:biosGuide=$biosBox.Text; $script:biosDone=$false
$t20.Add_VisibleChanged({ if($t20.Visible -and -not $script:biosDone){ $script:biosDone=$true; $biosBox.Text = (Get-BiosState) + "`r`n`r`n`r`nTHE GUIDE`r`n`r`n" + $script:biosGuide; $biosBox.Select(0,0) } })
# ---------- Side menu + pages ----------
# Pages that hold real content (each is scaled and centered by Fit-Page)
$script:leafPages=@($tHome,$t1,$t9,$t10,$t2,$t11,$t3,$t4,$t5,$t6,$t7,$t13,$t14,$t15,$t8,$t12,$t16,$t17,$t18,$t19,$t20)

# Grouped pages: Games = Game Boost + Game Tools + Potato. Maintenance = Maintenance + Network.
function New-Group($title,$subs){
  $g = New-Object Windows.Forms.Panel; $g.Dock='Fill'; $g.Visible=$false; $g.Text=$title
  $strip = New-Object Windows.Forms.Panel; $strip.Dock='Top'; $strip.Height=(Scale-Px 40)
  $x=10; $w=150; if(@($subs).Count -gt 4){ $w=141 }; if(@($subs).Count -gt 5){ $w=117 }
  foreach($sp in $subs){
    $b = New-Object Windows.Forms.Button; $b.Text=$sp.Text; $b.Tag=@($g,$sp)
    $b.Location=(New-Object Drawing.Point (Scale-Px $x),(Scale-Px 5)); $b.Size=(New-Object Drawing.Size (Scale-Px $w),(Scale-Px 30))
    $b.Add_Click({ param($sd,$e) Show-Sub $sd.Tag[0] $sd.Tag[1] })
    $script:subBtns[$sp.Text]=$b; [void]$strip.Controls.Add($b); $x+=$w+5
    [void]$g.Controls.Add($sp)       # content first, strip last, so the strip docks on top
  }
  $strip.Visible=$false
  [void]$g.Controls.Add($strip)
  $script:subOf[$title]=$subs; $script:curSub[$title]=$subs[0]
  return $g
}
$script:subBtns=@{}; $script:subOf=@{}; $script:curSub=@{}
$gP = New-Group 'Games' @($t9,$t17,$t18,$t10,$t2,$t11)
foreach($q in $t2,$t11){ try{ $script:subBtns[$q.Text].Visible=$false }catch{} }
$mP = New-Group 'Maintenance' @($t7,$t6,$t13,$t14,$t16)
$script:pages=@($tHome,$t1,$gP,$t15,$t3,$t4,$t5,$mP,$t8,$t12,$t19,$t20)
$script:navBtns=@{}
function Show-Sub($cont,$sub){
  foreach($q in $script:subOf[$cont.Text]){ $q.Visible = ($q -eq $sub) }
  $script:curSub[$cont.Text]=$sub
  Fit-Page $sub
  foreach($q in $script:subOf[$cont.Text]){ try{ if($q -eq $sub){ $script:subBtns[$q.Text].BackColor=$cAcc } else { $script:subBtns[$q.Text].BackColor=$cSurf2 } }catch{} }
  try{ if($sub -eq $t17){ Fill-Games } }catch{}
  try{ if($sub -eq $t18){ Fill-BoostGames } }catch{}
  try{ if($sub -eq $t2){ Update-PotatoNotice } }catch{}
  try{ if($sub -eq $t9){ Rebuild-List } }catch{}
  try{ if($sub -eq $t11){ $fnB1.PerformClick(); Rebuild-FnNet } }catch{}
  try{ if($sub -eq $t10){ Fill-ResBox } }catch{}
  try{ if($sub -eq $t14){ Fill-StretchBox } }catch{}
}
function Show-Page($pg){
  foreach($q in $script:pages){ $q.Visible = ($q -eq $pg) }
  if($script:subOf.ContainsKey($pg.Text)){ Show-Sub $pg $script:curSub[$pg.Text] } else { Fit-Page $pg }
  foreach($q in $script:pages){ try{ $nb=$script:navBtns[$q.Text]; if($q -eq $pg){ $nb.BackColor=$cAcc } else { $nb.BackColor=$cSurf } }catch{} }
  try{ if($pg -eq $t1){ Rebuild-List } }catch{}
  try{ if($pg -eq $t12){ $chB.PerformClick() } }catch{}
  try{ if($pg -eq $t8){ $tm.Start(); if(-not $sysTxt.Text){ $sysBtn.PerformClick() } } else { $tm.Stop() } }catch{}
  try{ if($pg -eq $t15){ $ctT.Start(); $ctFast.Start() } else { $ctT.Stop(); $ctFast.Stop() } }catch{}
}

# ---------- UI v2: plain names, a grouped menu, a header on every page (looks and navigation only; no behaviour changes) ----------
$script:curPage=$null
$script:pageInfo=@{}
$script:navItems=@(); $script:navHeads=@(); $script:navList=$null
$script:SubFriendly=@{ 'Game Boost'='Quick boost'; 'Game Tools'='Game tools'; 'Potato'='Low graphics'; 'Fortnite'='Fortnite'; 'Maintenance'='Cleanup'; 'Network'='Network and ping'; 'Health'='Health check'; 'Devices'='Devices and screens'; 'Apps'='Game apps' }
function Set-PageInfo($key,$title,$desc){ $script:pageInfo[$key]=@($title,$desc) }
$hdrP = New-Object Windows.Forms.Panel; $hdrP.Dock='Top'; $hdrP.Height=(Scale-Px 80)
$hdrT = New-Object Windows.Forms.Label; $hdrT.Location=(New-Object Drawing.Point (Scale-Px 24),(Scale-Px 8)); $hdrT.Size=(New-Object Drawing.Size (Scale-Px 760),(Scale-Px 32)); $hdrT.Anchor='Top,Left'; $hdrT.Font=New-Object Drawing.Font('Segoe UI Semibold',16)
$hdrD = New-Object Windows.Forms.Label; $hdrD.Location=(New-Object Drawing.Point (Scale-Px 24),(Scale-Px 42)); $hdrD.Size=(New-Object Drawing.Size (Scale-Px 760),(Scale-Px 34)); $hdrD.Anchor='Top,Left'
$hdrLine = New-Object Windows.Forms.Panel; $hdrLine.Dock='Bottom'; $hdrLine.Height=1
[void]$hdrP.Controls.Add($hdrT); [void]$hdrP.Controls.Add($hdrD); [void]$hdrP.Controls.Add($hdrLine)
# keep the title and description as wide as the header, so long descriptions wrap instead of running off the edge
$hdrP.Add_Resize({ try{ $w=[math]::Max(100,$hdrP.ClientSize.Width-(Scale-Px 48)); $hdrT.Width=$w; $hdrD.Width=$w }catch{} })
function Update-Header{
  try{
    $pg=$script:curPage; if(-not $pg){ return }
    $key=$pg; if($script:subOf.ContainsKey($pg.Text)){ $key=$script:curSub[$pg.Text] }
    $info=$script:pageInfo[$key]; if(-not $info){ $info=@($pg.Text,'') }
    $hdrT.Text=$info[0]; $hdrD.Text=$info[1]
    if($key -eq $t1 -and $script:cat){ $hdrT.Text=$script:cat + ' tweaks' }
  }catch{}
}
function Set-NavSide($side){
  $script:navSide=$side
  foreach($nb in $script:navItems){ if($nb.Tag.Side){ $nb.Visible = ($nb.Tag.Side -eq $side) } }
  if($script:navSettings){ $script:navSettings.Top = $script:navEnd[$side]; if($script:navHelp){ $script:navHelp.Top = $script:navSettings.Bottom } }
  if(-not $cAcc){ return }
  foreach($b in $script:navToggle){ $on=($b.Tag -eq $side); $b.BackColor=$(if($on){ $cAcc }else{ $cSurf2 }); $b.ForeColor=$cText }
}
function Update-NavSelection{
  try{
    $pg=$script:curPage; if(-not $pg){ return }
    $cs=$null; if($script:subOf.ContainsKey($pg.Text)){ $cs=$script:curSub[$pg.Text] }
    foreach($nb in $script:navItems){
      $t=$nb.Tag
      $sel = ($t.Page -eq $pg) -and (-not $t.Sub -or $t.Sub -eq $cs) -and ($pg -ne $t1 -or "$($t.Cat)" -eq "$($script:cat)")
      $t.Sel=$sel
      if($sel -and $t.Side -and $t.Side -ne $script:navSide){ Set-NavSide $t.Side }
      $nb.BackColor=$(if($sel){ $cSurf2 } else { $cSurf })
      $nb.ForeColor=$(if($sel){ $cText } else { $cNavTxt })
      $nb.Invalidate()
    }
  }catch{}
}
# ---- beginner tutorial, written so anyone can follow it ----
function Show-Tutorial{
  $steps=@(
    @('Welcome!', "MK Tweaks helps your PC run games better.`n`nNothing changes until you click something.`n`nThis short tour shows you how it works."),
    @('Step 1: Stay safe', "Before you change things, click Home. Then click Create restore point at the bottom.`n`nA restore point is like a save game for your PC. If something goes wrong, you can go back to it."),
    @('Step 2: Switches', "Each card has a switch.`n`nSwitch ON = the change is made.`nSwitch OFF = the change is taken back.`n`nRead the card first."),
    @('Step 3: Colors', "Green (Safe) = fine for most people.`nYellow (Caution) = read the warning first.`nOrange (Advanced) = usually not needed.`nRed (Danger) = can break things. If you are not sure, leave it off."),
    @('Step 4: The menu', "The menu is on the left.`n`nTweaks = changes to your PC.`nTools = things that help you play, like My games, Game booster and Controller."),
    @('Step 5: Your games', "Click Tools, then My games.`n`nClick a game picture. LOW makes the game run faster. HIGH makes it look better.`n`nClose the game first. 'Put my settings back' undoes it."),
    @('Tools: play better', "My games: change how a game looks.`nGame booster: close stuff while you play.`nQuick boost: one-click game fixes.`nController: see your sticks and buttons.`nFPS test: check if a change helped.`nClose apps: shut what you do not need."),
    @('Tools: fix and check', "Network and ping: why are you lagging?`nHealth check: is your PC OK? (changes nothing)`nCleanup: throw out junk files.`nDevices and screens: old gadgets, monitor checks.`nDiscord, Epic, NVIDIA: tidy them up.`nMy PC info: what is inside your PC."),
    @('Tweaks: the other pages', "Background services: turn off helpers you do not use.`nStartup apps: what opens when your PC turns on.`nRemove built-in apps: delete Windows extras.`nBIOS guides: what is already on, and how to change it."),
    @('All done!', "Start small. Turn on one or two Safe switches, then play a game.`n`nSomething wrong? Click Home, then Undo all changes.`n`nYou can see this tour again with 'How to use this app'.")
  )
  $script:tutAt=0
  $w=New-Object Windows.Forms.Form; $w.Text='How to use MK Tweaks'; $w.ClientSize='600,400'; $w.StartPosition='CenterParent'; $w.FormBorderStyle='FixedDialog'; $w.MaximizeBox=$false; $w.MinimizeBox=$false
  $w.BackColor=[Drawing.Color]::FromArgb(8,8,11); $w.ForeColor=[Drawing.Color]::White; try{ $w.Icon=$script:AppIcon }catch{}
  $head=New-Object Windows.Forms.Label; $head.Location='30,22'; $head.Size='540,44'; $head.Font=New-Object Drawing.Font('Segoe UI',19,[Drawing.FontStyle]::Bold)
  $body=New-Object Windows.Forms.Label; $body.Location='32,82'; $body.Size='536,240'; $body.Font=New-Object Drawing.Font('Segoe UI',13)
  $num=New-Object Windows.Forms.Label; $num.Location='30,352'; $num.Size='110,24'
  $skip=New-Object Windows.Forms.Button; $skip.Text='Skip it all'; $skip.Location='140,344'; $skip.Size='100,38'; $skip.DialogResult='Cancel'
  $back=New-Object Windows.Forms.Button; $back.Text='Back'; $back.Location='362,344'; $back.Size='76,38'
  $next=New-Object Windows.Forms.Button; $next.Location='446,344'; $next.Size='124,38'
  $part=New-Object Windows.Forms.Button; $part.Text='Skip this part'; $part.Location='248,344'; $part.Size='106,38'
  # where each part starts: basics, tools, other pages, the end
  $script:tutParts=@(4,6,7,($steps.Count-1))
  $part.Add_Click({ $to=@($script:tutParts | Where-Object{ $_ -gt $script:tutAt })[0]; if($null -ne $to){ $script:tutAt=$to; & $show } else { $w.Close() } })
  foreach($bt in $part,$skip,$back,$next){ $bt.FlatStyle='Flat'; $bt.BackColor=[Drawing.Color]::FromArgb(34,38,54) }
  $next.BackColor=[Drawing.Color]::FromArgb(0,132,255)
  $show={ $head.Text=$steps[$script:tutAt][0]; $body.Text=$steps[$script:tutAt][1]; $num.Text="$($script:tutAt+1) of $($steps.Count)"; $back.Enabled=($script:tutAt -gt 0); $next.Text=$(if($script:tutAt -eq $steps.Count-1){'Finish'}else{'Next'}) }
  $next.Add_Click({ if($script:tutAt -ge $steps.Count-1){ $w.Close() } else { $script:tutAt++; & $show } })
  $back.Add_Click({ if($script:tutAt -gt 0){ $script:tutAt--; & $show } })
  $w.Controls.AddRange(@($head,$body,$num,$skip,$part,$back,$next)); $w.CancelButton=$skip
  & $show
  [void]$w.ShowDialog(); $w.Dispose()
  try{ Remove-Item -LiteralPath "$env:APPDATA\MK-Tweaks-tips.txt" -ErrorAction SilentlyContinue }catch{}
}
$script:pageTips=@{
  'Home'="1. Top: type to search.`n2. Middle: cards. Flip a switch to turn one on or off.`n3. Bottom: Undo all, and Create restore point."
  'Tweaks'="1. These cards are one kind of change only.`n2. Read a card, then flip its switch.`n3. Flip it back to undo."
  'My games'="1. Click a game picture.`n2. LOW = faster. HIGH = prettier.`n3. 'Put my settings back' undoes it."
  'Game booster'="1. Pick your game at the top.`n2. Check the apps to close.`n3. Press Turn booster ON."
  'Quick boost'="1. Pick the game fixes you want.`n2. Press Preview to see them first.`n3. Then apply."
  'Controller'="1. Pick Xbox or PS5.`n2. Move your sticks and press buttons to watch them.`n3. Use the dead zone helper if a stick drifts."
  'FPS test and compare'="1. Measure your FPS before a change.`n2. Make the change.`n3. Measure again and compare."
  'Close apps'="1. Press Show my apps.`n2. Check what you do not need.`n3. Press Close checked apps."
  'Network and ping'="1. Run a test to find the lag.`n2. Read what it says.`n3. Try one fix at a time."
  'Health check'="1. These only look at your PC.`n2. Nothing here changes it."
  'Cleanup'="1. These throw away junk files.`n2. Your own files are not touched."
  'Devices and screens'="1. Clear out old unplugged gadgets.`n2. Check your screens are set right."
  'Discord, Epic, NVIDIA'="1. Tidies apps that run beside your game.`n2. Close that app first."
  'My PC info'="1. Shows the parts in your PC.`n2. Save a snapshot before and after changes."
  'Background services'="1. Helpers that run in the background.`n2. Check only ones you understand.`n3. Restore brings them back."
  'Startup apps'="1. Apps that open when your PC turns on.`n2. Turn off ones you do not need.`n3. You can turn them back on."
  'Remove built-in apps'="1. Press Find to list them.`n2. Check only what you never use.`n3. Press Remove."
  'BIOS guides'="1. Top: what is already on.`n2. Below: steps to change things yourself.`n3. This app never changes your BIOS."
}
function Show-PageTip($name){
  try{
    $key = if(@('General','Gaming','Network','Privacy and debloat','Input and devices','Advanced') -contains $name){'Tweaks'}else{$name}
    $text=$script:pageTips[$key]; if(-not $text -or $SnapDir){ return }
    $file="$env:APPDATA\MK-Tweaks-tips.txt"
    $seen=@(); if(Test-Path $file){ $seen=@(Get-Content -LiteralPath $file) }
    if($seen -contains '*' -or $seen -contains $key){ return }
    Add-Content -LiteralPath $file -Value $key
    $w=New-Object Windows.Forms.Form; $w.Text='Quick tip'; $w.ClientSize='480,250'; $w.StartPosition='CenterParent'; $w.FormBorderStyle='FixedDialog'; $w.MaximizeBox=$false; $w.MinimizeBox=$false
    $w.BackColor=[Drawing.Color]::FromArgb(8,8,11); $w.ForeColor=[Drawing.Color]::White; try{ $w.Icon=$script:AppIcon }catch{}
    $head=New-Object Windows.Forms.Label; $head.Text=$name; $head.Location='24,18'; $head.Size='430,36'; $head.Font=New-Object Drawing.Font('Segoe UI',16,[Drawing.FontStyle]::Bold)
    $body=New-Object Windows.Forms.Label; $body.Text=$text; $body.Location='26,64'; $body.Size='430,120'; $body.Font=New-Object Drawing.Font('Segoe UI',12.5)
    $none=New-Object Windows.Forms.Button; $none.Text='No more tips'; $none.Location='24,194'; $none.Size='150,38'; $none.DialogResult='No'
    $ok=New-Object Windows.Forms.Button; $ok.Text='Got it'; $ok.Location='306,194'; $ok.Size='150,38'; $ok.DialogResult='OK'
    foreach($bt in $none,$ok){ $bt.FlatStyle='Flat'; $bt.BackColor=[Drawing.Color]::FromArgb(34,38,54) }; $ok.BackColor=[Drawing.Color]::FromArgb(0,132,255)
    $w.Controls.AddRange(@($head,$body,$none,$ok)); $w.AcceptButton=$ok; $w.CancelButton=$ok
    if($w.ShowDialog() -eq 'No'){ Add-Content -LiteralPath $file -Value '*' }
    $w.Dispose()
  }catch{}
}
function Build-Nav{
  $script:navList = New-Object Windows.Forms.Panel; $script:navList.Dock='Fill'; $script:navList.AutoScroll=$true
  [void]$navP.Controls.Add($script:navList)
  $spec=@(
    @{L='Home'; P=$t1},
    @{S0='Tweaks'; L='General'; P=$t1; Cat='General'},
    @{S0='Tweaks'; L='Gaming'; P=$t1; Cat='Gaming'},
    @{S0='Tweaks'; L='Network'; P=$t1; Cat='Network'},
    @{S0='Tweaks'; L='Privacy and debloat'; P=$t1; Cat='Privacy and debloat'},
    @{S0='Tweaks'; L='Input and devices'; P=$t1; Cat='Input and devices'},
    @{S0='Tweaks'; L='Advanced'; P=$t1; Cat='Advanced'},
    @{S0='Tweaks'; L='Background services'; P=$t3},
    @{S0='Tweaks'; L='Startup apps'; P=$t5},
    @{S0='Tweaks'; L='Remove built-in apps'; P=$t19},
    @{S0='Tweaks'; L='BIOS guides'; P=$t20},
    @{S0='Tools'; L='My games'; P=$gP; S=$t17},
    @{S0='Tools'; L='Game booster'; P=$gP; S=$t18},
    @{S0='Tools'; L='Quick boost'; P=$gP; S=$t9},
    @{S0='Tools'; L='Controller'; P=$t15},
    @{S0='Tools'; L='FPS test and compare'; P=$gP; S=$t10},
    @{S0='Tools'; L='Close apps'; P=$t4},
    @{S0='Tools'; L='Network and ping'; P=$mP; S=$t6},
    @{S0='Tools'; L='Health check'; P=$mP; S=$t13},
    @{S0='Tools'; L='Cleanup'; P=$mP; S=$t7},
    @{S0='Tools'; L='Devices and screens'; P=$mP; S=$t14},
    @{S0='Tools'; L='Discord, Epic, NVIDIA'; P=$mP; S=$t16},
    @{S0='Tools'; L='My PC info'; P=$t8},
    @{L='Settings'; P=$t12}
  )
  $w=(Scale-Px 194); $script:navToggle=@(); $script:navEnd=@{}; $script:navSide='Tweaks'
  $top=(Scale-Px 76); $ys=@{Tweaks=$top; Tools=$top}
  $x=(Scale-Px 10)
  foreach($side in 'Tweaks','Tools'){
    $b=New-Object Windows.Forms.Button; $b.Text=$side; $b.Tag=$side; $b.FlatStyle='Flat'; $b.FlatAppearance.BorderSize=0; $b.Cursor=[Windows.Forms.Cursors]::Hand
    $b.Font=New-Object Drawing.Font('Segoe UI Semibold',9.5)
    $b.Location=(New-Object Drawing.Point $x,(Scale-Px 40)); $b.Size=(New-Object Drawing.Size (Scale-Px 86),(Scale-Px 30))
    $b.Add_Click({ param($sd,$e) Set-NavSide $sd.Tag })
    [void]$script:navList.Controls.Add($b); $script:navToggle += $b; $x += (Scale-Px 88)
  }
  foreach($it in $spec){
    $nb = New-Object Windows.Forms.Button; $nb.Text='   ' + $it.L; $nb.TextAlign='MiddleLeft'
    $y = if($it.S0){ $ys[$it.S0] } elseif($it.L -eq 'Home'){ Scale-Px 4 } else { 0 }
    $nb.Location=(New-Object Drawing.Point 0,$y); $nb.Size=(New-Object Drawing.Size $w,(Scale-Px 30)); $nb.Anchor='Top,Left,Right'
    $nb.Tag=@{Page=$it.P; Sub=$it.S; Cat=$it.Cat; Side=$it.S0; Sel=$false}
    $nb.Add_Click({ param($sd,$e) $tg=$sd.Tag; $script:cat=$tg.Cat; Show-Page $tg.Page; if($tg.Sub){ Show-Sub $tg.Page $tg.Sub }; if($tg.Page -eq $t1){ Rebuild-List; Update-Header; Update-NavSelection }; Show-PageTip $sd.Text.Trim().Replace('  (!)','') })
    $nb.Add_Paint({ param($sd,$e) try{ if($sd.Tag.Sel){ $br=New-Object Drawing.SolidBrush($cAcc); $e.Graphics.FillRectangle($br,0,[int]($sd.Height*0.16),(Scale-Px 4),[int]($sd.Height*0.68)); $br.Dispose() } }catch{} })
    [void]$script:navList.Controls.Add($nb); $script:navItems += $nb
    if($it.S0){ $ys[$it.S0] += (Scale-Px 30) }
    if($it.L -eq 'Settings'){ $script:navSettings=$nb }
    if(-not $script:navBtns.ContainsKey($it.P.Text)){ $script:navBtns[$it.P.Text]=$nb }
  }
  $script:navEnd=@{ Tweaks=($ys.Tweaks + (Scale-Px 8)); Tools=($ys.Tools + (Scale-Px 8)) }
  $h=New-Object Windows.Forms.Button; $h.Text='   How to use this app'; $h.TextAlign='MiddleLeft'; $h.Size=(New-Object Drawing.Size $w,(Scale-Px 30)); $h.Location=(New-Object Drawing.Point 0,0); $h.Cursor=[Windows.Forms.Cursors]::Hand
  $h.Add_Click({ Show-Tutorial }); [void]$script:navList.Controls.Add($h); $script:navHelp=$h
  Set-NavSide 'Tweaks'
}
# Wrap the old page switchers: keep everything they do, then update the header and the menu highlight.
$script:ShowPageOld = ${function:Show-Page}
$script:ShowSubOld  = ${function:Show-Sub}
function Show-Page($pg){ & $script:ShowPageOld $pg; $script:curPage=$pg; Update-Header; Update-NavSelection }
function Show-Sub($cont,$sub){ & $script:ShowSubOld $cont $sub; Update-Header; Update-NavSelection }
function Apply-UiV2{
  $hdrP.BackColor=$cBg; $hdrT.ForeColor=$cText; $hdrT.BackColor=$cBg; $hdrD.ForeColor=$cDim; $hdrD.BackColor=$cBg; $hdrLine.BackColor=$cSurf2
  $script:navList.BackColor=$cSurf
  Set-NavSide $script:navSide
  $script:navHelp.FlatStyle='Flat'; $script:navHelp.FlatAppearance.BorderSize=0; $script:navHelp.BackColor=$cSurf; $script:navHelp.ForeColor=$cNavTxt; $script:navHelp.Font=New-Object Drawing.Font('Segoe UI',10)
  foreach($h in $script:navHeads){ $h.ForeColor=$cDim; $h.BackColor=$cSurf }
  foreach($nb in $script:navItems){
    $nb.FlatStyle='Flat'; $nb.FlatAppearance.BorderSize=0; $nb.FlatAppearance.MouseOverBackColor=$cSurf2; $nb.FlatAppearance.MouseDownBackColor=$cSurf2
    $nb.Cursor=[Windows.Forms.Cursors]::Hand; $nb.Font=New-Object Drawing.Font('Segoe UI',10)
  }
  foreach($k in @($script:subBtns.Keys)){ if($script:SubFriendly.ContainsKey($k)){ $script:subBtns[$k].Text=$script:SubFriendly[$k] } }
  $tHome.BackColor=$cBg; $hmT.ForeColor=$cDim
  foreach($c in $script:homeCards){ $c.BackColor=$cSurf; $c.Controls[0].ForeColor=$cText; $c.Controls[1].ForeColor=$cDim }
  Set-PageInfo $tHome 'What would you like to do?' 'Pick one. Each page explains what it does before you click anything, and most changes can be undone.'
  Set-PageInfo $t1  'All tweaks' 'Flip a switch to turn a tweak on, flip it again to undo it. It happens right away. Click a card to read what it does.'
  Set-PageInfo $t4  'Close apps' 'See what is running and close apps you do not need while you play. Games, launchers and drivers are never closed for you.'
  Set-PageInfo $t9  'Quick boost' 'One click to get Fortnite ready, or choose individual game tweaks. Preview shows every change before it happens.'
  Set-PageInfo $t10 'Game tools' 'Make games use your real graphics card, measure your FPS and stutter before and after a change, and save reports.'
  Set-PageInfo $t2  'Low graphics' 'Lowers game graphics from outside the game for more FPS. Close the game first. A backup is saved next to each file.'
  Set-PageInfo $t11 'Fortnite' 'Fortnite settings, frame limits, network checks, and a report of which server each of your matches was played on.'
  Set-PageInfo $t15 'Controller' 'A live view of your controller as a game sees it, plus your Fortnite controller settings. Move the sticks and pull the triggers to fill in the numbers.'
  Set-PageInfo $t3  'Background services' 'Switch off background Windows services you may not need. Ones that could cause problems are unchecked by default, and you can restore them.'
  Set-PageInfo $t5  'Startup apps' 'Choose which apps start with Windows. Fewer startup apps means a quicker start and less running in the background. You can turn them back on any time.'
  Set-PageInfo $t7  'Cleanup' 'Built-in Windows maintenance. The clean-up buttons delete only caches and crash dumps, never your files.'
  Set-PageInfo $t6  'Network and ping' 'Find out why you are lagging, test your connection, and fix common network problems.'
  Set-PageInfo $t13 'Health check' 'Read-only checks of your PC and a live network monitor. Nothing here changes your PC.'
  Set-PageInfo $t14 'Devices and screens' 'Clean up old unplugged devices, check your screens for refresh-rate clashes, and see how your CPU cores are grouped.'
  Set-PageInfo $t16 'Discord, Epic, NVIDIA' 'Tidy up the apps that run next to your game. These change their settings and clear leftover files, never their program code.'
  Set-PageInfo $t8  'My PC info' 'What your PC is made of and how busy it is right now, plus before-and-after snapshots.'
  Set-PageInfo $t17 'My games' 'Pick a game for tips and one-click Windows game settings.'
  Set-PageInfo $t18 'Game booster' 'Keeps the apps you choose closed while you play.'
  Set-PageInfo $t19 'Remove built-in apps' 'Uninstall apps that came with Windows and that you do not use.'
  Set-PageInfo $t20 'BIOS guides' 'Settings worth checking in your BIOS, with the risks. Read only.'
  Set-PageInfo $t12 'Settings' 'Tray and startup options, and a list of everything this app has changed on your PC.'
  Update-Header; Update-NavSelection
}

# ---------- Busy indicator + background tasks ----------
$busyP = New-Object Windows.Forms.Panel; $busyP.Dock='Bottom'; $busyP.Height=(Scale-Px 26)
$busyBar = New-Object Windows.Forms.ProgressBar; $busyBar.Style='Marquee'; $busyBar.MarqueeAnimationSpeed=30; $busyBar.Visible=$false
$busyBar.Location=(New-Object Drawing.Point (Scale-Px 10),(Scale-Px 5)); $busyBar.Size=(New-Object Drawing.Size (Scale-Px 140),(Scale-Px 16))
$busyL = New-Object Windows.Forms.Label; $busyL.Location=(New-Object Drawing.Point (Scale-Px 160),(Scale-Px 4)); $busyL.Size=(New-Object Drawing.Size (Scale-Px 500),(Scale-Px 20)); $busyL.Text=''
[void]$busyP.Controls.Add($busyBar); [void]$busyP.Controls.Add($busyL)
$script:busyDepth=0
function Set-Busy($on,$msg){
  if($on){ $script:busyDepth++ } else { $script:busyDepth=[math]::Max(0,$script:busyDepth-1) }
  $b=($script:busyDepth -gt 0)
  $busyBar.Visible=$b; $busyL.Text=$(if($b){$msg}else{''}); $f.UseWaitCursor=$b
  [Windows.Forms.Application]::DoEvents()
}
# Runs a block on the UI thread with the busy bar showing. Returns whatever the block returns.
function Invoke-Busy($msg,[scriptblock]$work){
  Set-Busy $true $msg
  try{ return (& $work) } finally { Set-Busy $false '' }
}
# Runs functions on a background thread so the window stays responsive. $done gets (result text, error text).
$script:async=$null
$asyncT = New-Object Windows.Forms.Timer; $asyncT.Interval=250
$asyncT.Add_Tick({
  $a=$script:async; if(-not $a){ $asyncT.Stop(); return }
  if(-not $a.H.IsCompleted){ return }
  $asyncT.Stop(); $script:async=$null
  $out=''; $err=$null
  try{ $out=(($a.PS.EndInvoke($a.H) | Out-String).TrimEnd()); if($a.PS.HadErrors -and -not $out){ $err=$a.PS.Streams.Error[0].ToString() } }catch{ $err=$_.Exception.Message }
  try{ $a.PS.Dispose() }catch{}
  Set-Busy $false ''
  try{ & $a.Done $out $err }catch{}
})
function Start-Async($msg,[string[]]$fns,[string]$call,[scriptblock]$done){
  if($script:async){ return $false }
  $defs=($fns | ForEach-Object{ "function $_ {`n" + (Get-Command $_ -CommandType Function).Definition + "`n}" }) -join "`n"
  $p=[powershell]::Create(); [void]$p.AddScript($defs + "`n" + $call)
  $script:async=@{PS=$p;H=$p.BeginInvoke();Done=$done}
  Set-Busy $true $msg; $asyncT.Start()
  return $true
}
[void]$hostP.Controls.Add($t1)
foreach($pg in @($tHome,$gP,$t15,$t3,$t4,$t5,$mP,$t8,$t12,$t19,$t20)){ [void]$hostP.Controls.Add($pg) }
[void]$hostP.Controls.Add($busyP)
[void]$hostP.Controls.Add($hdrP)
$f.Controls.Add($hostP)
$ttl = New-Object Windows.Forms.Label; $ttl.Text='MK Tweaks'; $ttl.Dock='Top'; $ttl.Height=(Scale-Px 54); $ttl.TextAlign='MiddleCenter'; $ttl.Font=New-Object Drawing.Font('Segoe UI Black',17)
try{
  $hasHist = (New-Object Drawing.Text.InstalledFontCollection).Families.Name -contains 'Segoe UI Historic'
  if($hasHist){
    $ttl.Text = (-join ([char[]](0x16D7,0x16B2,0x20,0x16CF,0x16B9,0x16D6,0x16A8,0x16B2,0x16CB)))
    $ttl.Font = New-Object Drawing.Font('Segoe UI Historic',19,[Drawing.FontStyle]::Bold)
  }
}catch{}$ver = New-Object Windows.Forms.Label; $ver.Text="version $($script:AppVersion)"; $ver.Dock='Bottom'; $ver.Height=(Scale-Px 28); $ver.TextAlign='MiddleCenter'
Build-Nav
[void]$navP.Controls.Add($ttl); [void]$navP.Controls.Add($ver)
$f.Controls.Add($navP)

# When the window is made bigger the whole page is scaled up (buttons, boxes and text) and centered,
# so it fills the screen instead of sitting in the top-left corner.
$script:fitReady=$false
$script:fontCache=@{}
function Get-ScaledFont($family,$size,$style){
  $key="$family|$([math]::Round($size,1))|$style"
  if($script:fontCache.ContainsKey($key)){ return $script:fontCache[$key] }
  $nf=$null; try{ $nf=New-Object Drawing.Font($family,[single]$size,$style) }catch{}
  $script:fontCache[$key]=$nf; return $nf
}
function Set-Stretch($pg){
  $pg.Tag=@{}
  $pg.Add_Resize({ param($sd,$e) Fit-Page $sd })
}
function Fit-Page($pg){
  if(-not $script:fitReady){ return }
  try{
    $tg=$pg.Tag; if(-not $tg){ $tg=@{}; $pg.Tag=$tg }
    if(-not $tg.Geo){
      $geo=@{}; $bw=0; $bh=0
      foreach($x in $pg.Controls){
        $fs=0.0; $ff=$null; $fst=$null
        try{ $fs=[double]$x.Font.Size; $ff=$x.Font.FontFamily.Name; $fst=$x.Font.Style }catch{}
        $geo[$x]=@{L=$x.Left;T=$x.Top;W=$x.Width;H=$x.Height;FS=$fs;FF=$ff;ST=$fst}
        $bw=[math]::Max($bw,$x.Left+$x.Width); $bh=[math]::Max($bh,$x.Top+$x.Height)
      }
      $tg.Geo=$geo; $tg.BW=($bw+10); $tg.BH=($bh+10)
    }
    $cw=$pg.ClientSize.Width; $ch=$pg.ClientSize.Height
    if($cw -le 0 -or $ch -le 0){ return }
    # $r = extra growth on top of the screen's DPI scale. Use only about 45% of the spare room, never more than 1.4 times.
    $dp=$script:dpi
    $r=[math]::Min(($cw-2)/($tg.BW*$dp),($ch-2)/($tg.BH*$dp))
    $r=[math]::Max(1.0,$r); $r=[math]::Round([math]::Min(1.0+($r-1.0)*0.45,1.4),2)
    $sc=[math]::Round($dp*$r,3)   # pixel scale. Fonts are in points, so they already follow the DPI and only need $r.
    $sig="$sc|$cw|$ch"; if($tg.Last -eq $sig){ return }; $tg.Last=$sig
    $ox=[int][math]::Max(0,($cw-$tg.BW*$sc)/2); $oy=[int][math]::Max(0,($ch-$tg.BH*$sc)/2)
    $pg.SuspendLayout()
    foreach($x in $pg.Controls){
      $g=$tg.Geo[$x]; if(-not $g){ continue }
      $x.SetBounds([int]($ox+$g.L*$sc),[int]($oy+$g.T*$sc),[int]($g.W*$sc),[int]($g.H*$sc))
      if($g.FS -gt 0 -and $g.FF){ $nf=Get-ScaledFont $g.FF ($g.FS*$r) $g.ST; if($nf){ $x.Font=$nf } }
    }
    $pg.ResumeLayout()
  }catch{}
}
foreach($pg in $script:leafPages){ if($script:cardOk -and $pg -eq $t1){ continue }; try{ Set-Stretch $pg }catch{} }

# ---------- Dark theme (looks only; changes no behaviour) ----------
$cBg=[Drawing.Color]::FromArgb(0,0,0); $cSurf=[Drawing.Color]::FromArgb(9,9,12); $cSurf2=[Drawing.Color]::FromArgb(24,26,34)
$cText=[Drawing.Color]::FromArgb(232,235,242); $cDim=[Drawing.Color]::FromArgb(138,146,164); $cAcc=[Drawing.Color]::FromArgb(0,132,255); $cNavTxt=[Drawing.Color]::FromArgb(196,202,216)
function Set-Round($c){
  try{
    $apply = { param($s3,$e3) try{ $w=$s3.Width; $h=$s3.Height; if($w -gt 24 -and $h -gt 14){ $gp=New-Object Drawing.Drawing2D.GraphicsPath; $d=14; $gp.AddArc(0,0,$d,$d,180,90); $gp.AddArc($w-$d,0,$d,$d,270,90); $gp.AddArc($w-$d,$h-$d,$d,$d,0,90); $gp.AddArc(0,$h-$d,$d,$d,90,90); $gp.CloseFigure(); $s3.Region=(New-Object Drawing.Region($gp)) } }catch{} }
    $c.Add_SizeChanged($apply); & $apply $c $null
  }catch{}
}function Set-Theme($c){
  foreach($x in $c){
    try{
      if($x -is [Windows.Forms.Button]){ $x.FlatStyle='Flat'; $x.FlatAppearance.BorderSize=0; $x.BackColor=$cSurf2; $x.ForeColor=$cText; $x.FlatAppearance.MouseOverBackColor=$cAcc; try{ $x.Cursor=[Windows.Forms.Cursors]::Hand }catch{}; Set-Round $x }
      elseif($x -is [Windows.Forms.CheckedListBox]){ $x.BackColor=$cSurf; $x.ForeColor=$cText; $x.BorderStyle='None' }
      elseif($x -is [Windows.Forms.ListBox]){ $x.BackColor=$cBg; $x.ForeColor=$cText; $x.BorderStyle='None' }
      elseif($x -is [Windows.Forms.TextBox]){ $x.BackColor=$cSurf; $x.ForeColor=$cText; $x.BorderStyle='FixedSingle' }
      elseif($x -is [Windows.Forms.ComboBox]){ $x.FlatStyle='Flat'; $x.BackColor=$cSurf2; $x.ForeColor=$cText }
      elseif($x -is [Windows.Forms.Label]){ $x.ForeColor=$cText; $x.BackColor=[Drawing.Color]::Transparent }
      elseif($x -is [Windows.Forms.Panel]){ $x.BackColor=$cBg; $x.ForeColor=$cText }
    }catch{}
    if($x.Controls -and $x.Controls.Count){ Set-Theme $x.Controls }
  }
}
try{
  $f.BackColor=$cBg; $f.ForeColor=$cText; $f.Font=New-Object Drawing.Font('Segoe UI',9)
  Set-Theme $script:pages
  $busyP.BackColor=$cSurf; $busyL.ForeColor=$cText; $busyL.BackColor=$cSurf
  $navP.BackColor=$cSurf; $ttl.ForeColor=$cText; $ttl.BackColor=$cSurf; $ver.ForeColor=$cDim; $ver.BackColor=$cSurf
  foreach($k in @($script:navBtns.Keys)){ try{ $nb=$script:navBtns[$k]; $nb.FlatStyle='Flat'; $nb.FlatAppearance.BorderSize=0; $nb.BackColor=$cSurf; $nb.ForeColor=$cText; $nb.FlatAppearance.MouseOverBackColor=$cSurf2; try{ $nb.Cursor=[Windows.Forms.Cursors]::Hand }catch{}; try{ $nb.Font=New-Object Drawing.Font('Segoe UI',10) }catch{} }catch{} }
}catch{}
# ---- the older pages get the same card look: each section of a page sits on its own rounded card ----
function Add-SectionCards($page){
  try{ [Windows.Forms.Panel].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic').SetValue($page,$true,$null) }catch{}
  $page.Add_Paint({
    param($sd,$pe)
    try{
      $items=@($sd.Controls | Where-Object{ $_.Visible -and $_.Width -gt 0 -and $_.Height -gt 0 } | Sort-Object Top,Left)
      if(-not $items.Count){ return }
      $x1=($items | Measure-Object Left -Minimum).Minimum - 10
      $x2=($items | Measure-Object Right -Maximum).Maximum + 10
      $secs=New-Object Collections.ArrayList; $cur=$null
      foreach($c in $items){
        $isLabel = ($c -is [Windows.Forms.Label]) -and $c.Text
        if($null -eq $cur -or ($isLabel -and $cur.Body -and $c.Top -ge ($cur.Bottom + 4))){
          $cur=@{ Top=$c.Top; Bottom=$c.Bottom; Body=$false }; [void]$secs.Add($cur)
        }
        if($c.Bottom -gt $cur.Bottom){ $cur.Bottom=$c.Bottom }
        if(-not ($c -is [Windows.Forms.Label])){ $cur.Body=$true }
      }
      $g=$pe.Graphics; $g.SmoothingMode='AntiAlias'
      $fill=New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(7,7,10))
      $pen=New-Object Drawing.Pen ([Drawing.Color]::FromArgb(34,36,48))
      for($i=0;$i -lt $secs.Count;$i++){
        $top=$secs[$i].Top - 8; $bot=$secs[$i].Bottom + 8
        if($i -gt 0){ $top=[math]::Max($top,[int](($secs[$i-1].Bottom + $secs[$i].Top)/2) + 2) }
        if($i -lt $secs.Count-1){ $bot=[math]::Min($bot,[int](($secs[$i].Bottom + $secs[$i+1].Top)/2) - 2) }
        $d=16; $w=$x2-$x1; $h=$bot-$top
        if($h -le $d -or $w -le $d){ continue }
        $path=New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc($x1,$top,$d,$d,180,90); $path.AddArc($x1+$w-$d,$top,$d,$d,270,90)
        $path.AddArc($x1+$w-$d,$top+$h-$d,$d,$d,0,90); $path.AddArc($x1,$top+$h-$d,$d,$d,90,90); $path.CloseFigure()
        $g.FillPath($fill,$path); $g.DrawPath($pen,$path); $path.Dispose()
      }
      $fill.Dispose(); $pen.Dispose()
    }catch{}
  })
  $page.Add_Scroll({ param($sd,$e) $sd.Invalidate($true) })
  $page.Add_MouseWheel({ param($sd,$e) $sd.Invalidate($true) })
  $page.Add_Resize({ param($sd,$e) $sd.Invalidate($true) })
}
foreach($pg2 in @($t10,$t2,$t11,$t3,$t4,$t5,$t6,$t7,$t13,$t14,$t8,$t12,$t16,$t17,$t18,$t19,$t20)){ try{ Add-SectionCards $pg2 }catch{} }
$script:fitReady=$true
try{ Apply-UiV2 }catch{ try{ Write-Log ('UI styling failed: ' + $_.Exception.Message) }catch{} }
try{ Show-Page $t1 }catch{}
try{ Update-PotatoNotice }catch{}
$script:games=@()
# The checks below take a few seconds, so they run right after the window appears instead of before it.
$script:s0 = $s.Text
$s.Text = 'Checking which tweaks are already on...'
$firstT = New-Object Windows.Forms.Timer; $firstT.Interval=30
$firstT.Add_Tick({
  $firstT.Stop()
  try{ Refresh-Status }catch{ $s.Text = 'Could not check which tweaks are already on: ' + $_.Exception.Message }
  try{ $pn=@(Get-Pending); if($pn.Count){ $s.Text='RESTART STILL NEEDED (use Restart, not Shut down) for: ' + ($pn -join '; ') } }catch{}
  try{
    $lost=@(Get-LostTweaks)
    if($lost.Count){
      Rebuild-List
      $keep = if($s.Text -like 'RESTART STILL*'){ '   ' + $s.Text } else { '' }
      $s.Text = "WINDOWS (OR AN UPDATE) PUT BACK $($lost.Count) TWEAK(S) YOU APPLIED BEFORE: " + ($lost -join '; ') + '. They are checked for you. Click Apply selected to turn them on again.' + $keep
    }
  }catch{}
  if($s.Text -eq 'Checking which tweaks are already on...'){ $s.Text = $script:s0 }
  if(-not $f.Visible){ Set-Quiet $true }
})
$firstT.Start()
# ---------- System tray ----------
$script:startedInTray = [bool]$Tray
$script:reallyExit = $false; $script:trayTold = $false
$trayIcon = New-Object Windows.Forms.NotifyIcon
$trayIcon.Icon = $(if ($script:AppIcon) { $script:AppIcon } else { [Drawing.SystemIcons]::Application }); $trayIcon.Text = 'MK Tweaks'
# The launcher starts PowerShell hidden, and Windows can apply that to the first window too, so ask for it outright.
function Force-Visible{
  try{
    if(-not ('PCT.Show' -as [type])){ Add-Type -Namespace PCT -Name Show -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h,int c);' }
    [void][PCT.Show]::ShowWindow($f.Handle,5); [void]$f.Activate()
  }catch{}
}
function Show-MainWindow{ Set-Quiet $false; $f.Show(); $f.WindowState='Normal'; $f.ShowInTaskbar=$true; Force-Visible; $f.BringToFront() }
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
[void]$trayMenu.Items.Add('Open MK Tweaks',$null,{ Show-MainWindow })
[void]$trayMenu.Items.Add('Exit',$null,{ $script:reallyExit=$true; $f.Close() })
$trayIcon.ContextMenuStrip = $trayMenu
$trayIcon.Add_DoubleClick({ Show-MainWindow })
$trayIcon.Visible = ($trayCb.Checked -or $script:startedInTray)
$f.Add_FormClosing({
  param($sd,$e)
  if(-not $script:reallyExit -and $trayCb.Checked -and $e.CloseReason -eq 'UserClosing'){
    $e.Cancel=$true; $f.Hide(); Set-Quiet $true
    if(-not $script:trayTold){ $script:trayTold=$true; try{ $trayIcon.ShowBalloonTip(3000,'MK Tweaks','Still running in the tray. Right-click the icon and choose Exit to quit.',[Windows.Forms.ToolTipIcon]::Info) }catch{} }
  }
})
$f.Add_FormClosed({ try{ $trayIcon.Visible=$false; $trayIcon.Dispose() }catch{} })
if($script:startedInTray){ $f.Add_Shown({ $f.Hide() }) } else { $f.Add_Shown({ Force-Visible }) }
# a second launch signals here: bring the window back
$showT = New-Object Windows.Forms.Timer; $showT.Interval=700
$showT.Add_Tick({ try{ if($script:showEv.WaitOne(0)){ Show-MainWindow } }catch{} })
$showT.Start()
# keep the Program Files copy (used by Start with Windows) current
try{
  $instExe=Join-Path $instDir 'PC-Tweaker.exe'; $curExe=$env:OPTIMIZEV1_EXE
  if((Get-StartupTask) -and $curExe -and (Test-Path -LiteralPath $instExe) -and ($curExe -ne $instExe)){
    if((Get-FileHash -LiteralPath $curExe).Hash -ne (Get-FileHash -LiteralPath $instExe).Hash){ Copy-Item -LiteralPath $curExe -Destination $instExe -Force; Write-Log 'Updated the Program Files copy used by Start with Windows' }
  }
}catch{}
# ---- plain words: swap the technical wording on screen ----
$script:plain=@{
 'Undo all changes'='Undo everything'; 'Create restore point'='Make a safety save'; 'Refresh desktop'='Refresh screen'; 'Open log'='See history'
 'Flip a switch to turn a tweak on or off. Click a card to read what it does. Read the warning before anything marked Caution, Advanced or Danger.'='Switch on = change made. Switch off = taken back. Click a card to read about it. Be careful with anything not marked Safe.'
 'Apply selected boosts'='Do the checked ones'; 'Undo highlighted tweak'='Undo the clicked one'; 'Check all safe ones'='Check the safe ones'
 'OPTIMIZE FOR FORTNITE'='GET FORTNITE READY'; 'Preview what it will do'='Show me first'
 'One click: applies the game tweaks that are not on yet, drops Fortnite graphics to the lowest level, and closes overlays. Preview first - it lists every single change before anything happens.'='One button: turns on game fixes, lowers Fortnite graphics and closes pop-ups. Press Show me first to see the list.'
 '1. Run a game on your real graphics card. Many laptops and PCs with two graphics chips run games on the weak one by accident. This is a normal Windows setting and can be undone.'='1. Use your strong graphics card. Some PCs run games on the weak one by mistake. You can undo this.'
 'Fortnite: use high-performance GPU'='Fortnite: use strong graphics card'; 'Undo GPU settings'='Undo graphics card choice'
 '2. Frame-time recorder: measures your real FPS and stutter during a match, before and after tweaks. It needs the free PresentMon console program (download it once yourself, then point to it here).'='2. FPS test: record before a change, then after, then compare. It needs a free tool called PresentMon that you download yourself.'
 '3. Reports and fixes (they only read information, except Re-apply potato):'='3. Reports about your PC:'
 'Boot time report'='How fast it starts'; 'GPU monitor (NVIDIA)'='Watch graphics card'; 'Re-apply potato'='Low graphics again'
 'Disable selected'='Turn off checked'; 'Restore services'='Turn them back on'
 'Click a service to see what it does and what happens if you switch it off. Ticked ones are safe to stop. Unticked ones can break something, so they are off by default.'='These are helpers running in the background. Click one to read about it. Checked ones are safe to turn off.'
 'Disable'='Turn off'; 'Enable'='Turn on'
 'Check apps that launch at boot, then disable them. You can turn them back on any time. Do not disable drivers, audio, mouse or antivirus entries.'='These open when your PC turns on. Check the ones you do not need, then Turn off. Leave sound, mouse and antivirus ones alone.'
 'Ping test (type a server IP or website):'='Test your connection (type a website):'; 'Run ping test'='Test it'
 'DNS speeds up website lookups and game logins. It does not lower in-game ping much.'='DNS is the internet phone book. A faster one loads sites quicker. It does not change game ping much.'
 'Cloudflare DNS'='Use Cloudflare'; 'Google DNS'='Use Google'; 'Reset to automatic'='Put it back to normal'; 'Compare DNS speeds'='Which is fastest?'
 'Renew IP address'='Reconnect internet'; 'Reset network stack (restart needed)'='Fix broken internet (then restart)'; 'Test Fortnite regions (approximate)'='Which Fortnite region is closest?'
 'Bufferbloat check'='Lag when others download?'; 'MTU check'='Packet size check'; 'Router checklist'='Router tips'
 'Built-in Windows maintenance. TRIM and the file check use tools Windows already has. The clean-up buttons delete only caches and crash dumps, never your files.'='Tune-ups and junk cleaning. Your own files are never deleted.'
 'Run TRIM on SSDs'='Tidy up fast drives (SSD)'; 'Check Windows files (SFC)'='Check Windows for damage'; 'Clear shader cache'='Clear graphics leftovers'; 'Clear crash dumps and thumbnails'='Clear crash junk'; 'Defragment hard drives (never SSDs)'='Tidy old hard drives'; 'Repair Windows image (DISM)'='Repair Windows'
 'Read-only checks. Nothing here changes your PC. The network monitor only sends small ping packets.'='These only look. Nothing here changes your PC.'
 'Stability check'='Has it been crashing?'; 'Driver and BIOS'='Driver and BIOS age'; 'Frame history'='Past FPS tests'; 'Interrupt (MSI) report'='Deep hardware report'
 'Scan for ghost devices'='Find old gadgets'; 'Remove input ghosts (safe)'='Remove old controllers and mice (safe)'; 'Remove all ghosts'='Remove all old gadgets'
 'Check my screens'='Check my screens'; 'Show core pinning guide'='Show processor guide'
 'Fortnite input settings (read-only)'='See Fortnite controller settings'; 'Controller delay checklist'='Less delay: things to do'; 'Controller delay: apply the safe settings (one click)'='Less delay: do the safe ones for me'; 'Dead zone and trigger helper (hands off the controller for 4 seconds)'='Stick drift check (do not touch it for 4 seconds)'
 'Save BEFORE snapshot'='Save how it is now'; 'Compare to now'='What changed since?'; 'PC health check'='Is my PC OK?'
 'Keep running in the system tray when I close the window (needed for Fortnite auto re-apply)'='Keep running by the clock when I close the window'
 'Start MK Tweaks with Windows, hidden in the tray (no permission prompt at sign-in)'='Start MK Tweaks when my PC turns on (hidden by the clock)'
 'Record a session report each time Fortnite runs (keep this app open; tray is fine)'='Make a report after each Fortnite session'
 'Get apps ready for Fortnite'='Get my apps ready to play'; 'Check for overlays'='Find pop-ups over games'; 'Hardware acceleration: on / off'='Use graphics card: on / off'
 'Find which of these are installed'='Show what I have'; 'Remove the ticked apps'='Remove the checked apps'
 'Overlays and helpers: tick the ones to END while the booster is on. Windows or the app brings them back later.'='Pop-ups and helpers: check the ones to shut while you play. They come back later.'
 'Tick the apps you want CLOSED while you play. Ones hiding by the clock are ended too. Save your work first. Nothing is uninstalled.'='Check the apps you want shut while you play. Save your work first. Nothing is deleted.'
 'Use my big graphics card (pick .exe)'='Use my strong graphics card'
}
function Set-PlainWords($c){
  foreach($k in $c.Controls){
    if($k -is [Windows.Forms.Label] -or $k -is [Windows.Forms.ButtonBase]){ $new=$script:plain["$($k.Text)"]; if($new){ $k.Text=$new } }
    Set-PlainWords $k
  }
}
foreach($pg in $script:leafPages){ Set-PlainWords $pg }
Set-PageInfo $t1  'All tweaks' 'Switch on to make a change. Switch off to take it back.'
Set-PageInfo $t3  'Background services' 'Turn off helpers you do not use. You can turn them back on.'
Set-PageInfo $t4  'Close apps' 'Shut the apps you do not need while you play.'
Set-PageInfo $t5  'Startup apps' 'Pick what opens when your PC turns on.'
Set-PageInfo $t6  'Network and ping' 'Find out why you lag, and try fixes.'
Set-PageInfo $t7  'Cleanup' 'Throw out junk and tune up your PC.'
Set-PageInfo $t8  'My PC info' 'What is inside your PC and how hard it is working.'
Set-PageInfo $t9  'Quick boost' 'Game fixes in one place.'
Set-PageInfo $t10 'FPS test and compare' 'See if a change really helped.'
Set-PageInfo $t12 'Settings' 'How this app behaves.'
Set-PageInfo $t13 'Health check' 'Is your PC OK? These only look.'
Set-PageInfo $t14 'Devices and screens' 'Old gadgets and monitor checks.'
Set-PageInfo $t15 'Controller' 'See your sticks and buttons live.'
Set-PageInfo $t16 'Discord, Epic, NVIDIA' 'Tidy the apps that run next to your game.'
Set-PageInfo $t17 'My games' 'Pick a game, then make it faster or prettier.'
Set-PageInfo $t18 'Game booster' 'Shut extra stuff while you play.'
Set-PageInfo $t19 'Remove built-in apps' 'Delete Windows extras you never use.'
Set-PageInfo $t20 'BIOS guides' 'What is already on, and how to change the rest.'
$f.Add_Shown({
  if($script:startedInTray -or $SnapDir){ return }
  $flag="$env:APPDATA\MK-Tweaks-tutorial.txt"
  if(-not (Test-Path $flag)){ try{ Set-Content -LiteralPath $flag -Value 'seen'; Show-Tutorial }catch{} }
  Show-PageTip 'Home'
})
[Windows.Forms.Application]::Run($f)
