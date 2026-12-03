# 从克隆到复现

在 Windows cmd.exe 中运行。建议将仓库放在本地较短的英文路径。快速上板只需 Vivado 2022.2 Hardware Manager、板卡驱动和 [预编译包](../prebuilt/)。

```bat
git clone https://github.com/Uns1mple/FPGA_Handwriting-Recognition.git
cd FPGA_Handwriting-Recognition
set "XILINX_VIVADO=D:\Xilinx\Vivado\2022.2"
```

## 离线核对基线

```bat
python scripts\verify_board.py --baseline
certutil -hashfile prebuilt\cam6d.bin SHA256
```

检查器复读仓库保存的四份 ILA CSV，核对配套 bit/ltx 的 SHA-256 和板上摘要。ESP32 校验值见 [SHA256SUMS](../prebuilt/SHA256SUMS)。基线观测的帧数为 10、15、20。此模式不会连接硬件。

## 仿真和构建

安装带 XC7Z020 器件支持的 Vivado 2022.2 和 Python 3（本机使用 3.12）。预生成 HLS 后半网及其 ROM 已随仓库提供。

```bat
python -m pip install -r requirements-sim.txt
python scripts\sim.py
build.cmd
```

1. 测试样本来自 MNIST 测试集索引 84、0、1（Python 零基索引），第三幅场景用常值覆盖以验证低对比度显示。XSim 读取 [sources.list](../sources.list)，另加工具自带的 glbl 和测试用 ILA 替身。在 `build/sim/live.log` 查找 `TEST_PASS: 3 camera frames`。Python 随后检查三个实际扫描出的字符图像并输出 `TEST_PASS: LCD capture and all 3 displayed result glyphs`。仿真从解包器输入注入，实板 SPI 电气链路以 ILA 验证。
2. Vivado 从同一份清单读取 RTL、头文件目录、ROM 和约束。build.cmd 先校验随仓库提供的 Vivado 2022.2 单 ILA 调试核缓存，展开至本机 build/ip_cache，避免 Windows 另起调试核综合进程。缓存仅包含 dbg_hub 的工具生成文件，来自已验证的相机链路构建。每次重新创建可丢弃的工程，由同一进程完成综合、布局布线和写 bit。输出写入 `output/`。成功时有 `BUILD_PASS:`、bit/ltx、时序和 DRC 报告。对比 `spi_input_setup.rpt` 与 `spi_input_hold.rpt` 里的 MISO 路径。
对于 v1.0.0，可运行 `python scripts\compare_bitstreams.py prebuilt\lcd_top.bit output\lcd_top.bit`。检查器跳过 bit 容器头中的构建日期等元数据，逐字节比较实际配置区。

3. 如需在板上验收新输出，使用下列命令。产物与采集均按选择项区分；可随时用 `board.cmd program prebuilt` 恢复发布基线。

```bat
board.cmd program rebuilt
board.cmd check rebuilt
board.cmd length rebuilt
python scripts\verify_board.py --image rebuilt
```

## 从源码生成相机固件

Arduino IDE 安装 Espressif 的 esp32 核心 **2.0.9**，选择 **AI Thinker ESP32-CAM**，打开 [CAM6D 草图](../firmware/esp32_spi_camera_stage6_diag/esp32_spi_camera_stage6_diag.ino)。CLI 已配置 Espressif 开发板索引时也可在仓库根目录运行：

```bat
arduino-cli core install esp32:esp32@2.0.9
arduino-cli compile --fqbn esp32:esp32:esp32cam firmware\esp32_spi_camera_stage6_diag
```

预编译 cam6d.bin 由同一草图对应的原版 bootloader（0x1000）、分区表（0x8000）、boot_app0（0xe000）和应用（0x10000）合并，按 README 的单文件命令烧录。

## 修改模型或 HLS

`model/generated/` 是当前固定权重。只复现 FPGA 演示可直接使用仓库里的 RTL 与 ROM。重新训练需要 PyTorch 和 MNIST 网络下载，会更新生成物，建议先建立开发分支。运行 `python model\tools\train.py` 后运行 `python model\tools\rtl_constants.py`。要重新导出 HLS 后半网，安装 Vitis HLS 2022.2，在根目录运行：

```bat
if not exist model\build mkdir model\build
set LENET_TOP=lenet_tail
vitis_hls -f model/hls/build.tcl
```

检查 C 仿真、协同仿真通过后，将 `model/build/lenet_tail/solution/syn/verilog/` 中成套的 .v 和 .dat 替换至 `rtl/network/tail/`，同步新增或删除的 `sources.list` 条目，重新运行端到端仿真、构建和上板验证。训练、HLS 源码与发布权重分别位于 [模型目录](../model/)。

## 板级排查

| 现象 | 最先核对 |
|---|---|
| JTAG 找不到目标 | Hardware Manager / cable 驱动，脚本要求连接一个目标且有一个 XC7Z020；bit 与 LTX 使用同一组 |
| LCD 有静态画面但不更新 | ESP32 115200 串口 CAM6D 输出、READY、完整事务 20,736 位，随后查 frame_count 和 swap_count 增量 |
| 收帧增长但屏幕停住 | 依次查推理完成、换帧请求、LCD 帧起点及确认，见[时序说明](architecture.md) |
| 右侧一直显示横杠 | 检查左侧框内笔画及背景对比度；显示有效位在 probe34[12] |
| CRC 或短包增长 | 核对共地、引脚方向、GPIO12 启动条件和配套约束，保留完整包及 READY-dip 记录 |

## 发布与后续同步

从仓库根目录工作。开始改动前运行 `git pull --ff-only`。完成后查看 `git status --short` 和 `git diff`，显式暂存变更的源文件、说明和对应验证记录。提交后运行 `git push origin main`，用 `git rev-parse HEAD` 与 `git ls-remote origin refs/heads/main` 核对提交号。若远端有并行修改，先整合并重新验证再推送。

预编译文件是同一次板级验证的配对产物。普通源码更新写入独立的 output 目录；发布新的实板基线时同时更新预编译文件、SHA256SUMS、证据和版本标签。GitHub 标签的 Source code (zip) 包含表中所有复现输入。

仅上板包位于 [packages/FPGA-Handwriting-board.zip](../packages/FPGA-Handwriting-board.zip)。修改快速启动说明或更新发布镜像、板级脚本后，请运行 `python scripts\package_board.py` 同步生成烧录包，再提交。
