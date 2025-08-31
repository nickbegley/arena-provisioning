#!/bin/bash
# Arena Provisioning - Build Machine Setup Script
# This script sets up all dependencies needed for building Raspberry Pi images

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check if running as root
check_root() {
    if [[ $EUID -eq 0 ]]; then
        log_error "This script should not be run as root"
        exit 1
    fi
}

# Check if conda is available
check_conda() {
    if ! command -v conda &> /dev/null; then
        log_error "Conda is not installed or not in PATH"
        log_info "Please install Miniconda or Anaconda first"
        exit 1
    fi
    log_success "Conda found: $(conda --version)"
}

# Install system dependencies
install_system_deps() {
    log_info "Installing system dependencies..."
    
    # Update package list
    sudo apt-get update
    
    # Install required packages for image building
    local packages=(
        "qemu-user-static"      # For ARM emulation
        "parted"                # Disk partitioning
        "kpartx"                # Kernel partition mapping
        "xz-utils"              # Compression utilities
        "dosfstools"            # FAT filesystem tools
        "e2fsprogs"             # ext2/3/4 filesystem tools
        "ansible"               # Configuration management
        "rsync"                 # File synchronization
        "nfs-kernel-server"     # NFS server
        "nfs-common"            # NFS client utilities
        "curl"                  # Download utilities
        "wget"                  # Download utilities
        "git"                   # Version control
        "jq"                    # JSON processing
        "pv"                    # Progress viewer
        "tree"                  # Directory tree viewer
    )
    
    log_info "Installing packages: ${packages[*]}"
    sudo apt-get install -y "${packages[@]}"
    
    log_success "System dependencies installed"
}

# Setup conda environment
setup_conda_env() {
    log_info "Setting up conda environment..."
    
    # Check if environment already exists
    if conda env list | grep -q "arena-provisioning"; then
        log_warning "Conda environment 'arena-provisioning' already exists"
        read -p "Do you want to recreate it? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            conda env remove -n arena-provisioning -y
        else
            log_info "Skipping conda environment creation"
            return 0
        fi
    fi
    
    # Create new environment
    conda create -n arena-provisioning python=3.11 -y
    log_success "Conda environment created"
}

# Install Python dependencies
install_python_deps() {
    log_info "Installing Python dependencies..."
    
    # Activate conda environment and install
    eval "$(conda shell.bash hook)"
    conda activate arena-provisioning
    
    # Install arena-provisioning in development mode
    pip install -e ".[dev]"
    
    log_success "Python dependencies installed"
}

# Setup loop device support
setup_loop_devices() {
    log_info "Setting up loop device support..."
    
    # Check current loop device limit
    local current_max=$(cat /sys/module/loop/parameters/max_loop 2>/dev/null || echo "8")
    log_info "Current max loop devices: $current_max"
    
    # Increase loop device limit if needed
    if [[ $current_max -lt 16 ]]; then
        log_info "Increasing loop device limit to 16..."
        echo 'options loop max_loop=16' | sudo tee /etc/modprobe.d/loop.conf
        log_warning "Reboot required for loop device changes to take effect"
    fi
    
    log_success "Loop device support configured"
}

# Create necessary directories
create_directories() {
    log_info "Creating necessary directories..."
    
    local dirs=(
        "/srv/arena-images"
        "/srv/arena-images/base-images"
        "/srv/arena-images/built-images"
        "/srv/arena-images/configs"
        "/srv/arena-images/manifests"
        "/tmp/arena-build"
    )
    
    for dir in "${dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            sudo mkdir -p "$dir"
            sudo chown "$USER:$USER" "$dir"
            log_info "Created directory: $dir"
        fi
    done
    
    log_success "Directories created"
}

# Setup NFS exports
setup_nfs_exports() {
    log_info "Setting up NFS exports..."
    
    local export_line="/srv/arena-images *(rw,sync,no_subtree_check,no_root_squash)"
    
    # Check if export already exists
    if ! grep -q "/srv/arena-images" /etc/exports 2>/dev/null; then
        echo "$export_line" | sudo tee -a /etc/exports
        log_info "Added NFS export: $export_line"
    else
        log_info "NFS export already exists"
    fi
    
    # Restart NFS services
    sudo systemctl enable nfs-kernel-server
    sudo systemctl restart nfs-kernel-server
    sudo exportfs -ra
    
    log_success "NFS server configured and started"
}

# Verify installation
verify_installation() {
    log_info "Verifying installation..."
    
    # Check conda environment
    eval "$(conda shell.bash hook)"
    conda activate arena-provisioning
    
    # Test arena CLI tools
    if arena-image-factory --help &>/dev/null; then
        log_success "arena-image-factory CLI working"
    else
        log_error "arena-image-factory CLI not working"
        return 1
    fi
    
    # Check system tools
    local tools=("qemu-arm-static" "parted" "kpartx" "xz" "ansible")
    for tool in "${tools[@]}"; do
        if command -v "$tool" &>/dev/null; then
            log_success "$tool available"
        else
            log_error "$tool not found"
            return 1
        fi
    done
    
    # Check NFS
    if systemctl is-active --quiet nfs-kernel-server; then
        log_success "NFS server running"
    else
        log_error "NFS server not running"
        return 1
    fi
    
    log_success "All verifications passed!"
}

# Main execution
main() {
    log_info "Starting Arena Provisioning build machine setup..."
    
    check_root
    check_conda
    
    log_info "This script will install system dependencies and set up the build environment"
    read -p "Continue? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Setup cancelled"
        exit 0
    fi
    
    install_system_deps
    setup_conda_env
    install_python_deps
    setup_loop_devices
    create_directories
    setup_nfs_exports
    verify_installation
    
    log_success "Build machine setup complete!"
    log_info "Next steps:"
    log_info "1. Activate conda environment: conda activate arena-provisioning"
    log_info "2. Run base image download: ./scripts/download-base-images.sh"
    log_info "3. Test image building: ./scripts/build-arena-image.sh --dry-run"
    
    if grep -q "max_loop=16" /etc/modprobe.d/loop.conf 2>/dev/null; then
        log_warning "REBOOT REQUIRED for loop device changes to take effect"
    fi
}

# Run main function
main "$@"
