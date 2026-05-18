# KAIROS WorldArena Eval

一个很薄的启动包，用来在现有服务器环境里跑 KAIROS / Kairos-SenseNova 的 WorldArena 评测。

这个仓库不包含模型、数据、WorldArena 源码或 conda 环境。它默认复用服务器上已经配好的环境：

- WorldArena repo: `/kairos_vepfs_volc/data/yunhanyang/worldarena/repos/WorldArena`
- WorldArena env: `/kairos_vepfs_volc/data/yunhanyang/worldarena/envs/WorldArena`
- KAIROS repo: `/kairos_vepfs_volc/data/yunhanyang/worldarena/repos/kairos-sensenova`
- KAIROS env: `/kairos_vepfs_volc/data/yunhanyang/worldarena/envs/kairos-sensenova`

## 一键提交

在服务器上 clone 后直接运行：

```bash
git clone git@github.com:yhyang-myron/KAIROS_WorldArena_eval.git
cd KAIROS_WorldArena_eval

bash scripts/submit_kairos_eval.sh \
  --ckpt /path/to/step-2500.safetensors \
  --name kairos31_step2500 \
  --gpus 40
```

提交成功后会打印：

- Volc task id
- run root
- 生成的 Volc YAML 路径

## 先只生成 YAML

如果只想检查配置，不提交任务：

```bash
bash scripts/submit_kairos_eval.sh \
  --ckpt /path/to/model.safetensors \
  --name dryrun \
  --gpus 8 \
  --dry-run
```

## 查看进度

```bash
bash scripts/check_kairos_eval.sh TASK_ID RUN_ROOT
```

例子：

```bash
bash scripts/check_kairos_eval.sh \
  t-20260518114357-j8zbj \
  /kairos_vepfs_volc/data/yunhanyang/worldarena/outputs/kairos_sensenova/kairos31_4b_step2500_640x480_50steps_official40
```

## 默认参数

默认就是我们目前验证过的 WorldArena Track 1 配置：

| 参数 | 默认值 |
| --- | --- |
| `--gpus` | `40` |
| `--steps` | `50` |
| `--size` | `640x480` |
| `--frames` | `81` |
| `--fps` | `16` |
| queue | H20: `q-20260430142621-xqxtp` |
| resource family | `ml.hpcpni3ln` |

输出默认写到：

```text
/kairos_vepfs_volc/data/yunhanyang/worldarena/outputs/kairos_sensenova/<run_id>
```

评测完成后主要看：

```text
<run_root>/videos/
<run_root>/aggregate/*_11_metric_comparison.csv
```

## 改路径

大多数人不需要改。如果服务器路径不同，可以复制示例配置：

```bash
cp configs/default_server.env.example .env
vim .env
```

也可以直接用环境变量覆盖：

```bash
RUN_OUTPUT_ROOT=/your/output/root \
WORLD_ARENA_REPO=/your/WorldArena \
bash scripts/submit_kairos_eval.sh --ckpt /path/to/model.safetensors --name test --gpus 40
```

## 常见问题

**1. ckpt 放哪里？**  
任意服务器可读路径都可以，提交时用 `--ckpt` 指过去。

**2. 评测多少条？**  
默认跑 WorldArena full test 的 `1000` 条。

**3. 会自动算指标吗？**  
会。每个 worker 先生成视频，再跑标准指标；worker 0 等所有 worker 完成后聚合，并刷新 dashboard 数据。

**4. 只想用 8 卡测试可以吗？**  
可以：

```bash
bash scripts/submit_kairos_eval.sh --ckpt /path/to/model.safetensors --name debug8 --gpus 8
```

**5. 结果怎么看？**  
先用 `check_kairos_eval.sh` 看任务状态。完成后读：

```text
<run_root>/aggregate/*_11_metric_comparison.csv
```

