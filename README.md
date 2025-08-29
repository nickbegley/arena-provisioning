# Arena Provisioning

System image factory and provisioning tools for the embedded test arena platform.

## Overview

This repository provides the infrastructure for building, managing, and deploying system images for Raspberry Pi devices used in the embedded test arena. It handles:

- **System Image Factory**: Automated building of custom Raspberry Pi images
- **Ansible Provisioning**: Configuration management and device setup
- **Artifact Management**: Storage and versioning of built images and toolchains
- **Interface Contracts**: Well-defined APIs for integration with arena-orchestrator

## Architecture

```
arena-provisioning/
├── arena_provisioning/          # Python package
│   ├── image_factory/           # Image building and management
│   ├── ansible_runner/          # Ansible automation wrapper
│   ├── models/                  # Pydantic models and schemas
│   └── cli/                     # Command-line interfaces
├── ansible/                     # Ansible playbooks and roles
├── system_images/               # Built images and manifests
├── configs/                     # Configuration templates
└── scripts/                     # Build and utility scripts
```

## Quick Start

### Prerequisites

- Python 3.11+
- Ansible 2.9+
- Docker (for containerized builds)

### Installation

```bash
# Clone the repository
git clone https://github.com/nickbegley/arena-provisioning.git
cd arena-provisioning

# Install in development mode
pip install -e ".[dev]"

# Set up pre-commit hooks
pre-commit install
```

### Building a System Image

```bash
# Build a basic Raspberry Pi image
arena-image-factory build --config configs/pi4-base.yaml

# List available images
arena-image-factory list

# Verify an image
arena-image-factory verify system_images/arena-pi-20250829.img.xz
```

### Provisioning a Device

```bash
# Run Ansible provisioning
arena-provision device --inventory ansible/inventory/hosts.yaml --playbook ansible/playbooks/arena_pi.yml
```

## Interface with Arena Orchestrator

This repository provides the foundation that the `arena-orchestrator` deploys onto. Key integration points:

### Image Manifests
- **Location**: `system_images/*.manifest.json`
- **Schema**: Defined in `arena_provisioning/models/manifest.py`
- **Purpose**: Metadata about built images including versions, checksums, and capabilities

### Device Configuration
- **Location**: `configs/devices/`
- **Format**: YAML configuration files
- **Purpose**: Hardware definitions and provisioning parameters

### Artifact Storage
- **Location**: `system_images/`
- **Contents**: Compressed images (`.img.xz`), checksums (`.sha256`), manifests (`.json`)
- **Naming**: `arena-pi-YYYYMMDD-{variant}.{ext}`

## Development

### Running Tests

```bash
pytest
```

### Code Quality

```bash
# Format code
black arena_provisioning tests
isort arena_provisioning tests

# Type checking
mypy arena_provisioning

# Linting
flake8 arena_provisioning tests
```

### Building Images Locally

```bash
# Build with custom configuration
arena-image-factory build \
  --config configs/pi4-dev.yaml \
  --output system_images/ \
  --variant dev
```

## Configuration

### Image Factory Configuration

Example `configs/pi4-base.yaml`:

```yaml
base_image: "2024-07-04-raspios-bookworm-arm64-lite.img"
target_arch: "arm64"
packages:
  - git
  - python3-venv
  - docker.io
customizations:
  - enable_ssh: true
  - gpu_mem: 16
  - locale: "en_US.UTF-8"
```

### Ansible Configuration

Playbooks are organized by device type and purpose:
- `ansible/playbooks/arena_pi.yml`: Main Pi provisioning
- `ansible/roles/base/`: Base system configuration
- `ansible/roles/docker/`: Docker installation and setup
- `ansible/roles/toolchains/`: Development toolchain installation

## License

MIT License - see LICENSE file for details.
