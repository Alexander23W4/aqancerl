# AQANCERL 第 1 轮 · 双 Bank 写直达 D-Cache

基线 `89332b7`，实现 `3191f537`。四组回归、综合和 STA 均通过。
[基线运行](https://github.com/Alexander23W4/aqancerl/actions/runs/52125059231) · [实验运行](https://github.com/Alexander23W4/aqancerl/actions/runs/52135054810)

## 代码阅读顺序

1. [`vsrc/pipeline/_LSU.v`](../vsrc/pipeline/_LSU.v) 保存 EXU 的访存请求。原来每条 load 都经 AXI。现在增加 `LOOKUP` 状态，SDRAM 的对齐 load 命中时直接交给写回。其他地址和未对齐访问走原有总线通路。可缓存 miss 发出对齐的 32 位总线读，成功返回时填充缓存，仍用原有逻辑按字节偏移提取和扩展结果。
2. [`vsrc/compo/dcache.v`](../vsrc/compo/dcache.v) 用地址 bit 2 选 Bank，bits 4:3 选 Bank 内槽位。两个 Bank 各有 4 个单字缓存行，共 32 字节数据，直接映射。Store 走 AXI 写直达，收到成功响应后只更新命中项中被 strobe 选中的字节。Store miss 不分配，错误响应让命中项失效。
3. [`vsrc/dpi-f.sv`](../vsrc/dpi-f.sv) 和 [`csrc/items/tools.c`](../csrc/items/tools.c) 把命中、缺失和绕过次数写进仿真日志。[Makefile](../Makefile) 将 D-Cache 纳入 `ssyn`，使仿真与 STA 使用同一份实现。

LSU 一次处理一条访存，本轮只验证带 Bank 的缓存和命中路径。双端口并行服务需要 LSU 能同时发出独立请求。ysyxSoC、AM 和测试用例保持相同。

## 验证和基线对比

`bash run-four.sh` 中 Hello 通过、CPU Tests 35/35、RISC-V Tests 38/38、MicroBench 10/10。STA 使用 Nangate45、500 MHz。

| 指标 | 基线 | 双 Bank D-Cache | 变化 |
| --- | ---: | ---: | ---: |
| MicroBench `test` 周期 | 44,933,533 | 43,951,753 | −2.18% |
| 仿真器记录的指令数 | 592,465 | 592,184 | −0.05% |
| CPI | 75.84 | 74.22 | −2.14% |
| 最紧 setup 裕量（ns） | +1.240 | +1.229 | −0.011 |
| 综合面积（µm²） | 15,307.768 | 18,811.254 | +22.89% |
| 估算总功耗（mW） | 4.696 | 6.183 | +31.67% |

MicroBench 共 14,577 次命中、24,382 次缺失、35,727 次绕过，可缓存读命中率 37.42%。结果反映这个负载的完整运行，包含冷缺失、查找和绕过成本。指令计数也略有差异，因此周期下降不能单独归因于某条访存路径。仿真与综合均在同一个实验提交上完成。
