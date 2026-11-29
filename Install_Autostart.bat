@echo off
rem Makes the status bar start automatically when you log in to Windows.
set "TARGET=%~dp0Start_StatusBar.vbs"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Startup')+'\StatusBar.lnk'); $s.TargetPath='wscript.exe'; $s.Arguments='\"%TARGET%\"'; $s.WorkingDirectory='%~dp0'; $s.Save()"
echo.
echo Done. The status bar will now start automatically at login.
echo (Do not move or delete this folder, or autostart will stop working.)
pause
