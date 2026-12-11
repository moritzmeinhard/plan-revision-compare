@echo off
"%~dp0PlanSetupEN.exe" install
set "result=%ERRORLEVEL%"
if not "%result%"=="0" echo Installation stopped. If Windows blocked the preview, stop here.
echo Press any key to continue . . .
pause >nul
exit /b %result%
