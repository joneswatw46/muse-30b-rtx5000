# Muse Glimmer 1.5 30B performance

One RTX PRO 5000 Blackwell 72 GB, Ubuntu 26.04, driver 595.71.05,
Muse Inference 0.1.0rc6 with local SM120 fixes. See the [recipe](README.md)
for revisions and build settings. These are reference runs from the prepared
system, before packaging the portable scripts. No sustained-load claim.

## Default pair profile

The server had two slots, BF16 KV, a 131,072-token window, DFlash-2
with 15 draft tokens and two prefix entries. The coding client ran one
task at a time. Each row covers three two-turn tasks. Rates are per
request. Slash-separated values are turn 1 / turn 2 medians.

| Effort | Passed | Judged median (range), s | TTFT, ms | Decode, tokens/s |
| --- | --- | --- | --- | --- |
| high | 3/3 | 14.04 (13.49–15.37) | 46.06 / 75.89 | 204.43 / 205.45 |
| xhigh | 3/3 | 18.21 (15.50–18.71) | 44.41 / 76.37 | 198.73 / 194.61 |

Temperature 1.0, top_p 0.95, top_k 64. Prefix reuse varied. First-turn
cache hits out of 267 input tokens were 0, 266, 266 for high and
46, 266, 266 for xhigh. With only one new token, prefill rates mostly
reflect fixed overhead. Avoid extrapolating them to full prompts.

### Concurrent MySQL development tasks

Two independent tasks started together in each round. Times are to
submission, excluding grading. Each round used fresh tasks. The first
used an already running engine, the next two started after restarts.
Settings were high, temperature 0, top_p 1, top_k 0, seed 42 and a
32,768-token output limit.

| Round | Database selection score | Seconds | CSV score | Seconds |
| --- | ---: | ---: | ---: | ---: |
| 1 | 39/39 | 324.89 | 25/25 | 345.13 |
| 2 | 26/39 | 344.27 | 25/25 | 347.82 |
| 3 | 39/39 | 256.35 | 25/25 | 223.23 |

All six submitted, five had full marks (179/192 points). Across 226
requests, cached tokens divided by total prompt tokens was 80.04%.
Largest prompt: 73,517 tokens. Peak sampled GPU memory: 36,044 MiB.
In a separate six-way mixed-KV trial without prefix caching, all six
tasks timed out at 1,800 seconds. Multiple settings changed together.

## Cold two-turn coding comparison

Each configuration ran merge-intervals-v1 three times at concurrency one,
32,768 context, zero cache hits, xhigh, temperature 1.0, top_p 0.95 and
top_k 20. Turn 2 included the actual turn 1 answer. All 12 tasks stopped
naturally and passed 105 then 209 cases. Judged time starts before turn 1
and ends after turn 2 grading. The judge ran in a substitute Python 3.12
slim image. This was an exploratory comparison.

| KV | Draft | CSV tag | Median judged s | TTFT ms, T1 / T2 | Decode tokens/s, T1 / T2 | Peak MiB |
| --- | --- | --- | ---: | --- | --- | ---: |
| Mixed | off | bc | 48.68 | 109.24 / 120.76 | 66.55 / 66.50 | 16,742 |
| Mixed | 15 | dc | 17.62 | 88.45 / 115.59 | 200.94 / 212.68 | 18,702 |
| BF16 | off | bfbase | 54.47 | 118.10 / 143.22 | 67.92 / 67.83 | 16,678 |
| BF16 | 15 | bfcode | 17.93 | 100.02 / 126.03 | 192.54 / 210.95 | 18,892 |

| Tag | Prefill ms, T1 / T2 | Prefill tokens/s, T1 / T2 | Decode ms, T1 / T2 |
| --- | --- | --- | --- |
| bc | 60.89 / 71.80 | 4384.81 / 6869.89 | 25323.87 / 25522.20 |
| dc | 83.04 / 109.35 | 3215.28 / 4783.77 | 7191.35 / 9173.33 |
| bfbase | 70.58 / 94.90 | 3782.78 / 5456.91 | 22525.91 / 29818.34 |
| bfcode | 93.72 / 120.46 | 2849.00 / 4350.40 | 7578.77 / 10244.09 |

Each timing and rate is an independent median. Peaks are maxima across
the coding requests. Mixed means 39 BF16 and 13 NVFP4 KV layers. All
four use NVFP4 weights. The exports also differ in maximum KV sequences
(16 mixed, 6 BF16). Output lengths varied across runs.

For mixed KV with DFlash, 131,072 context and no prefix cache, one batch
each at 1, 2, 4 and 6 concurrent clients took 17.31, 31.56, 39.21 and
73.89 seconds respectively for the slowest client to finish. All 13
passed. The export allows four draft owners. Draft acceptance was unavailable.

## Long-context retrieval

Each prompt placed three random codes near the beginning, middle and end.
Success required all three in order and a natural stop. Windows include
1,024 reserved output positions. Each row is one request with varied
order records, temperature 1.0, top_p 0.95 and top_k 64.

| Profile / effort | Input / cached | Output | TTFT s | Prefill tokens/s | Decode tokens/s | Total s | Peak MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| pair high | 130048 / 46 | 468 | 30.46 | 4290.29 | 126.42 | 34.16 | 30,988 |
| pair xhigh | 130048 / 149 | 567 | 30.33 | 4304.94 | 157.85 | 33.92 | 30,988 |
| million high | 1047552 / 0 | 378 | 856.65 | 1224.79 | 38.18 | 866.47 | 44,678 |
| million xhigh | 1047552 / 0 | 433 | 856.64 | 1224.81 | 38.18 | 867.90 | 44,678 |

All four passed. Repetitive filler produced different results. With BF16
KV and no cache hits, both 32K prompts passed, both 128K and both 256K
prompts failed, and both full 1M prompts exhausted the output budget
(866.55 and 866.90 s). The full window used no DFlash.

## Data and measurement notes

- [130 request records](requests.csv) include completed responses, including
  wrong answers and length stops. [12 task records](tasks.csv) include
  the six timeouts (omp) and three paired rounds (pair, pair2, pair3).
  Blank means unavailable or inapplicable. Transport failures without a
  response are absent from the request table. An exploratory INT4 1M
  attempt timed out at 1,200 s and a subsequent request returned HTTP 429.
- Client measurements use streaming chat completions on loopback.
  seconds is request duration, ttft_ms measures time to first generated
  token including reasoning. two_turn_judged_s appears only on the second
  turn. Worker metrics supply prefill and decode timings and rates.
  GPU memory was sampled every 500 ms across the whole device and can
  be shared by concurrent requests.
- prompt, cached, new and output count input, reused, newly processed
  and generated tokens. reasoning comes from API usage. body_by_difference
  subtracts reasoning from output and may include tool or formatting tokens.
- bfcache denotes pair, multi denotes concurrent short coding. Code names
  end in the turn number. high and xhigh alone are Chinese coding prompts,
  tool and return mark lookup exchanges. Only code rows enter coding medians.
- For retrieval, bfprobe, bfmid and bflong use BF16 KV with DFlash,
  bffull disables it, nl uses mixed KV, and it / ifinal are exploratory
  INT4 with Q4 KV with / without DFlash. Varied records use bforders,
  norders, orders-prefixed tests or the 131072 bfcache rows. Other retrieval
  rows use repetitive filler. exact records ordered matching.
