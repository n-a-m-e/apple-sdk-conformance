# Research component adapters

The dedicated Handmade C research workflow executes independently sourced header probes, fixed upstream linker-stub experiments and framework inventories. Audit-only lanes fetch only the pinned, selected source paths, record the provenance and do not execute upstream build recipes. These are distinct from the complete SDK retargeting and Apple reference workflows.

Morpheus and Apple OSS Libc compile the original C reference without fallback system headers. LLVM fixtures and Silk use a previously verified generated-SDK object as an explicitly shared input to isolate the linker. Silk's pre-existing symbol table is serialized from its pinned source; no application import is added to it. AnyFS records the original framework stub contents and export inspection. None of these routes is independent SDK qualification.

MiniCompiler emits application-derived exports and is intentionally an audit-only control. DarNix and OpenOSX require proprietary Apple inputs for normal builds; no execution. Historical Nixpkgs, Darwinbuild, librecompat, Rasmalai, Rosemary, Arcan and GNUstep need further isolation or a later relevant capability fixture. Cider, Iron, Zynx and other unpinned leads remain in the research catalog until source and provenance are established.
