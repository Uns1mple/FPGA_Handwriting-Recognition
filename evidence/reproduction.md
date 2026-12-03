# v1.0.0 复现记录

2026-12-03 在 Windows 上核对发布输入。FPGA 构建使用 Vivado 2022.2、XC7Z020-2CLG400，在独立目录从源码清单创建工程。仓库已包含本次使用的 HLS Verilog、ROM、定点常量及 dbg_hub 种子缓存。

| 检查 | 观测 |
|---|---|
| CAM6D | 独立目录的草图使用 Arduino esp32:esp32@2.0.9、esp32cam 板型编译成功，程序使用 358,681 字节，全局变量 27,488 字节。发布烧录镜像由原版固件四段按地址合并，并逐段比对 |
| 实板记录回放 | 重新读取基线 CSV 和 SHA-256，LCD ID 7084、完整事务 20,736 位、收帧与换帧计数 10 → 15 → 20。实屏确认来自原实板验证 |
| XSim 与屏幕 | 完整运行三帧，核对 2,352 个推理输入、30 个分数、1,152,000 个像素，以及坏 CRC 拒绝换帧。三张输出 PNG 与原版逐字节一致。见 [XSim 原始日志](reproduction/xsim.log) 和 [独立字符图比对日志](reproduction/glyphs.log) |
| FPGA 实现 | 真实综合、布局布线、写出 bit 和 ltx。最终时序报告 WNS +3.997 ns、WHS +0.055 ns，SPI MISO setup +68.395 ns、hold +4.852 ns |
| 配置区比对 | 新 bit 与实板基线的配置区均为 4,045,564 字节，逐字节相同，SHA-256 为 `318337ebdffdb5e41f3376d77453a5c9ad64fe3e0b4ed47e1c2ebd62ef0a4caf` |
| DRC | 115 个普通警告，设计 DRC 无 Error 或 Critical Warning。Vivado 工具日志另有 Tcl Store、WebTalk 写权限和逐文件添加的性能提示 |

[完整 Vivado 日志（gzip）](reproduction/vivado.log.gz) · [最终时序](reproduction/timing.rpt) · [SPI setup](reproduction/spi_input_setup.rpt) · [SPI hold](reproduction/spi_input_hold.rpt) · [DRC](reproduction/drc.rpt) · [原实板记录](README.md)
