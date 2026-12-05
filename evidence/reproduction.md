# v2.1.0 复现记录

2026-12-05，独立阶段目录使用 Vitis HLS 和 Vivado 2022.2 构建 XC7Z020 版本。

| 验证 | 结果 |
|---|---|
| 动态裁剪模型 | 324 张留出照片分别放到四种位置，INT8 共正确 1,259 / 1,296。见[模型报告](model.md) |
| HLS | 10 个输入包和 60 个分数逐项校验，C/RTL 协同仿真 PASS |
| XSim | 左侧框 (16,71,16,103) 到右下框 (216,319,112,239) 的移动。逐项比较 1,568 个 CNN 输入、12 个分数和 1,152,000 个 LCD 扫描像素。无手时清框并跳过推理，坏 CRC 包未发布 |
| Vivado | WNS +0.519 ns、WHS +0.054 ns。SPI MISO setup +69.152 ns、hold +4.502 ns。使用 12292 LUT、116 RAMB36、25 RAMB18、81 DSP |
| 实板 | XC7Z020 的 LCD ID 7084，20,736 位完整 SPI 事务。收帧 12 → 21，换帧 12 → 21 |

[左侧框，输出类别 0](baseline/simulation_screen_0.png) · [右下框，输出类别 4](baseline/simulation_screen_1.png) · [无手横杠](baseline/simulation_screen_2.png)

[HLS 日志](reproduction/hls.log.gz) · [XSim 日志](reproduction/xsim.log) · [字符比对](reproduction/glyphs.log) · [Vivado 日志](reproduction/vivado.log.gz) · [时序](reproduction/timing.rpt) · [DRC](reproduction/drc.rpt) · [实板记录](README.md)
