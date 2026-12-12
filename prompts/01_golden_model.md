# 01 golden model

**Objective** — Build the integer oracle and reproducible demo data.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — None

Only these repository files may be created or modified:

- `model/golden.py`
- `model/test_golden.py`
- `model/low.mem`
- `model/high.mem`
- `docs/golden.md`
- `results/simulation/golden.md`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Design and freeze both tap sets per Arithmetic. Document response and quantization. Generate deterministic stimuli, S/F traces for each band and request/expected response packets under build/vectors/. Use one fixed-width zero-padded hex token per line, separate files per case and stream. Document names, seeds and regeneration command.

## Verification

Independently check impulse order, isolated channels, signed half steps, clipping, maximum square sums, ties, swapped 50/200 Hz tones, mixtures, silence, frame clear and packet counts. Regenerate twice and compare.

## Evidence and acceptance

Require repeatable vectors, correct tone winners and passing arithmetic checks. Record measured response and test summary. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
