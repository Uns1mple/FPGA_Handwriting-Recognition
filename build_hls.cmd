@echo off
setlocal
pushd "%~dp0"
if not defined VITIS_HLS_DIR set "VITIS_HLS_DIR=D:\Xilinx\Vitis_HLS\2022.2"
if not exist model\build mkdir model\build
set "LENET_TOP=lenet_tail"
call "%VITIS_HLS_DIR%\bin\vitis_hls.bat" -f model/hls/build.tcl -l model/build/lenet_tail-hls.log
set "rc=%errorlevel%"
if "%rc%"=="0" (
    python scripts\install_tail.py
    if errorlevel 1 set "rc=1"
)
popd
exit /b %rc%
