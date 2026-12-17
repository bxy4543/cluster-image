#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# The Sealos image suffix is not part of the upstream Helm chart version.
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl -fsSL https://higress.io/helm-charts/higress-2.1.3.tgz -o "$archive"
echo "c5b410c90a8cf43e38ad517d393987c54ec9a799f2a8067731a32599dd6afd7c  $archive" | sha256sum -c -
mkdir -p charts
tar -xzf "$archive" -C charts
