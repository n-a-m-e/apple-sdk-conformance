# Join selected rows with canonical identities without losing the execution scope.
# In particular, minimal "handmade-c" and "all" have different application lists.
{ selections }:
let
  manifest = import ./case-manifest.nix;
  catalogue = builtins.listToAttrs (map (c: { name = c.id; value = c; }) manifest.cases);
  fromPlan = selection:
    let
      assembly = builtins.elem selection.family [ "research" "retarget" "minimal" ];
      p = if assembly then import ./assembly-plan.nix {
        inherit (selection) family scope;
        laneKeys = selection.laneKeys or [];
        allowSharding = selection.family != "minimal";
      } else import ./execution-plan.nix { inherit (selection) family scope; focus = selection.focus or []; };
      caseFor = row:
        let
          subject = if selection.family == "linker" then row.tool.id else if selection.family == "clean-link" then row.route else row.sdk;
          id = selection.family + "/" + subject + "/" + row.target + "/" + toString row.replica;
          canonical = catalogue.${id};
          definitionSha256 = builtins.hashString "sha256" (builtins.toJSON row);
        in assert canonical.definitionSha256 == definitionSha256;
          canonical // {
            catalogueScope = canonical.scope;
            inherit (selection) scope;
            applicationOrder = p.order or [];
            executionSha256 = builtins.hashString "sha256" (builtins.toJSON ({
              inherit definitionSha256;
              inherit (selection) family scope;
              applicationOrder = p.order or [];
            } // (if assembly then {} else { sdkFilter = p.sdkFilter or ""; focus = selection.focus or []; })));
          };
    in map caseFor p.matrix.include;
  cases = builtins.concatLists (map fromPlan selections);
  ids = map (c: c.id) cases;
in
assert builtins.length ids == builtins.length (builtins.attrNames (builtins.listToAttrs (map (id: { name = id; value = true; }) ids)));
{ inherit cases selections; total = builtins.length cases; }
