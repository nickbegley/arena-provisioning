# System Images

This directory contains built Raspberry Pi system images for the Arena platform.

## Structure

Each image consists of three files:
- `arena-pi-YYYYMMDD-{variant}.img.xz` - Compressed system image
- `arena-pi-YYYYMMDD-{variant}.img.xz.sha256` - SHA256 checksum
- `arena-pi-YYYYMMDD-{variant}.manifest.json` - Image metadata

## Variants

- **base**: Minimal Arena installation with core tools
- **dev**: Development variant with additional debugging tools
- **prod**: Production-optimized variant

## Usage

### Flashing Images

```bash
# Extract and flash to SD card
xz -d arena-pi-20250829-base.img.xz
sudo dd if=arena-pi-20250829-base.img of=/dev/sdX bs=4M status=progress
```

### Verification

```bash
# Verify checksum
sha256sum -c arena-pi-20250829-base.img.xz.sha256

# Verify with arena tools
arena-image-factory verify arena-pi-20250829-base.img.xz
```

## Image Contents

All images include:
- Raspberry Pi OS Lite (64-bit)
- Python 3.11+ with venv support
- Docker and Docker Compose
- Git and development tools
- Arena user and directory structure
- SSH enabled with key-based authentication
- Basic security hardening

## Build Information

Images are built automatically via GitHub Actions from configurations in `configs/`.
Each image includes build metadata in the manifest file.

## Storage

- Images are stored compressed with xz for space efficiency
- Typical compressed size: 400-800 MB
- Uncompressed size: 2-4 GB depending on variant
