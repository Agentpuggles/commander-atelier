@echo off
rem Starts Forge for the game on Windows, as forge.sh does on Linux. forge.cmd <data folder> <port> <process id of the game>
rem VC_FORGE: folder with Forge's jar and res. VC_CLASSES: our compiled program. VC_JAVA: the java to use.
setlocal
if not defined VC_FORGE set "VC_FORGE=%~dp0forge"
if not defined VC_CLASSES set "VC_CLASSES=%~dp0classes"
if not defined VC_JAVA if exist "%~dp0java\bin\java.exe" set "VC_JAVA=%~dp0java\bin\java.exe"
set "data=%~f1"
set "work=%data%\forge-work"
for %%d in ("%work%\user" "%work%\cache" "%data%\decks" "%data%\.runtime") do if not exist "%%~d" mkdir "%%~d"
rem A junction needs no special rights, unlike a link. Made anew at every start, as the game folder may move.
if exist "%work%\res" rmdir "%work%\res"
mklink /J "%work%\res" "%VC_FORGE%\res" >nul
> "%work%\forge.profile.properties" (
  echo userDir=user
  echo cacheDir=cache
  echo cardPicsDir=cache/pics
)
if not defined VC_JAVA set "VC_JAVA=java"
set "JAVA_TOOL_OPTIONS="
set "_JAVA_OPTIONS="
set "JDK_JAVA_OPTIONS="
set "CLASSPATH="
cd /d "%work%"
"%VC_JAVA%" -Xmx3g -XX:-UsePerfData -Djava.awt.headless=true -Dfile.encoding=UTF-8 -Duser.language=en -Duser.country=US "-Dvc.home=%data%" "-Dvc.settings=%data%\settings.json" "-Dvc.save=%data%\save.json" -Dvc.port=%2 -Dvc.parent=%3 --add-opens java.base/java.util=ALL-UNNAMED --add-opens java.base/java.lang=ALL-UNNAMED --add-opens java.base/java.lang.reflect=ALL-UNNAMED --add-opens java.desktop/java.awt.font=ALL-UNNAMED -cp "%VC_CLASSES%;%VC_FORGE%\*" vc.Main > "%data%\forge.log" 2>&1
