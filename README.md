## Intel Undervolt (Ubuntu)

This repo provides a safe installer for Intel CPU undervolting using the `undervolt` Python CLI inside a dedicated virtualenv. It sets persistent undervolt via a systemd unit.

### What it does
- Installs dependencies and creates a venv at `/opt/intel-undervolt/venv`
- Installs `undervolt` into the venv (PEP 668 friendly)
- Creates `/usr/local/sbin/apply_intel_undervolt.sh`
- Enables `intel-undervolt.service` to apply on boot
- Applies `-160 mV` to `core` and `cache` immediately

### Install
Run as root:

```bash
sudo bash "./install_intel_undervolt.sh"
```

### Verify / Operate
```bash
sudo /opt/intel-undervolt/venv/bin/undervolt --read
sudo /usr/local/sbin/apply_intel_undervolt.sh
sudo systemctl status intel-undervolt.service
```

### Notes
- Secure Boot must be disabled or kernel lockdown must allow MSR writes.
- The `msr` kernel module is set to autoload.


