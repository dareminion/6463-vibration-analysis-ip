# Reproduction environment

Use Bash with Python 3.11 (standard library), Vivado 2026.1 with xsim and device support for `xc7z020clg400-1`. Put `python3`, `xvlog`, `xelab`, `xsim` and `vivado` on PATH. The [recorded environment](../results/simulation/tools.txt) reports Python 3.11.10+, xsim 2026.1, seed 6463, LANES=4 and FIFO_DEPTH=4.

Select the Python 3.11 environment before running the [README commands](../README.md). The [launcher](../scripts/simulate.sh) accepts older versions during discovery, so its version check alone does not reproduce this environment. Use `--sim xsim` to avoid automatic simulator selection.

The [comparison](comparison.md) uses the same part, 10 ns clock and FIFO depth for each run. Generated vectors, raw logs and intermediate reports stay under ignored `build/`. Absolute paths in saved summaries refer to the original build host.
