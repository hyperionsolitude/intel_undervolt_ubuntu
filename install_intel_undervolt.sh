#!/usr/bin/env bash
set -euo pipefail

# This script prepares Intel CPU undervolting using the python 'undervolt' tool.
# It installs dependencies, creates an apply script, and configures a systemd service
# to apply -160 mV to both core and cache at boot and on demand.

REQUIRED_UNDERVOLT_CORE_MV="-160"
REQUIRED_UNDERVOLT_CACHE_MV="-160"

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "This script must be run as root via sudo." >&2
  exit 1
fi

echo "[1/6] Verifying Intel CPU and kernel lockdown state..."
if ! lscpu | grep -q "Vendor ID:\s\+GenuineIntel"; then
  echo "Non-Intel CPU detected. Aborting." >&2
  exit 1
fi

if [[ -f /sys/kernel/security/lockdown ]]; then
  LOCKDOWN_STATE=$(cat /sys/kernel/security/lockdown || true)
  if [[ "$LOCKDOWN_STATE" != "[none] integrity confidentiality" && "$LOCKDOWN_STATE" != "[none]" ]]; then
    echo "Warning: Kernel lockdown may restrict MSR writes: $LOCKDOWN_STATE" >&2
  fi
fi

echo "[2/6] Installing dependencies (python3, venv, git, msr tools)..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y python3 python3-venv git gcc make

echo "[3/6] Ensuring msr module is available and persistent..."
modprobe msr || true
echo msr > /etc/modules-load.d/msr.conf

echo "[4/6] Installing 'undervolt' CLI into dedicated virtualenv (PEP 668 safe)..."
VENV_DIR="/opt/intel-undervolt/venv"
mkdir -p "$(dirname "$VENV_DIR")"
python3 -m venv "$VENV_DIR"
"$VENV_DIR/bin/pip" install --upgrade pip
"$VENV_DIR/bin/pip" install --upgrade undervolt
UNDERVOLT_BIN="$VENV_DIR/bin/undervolt"
if [[ ! -x "$UNDERVOLT_BIN" ]]; then
  echo "'undervolt' CLI not found at $UNDERVOLT_BIN after installation. Aborting." >&2
  exit 1
fi

echo "[5/6] Creating apply script and systemd service..."
APPLY_SCRIPT="/usr/local/sbin/apply_intel_undervolt.sh"
UNDERVOLT_BIN="$VENV_DIR/bin/undervolt"
cat >/usr/local/sbin/apply_intel_undervolt.sh <<'EOSH'
#!/usr/bin/env bash
set -euo pipefail

# Apply Intel CPU undervolt using 'undervolt' tool.
# Default target: -160 mV for core and cache. Accept env overrides.

CORE_MV=${CORE_MV:-"-160"}
CACHE_MV=${CACHE_MV:-"-160"}

# Ensure msr module is present
modprobe msr 2>/dev/null || true

apply() {
  local comp="$1"; shift
  local mv="$1"; shift
  echo "Applying $mv mV to $comp..."
  # undervolt expects values in mV as integers (negative allowed)
  "__UNDERVOLT_BIN__" --${comp} ${mv}
}

apply core "${CORE_MV}"
apply cache "${CACHE_MV}"

echo "Verifying current settings:"
"__UNDERVOLT_BIN__" --read || true
EOSH

chmod 0755 "$APPLY_SCRIPT"
chown root:root "$APPLY_SCRIPT"

# Inject actual undervolt binary path into the apply script
sed -i "s#__UNDERVOLT_BIN__#${UNDERVOLT_BIN//\/\\}#g" "$APPLY_SCRIPT"

cat >/etc/systemd/system/intel-undervolt.service <<EOSVC
[Unit]
Description=Apply Intel CPU undervolt at boot
After=multi-user.target
ConditionPathExists=$APPLY_SCRIPT

[Service]
Type=oneshot
ExecStart=$APPLY_SCRIPT
RemainAfterExit=yes
User=root
Group=root

[Install]
WantedBy=multi-user.target
EOSVC

systemctl daemon-reload
systemctl enable intel-undervolt.service

echo "[6/6] Applying undervolt now..."
"$APPLY_SCRIPT"

echo "All done. The undervolt will be applied at each boot."
echo "On-demand reapply (as root): $APPLY_SCRIPT"
echo "To inspect: sudo $UNDERVOLT_BIN --read"
echo "Or use the wrapper: sudo $APPLY_SCRIPT"

