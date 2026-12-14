# Development environment inventory (prompt 00)

Probed on 2026-12-13 on the team member's Windows workstation. Everything under
"Observed" was actually executed; everything under "Proposed" was **not** run.
No packages were installed and no source files were edited during this inventory.

## Summary by flow

| Flow | Status on this machine | Blocker / note |
|---|---|---|
| Python golden model (integer math, vectors, unit tests) | **Available** | Python 3.11.9 (stdlib only) and Python 3.14.7. No `pytest` in either interpreter, so tests must use stdlib `unittest`. |
| Python numerics and figures | **Available via Python 3.14 only** | numpy 2.5.3, scipy 1.18.1, matplotlib 3.11.2 exist only in 3.14 (`py -3.14` or `python3`). The default `python` (3.11.9) has none of them. |
| Shell automation (`scripts/*.sh`) | **Available** | Git Bash 5.3.15 (MSYS/MINGW64). No `make`. |
| SystemVerilog simulation | **Blocked: no simulator** | No Icarus Verilog, Verilator, Vivado xsim, Questa/ModelSim, VCS, Xcelium or Riviera on `PATH` or anywhere on `C:\`. |
| FPGA synthesis and timing | **Blocked: no synthesis tool** | No Vivado, Yosys, Quartus or other synthesis tool found. Part support and licensing are therefore **unknown**. |
| Installing missing tools | **Blocked** | Prohibited by `AGENTS.md` and the prompts ("avoid installs", "do not change dependencies"). Separately, pip cannot reach PyPI because SSL verification fails behind the corporate proxy. WSL is not installed. |

Impact: prompts 01 (Python only) can complete here. Any RTL compile,
simulation or synthesis evidence required by prompts 02–10 cannot be produced on
this machine until a simulator and/or Vivado are available.

## Observed probes

All commands were run from PowerShell 5 on Windows 11 Enterprise 10.0.26200
(Intel i5-1145G7, 31.7 GB RAM).

| # | Command (abbreviated) | Actual outcome |
|---|---|---|
| 1 | `Get-Command <tool>` for 43 tool names | Found: `python` → `C:\Users\andeng\AppData\Local\Programs\Python\Python311\python.exe`; `python3` → WindowsApps alias; `py` → `C:\WINDOWS\py.exe`; `pip`; `git`; `wsl.exe` (stub only). **Missing**: `iverilog`, `vvp`, `verilator`, `vivado`, `xvlog`, `xelab`, `xsim`, `yosys`, `nextpnr-xilinx`, `vsim`, `vlog`, `vcs`, `xrun`, `quartus_sh`, `gtkwave`, `sby`, `sv2v`, `slang`, `verible-verilog-lint`, `cocotb-config`, `ghdl`, `tclsh`, `make`, `gcc`, `g++`, `clang`, `cmake`, `docker`, `podman`, `conda`, `node`, `dot`, `pandoc`. |
| 2 | `Test-Path` on `C:\Xilinx`, `C:\AMD`, `C:\intelFPGA`, `C:\intelFPGA_lite`, `C:\altera`, `C:\iverilog`, `C:\oss-cad-suite`, `C:\msys64`, `C:\cygwin64`, `C:\questasim64`, `C:\modeltech64`, `C:\lscc`, `C:\Gowin`, `C:\Microchip`, `C:\NIFPGA`, user-local `oss-cad-suite` | All **absent**. National Instruments LabVIEW 2020–2023 and Keysight/Agilent IO Libraries are installed, but `C:\NIFPGA` (where LabVIEW FPGA places Xilinx compile tools) is absent. |
| 3 | `cmd /c "dir /s /b C:\vivado.bat C:\xvlog.bat C:\xsim.bat C:\iverilog.exe C:\verilator*.exe C:\vsim.exe C:\yosys.exe C:\quartus_sh.exe C:\vlog.exe C:\riviera*.exe C:\vsimsa.bat C:\vcs"` (whole-drive search, ~4 min) | **No** simulator or synthesis executables. The only hits were pip-internal `pip\_internal\vcs` directories (version-control helpers, unrelated to Synopsys VCS). |
| 4 | `wsl --status` | "The Windows Subsystem for Linux is not installed." |
| 5 | `python --version`; `python -m pip list` | Python 3.11.9 (MSC v.1938, 64-bit). Packages: `pip 24.0`, `setuptools 65.5.0` only. pip's version check failed with `SSLCertVerificationError ... unable to get local issuer certificate` for `pypi.org`. |
| 6 | `python3 --version` | Python 3.14.7 (the WindowsApps alias resolves to the 3.14 install). |
| 7 | `py -0p` | `-V:3.14` → `C:\Users\andeng\AppData\Local\Python\pythoncore-3.14-64\python.exe`; `-V:3.11` → `...\Python311\python.exe`. |
| 8 | `py -3.14 -c "import numpy, scipy, matplotlib ..."` | `3.14.7 numpy 2.5.3 scipy 1.18.1 matplotlib 3.11.2`. |
| 9 | `find_spec('pytest')` under both interpreters | Not installed in either. `unittest` is available. |
| 10 | `C:\Users\andeng\AppData\Local\Programs\Git\bin\bash.exe --version` and `bash -lc 'command -v python; python --version; py -3.14 --version; uname -a'` | GNU bash 5.3.15(2)-release; `uname`: `MINGW64_NT-10.0-26200 ... Msys`. Inside bash, `python` → 3.11.9 and `py -3.14` → 3.14.7. Git `usr\bin` provides `sh`, `diff`, `cmp`, `sha256sum`, `grep`, `sed`, `awk`, `perl`, `tee`; **no** `make`. |
| 11 | `git --version`; `git rev-parse --is-inside-work-tree` (repo root) | git 2.56.0.windows.3. The repository folder is **not** a git work tree ("fatal: not a git repository"), so tracked-file checks are unavailable until it is cloned/initialized by the team. |

## Target part and clock

| Item | Value | Provenance |
|---|---|---|
| Proposed part | `xc7z020clg400-1` (Zynq-7020, PYNQ-Z2 board) | Course page [Finding the FPGA part](https://sdrangan.github.io/hwdesign/docs/support/amd/fpga_part.html) lists it as one of the two class targets (the other is `xczu48dr-ffvg1517-2-e`, RFSoC 4x2). |
| Proposed clock | 100 MHz (10.000 ns period) on `clk` | Design proposal only. Typical PS-supplied fabric clock; not measured. |
| Part supported by an installed tool? | **Unknown** | No synthesis tool is installed here, so the part, device files and licence could not be checked. |

Throughput sanity (arithmetic, not a measurement): the requirement of 2,000
input samples/s equals 256 samples per 128 ms frame. At an assumed 100 MHz,
a header-to-header spacing of P cycles yields 256 × 10⁸ / P samples/s, so the
target holds for any P below 12.8 million cycles.

## Proposed invocations (not run here)

These are the commands later prompts intend to use once tools exist.
`$REPO` is the repository root; all generated files go under `build/`.

| Flow | Proposed command |
|---|---|
| Golden model | `python3 model/golden.py --out build/vectors` and `python3 -m unittest discover -s model -p "test_*.py"` (stdlib only for the integer model; figures need matplotlib). |
| Vivado xsim | `xvlog -sv rtl/<module>.sv tb/tb_<module>.sv` → `xelab -debug off tb_<module> -s tb_<module>` → `xsim tb_<module> -R`, run inside `build/sim/<name>/`. |
| Icarus Verilog (≥ 12) | `iverilog -g2012 -o build/sim/<name>/sim.vvp rtl/<module>.sv tb/tb_<module>.sv && vvp build/sim/<name>/sim.vvp`. SystemVerilog subset support is **unknown** until tried. |
| Verilator (≥ 5) | `verilator --binary --timing -Wall --top-module tb_<module> rtl/<module>.sv tb/tb_<module>.sv` (also needs a C++ compiler and make, both absent here). |
| Vivado synthesis | `vivado -mode batch -source scripts/synthesize.tcl -tclargs <args>` targeting `xc7z020clg400-1`, 10 ns clock. |
| Open-source estimate (alternative) | `yosys -p "synth_xilinx -family xc7 -top vibration_top"` (resource estimate only, no timing sign-off). |

## Reproduction checklist

Each line records what was actually observed on 2026-12-13.

- [x] Python 3.11.9 runs (`python --version`). Standard library only.
- [x] Python 3.14.7 runs with numpy 2.5.3, scipy 1.18.1, matplotlib 3.11.2 (`py -3.14`).
- [ ] `pytest`: **missing** in both interpreters. Use `unittest`.
- [x] Git Bash 5.3.15 runs and can call both Pythons. No `make`.
- [ ] SystemVerilog simulator: **missing** (probes 1–3). All RTL compile and simulation checks are blocked.
- [ ] FPGA synthesis (Vivado or Yosys): **missing** (probes 1–3). Part support, licence, timing and utilisation are **unknown**.
- [ ] Waveform viewer: **missing** (not required for self-checking benches).
- [ ] Package installation: not attempted (policy). PyPI is unreachable by pip due to SSL interception.
- [ ] Git work tree: **absent**. Tracked-file audits need a clone or `git init` by the team.

## Untested capabilities (unknown)

- Which SystemVerilog-2012 constructs a future simulator accepts (for example `$urandom`, queues, `always_ff`, `logic signed` arithmetic).
- Whether the proposed part is installed and licensed in the team's Vivado version, and whether 100 MHz closes timing.
- Byte-exact reproducibility of floating-point tap design across operating systems (the golden model therefore freezes and checks the quantized `.mem` files).
