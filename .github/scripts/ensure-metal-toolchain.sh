#!/usr/bin/env bash
# Makes `metal` work for the Xcode that xcode-select points at; mlx-swift compiles .metal files. Xcode ships the
# Metal toolchain as a separate download, and the runner image installs it for final Xcode releases only: the
# Xcode_27.3_Release_Candidate it added in December 2026 came without one. Downloads only when `metal` does not run.
set -euo pipefail

if xcrun metal --version; then
  echo "Metal toolchain is already installed"
  exit 0
fi

echo "No Metal toolchain for $(xcode-select -p), downloading it"
for attempt in 1 2 3; do
  if xcodebuild -downloadComponent MetalToolchain && xcrun metal --version; then
    echo "Metal toolchain installed"
    exit 0
  fi
  echo "attempt $attempt failed"
  if [ "$attempt" -lt 3 ]; then sleep 15; fi
done

echo "::error::No working Metal toolchain for $(xcode-select -p): 'xcodebuild -downloadComponent MetalToolchain' failed 3 times. The app cannot build without it (mlx-swift compiles .metal files)."
exit 1
