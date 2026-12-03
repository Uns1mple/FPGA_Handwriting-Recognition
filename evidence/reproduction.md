# v2.0.0 复现记录

2026-12-03 从 0–5 手势数据完成训练和 INT8 导出，随后在独立目录用 Vitis HLS 和 Vivado 2022.2 构建并上板。

| 检查 | 观测 |
|---|---|
| 训练与量化 | 原始留出照片 FP32 和 INT8 均为 302/324。见[模型与取景对照](model.md) |
| Vitis HLS | 10 个输入包、60 个分数及 AXI-Stream 字节标记等逐项校验，C/RTL 协同仿真 PASS |
| Vivado XSim | 核对三幅合成场景、2,352 个推理输入、18 个分数、1,152,000 个 LCD 像素，拒绝坏 CRC 包，检查右栏显示 0、4 和横杠 |
| FPGA 实现 | 综合、布局布线完成并写出 bit/ltx。WNS +3.432 ns、WHS +0.057 ns。SPI MISO setup +69.109 ns、hold +4.495 ns |
| DRC | 115 个设计警告。构建门限要求无 Error 和 Critical Warning。Vivado 工具日志另有本机 Tcl Store 和 WebTalk 权限提示 |
| JTAG 和 ILA | 发布 bit/ltx 在 XC7Z020 上验证。LCD ID 7084，SPI 事务 20,736 位，完整收帧 11 → 20，LCD 换帧 10 → 20 |

[Vitis HLS 日志](reproduction/hls.log.gz) · [XSim 日志](reproduction/xsim.log) · [字符比对日志](reproduction/glyphs.log) · [Vivado 日志](reproduction/vivado.log.gz) · [最终时序](reproduction/timing.rpt) · [DRC](reproduction/drc.rpt) · [实板结果](README.md)
