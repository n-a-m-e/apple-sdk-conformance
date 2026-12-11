# Constrained package options, no arbitrary derivation or shell injection.
{ family, definition, options }:
let
  validFlag = s: builtins.isString s && builtins.match "-D[A-Za-z_][A-Za-z0-9_]*(:[A-Z]+)?=[A-Za-z0-9_.,/+:-]+" s != null;
  allowed = if family == "sdks" then [ "retarget" ]
    else [ "doCheck" ] ++ (if definition.kind == "lld" then [ "packagingPatches" "cmakeFlags" ] else if family == "compilers" then [ "cmakeFlags" ] else []);
in
assert builtins.all (k: builtins.elem k allowed) (builtins.attrNames options);
assert builtins.all (k: !(builtins.hasAttr k options) || builtins.isBool options.${k}) [ "doCheck" "retarget" "packagingPatches" ];
assert !(options ? cmakeFlags) || (builtins.isList options.cmakeFlags && builtins.all validFlag options.cmakeFlags);
options
