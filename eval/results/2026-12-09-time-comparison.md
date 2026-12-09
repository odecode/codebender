# 2026-12-09 — cross-harness wall-clock benchmark (raw)
# model: deepseek/deepseek-v4.1-flash (codebender + opencode); codex = its own
# codebender ff93681 (brievc 6e9da549d); opencode-cli 2.2.5; codex 0.169.0-alpha.11.1
# 5 runs per (harness, task); cell = median [min-max] passes/total
# TUI rows include a fixed ~8s quiescence-detection window

| task | codebender | opencode | codex | opencode-tui | codebender-tui |
|---|---|---|---|---|---|
| create-file | 2.69s [1.97–4.36] 5/5 | 6.12s [5.47–8.38] 5/5 | 7.77s [6.48–13.69] 5/5 | 14.16s [13.93–14.97] 5/5 | 11.14s [9.66–12.18] 5/5 |
| edit-two-files | 4.46s [3.49–5.61] 5/5 | 6.45s [5.32–7.64] 5/5 | 9.82s [8.81–12.77] 5/5 | 14.61s [14.18–15.85] 5/5 | 12.70s [11.27–13.54] 5/5 |
| find-and-edit | 4.53s [3.01–6.39] 5/5 | 7.33s [6.53–8.74] 5/5 | 14.12s [11.56–19.23] 5/5 | 15.14s [14.13–16.44] 5/5 | 11.75s [10.92–12.96] 5/5 |
| find-all-drafts | 6.02s [4.41–7.27] 5/5 | 8.66s [8.02–10.62] 5/5 | 19.47s [14.72–20.93] 5/5 | 18.13s [16.75–20.26] 5/5 | 12.76s [11.61–15.37] 5/5 |
| create-module | 4.18s [3.22–4.79] 5/5 | 8.05s [6.45–9.11] 5/5 | 16.49s [15.59–20.78] 2/5 | 17.06s [15.89–17.59] 5/5 | 11.99s [10.57–13.03] 5/5 |

cell = median wall over PASS runs [min–max over all runs] passes/total

## raw (harness, task, rep, success, wall s)

```
codebender	create-file	1	PASS	1.97
codebender	create-file	2	PASS	4.36
codebender	create-file	3	PASS	2.92
codebender	create-file	4	PASS	2.69
codebender	create-file	5	PASS	2.03
opencode	create-file	1	PASS	5.47
opencode	create-file	2	PASS	6.60
opencode	create-file	3	PASS	6.02
opencode	create-file	4	PASS	8.38
opencode	create-file	5	PASS	6.12
codex	create-file	1	PASS	6.95
codex	create-file	2	PASS	6.48
codex	create-file	3	PASS	7.77
codex	create-file	4	PASS	13.69
codex	create-file	5	PASS	8.95
opencode-tui	create-file	1	PASS	14.78
opencode-tui	create-file	2	PASS	13.93
opencode-tui	create-file	3	PASS	14.16
opencode-tui	create-file	4	PASS	14.97
opencode-tui	create-file	5	PASS	14.05
codebender	edit-two-files	1	PASS	4.52
codebender	edit-two-files	2	PASS	5.61
codebender	edit-two-files	3	PASS	4.46
codebender	edit-two-files	4	PASS	3.49
codebender	edit-two-files	5	PASS	3.60
opencode	edit-two-files	1	PASS	7.35
opencode	edit-two-files	2	PASS	7.64
opencode	edit-two-files	3	PASS	5.32
opencode	edit-two-files	4	PASS	6.45
opencode	edit-two-files	5	PASS	6.13
codex	edit-two-files	1	PASS	8.98
codex	edit-two-files	2	PASS	9.82
codex	edit-two-files	3	PASS	10.80
codex	edit-two-files	4	PASS	12.77
codex	edit-two-files	5	PASS	8.81
opencode-tui	edit-two-files	1	PASS	14.32
opencode-tui	edit-two-files	2	PASS	15.85
opencode-tui	edit-two-files	3	PASS	14.69
opencode-tui	edit-two-files	4	PASS	14.18
opencode-tui	edit-two-files	5	PASS	14.61
codebender	find-and-edit	1	PASS	4.65
codebender	find-and-edit	2	PASS	4.29
codebender	find-and-edit	3	PASS	3.01
codebender	find-and-edit	4	PASS	6.39
codebender	find-and-edit	5	PASS	4.53
opencode	find-and-edit	1	PASS	8.01
opencode	find-and-edit	2	PASS	7.33
opencode	find-and-edit	3	PASS	8.74
opencode	find-and-edit	4	PASS	6.53
opencode	find-and-edit	5	PASS	7.08
codex	find-and-edit	1	PASS	14.00
codex	find-and-edit	2	PASS	14.87
codex	find-and-edit	3	PASS	19.23
codex	find-and-edit	4	PASS	14.12
codex	find-and-edit	5	PASS	11.56
opencode-tui	find-and-edit	1	PASS	14.95
opencode-tui	find-and-edit	2	PASS	16.44
opencode-tui	find-and-edit	3	PASS	16.36
opencode-tui	find-and-edit	4	PASS	15.14
opencode-tui	find-and-edit	5	PASS	14.13
codebender	find-all-drafts	1	PASS	7.15
codebender	find-all-drafts	2	PASS	4.41
codebender	find-all-drafts	3	PASS	7.27
codebender	find-all-drafts	4	PASS	6.02
codebender	find-all-drafts	5	PASS	5.52
opencode	find-all-drafts	1	PASS	8.66
opencode	find-all-drafts	2	PASS	8.66
opencode	find-all-drafts	3	PASS	10.23
opencode	find-all-drafts	4	PASS	10.62
opencode	find-all-drafts	5	PASS	8.02
codex	find-all-drafts	1	PASS	19.73
codex	find-all-drafts	2	PASS	15.22
codex	find-all-drafts	3	PASS	14.72
codex	find-all-drafts	4	PASS	20.93
codex	find-all-drafts	5	PASS	19.47
opencode-tui	find-all-drafts	1	PASS	20.13
opencode-tui	find-all-drafts	2	PASS	16.75
opencode-tui	find-all-drafts	3	PASS	17.78
opencode-tui	find-all-drafts	4	PASS	18.13
opencode-tui	find-all-drafts	5	PASS	20.26
codebender	create-module	1	PASS	4.79
codebender	create-module	2	PASS	4.18
codebender	create-module	3	PASS	4.72
codebender	create-module	4	PASS	3.22
codebender	create-module	5	PASS	3.59
opencode	create-module	1	PASS	9.11
opencode	create-module	2	PASS	8.05
opencode	create-module	3	PASS	6.82
opencode	create-module	4	PASS	8.68
opencode	create-module	5	PASS	6.45
codex	create-module	1	PASS	15.59
codex	create-module	2	PASS	17.39
codex	create-module	3	FAIL	20.78
codex	create-module	4	FAIL	18.24
codex	create-module	5	FAIL	18.84
opencode-tui	create-module	1	PASS	17.59
opencode-tui	create-module	2	PASS	17.51
opencode-tui	create-module	3	PASS	17.06
opencode-tui	create-module	4	PASS	16.34
opencode-tui	create-module	5	PASS	15.89
codebender-tui	create-file	1	PASS	9.66
codebender-tui	create-file	2	PASS	12.18
codebender-tui	create-file	3	PASS	10.76
codebender-tui	create-file	4	PASS	11.14
codebender-tui	create-file	5	PASS	11.33
codebender-tui	edit-two-files	1	PASS	12.78
codebender-tui	edit-two-files	2	PASS	11.69
codebender-tui	edit-two-files	3	PASS	13.54
codebender-tui	edit-two-files	4	PASS	12.70
codebender-tui	edit-two-files	5	PASS	11.27
codebender-tui	find-and-edit	1	PASS	11.18
codebender-tui	find-and-edit	2	PASS	11.75
codebender-tui	find-and-edit	3	PASS	12.96
codebender-tui	find-and-edit	4	PASS	12.15
codebender-tui	find-and-edit	5	PASS	10.92
codebender-tui	find-all-drafts	1	PASS	15.37
codebender-tui	find-all-drafts	2	PASS	12.85
codebender-tui	find-all-drafts	3	PASS	12.76
codebender-tui	find-all-drafts	4	PASS	11.68
codebender-tui	find-all-drafts	5	PASS	11.61
codebender-tui	create-module	1	PASS	11.99
codebender-tui	create-module	2	PASS	10.57
codebender-tui	create-module	3	PASS	11.15
codebender-tui	create-module	4	PASS	13.03
codebender-tui	create-module	5	PASS	12.73
```
