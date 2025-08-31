#!/bin/bash
# Arena Provisioning - Base Image Download and Management Script
# Downloads and manages Raspberry Pi OS base images

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
BASE_IMAGE_DIR="/srv/arena-images/base-images"
TEMP_DIR="/tmp/arena-download"
OFFICIAL_IMAGES_URL="https://downloads.raspberrypi.org/raspios_lite_arm64/images"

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

# Show usage
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS] [IMAGE_DATE]

Download and manage Raspberry Pi OS base images for Arena provisioning.

OPTIONS:
    -h, --help          Show this help message
    -l, --list          List available images (local and remote)
    -d, --download      Download specific image by date (YYYY-MM-DD format)
    -c, --cleanup       Clean up old images (keep latest 3)
    -v, --verify        Verify downloaded images
    -f, --force         Force download even if image exists
    --non-interactive   Run without user prompts (auto-confirm)
    --dry-run           Show what would be done without executing

EXAMPLES:
    $0 --list                           # List all available images
    $0 --download 2024-07-04           # Download specific image
    $0 --verify                        # Verify all local images
    $0 --cleanup --dry-run             # Show what cleanup would do
    $0 --force --non-interactive       # Force download without prompts

If no options are provided, downloads the latest recommended image.
EOF
}

# Create necessary directories
setup_directories() {
    mkdir -p "$BASE_IMAGE_DIR" "$TEMP_DIR"
}

# Get latest image info from Raspberry Pi Foundation
get_latest_image_info() {
    log_info "Fetching latest image information..."
    
    # This is a simplified approach - in reality you'd parse the official site
    # For now, we'll use the known good image from the config
    echo "2024-07-04-raspios-bookworm-arm64-lite"
}

# Download image with progress
download_image() {
    local image_name="$1"
    local image_url="$2"
    local output_file="$3"
    
    log_info "Downloading $image_name..."
    log_info "URL: $image_url"
    log_info "Output: $output_file"
    
    # Download with progress bar
    if command -v pv &> /dev/null; then
        curl -L "$image_url" | pv -N "Downloading $image_name" > "$output_file"
    else
        curl -L --progress-bar "$image_url" -o "$output_file"
    fi
    
    log_success "Download completed: $output_file"
}

# Verify image checksum
verify_image() {
    local image_file="$1"
    local checksum_file="$2"
    
    if [[ ! -f "$checksum_file" ]]; then
        log_warning "No checksum file found for $(basename "$image_file")"
        return 1
    fi
    
    log_info "Verifying checksum for $(basename "$image_file")..."
    
    # Extract expected checksum
    local expected_checksum=$(grep "$(basename "$image_file")" "$checksum_file" | cut -d' ' -f1)
    
    if [[ -z "$expected_checksum" ]]; then
        log_error "Could not find checksum for $(basename "$image_file")"
        return 1
    fi
    
    # Calculate actual checksum
    local actual_checksum=$(sha256sum "$image_file" | cut -d' ' -f1)
    
    if [[ "$expected_checksum" == "$actual_checksum" ]]; then
        log_success "Checksum verification passed"
        return 0
    else
        log_error "Checksum verification failed!"
        log_error "Expected: $expected_checksum"
        log_error "Actual:   $actual_checksum"
        return 1
    fi
}

# List local images
list_local_images() {
    log_info "Local base images in $BASE_IMAGE_DIR:"
    
    if [[ ! -d "$BASE_IMAGE_DIR" ]] || [[ -z "$(ls -A "$BASE_IMAGE_DIR" 2>/dev/null)" ]]; then
        log_warning "No local images found"
        return 0
    fi
    
    local count=0
    for img in "$BASE_IMAGE_DIR"/*.img*; do
        if [[ -f "$img" ]]; then
            local size=$(du -h "$img" | cut -f1)
            local date=$(stat -c %y "$img" | cut -d' ' -f1)
            echo "  $(basename "$img") ($size, downloaded: $date)"
            ((count++))
        fi
    done
    
    log_info "Total local images: $count"
}

# Download specific image by date
download_by_date() {
    local image_date="$1"
    local dry_run="${2:-false}"
    local force="${3:-false}"
    local non_interactive="${4:-false}"
    
    # Validate date format
    if [[ ! "$image_date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        log_error "Invalid date format. Use YYYY-MM-DD"
        return 1
    fi
    
    local image_name="${image_date}-raspios-bookworm-arm64-lite"
    local zip_name="${image_name}.img.xz"
    local checksum_name="${zip_name}.sha256"
    
    # Construct URLs (these would need to be updated based on actual Pi Foundation structure)
    local base_url="https://downloads.raspberrypi.org/raspios_lite_arm64/images/raspios_lite_arm64-${image_date}"
    local image_url="${base_url}/${zip_name}"
    local checksum_url="${base_url}/${checksum_name}"
    
    local local_image_path="$BASE_IMAGE_DIR/$zip_name"
    local local_checksum_path="$BASE_IMAGE_DIR/$checksum_name"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would download:"
        log_info "  Image: $image_url -> $local_image_path"
        log_info "  Checksum: $checksum_url -> $local_checksum_path"
        return 0
    fi
    
    # Check if already exists
    if [[ -f "$local_image_path" ]]; then
        if [[ "$force" == "true" ]]; then
            log_info "Force download enabled, re-downloading existing image"
        elif [[ "$non_interactive" == "true" ]]; then
            log_info "Non-interactive mode: skipping existing image"
            return 0
        else
            log_warning "Image already exists: $local_image_path"
            read -p "Re-download? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                log_info "Skipping download"
                return 0
            fi
        fi
    fi
    
    setup_directories
    
    # Download checksum first
    log_info "Downloading checksum file..."
    if ! curl -f -L "$checksum_url" -o "$local_checksum_path"; then
        log_error "Failed to download checksum file"
        log_error "URL may not exist: $checksum_url"
        return 1
    fi
    
    # Download image
    if ! download_image "$image_name" "$image_url" "$local_image_path"; then
        log_error "Failed to download image"
        rm -f "$local_image_path" "$local_checksum_path"
        return 1
    fi
    
    # Verify checksum
    if verify_image "$local_image_path" "$local_checksum_path"; then
        log_success "Image downloaded and verified: $local_image_path"
    else
        log_error "Image verification failed, removing files"
        rm -f "$local_image_path" "$local_checksum_path"
        return 1
    fi
}

# Download latest recommended image
download_latest() {
    local dry_run="${1:-false}"
    local force="${2:-false}"
    local non_interactive="${3:-false}"
    
    log_info "Downloading latest recommended image..."
    
    # For now, use the known good image from the config
    download_by_date "2024-07-04" "$dry_run" "$force" "$non_interactive"
}

# Verify all local images
verify_all_images() {
    log_info "Verifying all local images..."
    
    local verified=0
    local failed=0
    
    for img in "$BASE_IMAGE_DIR"/*.img*; do
        if [[ -f "$img" ]] && [[ "$img" != *.sha256 ]]; then
            local checksum_file="${img}.sha256"
            if verify_image "$img" "$checksum_file"; then
                ((verified++))
            else
                ((failed++))
            fi
        fi
    done
    
    log_info "Verification complete: $verified passed, $failed failed"
    return $failed
}

# Clean up old images
cleanup_old_images() {
    local keep_count="${1:-3}"
    local dry_run="${2:-false}"
    
    log_info "Cleaning up old images (keeping latest $keep_count)..."
    
    # Get list of images sorted by date (newest first)
    local images=()
    while IFS= read -r -d '' img; do
        images+=("$img")
    done < <(find "$BASE_IMAGE_DIR" -name "*.img*" -not -name "*.sha256" -printf '%T@ %p\0' | sort -rz | cut -d' ' -f2- | tr '\n' '\0')
    
    if [[ ${#images[@]} -le $keep_count ]]; then
        log_info "Only ${#images[@]} images found, nothing to clean up"
        return 0
    fi
    
    local to_delete=("${images[@]:$keep_count}")
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would delete ${#to_delete[@]} old images:"
        for img in "${to_delete[@]}"; do
            echo "  $(basename "$img")"
        done
        return 0
    fi
    
    log_warning "Will delete ${#to_delete[@]} old images:"
    for img in "${to_delete[@]}"; do
        echo "  $(basename "$img")"
    done
    
    read -p "Continue? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Cleanup cancelled"
        return 0
    fi
    
    local deleted=0
    for img in "${to_delete[@]}"; do
        local checksum_file="${img}.sha256"
        
        if rm -f "$img" "$checksum_file"; then
            log_info "Deleted: $(basename "$img")"
            ((deleted++))
        else
            log_error "Failed to delete: $(basename "$img")"
        fi
    done
    
    log_success "Cleanup complete: $deleted images deleted"
}

# Main function
main() {
    local action=""
    local image_date=""
    local dry_run=false
    local force=false
    local non_interactive=false
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_usage
                exit 0
                ;;
            -l|--list)
                action="list"
                shift
                ;;
            -d|--download)
                action="download"
                if [[ -n "${2:-}" ]] && [[ ! "$2" =~ ^- ]]; then
                    image_date="$2"
                    shift
                fi
                shift
                ;;
            -c|--cleanup)
                action="cleanup"
                shift
                ;;
            -v|--verify)
                action="verify"
                shift
                ;;
            -f|--force)
                force=true
                shift
                ;;
            --non-interactive)
                non_interactive=true
                shift
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            *)
                if [[ -z "$action" ]] && [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
                    action="download"
                    image_date="$1"
                else
                    log_error "Unknown option: $1"
                    show_usage
                    exit 1
                fi
                shift
                ;;
        esac
    done
    
    # Default action if none specified
    if [[ -z "$action" ]]; then
        action="download_latest"
    fi
    
    # Execute action
    case "$action" in
        list)
            list_local_images
            ;;
        download)
            if [[ -n "$image_date" ]]; then
                download_by_date "$image_date" "$dry_run" "$force" "$non_interactive"
            else
                log_error "No image date specified for download"
                exit 1
            fi
            ;;
        download_latest)
            download_latest "$dry_run" "$force" "$non_interactive"
            ;;
        verify)
            verify_all_images
            ;;
        cleanup)
            cleanup_old_images 3 "$dry_run"
            ;;
        *)
            log_error "Unknown action: $action"
            exit 1
            ;;
    esac
}

# Run main function
main "$@"
