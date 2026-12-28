# AQANCERL · 32 位 SDRAM 与两路缓存

## 32 位 SDRAM 基线

[`9dfdded1`](https://github.com/Alexander23W4/aqancerl/actions/runs/52237660163) 保留两颗 x16 组成一个 x32 rank、两个 rank 共用总线的拓扑。SDRAM 颗粒模型流水化 BL=1 读命令，控制器在同一打开行上省去一拍间隔。I-Cache 在 SDRAM 上做四拍回填，在其他地址仍用单拍读。`SIM` 仿真输出 SDRAM 请求、burst、返回拍和读忙周期。四组回归与综合、STA 均通过。

## 两路缓存

[`7d07315d`](https://github.com/Alexander23W4/aqancerl/actions/runs/52242370229) 将 [I-Cache](../vsrc/compo/icache.v) 改为 4 组 × 2 路 × 16 B，将 [D-Cache](../vsrc/compo/dcache.v) 改为 2 Bank × 4 组 × 2 路 × 4 B。容量为 128 B 和 64 B。两者优先选空路，每组用一位记录最近最少使用的路。I-Cache 在发出回填前锁定所选路。D-Cache 保持写直达，依 AXI 写响应更新命中路的对应字节。四组回归、综合与 STA 均通过。

| 指标 | 32 位 SDRAM 基线 | 两路缓存 |
| --- | ---: | ---: |
| MicroBench `test` 周期 | 19,614,601 | 13,134,082 |
| CPI | 33.16 | 22.03 |
| SDRAM 读请求 | 124,434 | 68,663 |
| D-Cache 命中 / 缺失 | 14,577 / 24,382 | 22,858 / 16,101 |
| 综合面积（µm²） | 21,615.160 | 30,445.562 |
| 估算功耗（mW） | 7.705 | 12.320 |
| 500 MHz setup 裕量（ns） | +1.189 | +1.033 |

在这一负载上，总周期少约 33.0%，综合面积多约 40.9%。容量和相联度同时变化，这次数据衡量的是组合效果。结合周期、面积和时序结果，本轮保留已通过的实现，未增加优化提交。
