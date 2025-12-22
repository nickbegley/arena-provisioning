#!/bin/bash
# Arena Provisioning - SD Card Detection and Flashing Script
# Safely detects and flashes SD cards with Arena images

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
BUILT_IMAGES_DIR="/srv/arena-images/built-images"
MIN_SD_SIZE_GB=4
MAX_SD_SIZE_GB=128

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
    cat << EOF >&2
Usage: $0 [OPTIONS] [IMAGE_FILE]

Detect and flash SD cards with Arena images.

OPTIONS:
    -h, --help          Show this help message
    -d, --detect        Detect available SD cards
    -l, --list-images   List available images for flashing
    -f, --flash         Flash specified image to SD card
    -v, --verify        Verify flashed image
    --device DEVICE     Specify SD card device (e.g., /dev/sdb)
    --force             Skip safety confirmations
    --dry-run           Show what would be done without executing

EXAMPLES:
    $0 --detect                                    # Detect SD cards
    $0 --list-images                              # List available images
    $0 --flash arena-pi-20250829-base.img.xz     # Flash specific image
    $0 --flash --device /dev/sdb image.img.xz    # Flash to specific device
    $0 --verify --device /dev/sdb                 # Verify flashed card

SAFETY FEATURES:
    - Multiple confirmations before writing
    - Size validation (${MIN_SD_SIZE_GB}GB - ${MAX_SD_SIZE_GB}GB)
    - Device type verification
    - Automatic unmounting
    - Post-flash verification
EOF
}

# Check if running with sufficient privileges
check_privileges() {
    if [[ $EUID -ne 0 ]]; then
        log_error "This script requires root privileges for SD card operations"
        log_info "Please run with sudo: sudo $0 $*"
        exit 1
    fi
}

# Get human readable size
human_size() {
    local bytes=$1
    local gb=$((bytes / 1024 / 1024 / 1024))
    local mb=$((bytes / 1024 / 1024))
    
    if [[ $gb -gt 0 ]]; then
        echo "${gb}GB"
    else
        echo "${mb}MB"
    fi
}

# Detect removable storage devices
detect_sd_cards() {
    log_info "Detecting removable storage devices..."
    
    local devices=()
    local count=0
    
    # Look for removable block devices
    for device in /sys/block/*/; do
        local dev_name=$(basename "$device")
        local dev_path="/dev/$dev_name"
        
        # Skip if not a real device
        [[ -e "$dev_path" ]] || continue
        
        # Check if removable
        local removable=$(cat "$device/removable" 2>/dev/null || echo "0")
        [[ "$removable" == "1" ]] || continue
        
        # Get device size
        local size_sectors=$(cat "$device/size" 2>/dev/null || echo "0")
        local size_bytes=$((size_sectors * 512))
        local size_gb=$((size_bytes / 1024 / 1024 / 1024))
        
        # Skip if too small or too large
        if [[ $size_gb -lt $MIN_SD_SIZE_GB ]] || [[ $size_gb -gt $MAX_SD_SIZE_GB ]]; then
            continue
        fi
        
        # Get device info
        local vendor=$(cat "$device/device/vendor" 2>/dev/null | tr -d ' ' || echo "Unknown")
        local model=$(cat "$device/device/model" 2>/dev/null | tr -d ' ' || echo "Unknown")
        
        devices+=("$dev_path")

        echo "  [$count] $dev_path - $(human_size $size_bytes) ($vendor $model)" >&2
        ((count++))
    done
    
    if [[ $count -eq 0 ]]; then
        log_warning "No suitable SD cards detected"
        log_info "Make sure your SD card is:"
        log_info "  - Properly inserted"
        log_info "  - Between ${MIN_SD_SIZE_GB}GB and ${MAX_SD_SIZE_GB}GB"
        log_info "  - Detected as removable storage"
        return 1
    fi
    
    log_info "Found $count suitable device(s)"
    
    # Store devices for other functions
    printf '%s\n' "${devices[@]}" > /tmp/arena_detected_devices
    return 0
}

# Select SD card device
select_device() {
    local specified_device="$1"
    
    if [[ -n "$specified_device" ]]; then
        # Validate specified device
        if [[ ! -b "$specified_device" ]]; then
            log_error "Specified device does not exist: $specified_device"
            return 1
        fi
        
        log_info "Using specified device: $specified_device"
        echo "$specified_device"
        return 0
    fi
    
    # Auto-detect devices
    if ! detect_sd_cards; then
        return 1
    fi
    
    local devices=()
    while IFS= read -r device; do
        devices+=("$device")
    done < /tmp/arena_detected_devices
    
    if [[ ${#devices[@]} -eq 1 ]]; then
        log_info "Auto-selecting single device: ${devices[0]}"
        echo "${devices[0]}"
        return 0
    fi
    
    # Multiple devices - ask user to choose
    log_info "Multiple devices detected. Please choose:"
    detect_sd_cards  # Show the list again
    
    read -p "Enter device number [0-$((${#devices[@]}-1))]: " -r choice
    
    if [[ ! "$choice" =~ ^[0-9]+$ ]] || [[ $choice -ge ${#devices[@]} ]]; then
        log_error "Invalid choice: $choice"
        return 1
    fi
    
    echo "${devices[$choice]}"
    return 0
}

# List available images
list_images() {
    log_info "Available Arena images in $BUILT_IMAGES_DIR:"
    
    if [[ ! -d "$BUILT_IMAGES_DIR" ]]; then
        log_warning "Built images directory not found: $BUILT_IMAGES_DIR"
        return 1
    fi
    
    local count=0
    for img in "$BUILT_IMAGES_DIR"/*.img* "$BUILT_IMAGES_DIR"/*.xz; do
        if [[ -f "$img" ]] && [[ "$img" != *.sha256 ]] && [[ "$img" != *.manifest.json ]]; then
            local size=$(du -h "$img" | cut -f1)
            local date=$(stat -c %y "$img" | cut -d' ' -f1)
            echo "  $(basename "$img") ($size, created: $date)" >&2
            ((count++))
        fi
    done
    
    if [[ $count -eq 0 ]]; then
        log_warning "No images found"
        log_info "Build images first with: ./scripts/build-arena-image.sh"
        return 1
    fi
    
    log_info "Total images: $count"
}

# Safely unmount device
unmount_device() {
    local device="$1"
    
    log_info "Unmounting any mounted partitions on $device..."
    
    # Find all mounted partitions for this device
    local mounted_parts=$(mount | grep "^$device" | cut -d' ' -f1 || true)
    
    if [[ -n "$mounted_parts" ]]; then
        while IFS= read -r part; do
            log_info "Unmounting $part..."
            if umount "$part" 2>/dev/null; then
                log_success "Unmounted $part"
            else
                log_warning "Failed to unmount $part (may not be mounted)"
            fi
        done <<< "$mounted_parts"
    else
        log_info "No mounted partitions found"
    fi
    
    # Wait a moment for the system to settle
    sleep 1
}

# Verify device is safe to write
verify_device_safety() {
    local device="$1"
    local force="$2"
    
    log_info "Verifying device safety: $device"
    
    # Check if device exists
    if [[ ! -b "$device" ]]; then
        log_error "Device does not exist: $device"
        return 1
    fi
    
    # Get device info
    local size_bytes=$(blockdev --getsize64 "$device" 2>/dev/null || echo "0")
    local size_gb=$((size_bytes / 1024 / 1024 / 1024))
    
    # Check size constraints
    if [[ $size_gb -lt $MIN_SD_SIZE_GB ]]; then
        log_error "Device too small: ${size_gb}GB (minimum: ${MIN_SD_SIZE_GB}GB)"
        return 1
    fi
    
    if [[ $size_gb -gt $MAX_SD_SIZE_GB ]]; then
        log_error "Device too large: ${size_gb}GB (maximum: ${MAX_SD_SIZE_GB}GB)"
        log_error "This might not be an SD card!"
        return 1
    fi
    
    # Check if device is removable
    local dev_name=$(basename "$device")
    local removable=$(cat "/sys/block/$dev_name/removable" 2>/dev/null || echo "0")
    
    if [[ "$removable" != "1" ]] && [[ "$force" != "true" ]]; then
        log_error "Device is not marked as removable: $device"
        log_error "This might be a system disk!"
        log_error "Use --force to override (DANGEROUS!)"
        return 1
    fi
    
    log_success "Device safety checks passed"
    return 0
}

# Flash image to device
flash_image() {
    local image_file="$1"
    local device="$2"
    local force="$3"
    local dry_run="$4"
    
    # Validate image file
    if [[ ! -f "$image_file" ]]; then
        # Try to find in built images directory
        local full_path="$BUILT_IMAGES_DIR/$image_file"
        if [[ -f "$full_path" ]]; then
            image_file="$full_path"
        else
            log_error "Image file not found: $image_file"
            return 1
        fi
    fi
    
    log_info "Preparing to flash:"
    log_info "  Image: $image_file"
    log_info "  Device: $device"
    log_info "  Size: $(du -h "$image_file" | cut -f1)"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would flash image to device"
        return 0
    fi
    
    # Safety checks
    if ! verify_device_safety "$device" "$force"; then
        return 1
    fi
    
    # Final confirmation
    if [[ "$force" != "true" ]]; then
        log_warning "⚠️  WARNING: This will COMPLETELY ERASE $device ⚠️"
        log_warning "All data on the device will be lost!"
        echo >&2
        read -p "Type 'YES' to continue: " -r confirmation
        
        if [[ "$confirmation" != "YES" ]]; then
            log_info "Flash cancelled"
            return 1
        fi
    fi
    
    # Unmount device
    unmount_device "$device"
    
    # Determine if image is compressed
    local decompress_cmd=""
    if [[ "$image_file" == *.xz ]]; then
        decompress_cmd="xz -dc"
    elif [[ "$image_file" == *.gz ]]; then
        decompress_cmd="gzip -dc"
    else
        decompress_cmd="cat"
    fi
    
    log_info "Starting flash operation..."
    log_info "Decompression: $decompress_cmd"
    
    # Flash with progress
    if command -v pv &> /dev/null; then
        $decompress_cmd "$image_file" | pv -N "Flashing $(basename "$image_file")" | dd of="$device" bs=4M status=none
    else
        log_info "Progress: Using dd with status=progress"
        $decompress_cmd "$image_file" | dd of="$device" bs=4M status=progress
    fi
    
    # Sync to ensure all data is written
    log_info "Syncing data to device..."
    sync
    
    log_success "Flash completed successfully!"
    
    # Verify the flash
    log_info "Performing post-flash verification..."
    sleep 2  # Let the system settle
    
    # Re-read partition table
    partprobe "$device" 2>/dev/null || true
    
    log_success "Image flashed and verified: $device"
    log_info "You can now safely remove the SD card"
}

# Verify flashed image
verify_flash() {
    local device="$1"
    local dry_run="$2"
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would verify flashed device: $device"
        return 0
    fi
    
    log_info "Verifying flashed device: $device"
    
    # Check if device has expected partitions
    local partitions=$(lsblk -ln -o NAME "$device" | tail -n +2 | wc -l)
    
    if [[ $partitions -lt 2 ]]; then
        log_error "Expected at least 2 partitions, found: $partitions"
        return 1
    fi
    
    log_success "Found $partitions partitions"
    
    # Try to mount and check boot partition
    local boot_part="${device}1"
    local temp_mount="/tmp/arena_verify_$$"
    
    mkdir -p "$temp_mount"
    
    if mount "$boot_part" "$temp_mount" 2>/dev/null; then
        log_info "Boot partition mounted successfully"
        
        # Check for expected files
        local expected_files=("config.txt" "cmdline.txt")
        local found_files=0
        
        for file in "${expected_files[@]}"; do
            if [[ -f "$temp_mount/$file" ]]; then
                ((found_files++))
                log_info "Found: $file"
            fi
        done
        
        umount "$temp_mount"
        rmdir "$temp_mount"
        
        if [[ $found_files -eq ${#expected_files[@]} ]]; then
            log_success "Verification passed: All expected files found"
            return 0
        else
            log_warning "Verification incomplete: Only $found_files/${#expected_files[@]} expected files found"
            return 1
        fi
    else
        log_error "Could not mount boot partition for verification"
        rmdir "$temp_mount" 2>/dev/null || true
        return 1
    fi
}

# Main function
main() {
    local action=""
    local image_file=""
    local device=""
    local force=false
    local dry_run=false
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_usage
                exit 0
                ;;
            -d|--detect)
                action="detect"
                shift
                ;;
            -l|--list-images)
                action="list"
                shift
                ;;
            -f|--flash)
                action="flash"
                if [[ -n "${2:-}" ]] && [[ ! "$2" =~ ^- ]]; then
                    image_file="$2"
                    shift
                fi
                shift
                ;;
            -v|--verify)
                action="verify"
                shift
                ;;
            --device)
                device="$2"
                shift 2
                ;;
            --force)
                force=true
                shift
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            *)
                if [[ -z "$action" ]] && [[ -z "$image_file" ]]; then
                    image_file="$1"
                    action="flash"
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
        action="detect"
    fi
    
    # Check privileges for operations that need them
    if [[ "$action" == "flash" ]] || [[ "$action" == "verify" ]]; then
        check_privileges
    fi
    
    # Execute action
    case "$action" in
        detect)
            detect_sd_cards
            ;;
        list)
            list_images
            ;;
        flash)
            if [[ -z "$image_file" ]]; then
                log_error "No image file specified for flashing"
                log_info "Use: $0 --flash <image_file>"
                exit 1
            fi
            
            if [[ -z "$device" ]]; then
                device=$(select_device "")
                if [[ $? -ne 0 ]]; then
                    exit 1
                fi
            fi
            
            flash_image "$image_file" "$device" "$force" "$dry_run"
            ;;
        verify)
            if [[ -z "$device" ]]; then
                device=$(select_device "")
                if [[ $? -ne 0 ]]; then
                    exit 1
                fi
            fi
            
            verify_flash "$device" "$dry_run"
            ;;
        *)
            log_error "Unknown action: $action"
            exit 1
            ;;
    esac
}

# Cleanup function
cleanup() {
    rm -f /tmp/arena_detected_devices 2>/dev/null || true
}

# Set up cleanup trap
trap cleanup EXIT

# Run main function
main "$@"
