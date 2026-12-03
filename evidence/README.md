# v2.0.0 实板验证

2026-12-03，将本版 `prebuilt/lcd_top.bit` 与配套 `lcd_top.ltx` 经 JTAG 加载至领航者 XC7Z020。相机继续运行原 CAM6D 固件。LCD 读得 ID 7084，完整 SPI 事务实测为 20,736 位。

| ILA 快照 | 有效包 | 完整相机帧 | LCD 换帧 | 该快照分类 |
|---:|---:|---:|---:|---:|
| 0 | 660 | 11 | 10 | 3 |
| 1 | 943 | 15 | 15 | 3 |
| 2 | 1,225 | 20 | 20 | 3 |

三份快照的坏包、负载 CRC 错误、SPI abort、timeout 和 READY 中途下降计数均为零。抓取时没有输入真实标签。初版实屏试用中，用户反馈 4、5 有时被判成 3 或 4。发布版针对小手势与偏心取景重新训练。用户复测确认 4、5 有改善，但仍偶尔判错。离线对照见[模型报告](model.md)。

[板上摘要和镜像指纹](baseline/board_capture.json) · [完整 SPI 包的 ILA CSV](baseline/full_packet.csv) · [复现记录](reproduction.md) · [旧数字版证据](https://github.com/Uns1mple/FPGA_Handwriting-Recognition/tree/v1.0.0/evidence)
