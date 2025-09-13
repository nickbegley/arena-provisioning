#!/bin/bash
# Arena Provisioning - Enhanced Image Building Script
# Builds Arena images with network integration and automation

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
BASE_IMAGE_DIR="/srv/arena-images/base-images"
BUILT_IMAGES_DIR="/srv/arena-images/built-images"
CONFIGS_DIR="configs"
WORK_DIR="/tmp/arena-build"
DEFAULT_CONFIG="pi4-base.yaml"

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1" >&2
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1" >&2
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1" >&2
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

# Show usage
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS] [CONFIG_FILE]

Build Arena system images with enhanced automation and network integration.

OPTIONS:
    -h, --help              Show this help message
    -c, --config CONFIG     Configuration file to use (default: $DEFAULT_CONFIG)
    -o, --output DIR        Output directory (default: $BUILT_IMAGES_DIR)
    -w, --work-dir DIR      Working directory (default: $WORK_DIR)
    -v, --variant VARIANT   Image variant (base, dev, prod)
    --base-image IMAGE      Override base image file
    --no-cleanup            Keep build artifacts
    --no-compress           Skip image compression
    --no-network-sync       Skip syncing to network share
    --dry-run               Show what would be done without executing
    --force                 Force rebuild even if image exists

EXAMPLES:
    $0                                      # Build with default config
    $0 --config configs/pi4-dev.yaml      # Build development variant
    $0 --variant prod --no-cleanup         # Build production, keep artifacts
    $0 --dry-run                           # Show build plan without executing

WORKFLOW:
    1. Validate configuration and dependencies
    2. Download/verify base image if needed
    3. Build custom image using arena-image-factory
    4. Compress and generate checksums
    5. Create manifest with metadata
    6. Sync to network share
    7. Cleanup temporary files
EOF
}

# Check if conda environment is activated
check_environment() {
    if [[ -z "${CONDA_DEFAULT_ENV:-}" ]] || [[ "$CONDA_DEFAULT_ENV" != "arena-provisioning" ]]; then
        log_error "Arena provisioning conda environment not activated"
        log_info "Please run: conda activate arena-provisioning"
        exit 1
    fi
    
    # Check if arena tools are available
    if ! command -v arena-image-factory &> /dev/null; then
        log_error "arena-image-factory not found in PATH"
        log_info "Make sure the arena-provisioning package is installed"
        exit 1
    fi
    
    log_success "Environment check passed"
}

# Validate configuration file
validate_config() {
    local config_file="$1"
    
    if [[ ! -f "$config_file" ]]; then
        log_error "Configuration file not found: $config_file"
        return 1
    fi
    
    # Check if it's valid YAML (basic check)
    if ! python3 -c "import yaml; yaml.safe_load(open('$config_file'))" 2>/dev/null; then
        log_error "Invalid YAML configuration: $config_file"
        return 1
    fi
    
    log_success "Configuration validated: $config_file"
    return 0
}

# Get base image from config
get_base_image_from_config() {
    local config_file="$1"
    
    python3 -c "
import yaml
with open('$config_file') as f:
    config = yaml.safe_load(f)
print(config.get('base_image', ''))
"
}

# Ensure base image is available
ensure_base_image() {
    local base_image_name="$1"
    local dry_run="$2"
    
    log_info "Checking base image availability: $base_image_name"
    
    # Strip .img extension if present to get the base name
    local base_name="${base_image_name%.img}"
    
    # Look for the image in base images directory
    local base_image_path=""
    for ext in ".img" ".img.xz" ".img.gz"; do
        local candidate="$BASE_IMAGE_DIR/$base_name$ext"
        if [[ -f "$candidate" ]]; then
            base_image_path="$candidate"
            break
        fi
    done
    
    if [[ -n "$base_image_path" ]]; then
        log_success "Base image found: $base_image_path"
        echo "$base_image_path"
        return 0
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would download base image: $base_image_name"
        echo "$BASE_IMAGE_DIR/$base_image_name.img.xz"
        return 0
    fi
    
    # Try to download the base image
    log_warning "Base image not found locally, attempting download..."
    
    # Extract date from image name (assuming format: YYYY-MM-DD-raspios-...)
    local image_date=""
    if [[ "$base_image_name" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2}) ]]; then
        image_date="${BASH_REMATCH[1]}"
    else
        log_error "Cannot extract date from base image name: $base_image_name"
        log_info "Please download the base image manually or use the download script"
        return 1
    fi
    
    # Use our download script
    if [[ -x "./scripts/download-base-images.sh" ]]; then
        log_info "Downloading base image using download script..."
        if ./scripts/download-base-images.sh --download "$image_date" --non-interactive; then
            # Try to find the downloaded image again
            for ext in ".img" ".img.xz" ".img.gz"; do
                local candidate="$BASE_IMAGE_DIR/$base_image_name$ext"
                if [[ -f "$candidate" ]]; then
                    base_image_path="$candidate"
                    break
                fi
            done
            
            if [[ -n "$base_image_path" ]]; then
                log_success "Base image downloaded: $base_image_path"
                echo "$base_image_path"
                return 0
            fi
        fi
    fi
    
    log_error "Failed to obtain base image: $base_image_name"
    log_info "Please download manually or check the download script"
    return 1
}

# Decompress base image if needed
decompress_base_image() {
    local base_image_path="$1"
    local dry_run="$2"
    
    # If already uncompressed, return as-is
    if [[ "$base_image_path" == *.img ]]; then
        echo "$base_image_path"
        return 0
    fi
    
    # Check if we need to decompress
    if [[ "$base_image_path" == *.img.xz ]] || [[ "$base_image_path" == *.img.gz ]]; then
        local decompressed_path="${base_image_path%.*}"  # Remove .xz or .gz extension
        
        if [[ "$dry_run" == "true" ]]; then
            log_info "[DRY RUN] Would decompress: $(basename "$base_image_path") -> $(basename "$decompressed_path")"
            echo "$decompressed_path"
            return 0
        fi
        
        # Check if already decompressed
        if [[ -f "$decompressed_path" ]]; then
            log_info "Decompressed image already exists: $(basename "$decompressed_path")"
            echo "$decompressed_path"
            return 0
        fi
        
        log_info "Decompressing base image: $(basename "$base_image_path")"
        
        if [[ "$base_image_path" == *.xz ]]; then
            if command -v pv &> /dev/null; then
                pv "$base_image_path" | xz -d > "$decompressed_path"
            else
                xz -d -c "$base_image_path" > "$decompressed_path"
            fi
        elif [[ "$base_image_path" == *.gz ]]; then
            if command -v pv &> /dev/null; then
                pv "$base_image_path" | gzip -d > "$decompressed_path"
            else
                gzip -d -c "$base_image_path" > "$decompressed_path"
            fi
        fi
        
        log_success "Base image decompressed: $(basename "$decompressed_path")"
        echo "$decompressed_path"
        return 0
    fi
    
    # Unknown compression or uncompressed
    echo "$base_image_path"
}

# Update config file with correct base image path
update_config_base_image() {
    local config_file="$1"
    local base_image_path="$2"
    local dry_run="$3"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would update config with base image path: $base_image_path"
        echo "$config_file"
        return 0
    fi
    
    # Create a temporary config file with updated base image path
    local temp_config="/tmp/arena_build_config_$$.yaml"
    
    # Use Python to update the YAML config
    python3 -c "
import yaml
import sys

with open('$config_file', 'r') as f:
    config = yaml.safe_load(f)

config['base_image'] = '$base_image_path'

with open('$temp_config', 'w') as f:
    yaml.dump(config, f, default_flow_style=False)
"
    
    echo "$temp_config"
}

# Create build directories
setup_build_environment() {
    local work_dir="$1"
    local output_dir="$2"
    local dry_run="$3"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would create build directories:"
        log_info "  Work dir: $work_dir"
        log_info "  Output dir: $output_dir"
        return 0
    fi
    
    log_info "Setting up build environment..."
    
    # Create directories
    mkdir -p "$work_dir" "$output_dir"
    
    # Set permissions
    chmod 755 "$work_dir" "$output_dir"
    
    log_success "Build environment ready"
}

# Build image using arena-image-factory
build_image() {
    local config_file="$1"
    local output_dir="$2"
    local work_dir="$3"
    local no_cleanup="$4"
    local dry_run="$5"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would build image with:"
        log_info "  Config: $config_file"
        log_info "  Output: $output_dir"
        log_info "  Work dir: $work_dir"
        log_info "  Cleanup: $([[ "$no_cleanup" == "true" ]] && echo "disabled" || echo "enabled")"
        return 0
    fi
    
    log_info "Building image with arena-image-factory..."
    
    # Get the full path to arena-image-factory
    local arena_factory_path
    if ! arena_factory_path=$(command -v arena-image-factory); then
        log_error "arena-image-factory not found in PATH"
        return 1
    fi
    
    # Prepare arena-image-factory command
    local cmd_args=(
        "sudo" "$arena_factory_path" "build"
        "--config" "$config_file"
        "--output" "$output_dir"
        "--work-dir" "$work_dir"
    )
    
    if [[ "$no_cleanup" == "true" ]]; then
        cmd_args+=("--no-cleanup")
    fi
    
    log_info "Running: ${cmd_args[*]}"
    log_warning "Image building requires sudo privileges for loop device mounting"
    
    # Execute the build
    if "${cmd_args[@]}"; then
        log_success "Image build completed successfully"
        return 0
    else
        log_error "Image build failed"
        return 1
    fi
}

# Compress image if needed
compress_image() {
    local image_file="$1"
    local no_compress="$2"
    local dry_run="$3"
    
    if [[ "$no_compress" == "true" ]]; then
        log_info "Skipping compression (--no-compress specified)"
        echo "$image_file"
        return 0
    fi
    
    # Check if already compressed
    if [[ "$image_file" == *.xz ]] || [[ "$image_file" == *.gz ]]; then
        log_info "Image already compressed: $(basename "$image_file")"
        echo "$image_file"
        return 0
    fi
    
    local compressed_file="${image_file}.xz"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would compress: $(basename "$image_file") -> $(basename "$compressed_file")"
        echo "$compressed_file"
        return 0
    fi
    
    log_info "Compressing image: $(basename "$image_file")"
    
    # Compress with progress if pv is available
    if command -v pv &> /dev/null; then
        pv "$image_file" | xz -9 > "$compressed_file"
    else
        xz -9 -k "$image_file"
    fi
    
    # Remove original uncompressed file
    rm -f "$image_file"
    
    log_success "Image compressed: $(basename "$compressed_file")"
    echo "$compressed_file"
}

# Generate checksums
generate_checksums() {
    local image_file="$1"
    local dry_run="$2"
    
    local checksum_file="${image_file}.sha256"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would generate checksum: $(basename "$checksum_file")"
        return 0
    fi
    
    log_info "Generating SHA256 checksum..."
    
    # Generate checksum
    (cd "$(dirname "$image_file")" && sha256sum "$(basename "$image_file")" > "$(basename "$checksum_file")")
    
    log_success "Checksum generated: $(basename "$checksum_file")"
}

# Sync to network share
sync_to_network() {
    local built_dir="$1"
    local no_network_sync="$2"
    local dry_run="$3"
    
    if [[ "$no_network_sync" == "true" ]]; then
        log_info "Skipping network sync (--no-network-sync specified)"
        return 0
    fi
    
    # Check if we're already building in the network location
    if [[ "$built_dir" == "$BUILT_IMAGES_DIR"* ]]; then
        log_info "Already building in network location, no sync needed"
        return 0
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would sync to network share: $BUILT_IMAGES_DIR"
        return 0
    fi
    
    log_info "Syncing to network share: $BUILT_IMAGES_DIR"
    
    # Ensure network directory exists
    mkdir -p "$BUILT_IMAGES_DIR"
    
    # Sync files
    rsync -av --progress "$built_dir"/ "$BUILT_IMAGES_DIR"/
    
    log_success "Network sync completed"
}

# Get image info for summary
get_image_info() {
    local image_file="$1"
    
    if [[ ! -f "$image_file" ]]; then
        echo "File not found"
        return 1
    fi
    
    local size=$(du -h "$image_file" | cut -f1)
    local checksum_file="${image_file}.sha256"
    local checksum="N/A"
    
    if [[ -f "$checksum_file" ]]; then
        checksum=$(cut -d' ' -f1 "$checksum_file")
    fi
    
    echo "Size: $size, SHA256: ${checksum:0:16}..."
}

# Main function
main() {
    local config_file=""
    local output_dir="$BUILT_IMAGES_DIR"
    local work_dir="$WORK_DIR"
    local variant=""
    local base_image_override=""
    local no_cleanup=false
    local no_compress=false
    local no_network_sync=false
    local dry_run=false
    local force=false
    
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
            -o|--output)
                output_dir="$2"
                shift 2
                ;;
            -w|--work-dir)
                work_dir="$2"
                shift 2
                ;;
            -v|--variant)
                variant="$2"
                shift 2
                ;;
            --base-image)
                base_image_override="$2"
                shift 2
                ;;
            --no-cleanup)
                no_cleanup=true
                shift
                ;;
            --no-compress)
                no_compress=true
                shift
                ;;
            --no-network-sync)
                no_network_sync=true
                shift
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            --force)
                force=true
                shift
                ;;
            *)
                if [[ -z "$config_file" ]]; then
                    config_file="$1"
                else
                    log_error "Unknown option: $1"
                    show_usage
                    exit 1
                fi
                shift
                ;;
        esac
    done
    
    # Set default config if none specified
    if [[ -z "$config_file" ]]; then
        config_file="$CONFIGS_DIR/$DEFAULT_CONFIG"
    fi
    
    # Make config path absolute if relative
    if [[ ! "$config_file" =~ ^/ ]]; then
        config_file="$(pwd)/$config_file"
    fi
    
    log_info "Starting Arena image build..."
    log_info "Configuration: $config_file"
    log_info "Output directory: $output_dir"
    log_info "Work directory: $work_dir"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "🔍 DRY RUN MODE - No actual changes will be made"
    fi
    
    # Environment checks
    check_environment
    
    # Validate configuration
    if ! validate_config "$config_file"; then
        exit 1
    fi
    
    # Get base image from config or override
    local base_image_name
    if [[ -n "$base_image_override" ]]; then
        base_image_name="$base_image_override"
    else
        base_image_name=$(get_base_image_from_config "$config_file")
    fi
    
    if [[ -z "$base_image_name" ]]; then
        log_error "No base image specified in config or command line"
        exit 1
    fi
    
    # Ensure base image is available
    local base_image_path
    if ! base_image_path=$(ensure_base_image "$base_image_name" "$dry_run"); then
        exit 1
    fi
    
    # Decompress base image if needed
    local decompressed_base_image_path
    if ! decompressed_base_image_path=$(decompress_base_image "$base_image_path" "$dry_run"); then
        exit 1
    fi
    
    # Setup build environment
    setup_build_environment "$work_dir" "$output_dir" "$dry_run"
    
    # Update config with correct base image path (use decompressed path)
    local updated_config_file
    if ! updated_config_file=$(update_config_base_image "$config_file" "$decompressed_base_image_path" "$dry_run"); then
        exit 1
    fi
    
    # Use updated config if not in dry run mode
    local final_config_file="$config_file"
    if [[ "$dry_run" != "true" ]]; then
        final_config_file="$updated_config_file"
    fi
    
    # Build the image
    if ! build_image "$final_config_file" "$output_dir" "$work_dir" "$no_cleanup" "$dry_run"; then
        # Clean up temporary config file
        [[ -f "$updated_config_file" ]] && rm -f "$updated_config_file"
        exit 1
    fi
    
    # Clean up temporary config file
    [[ -f "$updated_config_file" ]] && rm -f "$updated_config_file"
    
    if [[ "$dry_run" == "true" ]]; then
        log_success "Dry run completed successfully!"
        log_info "To perform actual build, run without --dry-run"
        exit 0
    fi
    
    # Find the built image (arena-image-factory creates compressed images)
    local built_image=""
    
    # Look for compressed images first (.img.xz)
    for img in "$output_dir"/*.img.xz; do
        if [[ -f "$img" ]]; then
            built_image="$img"
            break
        fi
    done
    
    # If no compressed image found, look for uncompressed (.img)
    if [[ -z "$built_image" ]]; then
        for img in "$output_dir"/*.img; do
            if [[ -f "$img" ]]; then
                built_image="$img"
                break
            fi
        done
    fi
    
    if [[ -z "$built_image" ]]; then
        log_error "Built image not found in output directory"
        log_info "Expected to find .img.xz or .img files in: $output_dir"
        log_info "Contents of output directory:"
        ls -la "$output_dir" || true
        exit 1
    fi
    
    # Compress image
    built_image=$(compress_image "$built_image" "$no_compress" "$dry_run")
    
    # Generate checksums
    generate_checksums "$built_image" "$dry_run"
    
    # Sync to network share
    sync_to_network "$output_dir" "$no_network_sync" "$dry_run"
    
    # Show summary
    log_success "🎉 Arena image build completed successfully!"
    log_info "Built image: $(basename "$built_image")"
    log_info "$(get_image_info "$built_image")"
    log_info "Location: $built_image"
    
    if [[ "$no_network_sync" != "true" ]] && [[ "$output_dir" != "$BUILT_IMAGES_DIR"* ]]; then
        log_info "Network copy: $BUILT_IMAGES_DIR/$(basename "$built_image")"
    fi
    
    log_info ""
    log_info "Next steps:"
    log_info "1. Flash to SD card: sudo ./scripts/detect-sd-card.sh --flash $(basename "$built_image")"
    log_info "2. Verify image: arena-image-factory verify $(basename "$built_image")"
    log_info "3. List all images: arena-image-factory list"
}

# Run main function
main "$@"
