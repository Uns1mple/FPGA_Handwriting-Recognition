@echo off
setlocal
pushd "%~dp0"
if not defined XILINX_VIVADO set "XILINX_VIVADO=D:\Xilinx\Vivado\2022.2"
set "image=%~2"
if not defined image set "image=prebuilt"
if not exist output mkdir output
call "%XILINX_VIVADO%\bin\vivado.bat" -mode batch -notrace -nojournal -log "output/board-%~1.log" -source scripts/board.tcl -tclargs "%~1" "%image%"
set "rc=%errorlevel%"
popd
exit /b %rc%
