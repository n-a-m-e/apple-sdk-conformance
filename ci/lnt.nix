# Local-only performance-report tooling; no server or network submission.
# Hashes are the published PyPI source distribution SHA-256 values.
let
  pkgs = (builtins.getFlake (import ../sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
  ps = pkgs.python312Packages;
  sqlalchemy13 = ps.buildPythonPackage rec {
    pname = "SQLAlchemy";
    version = "1.3.24";
    pyproject = true;
    src = pkgs.fetchPypi { inherit pname version; sha256 = "ebbb777cbf9312359b897bf81ba00dae0f5cb69fba2a18265dcc18a6f5ef7519"; };
    build-system = [ ps.setuptools ];
    doCheck = false;
    pythonImportsCheck = [ "sqlalchemy" ];
  };
in ps.buildPythonApplication rec {
  pname = "llvm-lnt";
  version = "0.4.16";
  pyproject = true;
  src = pkgs.fetchPypi {
    pname = "llvm_lnt";
    inherit version;
    sha256 = "1c601062707bb69368474b22671011d8de1e3d11b7c3a135cf7a999f2043c725";
  };
  build-system = [ ps.setuptools ps.setuptools-scm ];
  dependencies = with ps; [ aniso8601 certifi click flask-restful flask-wtf flask jinja2 markupsafe pyyaml requests sqlalchemy13 werkzeug wtforms ];
  # typing is part of Python 3.12's standard library.
  pythonRemoveDeps = [ "typing" ];
  doCheck = false;
  pythonImportsCheck = [ "lnt.testing" "lnt.lnttool" ];
}
