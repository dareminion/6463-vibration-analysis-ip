# Two-Channel, Two-Band Vibration Analysis Accelerator

ECE-GY 6463 Advanced Hardware Design · Darren Kuo, Andy Deng, and Khaliduzzaman Mredul

The planned SystemVerilog accelerator will classify each vibration channel by comparing energy from two 16-tap FIR filters over 128 samples. A Python reference and simulated AXI4-Stream host will support evaluation without a physical board.

**Preparation only.** Implementation files are empty. No verification or synthesis results are available.

## Repository guide

- [Proposal](project_proposal.md) and [initial plan](plans/initial_plan.md) preserve the original scope.
- [Requirements](plans/requirements.md), [interface contract](plans/interfaces.md) and [implementation order](plans/implementation_order.md) define the work.
- `rtl/`, `model/`, `tb/` and `scripts/` reserve hardware, Python, testbench and automation files.
- `docs/` will hold design notes. `results/simulation/` and `results/synthesis/` will hold curated evidence.

## Implementation prompts

Follow [AGENTS.md](AGENTS.md) and use one prompt per session. After setup, 01 and 03–06 can proceed independently. FIR needs 01. Integrate after all blocks pass, then verify, synthesize and document. Comparison is optional.

- [00 environment setup](prompts/00_environment_setup.md)
- [01 golden model](prompts/01_golden_model.md)
- [02 fir engine](prompts/02_fir_engine.md)
- [03 energy accumulator](prompts/03_energy_accumulator.md)
- [04 stream fifo](prompts/04_stream_fifo.md)
- [05 axis input](prompts/05_axis_input.md)
- [06 axis output](prompts/06_axis_output.md)
- [07 top level integration](prompts/07_top_level_integration.md)
- [08 system verification](prompts/08_system_verification.md)
- [09 synthesis](prompts/09_synthesis.md)
- [10 architecture comparison](prompts/10_architecture_comparison.md)
- [11 final documentation](prompts/11_final_documentation.md)
