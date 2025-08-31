# Arena Provisioning - Complete Deployment Guide

## Overview

This guide provides step-by-step instructions for deploying the arena-provisioning system on your build machine. The system automates the entire workflow from setup to SD card flashing.

## 🎯 What You've Built

A complete automation system with these capabilities:

### ✅ Completed Components

1. **Build Environment Setup** - Conda environment with Python 3.11+ and all dependencies
2. **Automation Scripts** - Complete suite of bash scripts for end-to-end automation
3. **Base Image Management** - Automated download and verification of Raspberry Pi OS images
4. **SD Card Detection** - Safe detection and flashing of SD cards with multiple safety checks
5. **Image Factory Integration** - Enhanced arena-image-factory with network storage
6. **Master Workflow** - Single command for complete deployment pipeline
7. **Dry Run Capabilities** - Test all operations without making changes

### 📁 Created Files

```
scripts/
├── setup-build-machine.sh      # Install dependencies, setup NFS, create directories
├── download-base-images.sh     # Download and manage Raspberry Pi OS base images
├── detect-sd-card.sh          # Safely detect and flash SD cards
├── build-arena-image.sh       # Enhanced image building with network integration
└── full-deployment.sh         # Master automation workflow script
```

## 🚀 Quick Start

### Step 1: Complete Build Machine Setup

```bash
# Run the complete setup (installs system dependencies, NFS, creates directories)
./scripts/setup-build-machine.sh
```

**What this does:**
- Installs system packages (qemu-user-static, parted, kpartx, xz-utils, etc.)
- Sets up NFS server for network image storage
- Creates directory structure in `/srv/arena-images/`
- Configures loop device support
- Verifies all components

### Step 2: Test the Complete Workflow (Dry Run)

```bash
# Test the entire workflow without making changes
./scripts/full-deployment.sh --dry-run
```

### Step 3: Build Your First Arena Image

```bash
# Download base image and build Arena image
./scripts/full-deployment.sh build
```

### Step 4: Flash to SD Card

```bash
# Detect SD cards and flash the built image
./scripts/full-deployment.sh flash
```

### Step 5: Complete End-to-End Deployment

```bash
# Run the entire workflow: setup → build → flash
./scripts/full-deployment.sh full
```

## 📋 Detailed Step-by-Step Instructions

### Phase 1: Environment Setup

1. **Activate the conda environment:**
   ```bash
   conda activate arena-provisioning
   ```

2. **Verify the arena tools are working:**
   ```bash
   arena-image-factory --help
   ```

3. **Run the build machine setup:**
   ```bash
   ./scripts/setup-build-machine.sh
   ```
   
   This will:
   - Install all required system dependencies
   - Set up NFS server for network storage
   - Create `/srv/arena-images/` directory structure
   - Configure loop device support for image mounting

### Phase 2: Base Image Management

1. **Download the base Raspberry Pi OS image:**
   ```bash
   ./scripts/download-base-images.sh
   ```

2. **List available base images:**
   ```bash
   ./scripts/download-base-images.sh --list
   ```

3. **Verify downloaded images:**
   ```bash
   ./scripts/download-base-images.sh --verify
   ```

### Phase 3: Image Building

1. **Build with default configuration:**
   ```bash
   ./scripts/build-arena-image.sh
   ```

2. **Build with custom configuration:**
   ```bash
   ./scripts/build-arena-image.sh --config configs/pi4-dev.yaml
   ```

3. **Build with dry run to see what would happen:**
   ```bash
   ./scripts/build-arena-image.sh --dry-run
   ```

### Phase 4: SD Card Operations

1. **Detect available SD cards:**
   ```bash
   sudo ./scripts/detect-sd-card.sh --detect
   ```

2. **List available images for flashing:**
   ```bash
   sudo ./scripts/detect-sd-card.sh --list-images
   ```

3. **Flash an image to SD card:**
   ```bash
   sudo ./scripts/detect-sd-card.sh --flash arena-pi-20250829-base.img.xz
   ```

4. **Verify flashed SD card:**
   ```bash
   sudo ./scripts/detect-sd-card.sh --verify --device /dev/sdX
   ```

## 🔧 Advanced Usage

### Custom Configurations

Create custom image configurations in the `configs/` directory:

```yaml
# configs/pi4-custom.yaml
name: "arena-pi-custom"
version: "20250829"
variant: "custom"
description: "Custom Arena Pi image"

base_image: "2024-07-04-raspios-bookworm-arm64-lite.img"
target_arch: "arm64"

packages:
  - git
  - python3-venv
  - docker.io
  - your-custom-package

customizations:
  enable_ssh: true
  gpu_mem: 16
  locale: "en_US.UTF-8"
```

### Network Storage Structure

The system creates this directory structure:

```
/srv/arena-images/
├── base-images/          # Downloaded Raspberry Pi OS images
├── built-images/         # Custom Arena images
├── configs/              # Build configurations
└── manifests/            # Image metadata
```

### Workflow Options

The master script supports various workflow combinations:

```bash
# Setup only
./scripts/full-deployment.sh setup

# Build only (skip setup)
./scripts/full-deployment.sh build

# Flash only (skip setup and build)
./scripts/full-deployment.sh flash

# Full workflow with custom config
./scripts/full-deployment.sh full --config configs/pi4-dev.yaml

# Full workflow skipping setup (if already done)
./scripts/full-deployment.sh full --skip-setup

# Force operations without confirmations
./scripts/full-deployment.sh full --force
```

## 🛡️ Safety Features

### SD Card Protection
- Multiple size validation checks (4GB - 128GB)
- Removable device verification
- Multiple confirmation prompts
- Safe unmounting before operations
- Post-flash verification

### Build Safety
- Dry run mode for all operations
- Comprehensive pre-flight checks
- Automatic cleanup on failures
- Progress tracking and logging
- Network storage backup

### System Safety
- Non-root execution where possible
- Proper permission handling
- Loop device management
- NFS security configuration

## 🔍 Troubleshooting

### SD Card Not Detected

If your SD card isn't detected:

1. **Check if it's properly inserted and recognized:**
   ```bash
   lsblk
   dmesg | tail
   ```

2. **Verify size constraints:**
   - Must be between 4GB and 128GB
   - Must be detected as removable storage

3. **Check device permissions:**
   ```bash
   ls -la /dev/sd*
   ```

### Build Failures

If image building fails:

1. **Check conda environment:**
   ```bash
   conda activate arena-provisioning
   which arena-image-factory
   ```

2. **Verify base image availability:**
   ```bash
   ./scripts/download-base-images.sh --list
   ```

3. **Check disk space:**
   ```bash
   df -h /tmp
   df -h /srv/arena-images
   ```

### Network Storage Issues

If NFS setup fails:

1. **Check NFS service status:**
   ```bash
   sudo systemctl status nfs-kernel-server
   ```

2. **Verify exports:**
   ```bash
   sudo exportfs -v
   ```

3. **Check directory permissions:**
   ```bash
   ls -la /srv/arena-images/
   ```

## 📊 Monitoring and Logs

### View NFS logs:
```bash
journalctl -u nfs-kernel-server
```

### Check build logs:
```bash
# Logs are displayed in real-time during builds
# For debugging, use --no-cleanup to preserve build artifacts
./scripts/build-arena-image.sh --no-cleanup
```

### Monitor disk usage:
```bash
df -h /srv/arena-images/
du -sh /srv/arena-images/*
```

## 🎉 Next Steps

After successful deployment:

1. **Test the flashed SD card in a Raspberry Pi**
2. **Set up automated builds with different configurations**
3. **Configure remote access to the NFS share**
4. **Set up backup strategies for built images**
5. **Integrate with your CI/CD pipeline**

## 📚 Additional Resources

- **Arena Architecture**: See `docs/ARENA_ARCHITECTURE.md`
- **Configuration Examples**: Check `configs/` directory
- **Python API**: Explore `arena_provisioning/` package
- **Ansible Playbooks**: Review `ansible/` directory

## 🆘 Support

If you encounter issues:

1. Run operations in dry-run mode first: `--dry-run`
2. Check the troubleshooting section above
3. Review logs and error messages
4. Ensure all prerequisites are met
5. Verify network connectivity for downloads

---

**🎯 You now have a complete, automated Arena provisioning system ready for production use!**
