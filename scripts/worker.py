"""Execute resolved cases using native tools; never cache measured outputs."""
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import traceback


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_json(path):
    return json.loads(Path(path).read_text())


def write_json(path, value):
    Path(path).write_text(json.dumps(value, indent=2) + "\n")


def check_run():
    subprocess.run(["git", "diff", "--quiet", "HEAD", "--"], check=True)
    require(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
            == os.environ["GITHUB_SHA"], "wrong checkout")
    identity = read_json("run.json")
    require(identity == {
        "commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
        "attempt": os.environ["GITHUB_RUN_ATTEMPT"],
        "plan": hashlib.sha256(Path("plan.json").read_bytes()).hexdigest(),
    }, "wrong run attempt or plan")
    return identity


def execute(case, work, log):
    """One fresh case. Arguments, cwd and environment are explicit."""
    evidence, payload = Path("evidence").resolve(), Path("payload").resolve()
    env = {k: v for k, v in os.environ.items() if not k.startswith("CG_")}
    runtime = case.get("runtime", {})
    stage = "setup"

    def run(*args, cwd=None, output=None, append=False, capture=False, check=True):
        args = [str(arg) for arg in args]
        log.write(("+ " + (f"cd {shlex.quote(str(cwd))} && " if cwd else "") + shlex.join(args) + "\n").encode())
        log.flush()
        if output is not None:
            with Path(output).open("ab" if append else "wb") as stream:
                result = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                        stdout=stream, stderr=log)
        else:
            result = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                    stdout=subprocess.PIPE if capture else log, stderr=log)
        if capture:
            log.write(result.stdout)
            log.flush()
        if check:
            result.check_returncode()
        return result.stdout.decode().strip() if capture else result.returncode

    def package(name, output="out"):
        require(re.fullmatch(r"[a-z0-9][a-z0-9-]*", name) and re.fullmatch(r"[A-Za-z0-9_+-]+", output),
                "invalid Nix package selection")
        roots = Path(os.environ["RUNNER_TEMP"]) / "nix-dependency-roots"
        roots.mkdir(exist_ok=True)
        path = Path(run("nix", "build", "--no-update-lock-file", "--out-link",
                        roots / f"{name}-{output}", "--print-out-paths", f".#{name}^{output}", capture=True))
        require(path.is_absolute() and path.is_dir(), "missing Nix output")
        return path

    def xcrun(tool):
        return run("xcrun", "--sdk", sdkname, "--find", tool, capture=True)

    def prepend_path(*paths):
        env["PATH"] = os.pathsep.join([*map(str, paths), env["PATH"]])

    def publish(exe, bundle=None, normalize=False):
        nonlocal stage
        stage = "collect"
        shutil.copyfile(exe, payload / "executable.tmp")
        (payload / "executable.tmp").replace(evidence / "executable")
        if bundle is not None:
            stage = "package"
            if normalize:
                exe.chmod(0o755)
                (bundle / "Info.plist").chmod(0o644)
            run("tar", "--format=gnu", "--sort=name", "--mtime=@0", "--owner=0", "--group=0",
                "--numeric-owner", "-cf", payload / "payload.tar", "-C", bundle.parent, bundle.name)
            (payload / "payload.tar").replace(evidence / "payload.tar")

    try:
        require(all(re.fullmatch(r"CG_[A-Z0-9_]+", k) and isinstance(v, str) and re.fullmatch(r"[0-9]+", v)
                    for k, v in runtime.items()), "invalid runtime controls")
        env.update(runtime)
        app = case.get("appDefinition", {})
        kind = case.get("suite", app.get("kind"))
        sdk, target = case.get("sdk"), case.get("target", "")
        simulator = target.startswith("simulator")
        sdkname = "iphonesimulator" if simulator else "iphoneos"
        if sdk == "apple":
            policy = json.loads(run("nix", "eval", "--json", "--file", "xcode-policy.nix", capture=True))
            env["DEVELOPER_DIR"] = policy["xcodePath"]
            require(Path(env["DEVELOPER_DIR"]).is_dir(), "missing selected Xcode")
            run("xcodebuild", "-version", output=evidence / "xcode.txt")
            versions = (evidence / "xcode.txt").read_text().splitlines()
            require(f'Xcode {policy["xcodeVersion"]}' in versions and
                    f'Build version {policy["xcodeBuild"]}' in versions, "wrong Xcode version")
            for flag, name in [("--show-sdk-version", "sdk-version.txt"), ("--show-sdk-build-version", "sdk-build.txt")]:
                run("xcrun", "--sdk", sdkname, flag, output=evidence / name)
            require((evidence / "sdk-version.txt").read_text().strip() == policy["iosSDKVersion"], "wrong SDK version")
            if not simulator and policy["iosSDKBuild"] is not None:
                require((evidence / "sdk-build.txt").read_text().strip() == policy["iosSDKBuild"], "wrong SDK build")
        key = (app or case.get("source", {})).get("sourceKey")
        src = None
        if key:
            src = (package("source-" + key) / "source").resolve(strict=True)
            require(src.is_dir(), "missing upstream source")
            run("nix", "hash", "path", src, output=evidence / "source.nar")
        if kind in ("asm", "c", "objc", "compiler-suite"):
            if sdk == "apple":
                root = run("xcrun", "--sdk", sdkname, "--show-sdk-path", capture=True)
            else:
                root = package(f"sdk-{sdk}-{target}")
                run("nix", "hash", "path", root, output=evidence / "sdk.nar")
            triple = case["triple"]
            arch = triple.split("-", 1)[0]

        if kind in ("asm", "c", "objc"):
            stage = "compiler"
            driver, extra = [], []
            if case["compilerDefinition"]["kind"] == "xcrun":
                cc = xcrun("clang")
            else:
                definition = case["compilerDefinition"]
                require(definition["kind"] == "nix", "unsupported compiler")
                cc = package(case["compiler"]) / "bin" / definition.get("executable", "clang")
                driver = definition.get("arguments", [])
                extra = case["profile"]["metadataFlags"]
                if Path(cc).name == "zig":
                    env.update(ZIG_GLOBAL_CACHE_DIR=str(work / "global"), ZIG_LOCAL_CACHE_DIR=str(work / "local"))
            run(cc, *driver, "--version")
            if Path(cc).name == "zig":
                run(cc, "version")
            run("sha256sum", cc, output=evidence / "compiler.sha256")
            stage = "source"
            if kind == "asm":
                source, flags, extra = f"tests/minimal-{arch}.s", [], []
            else:
                source, flags = src / app["file"], list(app["flags"])
                if app.get("embedDir"):
                    embed = src / app["embedDir"]
                    require(embed.is_dir(), "missing embed directory")
                    flags.append(f"--embed-dir={embed}")
            stage = "compile"
            run(cc, *driver, "-target", triple, "-isysroot", root, *flags, *extra, "-c", source, "-o", "payload/main.o")
            stage = "collect"
            (payload / "main.o").replace(evidence / "main.o")
            stage = "linker"
            linker = case["linkerDefinition"]["kind"]
            if linker == "native":
                ld = run("xcrun", "--find", "ld", capture=True)
            else:
                tools = package(case["linker"]) / "bin"
                ld = (run("find", "-L", tools, "-type", "f", "-name", "*-ld", "-print", "-quit", capture=True)
                      if linker == "cctools" else tools / {"lld": "ld64.lld", "mold": "ld64.mold"}[linker])
            if run(ld, "--version", check=False):
                run(ld, "-v", check=False)
            run("sha256sum", ld, output=evidence / "linker.sha256")
            stage = "prepare-bundle"
            for name in ("RC_UUID_SALT", "LD_FORCE_LEGACY_VERSION_LOAD_CMDS"):
                env.pop(name, None)
            leaf = app["leaf"]
            bundle = Path("payload") / app["bundleName"] if app["bundle"] else None
            exe = (bundle or Path("payload")) / leaf
            if bundle:
                bundle.mkdir()
                plist = (src / app["plist"]).resolve(strict=True)
                require(plist.is_relative_to(src), "plist escapes source")
                if app.get("template"):
                    control = dict(plists=[str(plist)], forced_plists=[{"CFBundleExecutable": leaf}],
                                   output=str(bundle / "Info.plist"), binary=False, target=leaf,
                                   variable_substitutions=dict(PRODUCT_NAME=leaf, PRODUCT_BUNDLE_IDENTIFIER="org.example." + leaf,
                                                               PRODUCT_BUNDLE_PACKAGE_TYPE="AAPL"))
                    write_json(evidence / "plist-control.json", control)
                    run("python3", src / "tools/plisttool/plisttool.py", "evidence/plist-control.json")
                else:
                    run("install", "-m", "644", plist, bundle / "Info.plist")
                for resource in app.get("resources", []):
                    source = (src / resource["source"]).resolve(strict=True)
                    dest = Path(resource["destination"])
                    require(source.is_relative_to(src) and not dest.is_absolute() and ".." not in dest.parts
                            and str(dest) != leaf and not (bundle / dest).exists(), "invalid resource")
                    run("install", "-D", "-m", "644", source, bundle / dest)
            frameworks = ["-framework", app["framework"]] if app.get("framework") else []
            if kind == "objc":
                frameworks.append("-lobjc")
            if linker == "native":
                flag = "-ld_classic" if case["linker"] == "apple-classic" else "-ld_new"
                cmd = [cc, "-target", triple, "-isysroot", root, "-Wl," + flag, "-Wl,-no_adhoc_codesign",
                       "evidence/main.o", *frameworks, "-o", exe]
            else:
                profile = case["profile"]
                cmd = [ld, "-arch", arch, "-platform_version", "ios-simulator" if simulator else "ios",
                       profile["deploymentVersion"], profile["sdkVersion"], "-no_adhoc_codesign",
                       *([] if linker == "cctools" else ["-fixup_chains"]), "-syslibroot", root,
                       "evidence/main.o", "-lSystem", *frameworks, "-o", exe]
            stage = "link"
            run(*cmd)
            publish(exe.resolve(), bundle.resolve() if bundle else None, normalize=True)

        elif kind == "xcode-project":
            stage = "source"
            run("cp", "-a", str(src / app["directory"]) + "/.", work)
            run("chmod", "-R", "u+w", work)
            if (work / "Podfile.lock").is_file():
                run("cmp", "Podfile.lock", "Pods/Manifest.lock", cwd=work)
            project, leaf, configuration = app["container"], app["leaf"], app["configuration"]
            container = [{".xcworkspace": "-workspace", ".xcodeproj": "-project"}[Path(project).suffix], project]
            flags = [*container, "-scheme", app["scheme"], "-configuration", configuration]
            signing = ["CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO",
                       "OTHER_LDFLAGS=$(inherited) -Wl,-no_adhoc_codesign"]
            stage = "toolchain"
            tools = evidence / "toolchain.txt"
            if sdk == "apple":
                run("sha256sum", xcrun("clang"), xcrun("ld"), output=tools)
                if app.get("swift"):
                    swift = xcrun("swiftc")
                    run(swift, "--version", output=tools, append=True)
                    run("sha256sum", swift, output=tools, append=True)
                cmd = ["xcodebuild", *flags, "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
                       "-derivedDataPath", work / "derived", "ARCHS=x86_64", "ONLY_ACTIVE_ARCH=NO",
                       *signing, "-disableAutomaticPackageResolution", "build"]
                bundle = work / "derived/Build/Products" / (configuration + "-iphonesimulator") / (leaf + ".app")
            else:
                dist = package("isim-distribution")
                cc, ld = package(case["compiler"]) / "bin/clang", package(case["linker"]) / "bin/ld64.lld"
                prepend_path(ld.parent, cc.parent)
                env.update(CLANG=str(cc), ISIM_SDK=str(dist / "sdk"), ISIM_BUILD_VERBOSE="1")
                sibling = cc.resolve().parent / "ld64.lld"
                require(not os.access(sibling, os.X_OK) or sibling.resolve() == ld.resolve(), "unintended sibling linker")
                require(Path(shutil.which("ld64.lld", path=env["PATH"])).resolve() == ld.resolve(), "wrong PATH linker")
                tools.write_text("iSim release NAR: ")
                run("nix", "hash", "path", dist, output=tools, append=True)
                with tools.open("a") as stream:
                    stream.write("SDK NAR: ")
                for command in [("nix", "hash", "path", dist / "sdk"), (cc, "--version"), (ld, "--version"), ("sha256sum", cc, ld)]:
                    run(*command, output=tools, append=True)
                if app.get("swift"):
                    swift = package("isim-swift")
                    env["ISIM_SWIFT_TOOLCHAIN"] = str(swift)
                    with tools.open("a") as stream:
                        stream.write("Swift compiler NAR: ")
                    run("nix", "hash", "path", swift, output=tools, append=True)
                    run(swift / "bin/swift-frontend", "--version", output=tools, append=True)
                    run(dist / "bin/isim", "toolchain", "status", output=tools, append=True)
                cmd = [dist / "bin/isim", "build", *flags, "-o", work / "products", "-disableAutomaticPackageResolution", *signing]
                bundle = work / "products" / (leaf + ".app")
            stage = "build"
            run(*cmd, cwd=work)
            publish(bundle / leaf, bundle)

        elif kind == "compiler-suite":
            llvm = package("lit-llvm-" + case["inspectVersion"]) / "bin"
            prepend_path(llvm)
            if sdk == "apple":
                cc, cxx, ld, ar, ranlib, strip = map(xcrun, ("clang", "clang++", "ld", "ar", "ranlib", "strip"))
                linkflags = "-Wl,-no_adhoc_codesign,-ld_new"
                sysroot = root
            else:
                compiler = package(case["compiler"]) / "bin"
                cc, cxx = compiler / "clang", compiler / "clang++"
                ld = package(case["linker"]) / "bin/ld64.lld"
                ar, ranlib, strip = (llvm / name for name in ("llvm-ar", "llvm-ranlib", "llvm-strip"))
                linkflags = f"--ld-path={ld} -Wl,-no_adhoc_codesign"
                sysroot = work / ("iPhoneSimulator.sdk" if simulator else "iPhoneOS.sdk")
                sysroot.symlink_to(root, target_is_directory=True)
            require(Path(sysroot).is_dir(), "missing sysroot")
            toolchain = evidence / "toolchain.cmake"
            settings = dict(SYSTEM_NAME="iOS", OSX_SYSROOT=sysroot, OSX_ARCHITECTURES=arch,
                            OSX_DEPLOYMENT_TARGET=triple.split("-apple-ios", 1)[1].removesuffix("-simulator"),
                            SYSTEM_PROCESSOR=case["processor"], C_COMPILER=cc, CXX_COMPILER=cxx,
                            C_COMPILER_TARGET=triple, CXX_COMPILER_TARGET=triple, TRY_COMPILE_TARGET_TYPE="STATIC_LIBRARY",
                            AR=ar, RANLIB=ranlib, STRIP=strip, EXE_LINKER_FLAGS_INIT=linkflags, FIND_ROOT_PATH=sysroot,
                            FIND_ROOT_PATH_MODE_PROGRAM="NEVER", FIND_ROOT_PATH_MODE_LIBRARY="ONLY",
                            FIND_ROOT_PATH_MODE_INCLUDE="ONLY", FIND_ROOT_PATH_MODE_PACKAGE="ONLY")
            toolchain.write_text("".join(f'set(CMAKE_{k} "{v}")\n' for k, v in settings.items()))
            run("sha256sum", cc, cxx, ld, ar, ranlib, strip, llvm / "llvm-objdump", output=evidence / "tools.sha256")
            stage = "configure"
            query = work / ".cmake/api/v1/query"
            query.mkdir(parents=True)
            (query / "codemodel-v2").touch()
            run("cmake", "-S", src, "-B", work, "-G", "Ninja", "--toolchain", toolchain, "-DTARGET_OS=Darwin",
                "-DARCH=" + case["architecture"], "-DENDIAN=" + case["endian"],
                "-DTEST_SUITE_SUBDIRS=" + ";".join(case["directories"]),
                *[f"-DTEST_SUITE_EXTRA_{k}_FLAGS=" + " ".join(case["flags"]) for k in ("C", "CXX", "EXE_LINKER")],
                "-DTEST_SUITE_RUN_BENCHMARKS=OFF", "-DTEST_SUITE_COLLECT_COMPILE_TIME=OFF",
                "-DTEST_SUITE_COLLECT_CODE_SIZE=OFF", "-DTEST_SUITE_DISABLE_PIE=OFF")
            stage = "inventory"
            reply = work / ".cmake/api/v1/reply"
            index, = reply.glob("index-*.json")
            model = read_json(reply / read_json(index)["reply"]["codemodel-v2"]["jsonFile"])
            config, = model["configurations"]
            def selected(p):
                return any(p == d or p.startswith(d + "/") for d in case["directories"])
            artifacts = []
            for entry in config["targets"]:
                t = read_json(reply / entry["jsonFile"])
                if t["type"] == "EXECUTABLE" and selected(t["paths"]["source"]):
                    artifact, = t["artifacts"]
                    p, name = artifact["path"], t["name"]
                    require(re.fullmatch(r"[A-Za-z0-9_+.-]+", name) and selected(p)
                            and re.fullmatch(r"([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+", p)
                            and not {".", ".."} & set(p.split("/")), "invalid artifact")
                    artifacts.append(dict(name=name, path=p))
            require(artifacts, "empty CMake inventory")
            artifacts.sort(key=lambda a: a["path"])
            write_json(evidence / "artifacts.json", artifacts)
            stage = "build"
            rc = run("cmake", "--build", work, "--target", *[a["name"] for a in artifacts],
                     "--parallel", "2", "--verbose", "--", "-k", "0", check=False)
            stage = "collect"
            ninja = work / ".ninja_log"
            if ninja.is_file():
                shutil.copyfile(ninja, evidence / "ninja.log")
                completed = {line.split("\t")[3] for line in ninja.read_text().splitlines()[1:] if len(line.split("\t")) == 5}
                for p in sorted(completed & {a["path"] for a in artifacts}):
                    binary = work / p
                    if binary.is_file() and binary.resolve() == binary and binary.stat().st_size:
                        dest = evidence / "executables" / p
                        dest.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(binary, dest)
            if rc:
                return "build", rc

        elif kind in ("upstream-llvm", "upstream-macho"):
            inspect = case["source"]["inspectVersion"]
            llvm = package("lit-llvm-" + inspect)
            dev = package("lld-site-llvm-dev-" + inspect, "dev")
            tblgen = package("lld-site-tblgen-" + inspect)
            build = work / "build"
            lit = src / "llvm/utils/lit/lit.py"
            project = case.get("project", "lld")
            directory = case.get("directory", "MachO")
            site_root = build / ("tools/clang/test" if project == "clang" else "test")
            common = ["-DLLVM_INCLUDE_TESTS=ON", "-DLLVM_BUILD_TESTS=OFF", f"-DLLVM_EXTERNAL_LIT={lit}"]
            if kind == "upstream-llvm":
                clang = package("llvm" + inspect + "-clang") if project == "clang" else None
                if clang:
                    run(clang / "bin/clang", "--version", output=evidence / "clang-version.txt")
                llvm_config = dev / "bin/llvm-config"
                run(llvm_config, "--version", "--targets-built", "--assertion-mode", "--build-mode",
                    "--host-target", "--has-rtti", "--shared-mode", output=evidence / "llvm-config.txt")
                version, targets, assertions, mode, host, rtti, linkage = (evidence / "llvm-config.txt").read_text().splitlines()
                require(assertions in ("ON", "OFF") and linkage in ("shared", "static"), "invalid LLVM configuration")
                run("nix", "path-info", "--json", llvm, dev, tblgen, *([clang] if clang else []), output=evidence / "llvm-tools.json")
                stage = "configure"
                run("nix", "develop", "--no-update-lock-file", f".#{project}-site-shell-{inspect}", "-c",
                    "cmake", "-G", "Ninja", "-S", src / "llvm", "-B", build,
                    *(["-DLLVM_ENABLE_PROJECTS=clang", "-DCLANG_INCLUDE_TESTS=ON"] if clang else []),
                    *common, "-DLLVM_INCLUDE_EXAMPLES=OFF", f"-DLLVM_ENABLE_ASSERTIONS={assertions}",
                    "-DLLVM_TARGETS_TO_BUILD=" + targets.replace(" ", ";"), f"-DLLVM_HOST_TRIPLE={host}",
                    f"-DLLVM_DEFAULT_TARGET_TRIPLE={host}", "-DLLVM_LINK_LLVM_DYLIB=" + ("ON" if linkage == "shared" else "OFF"),
                    f"-DLLVM_ENABLE_RTTI={rtti}", "-DLLVM_ENABLE_FFI=ON",
                    f"-DLLVM_TABLEGEN={tblgen}/bin/llvm-tblgen", f"-DCMAKE_BUILD_TYPE={mode}")
                stage = "inventory"
                bin_dir = build / "bin"
                bin_dir.mkdir(exist_ok=True)
                run("ln", "-s", *sorted((llvm / "bin").glob("*")), bin_dir)
                run("ln", "-sf", llvm_config, bin_dir / "llvm-config")
                run("ln", "-sf", tblgen / "bin/llvm-tblgen", bin_dir / "llvm-tblgen")
                if clang:
                    for tool in sorted((clang / "bin").glob("*")):
                        if not (bin_dir / tool.name).exists():
                            (bin_dir / tool.name).symlink_to(tool)
                    run("ln", "-sf", clang / "bin/clang", bin_dir / "clang")
                    run(bin_dir / "clang", "-print-resource-dir", output=evidence / "clang-resource-dir.txt")
                    require((Path((evidence / "clang-resource-dir.txt").read_text().strip()) / "include/stddef.h").is_file(),
                            "missing Clang resource headers")
                shutil.copyfile(build / "CMakeCache.txt", evidence / "CMakeCache.txt")
                prepend_path(bin_dir)
            else:
                linker = package(case["linker"]) / "bin"
                prepend_path(linker, llvm / "bin")
                run("sha256sum", linker / "ld64.lld", output=evidence / "linker.sha256")
                run(linker / "ld64.lld", "--version", output=evidence / "linker-version.txt")
                stage = "configure"
                run("nix", "develop", "--no-update-lock-file", f".#lld-site-shell-{inspect}", "-c",
                    "cmake", "-G", "Ninja", "-S", src / "lld", "-B", build,
                    f"-DLLVM_DIR={dev}/lib/cmake/llvm", f"-DLLVM_MAIN_SRC_DIR={dev}", *common,
                    f"-DLLVM_TABLEGEN_EXE={tblgen}/bin/llvm-tblgen", "-DCMAKE_BUILD_TYPE=Release")
                stage = "inventory"
                with (site_root / "lit.site.cfg.py").open("a") as stream:
                    stream.write('\nimport os\nconfig.environment.update({k: v for k, v in os.environ.items() if k.startswith("CG_")})\n')
                (build / "bin").mkdir(exist_ok=True)
                run("ln", "-s", *[linker / n for n in ("ld.lld", "lld-link", "ld64.lld", "wasm-ld")], build / "bin")
            shutil.copyfile(site_root / "lit.site.cfg.py", evidence / "lit.site.cfg.py")
            test_root = site_root / directory
            test_root.mkdir(parents=True, exist_ok=True)
            tests = [test_root] if case["discover"] else [test_root / n for n in case["tests"]]
            if case["discover"]:
                run("python3", lit, "--show-tests", *tests, output=evidence / "discovered.txt")
            stage = "test"
            run("python3", lit, "-v", "-j", "2", "--order=lexical", "--time-tests", "--output", "evidence/lit.json", *tests)

        elif kind == "classic-ld64":
            cc = package("llvm22-clang") / "bin/clang"
            ld = run("find", "-L", package("cctools") / "bin", "-maxdepth", "1", "-type", "f",
                     "-name", "*-ld", "-print", "-quit", capture=True)
            require(os.access(ld, os.X_OK), "missing classic linker")
            nm = package("lit-llvm-22") / "bin/llvm-nm"
            run("sha256sum", cc, ld, nm, output=evidence / "tools.sha256")
            stage = "inventory"
            tests = work / "unit-tests/test-cases"
            tests.mkdir(parents=True)
            (work / "bin").mkdir()
            upstream = src / "unit-tests"
            run("cp", "-R", upstream / "bin", upstream / "include", work / "unit-tests")
            run("cp", "-R", *[upstream / "test-cases" / n for n in case["tests"]], tests)
            run("chmod", "-R", "u+w", work)
            (work / "bin/nm").symlink_to(nm)
            resource = run(cc, "-print-resource-dir", capture=True)
            prepend_path(work / "bin")
            env["LD_UNIT_TEST_CONCURRENCY"] = "2"
            stage = "test"
            run("timeout", "360", "perl", "../bin/make-recursive.pl", "all", "ARCH=x86_64",
                f"BUILT_PRODUCTS_DIR={work}/bin", f"CC={cc} -target {target} -nostdinc -isystem {resource}/include",
                f"LD={ld}", "OSX_SDK=", "IOS_SDK=", "SDK=", cwd=tests, output=evidence / "make-recursive.txt")
        else:
            raise ValueError(f"unsupported case kind: {kind}")
        return None, 0
    except subprocess.CalledProcessError as exc:
        log.write((str(exc) + "\n").encode())
        return stage, exc.returncode
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        log.write(traceback.format_exc().encode())
        return "infrastructure" if stage != "setup" else stage, 1


def write_manifest(root):
    files = list(root.rglob("*"))
    require(all(not p.is_symlink() and (p.is_file() or p.is_dir()) for p in files), "nonregular evidence tree")
    names = sorted(os.fsencode("./" + p.relative_to(root).as_posix()) for p in files
                   if p.is_file() and p != root / "SHA256SUMS")
    require(names and all(not any(c in name for c in (b"\\", b"\n", b"\r")) for name in names), "invalid evidence filenames")
    with (root / "SHA256SUMS").open("wb") as stream:
        subprocess.run(["xargs", "-0", "sha256sum", "--"], cwd=root, input=b"\0".join(names) + b"\0",
                       stdout=stream, check=True)


def main():
    identity = check_run()
    if sys.argv[1:] == ["--check-run"]:
        return
    require(not sys.argv[1:], "expected no arguments or --check-run")
    require(Path("flake.lock").is_file(), "reviewed lock required")
    os.umask(0o022)
    replica = int(os.environ["REPLICA"])
    require(replica in (1, 2), "invalid replica")
    plan = read_json("plan.json")
    shard, = [s for s in plan["shards"] if s["id"] == os.environ["SHARD"] and s["runner"] == os.environ["RUNNER_LABEL"]]
    cases = {c["id"]: c for c in plan["cases"] + plan["regressionCases"]}
    results = Path("shard-evidence")
    results.mkdir()
    for cid in shard["caseIds"]:
        require(re.fullmatch(r"[a-zA-Z0-9_.+-]+", cid) and cid not in (".", ".."), "unsafe case ID")
        case = cases[cid]
        print(f"Measuring {cid}, replica {replica}", flush=True)
        evidence = Path("evidence")
        evidence.mkdir()
        Path("payload").mkdir()
        shutil.copyfile("run.json", evidence / "identity.json")
        write_json(evidence / "case.json", case | {"replica": replica})
        with (evidence / "host.txt").open("w") as host:
            subprocess.run(["uname", "-srm"], stdout=host, check=True)
            for key, names in {"image": ("ImageOS", "ImageVersion"), "runner": ("RUNNER_OS", "RUNNER_ARCH"),
                               "locale": ("LC_ALL",), "timezone": ("TZ",), "zero_ar_date": ("ZERO_AR_DATE",)}.items():
                host.write(key + "=" + "/".join(os.environ.get(n, "unknown" if len(names) > 1 else "unset") for n in names) + "\n")
            host.write("umask=0022\n")
            host.flush()
            subprocess.run(["nix", "--version"], stdout=host, check=True)
            subprocess.run(["sw_vers"] if sys.platform == "darwin" else ["cat", "/etc/os-release"], stdout=host, check=True)
        with tempfile.TemporaryDirectory(prefix="conformance.", dir=os.environ["RUNNER_TEMP"]) as scratch:
            with (evidence / "worker.log").open("wb") as log:
                stage, rc = execute(case, Path(scratch).resolve(), log)
        if rc < 0:
            rc = 128 - rc
        (evidence / "worker.exit").write_text(f"{rc}\n")
        if rc:
            (evidence / "failure-stage.txt").write_text(stage + "\n")
        write_manifest(evidence)
        evidence.rename(results / f"result-{cid}-{replica}")
        shutil.rmtree("payload")
        print(f"{cid}: exit {rc}, stage {stage or 'complete'}", flush=True)


if __name__ == "__main__":
    main()
