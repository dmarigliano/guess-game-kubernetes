#!/bin/sh
# Carrega as três imagens pré-compiladas da release no cluster escolhido.
set -eu
cluster=${1:-guess-entrega}
arquitetura=$(kubectl --context "k3d-$cluster" get nodes -l node-role.kubernetes.io/control-plane -o jsonpath='{.items[0].status.nodeInfo.architecture}')
case "$arquitetura" in
    amd64|arm64) ;;
    *) echo "Arquitetura sem pacote: $arquitetura" >&2; exit 1 ;;
esac
arquivo="guess-game-linux-$arquitetura.tar.gz"
base=https://github.com/dmarigliano/guess-game-kubernetes/releases/download/v1.1.0
pasta=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
soma=$(awk -v nome="$arquivo" '$2 == nome {print $1}' "$pasta/imagens.sha256")
test -n "$soma"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
curl --fail --location --silent --show-error --retry 3 "$base/$arquivo" -o "$temp/$arquivo"
(
    cd "$temp"
    if command -v sha256sum >/dev/null; then
        printf '%s  %s\n' "$soma" "$arquivo" | sha256sum -c -
    else
        printf '%s  %s\n' "$soma" "$arquivo" | shasum -a 256 -c -
    fi
)
k3d image import "$temp/$arquivo" --cluster "$cluster"
