#!/usr/bin/env bash
# fleet-compile — probe + pointer. The real, reconfigurable pooling layer lives
# in randomesh: `bin/mesh sccache setup|server|status` (shared Redis cache on
# pansa, password auth, wires ~/.cargo/config.toml) and `bin/mesh build <repo>`
# (syncs source to the least-loaded node and builds there).
# Pool config: ~/dev/randomesh/config/compile-pool.json (env overrides win).
# icecc is NOT deployed — needs one-time sudo, see `icecc-help`.
set -u

PROBE=$(cat <<'EOF'
export PATH="$HOME/.cargo/bin:$PATH"
echo "host=$(hostname) arch=$(uname -m)"
echo "rustc=$(rustc --version 2>/dev/null || echo MISSING)"
echo "cargo=$(cargo --version 2>/dev/null || echo MISSING)"
echo "gcc=$(gcc --version 2>/dev/null | head -1 || echo MISSING)"
echo "clang=$(clang --version 2>/dev/null | head -1 || echo MISSING)"
for t in sccache ccache icecc; do echo "$t=$(command -v $t || echo MISSING)"; done
echo "mem_avail=$(awk '/MemAvailable/{printf "%.1fG", $2/1048576}' /proc/meminfo)"
for d in / /mnt/bigstore /mnt/29F19CF06CA44E9F; do
  if [ "$d" = / ] || mountpoint -q "$d"; then
    df -BG "$d" | tail -1 | awk '{print "disk", $6, $4, "free"}'
  fi
done
EOF
)

run_local()  { bash -c "$PROBE" 2>&1; }
run_remote() {
  timeout 10 ssh -o ConnectTimeout=4 -o BatchMode=yes "$1" "$PROBE" 2>&1 \
    || echo "host=UNREACHABLE ($1)"
}

case "${1:-doctor}" in
doctor)
  echo "== pansa (local)"; run_local
  echo; echo "== omo"; run_remote omo-ts
  echo; echo "== feather"; run_remote feather-ts
  echo; echo "pool: cd ~/dev/randomesh && bin/mesh sccache status && bin/mesh build <repo> --dry-run"
  ;;
env)
  cat <<'EOF'
# global compile pool — reconfigure in ~/dev/randomesh/config/compile-pool.json
# one-time per node (wires ~/.cargo/config.toml to the shared Redis cache):
cd ~/dev/randomesh && bin/mesh sccache setup
# cache server (on pansa):  cd ~/dev/randomesh && bin/mesh sccache server
# build on the least-loaded node:
cd ~/dev/randomesh && bin/mesh build physis-pro|physis-next|aion|randomesh
EOF
  ;;
icecc-help)
  cat <<'EOF'
# one-time, needs sudo — run on pansa AND omo (both x86_64, gcc 16.2):
sudo apt-get install -y icecc
# worker on every node:
sudo systemctl enable --now iceccd
# scheduler on one node only (pansa):
sudo systemctl enable --now icecc-scheduler
# then in the build dir (on omo):
ICECC_VERSION=$(icecc-create-env --gcc /usr/bin/gcc /usr/bin/g++) \
PATH=/usr/lib/icecc/bin:$PATH make -j24
# cargo: rustc does not farm out via icecc; use it for C deps only.
EOF
  ;;
*)
  echo "usage: $0 doctor|env|icecc-help"; exit 2
  ;;
esac
