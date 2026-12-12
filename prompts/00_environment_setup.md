# 00 environment setup

**Objective** — Inventory the local development environment.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Additional inputs (read only) — No implementation prerequisites.

Only these repository files may be created or modified:

- `docs/environment.md`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Inspect installed Python and numerical packages, SystemVerilog simulator support and FPGA synthesis tools. Record versions, paths, supported target part and proposed clock if known. Separate observed commands from proposed invocations. Avoid installs and source edits.

## Verification

Check version probes, missing executables, inaccessible licenses and unsupported targets. Mark untested capabilities unknown.

## Evidence and acceptance

Provide a reproduction checklist with actual probe outcomes and blockers for each flow. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
