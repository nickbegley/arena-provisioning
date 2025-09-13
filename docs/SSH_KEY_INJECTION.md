# SSH Key Injection

This document describes the SSH key injection functionality added to the Arena image builder process.

## Overview

The image builder now supports injecting SSH public keys into the built images, allowing secure SSH access to the `arena` user without requiring password authentication.

## Configuration

SSH keys can be configured in two ways in your image configuration YAML file:

### 1. Direct SSH Keys

Add SSH public keys directly in the configuration:

```yaml
ssh_keys:
  - "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQC7... user@example.com"
  - "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI... user@workstation"
```

### 2. SSH Key Files

Reference paths to SSH public key files that will be read during the build:

```yaml
ssh_key_files:
  - "~/.ssh/id_rsa.pub"
  - "~/.ssh/id_ed25519.pub"
  - "/path/to/team_key.pub"
```

### Complete Example

```yaml
# Base Raspberry Pi 4 configuration for Arena with SSH key injection
name: "arena-pi"
version: "20250829"
variant: "base-ssh-keys"
description: "Base Raspberry Pi 4 image for embedded test arena with SSH key injection"

# Base image
base_image: "2024-07-04-raspios-bookworm-arm64-lite.img"
target_arch: "arm64"

# System packages
packages:
  - git
  - python3-venv
  - docker.io
  - screen
  - htop
  - vim

# Arena-specific settings
enable_ssh: true
install_docker: true
install_arena_tools: true

# SSH key configuration
ssh_keys:
  # Direct SSH public keys
  - "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQC7... user@example.com"
  - "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI... user@workstation"

ssh_key_files:
  # Paths to SSH public key files (use absolute paths when building with sudo)
  - "/home/username/.ssh/id_rsa.pub"
  - "/home/username/.ssh/id_ed25519.pub"

# Build settings
cleanup: true
```

## Implementation Details

### Arena User Creation

The image builder creates an `arena` user with the following characteristics:

- Home directory: `/home/arena`
- Shell: `/bin/bash`
- Groups: `sudo`, `docker`
- SSH access: Configured with injected public keys

### SSH Key Injection Process

1. **Key Collection**: The builder collects SSH keys from both direct configuration (`ssh_keys`) and key files (`ssh_key_files`)

2. **Directory Creation**: Creates `/home/arena/.ssh/` with proper permissions (700)

3. **Key Installation**: Writes all collected keys to `/home/arena/.ssh/authorized_keys` with proper permissions (600)

4. **Ownership**: Sets ownership of the SSH directory and files to the `arena` user

### File Permissions

The SSH key injection process ensures proper security permissions:

- `/home/arena/.ssh/`: 700 (drwx------)
- `/home/arena/.ssh/authorized_keys`: 600 (-rw-------)
- Owner: `arena:arena`

## Usage

### Building an Image with SSH Keys

1. Create or modify your configuration file to include SSH keys:

```bash
cp configs/pi4-base.yaml configs/my-custom-config.yaml
# Edit my-custom-config.yaml to add ssh_keys and ssh_key_files
```

2. Build the image:

```bash
python -m arena_provisioning.image_factory.cli build configs/my-custom-config.yaml
```

### Connecting to the Device

Once the image is flashed and the device is running:

```bash
ssh arena@<device-ip>
```

No password will be required if your private key corresponds to one of the injected public keys.

## Security Considerations

1. **Key Management**: Ensure SSH private keys are kept secure and not shared
2. **Key Rotation**: Regularly update SSH keys and rebuild images as needed
3. **Access Control**: Only include SSH keys for users who should have access to the devices
4. **File Permissions**: The builder automatically sets secure permissions, but verify on the target device

## Troubleshooting

### SSH Key File Not Found

If you see warnings like "SSH key file not found", ensure:

- The file path is correct and accessible
- The file exists and is readable
- Use absolute paths or paths relative to the build directory

**Important**: When the image builder runs with `sudo` privileges (which is required for mounting images), the tilde (`~`) expansion resolves to the root user's home directory (`/root`) instead of your user's home directory. To avoid this issue:

1. **Use absolute paths** in your configuration:
   ```yaml
   ssh_key_files:
     - "/home/yourusername/.ssh/id_rsa.pub"
   ```

2. **Or use the SUDO_USER environment variable** (the builder automatically handles this):
   ```yaml
   ssh_key_files:
     - "~/.ssh/id_rsa.pub"  # Will resolve to /home/$SUDO_USER/.ssh/id_rsa.pub
   ```

### SSH Connection Issues

If SSH connection fails:

1. Verify the SSH service is enabled (`enable_ssh: true`)
2. Check that your private key matches one of the injected public keys
3. Ensure the device is accessible on the network
4. Verify SSH key permissions on the device

### Permission Issues

If SSH keys don't work due to permissions:

1. Check `/home/arena/.ssh/` permissions (should be 700)
2. Check `/home/arena/.ssh/authorized_keys` permissions (should be 600)
3. Verify ownership is set to `arena:arena`

## Example SSH Key Generation

To generate a new SSH key pair for use with Arena devices:

```bash
# Generate ED25519 key (recommended)
ssh-keygen -t ed25519 -C "arena-device-access"

# Generate RSA key (alternative)
ssh-keygen -t rsa -b 4096 -C "arena-device-access"
```

The public key (`.pub` file) should be added to your configuration.
