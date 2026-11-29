# StatusBar
Transparent macOS-style system monitor bar for Windows 11: CPU, GPU, RAM, LAN, disk, Wi-Fi, top process, uptime and clock. Click-through to Task Manager, no install needed.

STATUS BAR  (v4.1)
==================
START:    double-click StatusBar.exe   (nothing else is needed)
CLOSE:    right-click the bar -> Exit status bar
OPTIONS:  right-click the bar -> text size, alignment, position, always on top, autostart

Put StatusBar.exe in a permanent folder first (for example C:\Tools\StatusBar),
THEN use "Add to autostart" from the right-click menu. If you move the exe later,
choose "Add to autostart" again.

CLICKING:
  CPU / GPU / RAM / DISK / TOP / PROC / UP  -> opens Task Manager
  LAN / NET                                 -> opens Windows network settings

LOGO:
  Save your logo as  logo.png  (or logo.jpg)  in the SAME folder as StatusBar.exe
  (or in %APPDATA%\StatusBar). Transparent PNG with white/light artwork works best.
  Restart the bar to see it.

SAVED CHOICES:  %APPDATA%\StatusBar\settings.json   (delete it to reset)

IF THE BAR IS NOT AT THE VERY TOP / LEAVES A GAP:
  A previous copy that was force-closed can leave an empty reserved strip.
  Close the bar, press Ctrl+Shift+Esc, find "Windows Explorer", click Restart,
  then start StatusBar.exe again. (Signing out and in also works.)
  Always close the bar with right-click -> Exit rather than End Task.
