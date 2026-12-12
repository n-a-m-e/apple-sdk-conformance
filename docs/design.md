# Design

See the core objectives in AGENTS.md. Nix resolves selected application and upstream regression cases, with two independent replicas and native Apple references. Hestia evaluates dependency derivations and builds/cache-distributes them through its upstream matrix action. Workers and the verifier use locked flake outputs; the main Linux workers and verifier consume the Hestia cache read-only. Native Nix upstream substitution remains the underlying package mechanism. Measured products are never Nix cache outputs.

GitHub artifacts carry current-attempt plans, evidence and machine-readable comparison results. Verify identity, integrity, unsigned architecture and original complete payload equality independently. Native upstream tests use their own execution and result formats. Keep original files; regenerate detailed diagnostics with upstream tools when needed.

No legacy result formats, optional cache backends, cache-proof jobs, automated diagnostics, runtime or SDK-wide capability probes are retained. Synthetic identity and reference-derived alignment are removed. Genuine linker patches and public SDK retargeting remain explicitly identified inputs. Standalone classic regression and larger Apple application workflows still need consolidation. Lock generation and execution qualification remain outstanding.
