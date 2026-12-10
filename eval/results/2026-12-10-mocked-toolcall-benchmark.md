# 2026-12-10 — mocked-model tool-call benchmark (raw)
# workload: read->edit->grep cycle, N=500 tool calls, mock model (~0 latency)
# 3 runs per harness; all complete (501 model calls, data.txt ends STATE=B)

| harness | wall s (median [min-max]) | per-call ms | peak RSS MB | completed |
|---|---:|---:|---:|:--:|
| codebender | 3.31 [3.24-3.39] | 6.6 | 349 | yes |
| claude | 14.04 [13.90-15.72] | 28.1 | 338 | yes |
| opencode | 33.83 [33.27-36.69] | 67.7 | 478 | yes |
| codex | 104.58 [102.70-107.03] | 209.2 | 177 | yes |

## raw (harness, rep, wall s, rss KB, model calls, rc, final data.txt)

```
codebender	1	3.39	357604	501	0	STATE=B
claude	1	15.72	345560	501	0	STATE=B
opencode	1	36.69	489012	501	0	STATE=B
codex	1	104.58	178704	501	0	STATE=B
codebender	2	3.31	357784	501	0	STATE=B
claude	2	14.04	338684	501	0	STATE=B
opencode	2	33.27	489696	501	0	STATE=B
codex	2	107.03	180944	501	0	STATE=B
codebender	3	3.24	357848	501	0	STATE=B
claude	3	13.90	347096	501	0	STATE=B
opencode	3	33.83	484256	501	0	STATE=B
codex	3	102.70	181604	501	0	STATE=B
```
