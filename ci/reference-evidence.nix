# Immutable evidence sources; the route identity is part of the reference.
{
  handmade-c = {
    native = { run = "48550211021"; prefix = "native-tools"; routes = [ "default" "classic" ]; };
    sharedOpen = { run = "48506483952"; prefix = "generated-c"; classification = "shared-object-control"; };
    officialOpenLLVM = { run = "48525512643"; prefix = "apple-reference"; routes = [ "open-llvm" ]; };
  };
}
