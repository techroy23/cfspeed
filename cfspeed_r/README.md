# R (experimental CLI)

Linux, R 4.x, jsonlite, curl and GNU timeout. Independent forked R workers with curl subprocess transport; fork scheduling uses a shared wall-clock deadline on entry and per-worker elapsed timing. Direct HTTP(S) only; explicit proxies and TLS bypass rejected. Process overhead included; caller cancellation and Windows support pending.

```sh
Rscript -e 'install.packages("jsonlite", repos="https://cloud.r-project.org")'
Rscript --vanilla cfspeed_r/main.R --duration 5 --json
```
