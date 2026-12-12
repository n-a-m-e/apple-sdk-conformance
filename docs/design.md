# Design

See the core objectives in AGENTS.md. Nix resolves selected application and upstream regression cases, with two independent replicas and native Apple references. Hestia evaluates dependency derivations and builds/cache-distributes them through its upstream matrix action. Workers and the verifier use locked flake outputs; the main Linux workers and verifier consume the Hestia cache read-only. Native Nix upstream substitution remains the underlying package mechanism. Measured products are never Nix cache outputs.

GitHub artifacts carry current-attempt plans, evidence and machine-readable comparison results. Verify identity, integrity, unsigned architecture and original complete payload equality independently. Native upstream tests use their own execution and result formats. Keep original files; regenerate detailed diagnostics with upstream tools when needed.

No legacy result formats, optional cache backends, cache-proof jobs, automated diagnostics, runtime or SDK-wide capability probes are retained. Synthetic identity and reference-derived alignment are removed. Genuine linker patches and public SDK retargeting remain explicitly identified inputs. Classic linker regressions now use the shared plan, worker and verifier; upstream Makefiles remain authoritative. Lock generation and execution qualification remain outstanding.

Native lit JSON is retained only in the original worker artifacts; no XML or copied report tree is generated. Binary inspection is performed by the independent verifier, not recorded as a redundant application artifact. Larger native applications retain necessary dependency identity and original payloads, not link maps, derived symbol dumps or duplicate plist listings.

Larger native applications share the same planner, reference workers, evidence identity, artifact storage and independent verifier. Their upstream build adapters retain payloads and executables rather than a nonexistent single intermediate object. They establish native reproducibility only until Linux counterparts exist. Native Xcode metadata is no longer overridden with a fabricated host build identifier.

Each public SDK and target exposes a single build-ready Nix package. Internal assembly, patching and stub retargeting derivations remain in its dependency graph, which Hestia manages. Compile and link use that same sysroot; retain its NAR hash and the immutable SDK definition. Retargeting only changes library stubs, not header contents. Fresh compilation must validate that using the final sysroot does not introduce unintended differences.
