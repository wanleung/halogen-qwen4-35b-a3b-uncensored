## Q4_K_M
| model                          |       size |     params | backend    | ngl |  fa |            test |                  t/s |
| ------------------------------ | ---------: | ---------: | ---------- | --: | --: | --------------: | -------------------: |
| qwen4exp 35B.A3B Q4_K - Medium |  33.52 GiB |    55.52 B | Vulkan     |  99 |   1 |           pp512 |       1207.01 ± 8.24 |
| qwen4exp 35B.A3B Q4_K - Medium |  33.52 GiB |    55.52 B | Vulkan     |  99 |   1 |          pp4096 |       1205.65 ± 2.08 |
| qwen4exp 35B.A3B Q4_K - Medium |  33.52 GiB |    55.52 B | Vulkan     |  99 |   1 |           tg128 |         53.52 ± 0.11 |

build: d26407674 (13119)

## Q8_0
| model                          |       size |     params | backend    | ngl |  fa |            test |                  t/s |
| ------------------------------ | ---------: | ---------: | ---------- | --: | --: | --------------: | -------------------: |
| qwen4exp 35B.A3B Q8_0          |  55.31 GiB |    55.52 B | Vulkan     |  99 |   1 |           pp512 |       1212.27 ± 4.00 |
| qwen4exp 35B.A3B Q8_0          |  55.31 GiB |    55.52 B | Vulkan     |  99 |   1 |          pp4096 |       1216.33 ± 1.35 |
| qwen4exp 35B.A3B Q8_0          |  55.31 GiB |    55.52 B | Vulkan     |  99 |   1 |           tg128 |         42.83 ± 0.13 |

build: d26407674 (13119)

