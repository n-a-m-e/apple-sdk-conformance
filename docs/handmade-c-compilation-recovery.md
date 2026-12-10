# Handmade C compilation recovery

Original failure lanes stay in the matrix. Recovery lanes use the same reference source, LLVM 22, targets, flags and two replicas. Do not count a composite result as an additional independent complete SDK.

| Lane | Input correction | Classification |
|---|---|---|
| apple-oss-libc-assembled | Public Libc headers, public XNU headers and their original availability generators | Public source composite |
| finch-oss-overlay | Finch's original private-header overlay with the same public source base | Composite overlay |
| darling-libc-resolved | Standalone Darling Libc revision with the resolved Darling family header tree | Composite overlay |
| librecompat-scion-overlay | Original librecompat include_next wrapper with the pinned Scion public headers | Composite overlay |

Header tracing is captured in compile.log. A byte-identical object only establishes the tested compilation path; it does not establish full SDK equivalence or runtime functionality. GamePack and Kuna do not supply unistd.h; do not manufacture their missing C headers or count an unrelated sysroot as their own. XNU by itself is a kernel header component, and Finch's original assembly expects a separate public SDK. No proprietary SDK is used in the recovery lanes.
