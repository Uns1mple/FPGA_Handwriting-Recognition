@echo off
setlocal
pushd "%~dp0"
if not defined XILINX_VIVADO set "XILINX_VIVADO=D:\Xilinx\Vivado\2022.2"
python scripts\prepare_ip_cache.py
if errorlevel 1 (popd & exit /b 1)
call "%XILINX_VIVADO%\bin\vivado.bat" -mode batch -notrace -nojournal -log lcd_build.log -source scripts/build.tcl
set "rc=%errorlevel%"
if "%rc%"=="0" (findstr /C:"BUILD_PASS:" lcd_build.log >nul || set "rc=1")
popd
exit /b %rc%
