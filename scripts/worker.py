"""Execute resolved cases using native tools; never cache measured outputs."""
from contextlib import nullcontext
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import traceback

from ninja_evidence import completed_paths, executable_paths
from verify import (verified_outcome, check_run, digest, write_manifest, read_evidence,
                    read_json, write_json, require, installed_sdk, installed_tool, needs_xcode, ios_target,
                    apple_sdk_name, validate_xcode, planned_cases, result_root, artifact_name, measurement_name,
                    llvm_configuration, llvm_package_inventory)


def clang_link_flags(definition):
    # Project builders and CMake both invoke the native Clang driver.
    interface = definition.get("clangLinkInterface")
    require(interface in ("darwin", "driver"), "unsupported compiler driver linker interface")
    flags = definition["linkFlags"]
    return ["-Wl,-no_adhoc_codesign"] + (flags if interface == "driver" else
            [arg for flag in flags for arg in ("-Xlinker", flag)])


def execute(case, work, log, dependencies, resolved_dependencies, shared_object=None):
    """One fresh case. Arguments, cwd and environment are explicit."""
    evidence, payload = Path("evidence").resolve(), Path("payload").resolve()
    # Native driver search paths and CMake's initial flag variables can
    # otherwise inject undeclared headers, libraries or compiler arguments.
    # Upstream lit and iSim environment controls can likewise override the plan.
    overrides = {
        "RC_UUID_SALT", "LD_FORCE_LEGACY_VERSION_LOAD_CMDS", "FILECHECK_OPTS", "CLANG",
        "TAR_OPTIONS",
        # xcodebuild and xcrun can otherwise select an undeclared settings
        # file or toolchain, even with explicit project arguments.
        "XCODE_XCCONFIG_FILE", "TOOLCHAINS", "DEVELOPER_DIR",
        "CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "OBJC_INCLUDE_PATH",
        "OBJCPLUS_INCLUDE_PATH", "LIBRARY_PATH", "COMPILER_PATH", "GCC_EXEC_PREFIX",
        "SDKROOT", "MACOSX_DEPLOYMENT_TARGET", "IPHONEOS_DEPLOYMENT_TARGET",
        "CCC_OVERRIDE_OPTIONS", "CLANG_NO_DEFAULT_CONFIG", "NASMENV",
        "CFLAGS", "CXXFLAGS", "CPPFLAGS", "OBJCFLAGS",
        "OBJCXXFLAGS", "ASMFLAGS", "LDFLAGS", "CMAKE_TOOLCHAIN_FILE", "CMAKE_PREFIX_PATH",
        "CMAKE_BUILD_TYPE", "CMAKE_CONFIGURATION_TYPES",
        # These native environment defaults can change policy evaluation
        # or replace installed files with symlinks in fresh build trees.
        "CMAKE_POLICY_VERSION_MINIMUM", "CMAKE_INSTALL_MODE",
        # Native CMake find commands otherwise search inherited locations.
        "CMAKE_INCLUDE_PATH", "CMAKE_LIBRARY_PATH", "CMAKE_FRAMEWORK_PATH",
        "CMAKE_PROGRAM_PATH", "CMAKE_APPBUNDLE_PATH", "CMAKE_INSTALL_PREFIX",
        # No undeclared emulator may turn a cross-compilation probe into a
        # host-specific execution, or change the native configuration result.
        "CMAKE_CROSSCOMPILING_EMULATOR",
        "MAKEFLAGS", "MFLAGS", "GNUMAKEFLAGS", "MAKEOVERRIDES", "MAKEFILES",
    }
    # CMake initializes language-specific launchers and implicit-link
    # exclusions from the environment. Preserve native driver detection
    # rather than inherited execution or link-input substitutions.
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("LIT_", "ISIM_")) and k not in overrides
           and not (k.startswith("CMAKE_") and k.endswith((
               "_COMPILER_LAUNCHER", "_LINKER_LAUNCHER",
               "_IMPLICIT_LINK_DIRECTORIES_EXCLUDE", "_IMPLICIT_LINK_LIBRARIES_EXCLUDE")))}
    # Zig's native cache overrides must point into the fresh case directory,
    # regardless of whether Zig is invoked directly or by an upstream builder.
    env.update(ZIG_GLOBAL_CACHE_DIR=str(work / "global"), ZIG_LOCAL_CACHE_DIR=str(work / "local"))
    stage = "setup"

    def run(*args, cwd=None, output=None, capture=False, check=True, merge_stderr=False, timeout=None):
        args = [str(arg) for arg in args]
        log.write(("+ " + (f"cd {shlex.quote(str(cwd))} && " if cwd else "") + shlex.join(args) + "\n").encode())
        log.flush()
        with Path(output).open("wb") if output is not None else nullcontext(subprocess.PIPE if capture else log) as stream:
            result = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=stream,
                                    stderr=subprocess.STDOUT if merge_stderr else log, timeout=timeout)
        if capture:
            log.write(result.stdout)
            log.flush()
        if check:
            result.check_returncode()
        return result.stdout.decode().strip() if capture else result.returncode

    def probe(name, *args):
        # Native introspection must not change whether an actual build succeeds.
        try:
            rc = run(*args, output=evidence / name, check=False, merge_stderr=True, timeout=30)
            log.write(f"diagnostic {name}: exit {rc}\n".encode())
        except (OSError, subprocess.TimeoutExpired) as exc:
            log.write(f"diagnostic {name}: {exc}\n".encode())

    def tool_version(role, executable):
        probe(f"{role}-version.txt", executable,
              *case[role + "Definition"].get("versionArgs", ["--version"]))

    def driver_command(name, cmd, template):
        # Probe only a declared component driver and its native dry-run
        # arguments. The command's role, not its executable basename, owns
        # the interface; auxiliary pipeline steps are not probed implicitly.
        role = {"{compiler}": "compiler", "{linker}": "linker"}.get(template[0])
        args = case[role + "Definition"].get("driverProbeArgs", []) if role else []
        if args:
            probe(name, *cmd, *args)

    def installable(name):
        require(re.fullmatch(r"[a-z0-9][a-z0-9-]*", name), "invalid Nix package selection")
        require(case["host"] != "linux" or name in dependencies,
                f"unplanned Linux dependency: {name}")
        return f".#{name}"

    def package(name, output="out"):
        selector = installable(name)
        require(re.fullmatch(r"[A-Za-z0-9_+-]+", output), "invalid Nix output selection")
        key = (name, output)
        if key in resolved_dependencies:
            path = resolved_dependencies[key]
            require(path.is_absolute() and path.is_dir(), "missing Nix output")
            log.write(f"Resolved dependency {selector}^{output}: {path}\n".encode())
            return path
        roots = Path(os.environ["RUNNER_TEMP"]) / "nix-dependency-roots"
        roots.mkdir(exist_ok=True)
        path = Path(run("nix", "build", "--no-update-lock-file", "--out-link",
                        roots / f"{name}-{output}", "--print-out-paths", f"{selector}^{output}", capture=True))
        require(path.is_absolute() and path.is_dir(), "missing Nix output")
        # Remember only native Nix's already-rooted output path in this
        # worker process. Every case still hashes its own actual inputs.
        resolved_dependencies[key] = path
        return path

    def xcrun(tool):
        # Use the Apple system dispatcher, not an executable from the Nix
        # worker's PATH. DEVELOPER_DIR selects the installed Xcode.
        return run("/usr/bin/xcrun", "--sdk", sdkname, "--find", tool, capture=True)

    def tool(role):
        definition = case[role + "Definition"]
        executable = definition["executable"]
        if installed_tool(case, role):
            return Path(xcrun(executable))
        return package(case[role]) / "bin" / executable

    def command(argv, values, directory):
        # Whole-token list values expand to argv entries; scalar values can
        # be embedded in a token. No shell, tool-name branches or fallbacks.
        args = []
        for token in argv:
            value = values.get(token[1:-1]) if token.startswith("{") and token.endswith("}") else None
            if isinstance(value, list):
                args.extend(map(str, value))
            else:
                args.append(token.format_map(values))
        require(bool(args), "empty component command")
        executable = Path(args[0])
        if not executable.is_absolute():
            executable = directory / executable
        return [executable, *args[1:]]

    def prepend_path(*paths):
        env["PATH"] = os.pathsep.join([*map(str, paths), env["PATH"]])

    def publish(exe, bundle=None):
        nonlocal stage
        stage = "collect"
        require((bundle is not None) == ("payload.tar" in case["products"]), "wrong declared bundle product")
        shutil.copyfile(exe, payload / "executable.tmp")
        (payload / "executable.tmp").replace(evidence / "executable")
        if bundle is not None:
            stage = "package"
            run("tar", "--format=gnu", "--sort=name", "--mtime=@0", "--owner=0", "--group=0",
                "--numeric-owner", "-cf", payload / "payload.tar", "-C", bundle.parent, bundle.name)
            (payload / "payload.tar").replace(evidence / "payload.tar")

    try:
        app = case.get("appDefinition", {})
        kind = case.get("suite", app.get("kind"))
        sdk, target = case.get("sdk"), case.get("target", "")
        triple = case.get("triple", "")
        if sdk is not None:
            arch, deployment, abi_suffix = ios_target(triple)
            simulator = bool(abi_suffix)
            sdkname = apple_sdk_name(triple)
            processor = "aarch64" if arch == "arm64" else arch
        native_sdk = installed_sdk(case)
        native_compiler = installed_tool(case, "compiler")
        native_linker = installed_tool(case, "linker")
        if needs_xcode(case):
            policy = read_json("xcode-policy.json")
            env["DEVELOPER_DIR"] = policy["xcodePath"]
            require(Path(env["DEVELOPER_DIR"]).is_dir(), "missing selected Xcode")
            run("/usr/bin/xcodebuild", "-version", output=evidence / "xcode.txt")
            if native_sdk:
                for flag, name in [("--show-sdk-version", "sdk-version.txt"), ("--show-sdk-build-version", "sdk-build.txt")]:
                    run("/usr/bin/xcrun", "--sdk", sdkname, flag, output=evidence / name)
            validate_xcode(evidence, policy, case)
        key = case["source"].get("sourceKey")
        src = Path(".")
        if key is not None:
            src = (package("source-" + key) / "source").resolve(strict=True)
            require(src.is_dir(), "missing upstream source")
            run("nix", "hash", "path", src, output=evidence / "source.nar")
        source_root = src.resolve()
        if sdk is not None:
            if native_sdk:
                root = run("/usr/bin/xcrun", "--sdk", sdkname, "--show-sdk-path", capture=True)
            else:
                root = package(f"sdk-{sdk}-{target}")
                run("nix", "hash", "path", root, output=evidence / "sdk.nar")

        if kind == "direct":
            stage = "compiler"
            cc = tool("compiler")
            stage = "source"
            source, flags = src / app["file"], list(app["flags"])
            require(source.is_file() and source.resolve().is_relative_to(source_root), "missing or unsafe source")
            if app.get("embedDir"):
                embed = src / app["embedDir"]
                require(embed.is_dir() and embed.resolve().is_relative_to(source_root), "missing or unsafe embed directory")
                flags.append(f"--embed-dir={embed}")
            stage = "compiler"
            definition = case["compilerDefinition"]
            target_values = dict(compiler=str(cc), arch=arch, triple=triple, sdk=str(root))
            values = dict(target_values, source=str(source), object="payload/main.o", flags=flags,
                          metadataFlags=case["profile"]["metadataFlags"])
            values.update(definition.get("targetVariables", {}).get(arch, {}))
            commands = [command(argv, values, cc.parent) for argv in definition["compileSteps"]]
            # Record every actual compilation executable once, before measurement.
            # Missing tools are preparation failures, not compiler failures.
            run("sha256sum", *dict.fromkeys(cmd[0] for cmd in commands), output=evidence / "tools.sha256")
            tool_version("compiler", cc)
            if shared_object is None:
                stage = "compile"
                for index, (template, cmd) in enumerate(zip(definition["compileSteps"], commands)):
                    driver_command(f"compile-driver-{index}.txt", cmd, template)
                    run(*cmd)
                stage = "collect"
                (payload / "main.o").replace(evidence / "main.o")
            else:
                stage = "relink-input"
                shutil.copyfile(shared_object, evidence / "main.o")
                require(digest(evidence / "main.o") == digest(shared_object), "shared object changed")
                log.write(b"Relinking a separately verified current-attempt object; no compilation\n")
            stage = "linker"
            definition = case["linkerDefinition"]
            ld = tool("linker")
            run("sha256sum", ld, output=evidence / "linker.sha256")
            tool_version("linker", ld)
            stage = "prepare-bundle"
            leaf = app["leaf"]
            bundle = Path("payload") / (leaf + ".app") if "payload.tar" in case["products"] else None
            exe = (bundle or Path("payload")) / leaf
            if bundle:
                bundle.mkdir()
                plist = (src / app["plist"]).resolve(strict=True)
                require(plist.is_relative_to(source_root), "plist escapes source")
                if "plistTool" in app:
                    plist_tool = (src / app["plistTool"]).resolve(strict=True)
                    require(plist_tool.is_file() and plist_tool.is_relative_to(source_root), "missing or unsafe plist tool")
                    control = dict(plists=[str(plist)], forced_plists=[{"CFBundleExecutable": leaf}],
                                   output=str(bundle / "Info.plist"), binary=False, target=leaf,
                                   variable_substitutions=dict(PRODUCT_NAME=leaf, PRODUCT_BUNDLE_IDENTIFIER="org.example." + leaf,
                                                               PRODUCT_BUNDLE_PACKAGE_TYPE="AAPL"))
                    write_json(evidence / "plist-control.json", control)
                    run("python3", plist_tool, "evidence/plist-control.json")
                else:
                    run("install", "-m", "644", plist, bundle / "Info.plist")
                for resource in app.get("resources", []):
                    source = (src / resource["source"]).resolve(strict=True)
                    dest = Path(resource["destination"])
                    require(source.is_relative_to(source_root) and not dest.is_absolute() and ".." not in dest.parts
                            and str(dest) != leaf and not (bundle / dest).exists(), "invalid resource")
                    run("install", "-D", "-m", "644", source, bundle / dest)
            values = dict(target_values, linker=str(ld), processor=processor, abiSuffix=abi_suffix,
                          platform="ios" + abi_suffix, deployment=deployment,
                          sdkVersion=case["profile"]["sdkVersion"],
                          object="evidence/main.o", output=str(exe),
                          linkFlags=definition["linkFlags"], libraries=app.get("linkFlags", []))
            cmd = command(definition["linkCommand"], values, ld.parent)
            stage = "link"
            driver_command("link-driver.txt", cmd, definition["linkCommand"])
            run(*cmd)
            publish(exe.resolve(), bundle.resolve() if bundle else None)

        elif kind == "xcode-project":
            stage = "source"
            project_source = (src / app["directory"]).resolve(strict=True)
            require(project_source.is_dir() and project_source.is_relative_to(source_root), "missing or unsafe project source")
            run("cp", "-a", str(project_source) + "/.", work)
            derived, packages = work / "derived", work / "packages"
            require(not any(p.exists() or p.is_symlink() for p in (derived, packages)),
                    "project contains reserved build or package cache path")
            run("chmod", "-R", "u+w", work)
            if (work / "Podfile.lock").is_file():
                run("cmp", "Podfile.lock", "Pods/Manifest.lock", cwd=work)
            project, leaf, configuration = app["container"], app["leaf"], app["configuration"]
            container = [{".xcworkspace": "-workspace", ".xcodeproj": "-project"}[Path(project).suffix], project]
            flags = [*container, "-scheme", app["scheme"], "-configuration", configuration,
                     "-derivedDataPath", derived, "-disableAutomaticPackageResolution",
                     f"IPHONEOS_DEPLOYMENT_TARGET={deployment}"]
            signing = ["CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO",
                       "OTHER_LDFLAGS=$(inherited) " + shlex.join(clang_link_flags(case["linkerDefinition"]))]
            stage = "toolchain"
            cc, ld = tool("compiler"), tool("linker")
            tools = [cc, ld]
            if native_sdk and native_compiler and native_linker:
                if "swiftPackage" in app:
                    tools.append(xcrun("swiftc"))
                destination = "generic/platform=iOS" + (" Simulator" if simulator else "")
                cmd = ["/usr/bin/xcodebuild", *flags, "-sdk", sdkname, "-destination", destination,
                       "-clonedSourcePackagesDirPath", packages,
                       "-disablePackageRepositoryCache", f"ARCHS={arch}", "ONLY_ACTIVE_ARCH=NO", *signing, "build"]
            else:
                require(case["host"] == "linux", "selected project builder has no native distribution")
                dist = package(app["builderPackage"])
                prepend_path(ld.parent, cc.parent)
                env.update(CLANG=str(cc), ISIM_SDK=str(root), ISIM_MIN_IOS=deployment, ISIM_BUILD_VERBOSE="1")
                sibling = cc.resolve().parent / ld.name
                require(not os.access(sibling, os.X_OK) or sibling.resolve() == ld.resolve(), "unintended sibling linker")
                require(Path(shutil.which(ld.name, path=env["PATH"])).resolve() == ld.resolve(), "wrong PATH linker")
                tools.append(dist / "bin/isim")
                run("nix", "hash", "path", dist, output=evidence / "builder.nar")
                if "swiftPackage" in app:
                    swift = package(app["swiftPackage"])
                    env["ISIM_SWIFT_TOOLCHAIN"] = str(swift)
                    run("nix", "hash", "path", swift, output=evidence / "swift.nar")
                    tools.append(swift / "bin/swift-frontend")
                cmd = [dist / "bin/isim", "build", *flags, "-package-cache", packages, *signing]
                products = derived
            run("sha256sum", *tools, output=evidence / "tools.sha256")
            tool_version("compiler", cc)
            tool_version("linker", ld)
            stage = "build"
            run(*cmd, cwd=work)
            stage = "collect"
            if native_sdk and native_compiler and native_linker:
                # Use Xcode's effective settings, not its default layout.
                # Preserve the original query and require one declared app
                # inside this case's fresh derived-data directory.
                settings = evidence / "xcode-build-settings.json"
                run(*cmd[:-1], "-showBuildSettings", "-json", cwd=work, output=settings)
                matches = [row["buildSettings"] for row in read_json(settings)
                           if row["buildSettings"].get("FULL_PRODUCT_NAME") == leaf + ".app"]
                require(len(matches) == 1, "ambiguous or missing native application settings")
                products = Path(matches[0]["TARGET_BUILD_DIR"])
                require(products.is_absolute() and products.resolve() == products
                        and products.is_relative_to(derived), "native application outside fresh derived data")
            bundle = products / (leaf + ".app")
            require(bundle.is_dir() and bundle.resolve() == bundle
                    and (bundle / leaf).is_file() and (bundle / leaf).resolve() == bundle / leaf,
                    "project product is missing or aliases another path")
            publish(bundle / leaf, bundle)

        elif kind == "compiler-suite":
            definition = case["linkerDefinition"]
            cc, ld = tool("compiler"), tool("linker")
            if native_compiler:
                cxx, ar, ranlib, strip = map(xcrun, ("clang++", "ar", "ranlib", "strip"))
            else:
                llvm = package("lit-llvm-" + case["source"]["inspectVersion"]) / "bin"
                prepend_path(llvm)
                cxx = cc.parent / "clang++"
                ar, ranlib, strip = (llvm / name for name in ("llvm-ar", "llvm-ranlib", "llvm-strip"))
            linkflags = shlex.join(
                ([] if native_compiler and native_linker else [f"--ld-path={ld}"])
                + clang_link_flags(definition))
            sysroot = root
            if not native_sdk:
                sysroot = work / ("iPhoneSimulator.sdk" if simulator else "iPhoneOS.sdk")
                sysroot.symlink_to(root, target_is_directory=True)
            require(Path(sysroot).is_dir(), "missing sysroot")
            toolchain = evidence / "toolchain.cmake"
            settings = dict(SYSTEM_NAME="iOS", OSX_SYSROOT=sysroot, OSX_ARCHITECTURES=arch,
                            OSX_DEPLOYMENT_TARGET=deployment,
                            SYSTEM_PROCESSOR=processor,
                            C_COMPILER=cc, CXX_COMPILER=cxx,
                            C_COMPILER_TARGET=triple, CXX_COMPILER_TARGET=triple, TRY_COMPILE_TARGET_TYPE="STATIC_LIBRARY",
                            AR=ar, RANLIB=ranlib, STRIP=strip, EXE_LINKER_FLAGS_INIT=linkflags, FIND_ROOT_PATH=sysroot,
                            FIND_ROOT_PATH_MODE_PROGRAM="NEVER", FIND_ROOT_PATH_MODE_LIBRARY="ONLY",
                            FIND_ROOT_PATH_MODE_INCLUDE="ONLY", FIND_ROOT_PATH_MODE_PACKAGE="ONLY",
                            FIND_USE_PACKAGE_REGISTRY="FALSE", FIND_USE_SYSTEM_PACKAGE_REGISTRY="FALSE")
            toolchain.write_text("".join(f'set(CMAKE_{k} "{v}")\n' for k, v in settings.items()))
            run("sha256sum", cc, cxx, ld, ar, ranlib, strip, output=evidence / "tools.sha256")
            tool_version("compiler", cc)
            tool_version("linker", ld)
            stage = "configure"
            api = work / ".cmake/api/v1"
            query = api / "query"
            query.mkdir(parents=True)
            (query / "codemodel-v2").touch()
            rc = run("cmake", "-S", src, "-B", work, "-G", "Ninja", "--toolchain", toolchain, "-DTARGET_OS=Darwin",
                "-DTEST_SUITE_SUBDIRS=" + ";".join(case["directories"]),
                *[f"-DTEST_SUITE_EXTRA_{k}_FLAGS=" + " ".join(case["flags"])
                  for k in ("C", "CXX", "EXE_LINKER") if case["flags"]],
                # Upstream xcode_sdk.cmake disables these false-positive static-library probes.
                "-DHAVE_RE_COMP:BOOL=NO", "-DHAVE_LIB_RT:BOOL=NO",
                "-DTEST_SUITE_COLLECT_COMPILE_TIME=OFF",
                "-DTEST_SUITE_COLLECT_CODE_SIZE=OFF", "-DTEST_SUITE_DISABLE_PIE=OFF", check=False)
            # Retain native configuration evidence even on a rejected configure.
            stage = "collect"
            for relative in ("CMakeCache.txt", "CMakeFiles/CMakeConfigureLog.yaml"):
                native = work / relative
                if native.is_file():
                    shutil.copyfile(native, evidence / native.name)
            if rc:
                return "configure", rc
            require((evidence / "CMakeCache.txt").is_file(), "missing native CMake cache")
            stage = "inventory"
            reply = evidence / "cmake-reply"
            shutil.copytree(api / "reply", reply)
            paths = executable_paths(reply, case["directories"])
            stage = "build"
            rc = run("ninja", "-j", "2", "-v", "-k", "0", *paths, cwd=work, check=False)
            stage = "collect"
            ninja = work / ".ninja_log"
            if ninja.is_file():
                shutil.copyfile(ninja, evidence / "ninja.log")
            # Collect against the exact native log retained for verification.
            for p in sorted(completed_paths(evidence / "ninja.log") & set(paths)):
                binary = work / p
                if binary.is_file() and binary.resolve() == binary and binary.stat().st_size:
                    dest = evidence / "executables" / p
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(binary, dest)
            if rc:
                return "build", rc

        elif kind == "lit":
            inspect = case["source"]["inspectVersion"]
            llvm = package("lit-llvm-" + inspect)
            dev = package("lit-llvm-" + inspect, "dev")
            tblgen = llvm / "bin/llvm-tblgen"
            require(tblgen.is_file(), "missing packaged LLVM TableGen")
            build = work / "build"
            lit = src / "llvm/utils/lit/lit.py"
            project, directory = case["project"], case["directory"]
            original_tests = src / project / "test" / directory
            require(original_tests.is_dir() and original_tests.resolve().is_relative_to(source_root),
                    "missing or unsafe upstream test directory")
            if case["tests"] is not None:
                require(all((original_tests / name).is_file()
                            and (original_tests / name).resolve().is_relative_to(original_tests)
                            for name in case["tests"]), "missing or unsafe upstream test path")
            site_root = (build if project == "llvm" else build / "tools" / project) / "test"
            # Test tools follow the test-source release, independently of the
            # selected compiler or linker release in cross-version experiments.
            selected = {label: tool(role) for role, label in
                        (("compiler", "clang"), ("linker", "linker")) if role in case}
            llvm_config = dev / "bin/llvm-config"
            run(llvm_config, "--version", "--targets-built", "--assertion-mode", "--build-mode",
                "--host-target", "--has-rtti", "--shared-mode", output=evidence / "llvm-config.txt")
            _, targets, assertions, mode, host, rtti, linkage = llvm_configuration(
                evidence, case["source"]["release"])
            packages = {llvm, dev}
            packages.update(executable.parent.parent for executable in selected.values())
            run("nix", "path-info", "--json", *sorted(packages), output=evidence / "llvm-tools.json")
            require(set(llvm_package_inventory(evidence)) == set(map(str, packages)),
                    "wrong native LLVM package inventory")
            for label, executable in selected.items():
                run(executable, "--version", output=evidence / f"{label}-version.txt")
            options = [
                f"-DLLVM_ENABLE_PROJECTS={'' if project == 'llvm' else project}",
                "-DLLVM_INCLUDE_EXAMPLES=OFF", f"-DLLVM_ENABLE_ASSERTIONS={assertions}",
                "-DLLVM_TARGETS_TO_BUILD=" + targets.replace(" ", ";"), f"-DLLVM_HOST_TRIPLE={host}",
                "-DLLVM_LINK_LLVM_DYLIB=" + ("ON" if linkage == "shared" else "OFF"),
                f"-DLLVM_ENABLE_RTTI={rtti}", "-DLLVM_ENABLE_FFI=ON",
                f"-DLLVM_TABLEGEN={tblgen}", f"-DCMAKE_BUILD_TYPE={mode}"]
            stage = "prepare-site"
            run("nix", "develop", "--no-update-lock-file", installable("llvm-site-shell-" + inspect), "-c",
                "cmake", "-G", "Ninja", "-S", src / "llvm", "-B", build,
                f"-DLLVM_EXTERNAL_LIT={lit}", *options)
            stage = "inventory"
            bin_dir = build / "bin"
            bin_dir.mkdir(exist_ok=True)
            # All suites use one scratch tool directory. Nixpkgs splits
            # llvm-config into dev, but lit feature_config expects it beside LLVM tools.
            run("ln", "-sf", *sorted((llvm / "bin").glob("*")), bin_dir)
            # Selected packages own their installed driver aliases. The
            # version-matched configuration tools always take precedence.
            for executable in selected.values():
                require(executable.is_file(), "missing selected regression tool")
                run("ln", "-sf", *sorted(executable.parent.glob("*")), bin_dir)
            run("ln", "-sf", llvm_config, tblgen, bin_dir)
            if "clang" in selected:
                # Native lit use_clang() accepts CLANG ahead of its tool directory.
                # Both native discovery and execution must use the planned driver.
                clang = bin_dir / selected["clang"].name
                require(clang.resolve(strict=True) == selected["clang"].resolve(strict=True),
                        "wrong selected Clang driver")
                env["CLANG"] = str(clang)
                run(clang, "-print-resource-dir", output=evidence / "clang-resource-dir.txt")
            prepend_path(bin_dir)
            shutil.copyfile(build / "CMakeCache.txt", evidence / "CMakeCache.txt")
            shutil.copyfile(site_root / "lit.site.cfg.py", evidence / "lit.site.cfg.py")
            test_root = site_root / directory
            tests = [test_root] if case["tests"] is None else [test_root / n for n in case["tests"]]
            run("python3", lit, "--show-tests", *tests, output=evidence / "discovered.txt")
            stage = "test"
            run("python3", lit, "-v", "-j", "2", "--order=lexical", "--time-tests", "--output", "evidence/lit.json", *tests)

        elif kind == "classic-ld64":
            cc, ld = tool("compiler"), tool("linker")
            nm = package("lit-llvm-" + case["source"]["inspectVersion"]) / "bin/llvm-nm"
            run("sha256sum", cc, ld, nm, output=evidence / "tools.sha256")
            stage = "inventory"
            tests = work / "unit-tests/test-cases"
            tests.mkdir(parents=True)
            (work / "bin").mkdir()
            upstream = src / "unit-tests"
            for name in ("bin", "include"):
                (tests.parent / name).symlink_to(upstream / name, target_is_directory=True)
            run("cp", "-R", *[upstream / "test-cases" / n for n in case["tests"]], tests)
            run("chmod", "-R", "u+w", tests)
            (work / "bin/nm").symlink_to(nm)
            resource = run(cc, "-print-resource-dir", capture=True)
            env["LD_UNIT_TEST_CONCURRENCY"] = "2"
            stage = "test"
            run("timeout", "360", "perl", "../bin/make-recursive.pl", "all", "ARCH=" + target.split("-", 1)[0],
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


def shared_input(shards, cases, request, replica, identity):
    origin = cases[request["origin"]]
    dest = cases[request["destination"]]
    require(origin["id"] != dest["id"] and origin["app"] == dest["app"]
            and origin["target"] == dest["target"] and origin["source"] == dest["source"]
            and origin["appDefinition"]["kind"] == dest["appDefinition"]["kind"] == "direct",
            "incompatible shared-object cases")
    root = result_root(shards[origin["id"]], origin["id"], replica, identity)
    data = read_evidence(root, origin, replica, identity)
    require(data is not None, "missing current-attempt origin evidence")
    outcome = verified_outcome(origin, data, read_json("flake.lock"))
    sha = outcome.get("sha256", {}).get("main.o")
    require(sha is not None, "origin has no verified object")
    return root / "main.o", {"origin": origin["id"], "replica": replica, "sha256": sha}


def relink_requests(plan, shard):
    destinations = set(shard["caseIds"])
    return [r for r in plan["relinks"] if r["destination"] in destinations]


def relink_artifact_pattern(plan, by_case, shard, replica, identity):
    # The pinned download-artifact action uses Minimatch with native brace
    # expansion. Match only origin shards in this attempt and replica.
    origins = {r["origin"] for r in relink_requests(plan, shard)}
    shards = sorted({by_case[cid] for cid in origins})
    require(shards and all(re.fullmatch(r"[a-z0-9.-]+", s) for s in shards),
            "empty or invalid relink origin shards")
    attempt = identity["attempt"]
    require(re.fullmatch(r"[0-9]+", attempt) and replica in (1, 2), "invalid artifact identity")
    pattern = shards[0] if len(shards) == 1 else "{" + ",".join(shards) + "}"
    return artifact_name(pattern, replica, identity)


def main():
    identity = check_run()
    if sys.argv[1:] == ["--check-run"]:
        return
    require(sys.argv[1:] in ([], ["--relink-artifact-pattern"]), "unexpected worker arguments")
    require(Path("flake.lock").is_file(), "reviewed lock required")
    os.umask(0o022)
    replica = int(os.environ["REPLICA"])
    require(replica in (1, 2), "invalid replica")
    plan = read_json("plan.json")
    shard, = [s for s in plan["shards"] if s["id"] == os.environ["SHARD"] and s["runner"] == os.environ["RUNNER_LABEL"]]
    cases, shards = planned_cases(plan)
    if sys.argv[1:] == ["--relink-artifact-pattern"]:
        print(relink_artifact_pattern(plan, shards, shard, replica, identity))
        return
    dependencies = set(plan["dependencies"])
    resolved_dependencies = {}
    results = Path("shard-evidence")
    results.mkdir()
    host = subprocess.check_output(["uname", "-srm"], text=True)
    for key, names in {"image": ("ImageOS", "ImageVersion"), "runner": ("RUNNER_OS", "RUNNER_ARCH"),
                       "locale": ("LC_ALL",), "timezone": ("TZ",), "zero_ar_date": ("ZERO_AR_DATE",)}.items():
        host += key + "=" + "/".join(os.environ.get(n, "unknown" if len(names) > 1 else "unset") for n in names) + "\n"
    host += "umask=0022\n" + subprocess.check_output(["nix", "--version"], text=True)
    host += subprocess.check_output(["sw_vers"] if sys.platform == "darwin" else ["cat", "/etc/os-release"], text=True)
    relink = os.environ.get("RELINK", "false") == "true"
    selected = ([(r["id"], cases[r["destination"]], r)
                 for r in relink_requests(plan, shard)] if relink else
                [(cid, cases[cid], None) for cid in shard["caseIds"]])
    require(selected, "empty selected shard")
    for cid, case, request in selected:
        require(re.fullmatch(r"[a-zA-Z0-9_.+-]+", cid) and cid not in (".", ".."), "unsafe case ID")
        print(f"Measuring {cid}, replica {replica}", flush=True)
        evidence = Path("evidence")
        evidence.mkdir()
        Path("payload").mkdir()
        (evidence / "host.txt").write_text(host)
        with tempfile.TemporaryDirectory(prefix="conformance.", dir=os.environ["RUNNER_TEMP"]) as scratch:
            with (evidence / "worker.log").open("wb") as log:
                if request is None:
                    stage, rc = execute(case, Path(scratch).resolve(), log, dependencies, resolved_dependencies)
                else:
                    try:
                        shared, origin = shared_input(shards, cases, request, replica, identity)
                        write_json(evidence / "relink-input.json", origin)
                        stage, rc = execute(case, Path(scratch).resolve(), log, dependencies, resolved_dependencies,
                                            shared_object=shared)
                    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.SubprocessError):
                        log.write(traceback.format_exc().encode())
                        stage, rc = "relink-input", 1
        if rc < 0:
            rc = 128 - rc
        write_json(evidence / "measurement.json", {
            "identity": identity, "case": cid, "replica": replica, "exit": rc, "stage": stage,
        })
        write_manifest(evidence)
        evidence.rename(results / measurement_name(cid, replica))
        shutil.rmtree("payload")
        print(f"{cid}: exit {rc}, stage {stage or 'complete'}", flush=True)


if __name__ == "__main__":
    main()
