#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp
swiftc -O Mac/src/{Language,Printer,Protocol,Profiles,Engine,Proof,Preview,Options,Library,Checks}.swift -o tmp/check
tmp/check "$@"
if [[ "${1:-}" == "--ui" ]]; then
    swiftc -D PREVIEW_CHECK -O Mac/src/{App,Language,Protocol,Profiles,Setup,Options,Engine,Printer,Proof,Preview,Library,LibraryUI}.swift -o tmp/ui/Review
    for lang in en pl; do
        tmp/ui/Review --check "--$lang" > "tmp/ui/check-$lang.log"
        grep -F "project restoration OK" "tmp/ui/check-$lang.log"
        mkdir -p "tmp/ui/$lang"
        cp tmp/ui/*.png "tmp/ui/$lang/"
    done
fi
