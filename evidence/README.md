# ESP32-CAM 与 ATK-7084 双栏分类验证

2026-12-03，领航者 XC7Z020 已通过 JTAG 加载prebuilt/ 中的 bit 和 ltx。相机每收到一幅完整帧即触发一次真实 LeNet 推理，显示侧在 LCD 帧边界切换相机图像和预测结果。

## 实板记录

用户在已连接的 ATK-7084 实屏上确认“双栏正常，画面和结果都在更新”。

| ILA 快照 | LCD ID | 有效包 | 完整相机帧 | 显示换帧 | 已提交类别 |
|---|---|---:|---:|---:|---:|
| 0 | 7084 | 646 | 10 | 10 | 4 |
| 1 | 7084 | 927 | 15 | 15 | 2 |
| 2 | 7084 | 1,209 | 20 | 20 | 4 |

在三个采样点，坏包数、负载 CRC 错误数、SPI abort、timeout 和 READY 中途拉低的累计计数均为零。另一次硬件触发记录到 20,736 位（2,592 字节）的完整事务，当时完整帧和换帧计数均达到 117。这些采样验证连接、整帧提交与动态更新；现场物体的真实类别没有标注，相机识别准确率没有做统计测量。[板上摘要](baseline/board_capture.json) · [完整包波形 CSV](baseline/full_packet.csv)

## 实现与时序

XSim 从 EIMG 包解析入口注入三幅测试图，依次核对 2,352 个输入强度、30 个真实网络输出分数和三幅 800×480 液晶扫描输出。亮字暗底的 8、暗字亮底的 7、低对比度区域分别呈现为 8、7 和横杠。随后注入的坏 CRC 包没有触发换帧。仿真日志和独立结果图比对均出现实际 `TEST_PASS:`。[XSim 日志](baseline/live.log) · [数字 8](baseline/simulation_screen_0.png) · [数字 7](baseline/simulation_screen_1.png) · [低对比度横杠](baseline/simulation_screen_2.png)

Vivado 2022.2 进程内综合、布局布线及 bit 写入均完成。顶层占用 11,380 LUT、12,279 FF、91 个 RAMB36、25 个 RAMB18、81 DSP。全设计 WNS +3.997 ns、WHS +0.055 ns。SPI MISO 回程单独检查，setup 余量 +68.395 ns、hold 余量 +4.852 ns。设计 DRC 保留 115 个普通警告，Error 和 Critical Warning 为零。LCD 外部板级时序沿用 Stage7 的实物配置，未增加新的电气时序签核。[时序](baseline/timing.rpt) · [资源](baseline/utilization.rpt) · [DRC](baseline/drc.rpt)
