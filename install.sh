#!/bin/sh
# Install agent-secrets for the current user.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
bin_dir=${BIN_DIR:-$HOME/.local/bin}
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/agent-secrets
backend=
uninstall=

usage() {
    cat << 'EOF'
Usage: ./install.sh [--backend keychain|secret-service|file] [--uninstall]

Installs agent-secrets into $BIN_DIR (default: ~/.local/bin).
EOF
}

die() {
    printf 'install.sh: %s\n' "$*" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case $1 in
    --backend)
        [ $# -ge 2 ] || die "--backend needs a value."
        backend=$2
        shift 2
        ;;
    --backend=*)
        backend=${1#--backend=}
        shift
        ;;
    --uninstall)
        uninstall=1
        shift
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        exit 2
        ;;
    esac
done

if [ -n "$uninstall" ]; then
    rm -f "$bin_dir/agent-secrets"
    echo "Removed $bin_dir/agent-secrets. Stored values were not changed."
    echo "Delete them first with 'agent-secrets delete NAME' if you no longer need them."
    exit 0
fi

case $backend in
'' | keychain | file) ;;
secret-service) command -v secret-tool > /dev/null || die "secret-tool is not installed." ;;
*) die "unknown backend '$backend'. Use keychain, secret-service, or file." ;;
esac

mkdir -p "$bin_dir"
cp "$repo/agent-secrets" "$bin_dir/agent-secrets.tmp"
chmod 755 "$bin_dir/agent-secrets.tmp"
mv "$bin_dir/agent-secrets.tmp" "$bin_dir/agent-secrets"
echo "Installed $bin_dir/agent-secrets."

if [ -n "$backend" ]; then
    if [ -f "$config_dir/backend" ] && [ "$(cat "$config_dir/backend")" != "$backend" ]; then
        echo "Warning: values stored in the old backend are not moved. Set them again." >&2
    fi
    mkdir -p "$config_dir"
    printf '%s\n' "$backend" > "$config_dir/backend"
fi
echo "Backend: $("$bin_dir/agent-secrets" backend)"

case ":$PATH:" in
*":$bin_dir:"*) ;;
*) echo "Warning: $bin_dir is not in PATH. Add it to use agent-secrets by name." >&2 ;;
esac
