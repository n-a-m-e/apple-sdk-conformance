# Remaining failed Handmade C and component compilation lanes

Original failures remain visible. The source-recovery run 48544477723 verified ten independent compilation jobs: Apple public Libc/XNU/pthread, Finch overlay and Darling Libc overlay all produced reference-identical objects. These are composite header results.

- GamePack: upstream documents ISO C only, no POSIX unistd.h. Test the original headers over the public-source POSIX base, explicitly labelled composite. Inspect the header trace: if only the base is used, do not count this as a GamePack implementation of POSIX.
- Kuna: the pinned fixture is Objective-C/Swift-specific, not a C sysroot. Keep its original failure; no artificial standalone SDK.
- Morpheus and Refract: current pinned revisions still lack sleep; separately supplemented declaration tests already match the reference object. Do not count those as original successes.
- Pthread, malloc, libplatform, Apple dispatch and Swift corelibs dispatch: retry actual upstream header compilation on the working public-source header base. Use PadMint's original device-only TargetConditionals for ARM64, and the generated public availability header. Component syntax success is not Handmade C or full application success.
- Darling Nix: resolved source headers compile, but its separate whole SDK derivation still fails during Nix evaluation.
