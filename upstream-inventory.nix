# Source-only inventory; not approved runnable build routes.
{
  sources = [
    { id = "handmade-c"; repository = "tommylau-exe/handmade-ios"; rev = "b2d74e0841616519748ac29b13c789d5aaa94e10"; kind = "direct"; roots = [ "." ]; }
    { id = "handmade-uikit"; repository = "tommylau-exe/handmade-ios"; rev = "7b086608f9aa0e2e953c7da7c341267e24fc662c"; kind = "direct"; roots = [ "." ]; }
    { id = "rules-apple"; repository = "bazelbuild/rules_apple"; rev = "22c1f07e15300a04d593d6d17ee9f2791c172dd9"; kind = "bazel"; roots = [ "examples" "test/starlark_tests" ]; }
    { id = "rules-ios"; repository = "bazel-ios/rules_ios"; rev = "0a0d0f886e90fe647047b18e664c67d99577ce06"; kind = "bazel"; roots = [ "tests" "examples" ]; }
    { id = "tuist"; repository = "tuist/tuist"; rev = "d0474439f09326f6e95403cfb74a6d8bd086c60a"; kind = "tuist"; roots = [ "examples/xcode" ]; }
    { id = "isim"; repository = "kolabs-dev/isim"; rev = "a9d8a1b82ef570e925c3d950706c8e8447f59a91"; kind = "isim"; roots = [ "isim/samples" "isim/tests/ui" "isim/tools" ]; }
    { id = "swiftpm"; repository = "swiftlang/swift-package-manager"; rev = "cc06d241b2f8e1c415a22295b559844db53679c1"; kind = "swiftpm"; roots = [ "Fixtures" ]; }
    { id = "swift-build"; repository = "swiftlang/swift-build"; rev = "6402e8993b506e8bf66074a15ac06b3652e21c7d"; kind = "swift-build"; roots = [ "Tests" ]; }
    { id = "xcodegen"; repository = "yonaskolb/XcodeGen"; rev = "9a5e725b6f576216344d5d8f90e3ecab26672501"; kind = "xcodegen"; roots = [ "Tests/Fixtures" ]; }
    { id = "kotlin"; repository = "JetBrains/kotlin"; rev = "0685dbf875908f31a101ce8af97347c0e48f2415"; kind = "gradle"; roots = [ "libraries/tools/kotlin-gradle-plugin-integration-tests/src/test/resources/testProject" "kotlin-native/backend.native/tests" ]; }
    { id = "compose"; repository = "JetBrains/compose-multiplatform"; rev = "7f384be8ff70fa50925f532607515ed2a8558bfb"; kind = "gradle"; roots = [ "examples" ]; }
    { id = "llvm"; repository = "llvm/llvm-project"; rev = "be8e2cad27f14ec1c41fb235a3b063877ae19ddd"; kind = "lit"; roots = [ "lld/test/MachO" "clang/test/CodeGen" "clang/test/CodeGenObjC" "clang/test/CodeGenCXX" ]; }
    { id = "ld64"; repository = "apple-oss-distributions/ld64"; rev = "f60a74eaa2c99585de1dc0f2820e7a9f8aaf522c"; kind = "make"; roots = [ "unit-tests" ]; }
    { id = "llvm-test-suite"; repository = "llvm/llvm-test-suite"; rev = "60759a3d49eaf7e9b86df746fc53fd82fadb3ffa"; kind = "cmake"; roots = [ "SingleSource" "MultiSource" ]; }
    { id = "swift"; repository = "swiftlang/swift"; rev = "987d03f189a9f4d09d143a1faae2340c4b5912f1"; kind = "lit"; roots = [ "test" ]; }
    { id = "rules-swift"; repository = "bazelbuild/rules_swift"; rev = "79f292fe70864957592f1e3d1e67fadf8217f5fe"; kind = "bazel"; roots = [ "examples" "test" ]; }
    { id = "kmp-networking"; repository = "kotlin-hands-on/kmp-networking-and-data-storage"; rev = "a35a672b327c376d0cf4b4a9bc5aa84ef83288ce"; kind = "gradle"; roots = [ "." ]; }
    { id = "swift-export"; repository = "Kotlin/swift-export-sample"; rev = "a3f60fbb9205dd027c6634b36a4c391322744b28"; kind = "gradle"; roots = [ "." ]; }
    { id = "kmp-template"; repository = "Kotlin/KMP-App-Template"; rev = "6b6d09e4f3f5e845116422d59b658791ed6149c6"; kind = "gradle"; roots = [ "." ]; }
    { id = "people-in-space"; repository = "joreilly/PeopleInSpace"; rev = "2db46a039837989b3a9337a56bab832318c05fa4"; kind = "gradle"; roots = [ "." ]; }
    { id = "sqldelight"; repository = "sqldelight/sqldelight"; rev = "74b446bc5bd960f238f681372aba0960714f810b"; kind = "gradle"; roots = [ "." ]; }
    { id = "ktor"; repository = "ktorio/ktor"; rev = "caa1dae2f004843535e5edaf38b2b811090da759"; kind = "gradle"; roots = [ "." ]; }
    { id = "trixnity"; repository = "connect2x-de/trixnity"; rev = "ab124c7fb1a783603b26fc7b34e66e224ec08caa"; kind = "gradle"; roots = [ "." ]; }
    { id = "trixnity-messenger"; repository = "connect2x-de/trixnity-messenger"; rev = "d05d35642a962e026933c47373321ba8f65f2b59"; kind = "gradle"; roots = [ "." ]; }
  ];
}
