# Alternative toolchain conformance

The native Xcode 26.3 / SDK 26.2 default route is the strict reference. LLVM 22 is a control only. Prior aligned SDK artifacts provide 13 candidates (21 architecture lanes), of which two are shared-reference-object linker controls. Every lane has two replicas; prior matched payloads are checked before reuse. No Apple SDK is transferred to Linux.

1. Compare freshly compiled objects for LLVM 17–23 from pinned open Mine headers against independently built Apple native objects. LLVM 17 uses the older pinned Nixpkgs; 18–23 use the current pin.
2. Test each LLVM LLD and two Linux Darwin linker distributions (historical Nixpkgs cctools-port and Darwin Tools Linux 2.4.0, release digest gate or source build). A setup failure is reported rather than silently switching linkers.
3. Build native default, ld_classic, ld_new, ld_prime and public-source ld64 on macOS. Unsupported options are separate failed routes. The default native SDK output is not adjusted.
4. Sweep each verified candidate library and object against every linker, separately record shared-object controls. MiniDarwin also tests its binder-absent input. TinyGo builds its original stub assembly with the tested linker. Record metadata-only alignment against native.
5–7. Capture unwind contents, indirect symbols, bindings, Mach-O load commands and UUIDs; test documented encryption/fixup options one at a time and together. A no-UUID experiment is diagnostic only. Never overwrite UUIDs or binary bytes.
8. A native matching TinyGo/iSim LLD configuration triggers two clean Linux and two clean Mac source builds with the same pinned compiler/linker and input flags. Other winning candidates/linker types remain diagnostic pending a clean cross-host adapter. No clean verification runs without a verified native match.

The sweep reuses independent candidate objects and is not a fresh compilation of each SDK under every compiler. The compiler-version comparison is separate; clean verification reruns source compilation with the selected candidate. Library metadata alignment, retargeting and supplementary binder controls remain explicit qualifications.
