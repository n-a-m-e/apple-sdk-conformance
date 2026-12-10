# Upstream tools and shared fixture. No application or SDK is vendored.
{
  sources = {
    viraptor = "github:viraptor/actool/e7a65f308dea3aa25cf885d2ae33a0caec4448bb";
    applecross = "github:apple-cross-toolchain/rules_applecross/1db4d17f85e9771cc45ba807a0c2d6fc5b4ddcf6";
  };
  assetFixture = "examples/ios/CleanRoom/Resources/Assets.xcassets";
  platform = "iphoneos";
  deploymentTarget = "18.0";
  resourceMatrix = {
    include = [
      { tool = "apple"; os = "macos-26"; replica = 1; }
      { tool = "apple"; os = "macos-26"; replica = 2; }
      { tool = "viraptor"; os = "ubuntu-24.04"; replica = 1; }
      { tool = "viraptor"; os = "ubuntu-24.04"; replica = 2; }
      { tool = "apple27"; os = "xcode-27"; replica = 1; }
      { tool = "apple27"; os = "xcode-27"; replica = 2; }
      { tool = "applecross"; os = "ubuntu-24.04"; replica = 1; }
      { tool = "applecross"; os = "ubuntu-24.04"; replica = 2; }
    ];
  };
}
