# Arena Architecture Overview

This document provides a condensed overview of the embedded test arena architecture, focusing on the arena-provisioning repository and its interfaces with the arena-orchestrator.

## System Overview

The embedded test arena consists of two main repositories:

1. **arena-provisioning** (this repo) - System image factory and device provisioning
2. **arena-orchestrator** - Test orchestration, job queue, and device management

## Arena Provisioning Responsibilities

### Core Functions

- **System Image Factory**: Build custom Raspberry Pi images with embedded testing tools
- **Ansible Automation**: Provision and configure devices consistently
- **Artifact Management**: Store, version, and distribute built images
- **Interface Contracts**: Provide well-defined APIs for orchestrator integration

### Key Components

```
arena-provisioning/
├── arena_provisioning/          # Python package
│   ├── image_factory/           # Image building and management
│   ├── models/                  # Data models and schemas
│   └── cli/                     # Command-line interfaces
├── ansible/                     # Device provisioning automation
├── system_images/               # Built images and manifests
└── configs/                     # Configuration templates
```

## Interface Contracts with Arena Orchestrator

### 1. Image Manifests

**Purpose**: Metadata about built system images
**Location**: `system_images/*.manifest.json`
**Schema**: Defined in `arena_provisioning.models.manifest.ImageManifest`

```json
{
  "name": "arena-pi",
  "version": "20250829",
  "variant": "base",
  "compressed_filename": "arena-pi-20250829-base.img.xz",
  "sha256_hash": "abc123...",
  "system_info": {
    "os_name": "Raspberry Pi OS",
    "architecture": "arm64",
    "python_version": "3.11"
  },
  "build_info": {
    "build_date": "2025-08-29T15:30:00Z",
    "git_commit": "abc123..."
  },
  "compatible_orchestrator_versions": ["0.1.0"],
  "supported_boards": ["pi4", "pi5"]
}
```

### 2. Device Configuration

**Purpose**: Hardware definitions and provisioning parameters
**Location**: `configs/devices/`
**Format**: YAML configuration files

```yaml
device_id: "arena-pi-001"
device_type: "pi4"
hostname: "arena-pi-001"
orchestrator_url: "http://orchestrator:8000"
device_role: "worker"
gpio_config:
  reset_pin: "18"
  status_led: "24"
usb_devices:
  - "saleae_logic"
  - "rigol_scope"
```

### 3. Artifact Storage

**Purpose**: Compressed images, checksums, and manifests
**Location**: `system_images/`
**Naming Convention**: `arena-pi-YYYYMMDD-{variant}.{ext}`

Files per image:
- `arena-pi-20250829-base.img.xz` - Compressed image
- `arena-pi-20250829-base.img.xz.sha256` - Checksum file
- `arena-pi-20250829-base.manifest.json` - Metadata

## Integration Points

### Image Discovery

The orchestrator discovers available images by:
1. Scanning `system_images/` for `*.manifest.json` files
2. Loading manifests using `ImageManifest.from_file()`
3. Filtering by compatibility and board support

### Device Provisioning

Device setup workflow:
1. Flash image to SD card using manifest information
2. Boot device and run Ansible provisioning
3. Configure device-specific settings
4. Register with orchestrator using device configuration

### Version Compatibility

Images declare compatible orchestrator versions in manifests:
- `compatible_orchestrator_versions`: List of supported versions
- Orchestrator checks compatibility before using images
- Semantic versioning for compatibility decisions

## Build and Deployment Workflow

### 1. Image Building

```bash
# Build base image
arena-image-factory build --config configs/pi4-base.yaml

# List available images
arena-image-factory list

# Verify image integrity
arena-image-factory verify system_images/arena-pi-20250829-base.img.xz
```

### 2. Device Provisioning

```bash
# Provision device with Ansible
arena-provision device \
  --inventory ansible/inventory/hosts.yaml \
  --playbook ansible/playbooks/arena_pi.yml
```

### 3. CI/CD Integration

- GitHub Actions build and test images
- Automated security scanning and linting
- Release artifacts to GitHub releases
- Integration testing with mock orchestrator

## Configuration Management

### Image Configuration

Example `configs/pi4-base.yaml`:
```yaml
name: "arena-pi"
version: "20250829"
target_arch: "arm64"
packages:
  - git
  - python3-venv
  - docker.io
  - openocd
customizations:
  enable_ssh: true
  gpu_mem: 16
```

### Ansible Variables

Key variables for device provisioning:
- `arena_user`: System user for arena services
- `arena_home`: Installation directory (`/opt/arena`)
- `orchestrator_url`: URL of orchestrator service
- `device_role`: Role in arena (worker, controller)

## Security Considerations

### Image Security

- All images signed with SHA256 checksums
- Base images from official Raspberry Pi sources
- Minimal package installation (security surface)
- Regular security scanning in CI/CD

### Device Security

- SSH key-based authentication only
- Firewall rules for arena services
- User privilege separation
- Audit logging for system changes

## Monitoring and Maintenance

### Image Management

- Automatic cleanup of old image versions
- Storage usage monitoring
- Build failure notifications
- Integrity verification

### Device Health

- System metrics collection
- Log aggregation to orchestrator
- Automated health checks
- Remote update capabilities

## Future Enhancements

### Planned Features

1. **Delta Updates**: Incremental image updates
2. **Multi-Architecture**: Support for different Pi models
3. **Custom Toolchains**: Board-specific development tools
4. **Automated Testing**: Integration test suites
5. **GitOps Sync**: Declarative configuration management

### Integration Roadmap

- Phase 1: Basic image factory and provisioning
- Phase 2: Orchestrator integration and device registry
- Phase 3: Advanced features and monitoring
- Phase 4: Production hardening and scaling
