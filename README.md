# FPGA 实时手势识别和跟踪

普通 AI-Thinker ESP32-CAM（OV2640）采集 320×240 图像。XC7Z020 在每个完整帧内定位单手，从手的位置裁剪图像并执行 INT8 LeNet。ATK-7084 左栏用黄色框跟随手的位置，右栏显示同一帧的手势类别 0–5。手移出画面时，黄色框消失，右栏显示横杠。

| 我想做什么 | 从这里开始 |
|---|---|
| 把演示跑到板上 | 下文的接线、固件和 JTAG 步骤 |
| 没有板卡，先验证源码 | [仿真、综合与再训练](docs/reproduce.md) |
| 修改采集、推理或显示 | [一帧的生命周期](docs/architecture.md) · [构建清单](sources.list) |
| 对照已测结果 | [实板记录、时序及仿真截图](evidence/README.md) · [发布文件校验值](prebuilt/SHA256SUMS) |

[仅上板：下载烧录包](https://github.com/Uns1mple/FPGA_Handwriting-Recognition/raw/refs/tags/v2.1.0/packages/FPGA-Handwriting-board.zip) · [下载 v2.1.0 完整 ZIP](https://github.com/Uns1mple/FPGA_Handwriting-Recognition/archive/refs/tags/v2.1.0.zip) · [版本复现记录](evidence/reproduction.md)

固定框手势版见 [v2.0.0](https://github.com/Uns1mple/FPGA_Handwriting-Recognition/tree/v2.0.0)。旧版手写数字演示可通过 [v1.0.0](https://github.com/Uns1mple/FPGA_Handwriting-Recognition/tree/v1.0.0) 获取。

## 接线和首次启动

准备普通 ESP32-CAM（带 PSRAM 和 OV2640）、3.3 V 逻辑的 USB 转串口、领航者 XC7Z020-2CLG400、ATK-7084 800×480 RGB LCD、JTAG 下载器，以及安装 Vivado 2022.2 和对应 cable 驱动的 Windows PC。LCD 接板上配套 RGB 接口。断电连接信号，两板共地，ESP32-CAM 按模块规格供电，取出 TF 卡。

| 信号 | ESP32-CAM | 领航者 | FPGA 端方向 |
|---|---|---|---|
| SCLK | GPIO14 | J4-1 / V5 | 输出 |
| CS | GPIO15 | J4-3 / U5 | 输出 |
| MOSI | GPIO13 | J4-5 / V7 | 输出 |
| MISO | GPIO12 | J4-7 / W8 | 输入，无上拉 |
| READY | GPIO2 | J4-9 / U9 | 输入 |
| GND | GND | J4-37 或 39 | 共地 |
| UART TX | GPIO1 / U0TXD | FPGA T9（原接线） | 输入 |

1. 克隆仓库或解压完整 ZIP，在根目录打开 cmd.exe。若安装目录与示例不同，请将下方路径改为实际位置。
2. 已运行 CAM6D 的 ESP32 可直接进行第 3 步。首次烧录可先与 FPGA 信号线断开，使用 USB 转串口，将 GPIO0 接地后复位进入下载模式。安装 esptool 4.x，把命令里的 COM5 换成实际端口。写入完成后解除 GPIO0 接地，断电恢复接线。合并镜像从地址 0 写入，会替换原 ESP32 程序。

   ```bat
   python -m pip install "esptool==4.5.1"
   python -m esptool --chip esp32 --port COM5 write_flash 0x0 prebuilt\cam6d.bin
   ```

3. 上电并连接 JTAG，先配置 FPGA，再复位相连的 ESP32。GPIO12 是启动绑带脚。JTAG 配置掉电后需重新加载。

   ```bat
   set "XILINX_VIVADO=D:\Xilinx\Vivado\2022.2"
   board.cmd program
   ```

4. 在单色哑光背景前展示一只手，把指尖留在预览画面内。前后移动可改变框的大小，从左到右移动可检验跟随。0 是拇指和食指成圈。肤色相近的背景或另一只手可能干扰定位。要记录硬件证据，在根目录执行以下命令。检查器要求 LCD ID 为 7084、完整 SPI 事务达到 20,736 位、有效包数及收帧/换帧计数连续增长。快照存入 `output/captures/prebuilt/`。

   ```bat
   board.cmd check
   board.cmd length
   python scripts\verify_board.py
   ```

[板级排查](docs/reproduce.md#板级排查) · [原始实板证据](evidence/README.md)

## 目录

| 目录 | 内容 |
|---|---|
| `prebuilt/` | 经过实板验证的 FPGA bit/ltx 配对、由原 CAM6D 编译产物合并的 ESP32 镜像和 SHA-256 |
| `firmware/` | CAM6D Arduino 草图和相机、协议头文件 |
| `rtl/`、`constraints/` | 显示顶层、相机接收、跨时钟换帧、推理和板级时序约束 |
| `rtl/network/`、`model/` | 手写 Conv1、HLS 后半网的 Verilog/ROM、定点权重、HLS C++ 与训练/导出源码 |
| `tb/`、`scripts/` | 仿真输入、合成手势测试场景、构建、下载及证据复核脚本 |
| `evidence/` | 原版验证记录。重新构建的输出位于本机 `output/` |

`main` 是维护分支。每次完成主线修改后，同步更新使用说明、运行相应验证、提交并推送。发布可下载版本时使用带版本号的 Git 标签。
