# Clean conformance branch
One orchestration workflow and one reusable worker. Add registry entries rather than workflows per experiment. Fetch pinned upstream sources, use free hosted runners and no Docker, never export official SDKs. No historical CI result imports. Two independent fresh compilations per case, original complete payload comparison, explicit exclusions. Synthetic identity and aligned or retargeted inputs are diagnostic-only; never rewrite binaries or copy reference UUIDs. Expectations do not qualify failures. No ci/start.json or workflow dispatch until explicitly approved. Prefer Nix and upstream tools; add capabilities incrementally.

Experimental branches inherit a pinned baseline; use experiment.nix for exact focused cases and named Linux package variants with standard local or hash-pinned remote patches. Never vendor upstream source. Do not merge exploratory patches or results without review; no activation until explicitly approved.

Use approximately 5–20 workflows as a flexible guideline; one per distinct responsibility, not per SDK, linker, or experiment. No automatic activation while preparing the clean branch.
