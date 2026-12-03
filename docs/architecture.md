# 一帧如何显示

| 事件 | 产生位置 | 下游动作 |
|---|---|---|
| 收齐相机帧 `capture_frame_done` | [顶层](../rtl/lcd_top.v)连接[包解析器](../rtl/camera/image_packet_parser.v) | 60 个有序、CRC 有效的 EIMG 分包构成一帧。启动对当前写入缓冲区的 ROI 推理 |
| 分类完成 `inference_done` | [live_lenet](../rtl/live_lenet.v) | 手写 Conv1 和 HLS 后半网输出 6 个有符号分数（标签 0–5），顶层把获胜手势类别及对比度有效位写入对应缓冲区的结果寄存器 |
| 允许显示 `frame_ready_to_present` | [顶层](../rtl/lcd_top.v) | 当前设计在分类完成时发布同一缓冲区的图像和结果 |
| LCD 帧起点 `frame_start` | [显示时序](../rtl/camera/lcd_driver.v) | [frame_exchange](../rtl/camera/frame_exchange.v) 在像素时钟域切换读缓冲区并返回确认 |

新 SPI 事务在推理或换帧等待期间暂停。READY 仅决定能否开始；已开始的事务读满固定长度，并独立记录 READY 中途下降。CRC 错包不会发布新帧。

[crop_digit](../rtl/crop_digit.v) 将相机坐标 (104,64) 起的 112×112 ROI 缩到 28×28。[split_view](../rtl/split_view.v) 把 320×240 图放到 LCD 的 (40,120)，据此画出对应边框。改 ROI 时同时核对这两处及 [test_vectors.py](../scripts/test_vectors.py) 的独立期望。

probe34[12:8] 取显示缓冲区的有效位和手势类别，[3:0] 为最近的推理值。两者可能在 LCD 切换前短暂不同。板级检查器按配套 LTX 定位显示字段。ILA 共 47 个探针。
