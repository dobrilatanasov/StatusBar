@echo off
rem Builds StatusBar.exe from the source files in this folder.
rem Uses the C# compiler that is already part of Windows (no downloads needed).
setlocal
cd /d "%~dp0"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
  echo Could not find the Windows C# compiler.
  pause
  exit /b 1
)
"%CSC%" /nologo /target:winexe /out:StatusBar.exe /win32icon:StatusBar.ico /resource:StatusBar.ps1,StatusBar.ps1 /reference:System.Windows.Forms.dll Launcher.cs
if errorlevel 1 (
  echo Build failed.
  pause
  exit /b 1
)
echo.
echo Done: StatusBar.exe created in this folder.
pause
