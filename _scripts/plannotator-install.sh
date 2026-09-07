#!/bin/bash
# Restore the reviewed runtime; Stow owns the launcher and skills.
set -euo pipefail
version=v0.27.12
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) digest=f0b2df2b55d95c96912891ce99b2bbdac918df2d6354c4a6649e55f84c5d7029 ;;
    *) echo 'This reviewed runtime pin supports macOS ARM64 only.' >&2; exit 1 ;;
esac
binary="$HOME/.local/lib/plannotator/$version/plannotator"
if [[ -x "$binary" ]] && [[ "$(shasum -a 256 "$binary" | cut -d ' ' -f 1)" == "$digest" ]]; then
    echo "Verified existing runtime: $binary"
    exit 0
fi
command -v gh >/dev/null
scratch=$(mktemp -d)
trap '/usr/bin/trash -- "$scratch"' EXIT
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    "https://github.com/backnotprop/plannotator/releases/download/$version/plannotator-darwin-arm64" \
    --output "$scratch/plannotator"
[[ "$(shasum -a 256 "$scratch/plannotator" | cut -d ' ' -f 1)" == "$digest" ]] || {
    echo 'Runtime checksum mismatch; installation stopped.' >&2
    exit 1
}
gh attestation verify "$scratch/plannotator" --repo backnotprop/plannotator \
    --source-ref "refs/tags/$version" \
    --signer-workflow backnotprop/plannotator/.github/workflows/release.yml
mkdir -p "$(dirname "$binary")"
install -m 755 "$scratch/plannotator" "$binary"
echo "Installed verified runtime: $binary"
