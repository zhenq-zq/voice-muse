# Sourced by build.sh and test.sh.
# Some Command Line Tools installs ship a stale *.private.swiftinterface next to the
# manifest library, which breaks every Package.swift. Build against a clean copy.
PM=/Library/Developer/CommandLineTools/usr/lib/swift/pm
if ls "$PM"/ManifestAPI/*/*.private.swiftinterface >/dev/null 2>&1; then
    mkdir -p .build/pmlibs
    cp -R "$PM/ManifestAPI" "$PM/PluginAPI" .build/pmlibs/
    rm -f .build/pmlibs/*/*.swiftmodule/*.private.swiftinterface
    export SWIFTPM_CUSTOM_LIBS_DIR="$PWD/.build/pmlibs"
fi
