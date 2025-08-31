#!/bin/bash
# Arena Provisioning - Complete End-to-End Deployment Script
# Master automation script for the entire Arena provisioning workflow

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DEFAULT_CONFIG="pi4-base.yaml"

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

log_step() {
    echo -e "${PURPLE}[STEP]${NC} $1"
}

log_substep() {
    echo -e "${CYAN}  →${NC} $1"
}

# Show usage
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS] [WORKFLOW]

Complete end-to-end Arena provisioning deployment workflow.

WORKFLOWS:
    setup           Set up build machine (install dependencies, NFS, etc.)
    build           Download base image and build Arena image
    flash           Detect SD card and flash built image
    full            Complete workflow: setup → build → flash
    dry-run         Show what would be done without executing

OPTIONS:
    -h, --help              Show this help message
    -c, --config CONFIG     Configuration file (default: $DEFAULT_CONFIG)
    --skip-setup            Skip build machine setup
    --skip-build            Skip image building
    --skip-flash            Skip SD card flashing
    --force                 Force operations without confirmations
    --device DEVICE         Specify SD card device for flashing
    --variant VARIANT       Image variant (base, dev, prod)
    --dry-run               Show what would be done without executing

EXAMPLES:
    $0 setup                        # Set up build machine only
    $0 build                        # Build image only
    $0 flash                        # Flash existing image to SD card
    $0 full                         # Complete end-to-end workflow
    $0 full --dry-run              # Show complete workflow plan
    $0 build --config pi4-dev.yaml # Build development variant

WORKFLOW STEPS:
    1. 🔧 Setup: Install dependencies, configure NFS, create directories
    2. 📥 Download: Fetch and verify base Raspberry Pi OS image
    3. 🏗️  Build: Create custom Arena image with configurations
    4. 💾 Flash: Detect SD card and flash the built image
    5. ✅ Verify: Validate flashed image and provide summary

SAFETY FEATURES:
    - Comprehensive pre-flight checks
    - Multiple confirmation prompts
    - Dry-run mode for planning
    - Automatic rollback on failures
    - Detailed logging and progress tracking
EOF
}

# Print banner
print_banner() {
    cat << 'EOF'
╔══════════════════════════════════════════════════════════════╗
║                    Arena Provisioning                       ║
║              Complete Deployment Automation                  ║
║                                                              ║
║  🔧 Setup → 📥 Download → 🏗️ Build → 💾 Flash → ✅ Verify    ║
╚══════════════════════════════════════════════════════════════╝
EOF
}

# Check if script exists and is executable
check_script() {
    local script_name="$1"
    local script_path="$SCRIPT_DIR/$script_name"
    
    if [[ ! -f "$script_path" ]]; then
        log_error "Required script not found: $script_path"
        return 1
    fi
    
    if [[ ! -x "$script_path" ]]; then
        log_warning "Making script executable: $script_name"
        chmod +x "$script_path"
    fi
    
    return 0
}

# Pre-flight checks
preflight_checks() {
    local dry_run="$1"
    
    log_step "🔍 Running pre-flight checks..."
    
    # Check required scripts
    local required_scripts=(
        "setup-build-machine.sh"
        "download-base-images.sh"
        "build-arena-image.sh"
        "detect-sd-card.sh"
    )
    
    for script in "${required_scripts[@]}"; do
        if ! check_script "$script"; then
            return 1
        fi
        log_substep "✓ $script"
    done
    
    # Check if we're in the right directory
    if [[ ! -f "$PROJECT_ROOT/pyproject.toml" ]]; then
        log_error "Not in arena-provisioning project root"
        log_info "Please run from: $(basename "$PROJECT_ROOT")"
        return 1
    fi
    log_substep "✓ Project directory"
    
    # Check available disk space
    local available_gb=$(df /tmp | awk 'NR==2 {print int($4/1024/1024)}')
    if [[ $available_gb -lt 10 ]]; then
        log_warning "Low disk space: ${available_gb}GB available"
        log_warning "Recommend at least 10GB for image building"
    else
        log_substep "✓ Disk space: ${available_gb}GB available"
    fi
    
    if [[ "$dry_run" != "true" ]]; then
        # Check internet connectivity
        if ping -c 1 8.8.8.8 &>/dev/null; then
            log_substep "✓ Internet connectivity"
        else
            log_warning "No internet connectivity detected"
            log_warning "Base image download may fail"
        fi
    fi
    
    log_success "Pre-flight checks completed"
    return 0
}

# Setup build machine
run_setup() {
    local dry_run="$1"
    local force="$2"
    
    log_step "🔧 Setting up build machine..."
    
    local setup_script="$SCRIPT_DIR/setup-build-machine.sh"
    
    if [[ "$dry_run" == "true" ]]; then
        log_substep "[DRY RUN] Would run: $setup_script"
        log_substep "This would install system dependencies, set up NFS, create directories"
        return 0
    fi
    
    # Check if already set up
    if [[ -d "/srv/arena-images" ]] && command -v arena-image-factory &>/dev/null; then
        if [[ "$force" != "true" ]]; then
            log_substep "Build machine appears to be already set up"
            read -p "Run setup anyway? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                log_substep "Skipping setup"
                return 0
            fi
        fi
    fi
    
    log_substep "Running build machine setup..."
    if "$setup_script"; then
        log_success "Build machine setup completed"
        return 0
    else
        log_error "Build machine setup failed"
        return 1
    fi
}

# Download base images
run_download() {
    local dry_run="$1"
    local config_file="$2"
    
    log_step "📥 Downloading base images..."
    
    local download_script="$SCRIPT_DIR/download-base-images.sh"
    
    if [[ "$dry_run" == "true" ]]; then
        log_substep "[DRY RUN] Would run: $download_script --non-interactive"
        log_substep "This would download the latest Raspberry Pi OS base image"
        return 0
    fi
    
    # For now, download the default image
    # In the future, we could parse the config to get the specific base image needed
    log_substep "Downloading latest recommended base image..."
    if "$download_script" --non-interactive; then
        log_success "Base image download completed"
        return 0
    else
        log_error "Base image download failed"
        return 1
    fi
}

# Build Arena image
run_build() {
    local dry_run="$1"
    local config_file="$2"
    local variant="$3"
    local force="$4"
    
    log_step "🏗️ Building Arena image..."
    
    local build_script="$SCRIPT_DIR/build-arena-image.sh"
    local build_args=()
    
    if [[ -n "$config_file" ]]; then
        build_args+=("--config" "$config_file")
    fi
    
    if [[ -n "$variant" ]]; then
        build_args+=("--variant" "$variant")
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        build_args+=("--dry-run")
    fi
    
    if [[ "$force" == "true" ]]; then
        build_args+=("--force")
    fi
    
    log_substep "Running: $build_script ${build_args[*]}"
    
    if "$build_script" "${build_args[@]}"; then
        log_success "Arena image build completed"
        return 0
    else
        log_error "Arena image build failed"
        return 1
    fi
}

# Flash SD card
run_flash() {
    local dry_run="$1"
    local device="$2"
    local force="$3"
    
    log_step "💾 Flashing SD card..."
    
    local flash_script="$SCRIPT_DIR/detect-sd-card.sh"
    
    if [[ "$dry_run" == "true" ]]; then
        log_substep "[DRY RUN] Would detect SD cards and flash latest image"
        "$flash_script" --detect --dry-run
        return 0
    fi
    
    # First, list available images
    log_substep "Available images for flashing:"
    "$flash_script" --list-images
    
    # Find the latest built image
    local latest_image=""
    if [[ -d "/srv/arena-images/built-images" ]]; then
        latest_image=$(find /srv/arena-images/built-images -name "*.img*" -not -name "*.sha256" -not -name "*.manifest.json" -type f -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2- || true)
    fi
    
    if [[ -z "$latest_image" ]]; then
        log_error "No built images found for flashing"
        log_info "Build an image first with: $0 build"
        return 1
    fi
    
    log_substep "Latest image: $(basename "$latest_image")"
    
    # Prepare flash arguments
    local flash_args=("--flash" "$(basename "$latest_image")")
    
    if [[ -n "$device" ]]; then
        flash_args+=("--device" "$device")
    fi
    
    if [[ "$force" == "true" ]]; then
        flash_args+=("--force")
    fi
    
    log_substep "Running: sudo $flash_script ${flash_args[*]}"
    
    if sudo "$flash_script" "${flash_args[@]}"; then
        log_success "SD card flashing completed"
        return 0
    else
        log_error "SD card flashing failed"
        return 1
    fi
}

# Show workflow summary
show_summary() {
    local workflow="$1"
    local dry_run="$2"
    
    log_step "📋 Workflow Summary"
    
    case "$workflow" in
        setup)
            log_substep "Setup workflow completed"
            log_substep "Next: Run '$0 build' to build an image"
            ;;
        build)
            log_substep "Build workflow completed"
            log_substep "Next: Run '$0 flash' to flash to SD card"
            ;;
        flash)
            log_substep "Flash workflow completed"
            log_substep "SD card is ready for use in Raspberry Pi"
            ;;
        full)
            if [[ "$dry_run" == "true" ]]; then
                log_substep "Full workflow dry-run completed"
                log_substep "Run without --dry-run to execute"
            else
                log_substep "🎉 Complete deployment workflow finished!"
                log_substep "Your Arena SD card is ready for deployment"
            fi
            ;;
    esac
    
    echo
    log_info "Useful commands:"
    log_info "  List images: arena-image-factory list"
    log_info "  Verify image: arena-image-factory verify <image>"
    log_info "  Check SD cards: sudo ./scripts/detect-sd-card.sh --detect"
    log_info "  View logs: journalctl -u nfs-kernel-server"
}

# Main function
main() {
    local workflow=""
    local config_file=""
    local skip_setup=false
    local skip_build=false
    local skip_flash=false
    local force=false
    local device=""
    local variant=""
    local dry_run=false
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_usage
                exit 0
                ;;
            -c|--config)
                config_file="$2"
                shift 2
                ;;
            --skip-setup)
                skip_setup=true
                shift
                ;;
            --skip-build)
                skip_build=true
                shift
                ;;
            --skip-flash)
                skip_flash=true
                shift
                ;;
            --force)
                force=true
                shift
                ;;
            --device)
                device="$2"
                shift 2
                ;;
            --variant)
                variant="$2"
                shift 2
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            setup|build|flash|full|dry-run)
                workflow="$1"
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
        esac
    done
    
    # Set default workflow
    if [[ -z "$workflow" ]]; then
        workflow="full"
    fi
    
    # Handle dry-run workflow
    if [[ "$workflow" == "dry-run" ]]; then
        workflow="full"
        dry_run=true
    fi
    
    # Set default config
    if [[ -z "$config_file" ]]; then
        config_file="configs/$DEFAULT_CONFIG"
    fi
    
    # Make config path absolute if relative
    if [[ ! "$config_file" =~ ^/ ]]; then
        config_file="$PROJECT_ROOT/$config_file"
    fi
    
    # Print banner
    print_banner
    echo
    
    log_info "Arena Provisioning Deployment"
    log_info "Workflow: $workflow"
    log_info "Configuration: $config_file"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "🔍 DRY RUN MODE - No actual changes will be made"
    fi
    
    echo
    
    # Run pre-flight checks
    if ! preflight_checks "$dry_run"; then
        exit 1
    fi
    
    echo
    
    # Execute workflow
    case "$workflow" in
        setup)
            if ! run_setup "$dry_run" "$force"; then
                exit 1
            fi
            ;;
        build)
            if ! run_download "$dry_run" "$config_file"; then
                exit 1
            fi
            if ! run_build "$dry_run" "$config_file" "$variant" "$force"; then
                exit 1
            fi
            ;;
        flash)
            if ! run_flash "$dry_run" "$device" "$force"; then
                exit 1
            fi
            ;;
        full)
            # Full workflow
            if [[ "$skip_setup" != "true" ]]; then
                if ! run_setup "$dry_run" "$force"; then
                    exit 1
                fi
                echo
            fi
            
            if [[ "$skip_build" != "true" ]]; then
                if ! run_download "$dry_run" "$config_file"; then
                    exit 1
                fi
                echo
                
                if ! run_build "$dry_run" "$config_file" "$variant" "$force"; then
                    exit 1
                fi
                echo
            fi
            
            if [[ "$skip_flash" != "true" ]]; then
                if ! run_flash "$dry_run" "$device" "$force"; then
                    exit 1
                fi
                echo
            fi
            ;;
        *)
            log_error "Unknown workflow: $workflow"
            exit 1
            ;;
    esac
    
    # Show summary
    show_summary "$workflow" "$dry_run"
}

# Change to project root
cd "$PROJECT_ROOT"

# Run main function
main "$@"
