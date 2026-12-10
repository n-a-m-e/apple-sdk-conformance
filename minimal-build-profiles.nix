# Common compiler flags for minimal cross-host builds.
# Keep the original optimized baseline distinct from diagnostic profiles.
{
  optimized = [ "-O2" "-g0" ];
  unoptimized-strong = [ "-O0" "-g0" "-fstack-protector-strong" ];
  unoptimized-all = [ "-O0" "-g0" "-fstack-protector-all" ];
}
