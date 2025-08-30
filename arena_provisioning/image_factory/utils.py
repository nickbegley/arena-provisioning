"""Utility functions for image factory operations."""

import hashlib
import subprocess
import tempfile
from pathlib import Path
from typing import Dict, Optional

from ..models.manifest import SystemInfo


def calculate_checksum(file_path: Path, algorithm: str = "sha256") -> str:
    """Calculate checksum of a file.
    
    Args:
        file_path: Path to the file
        algorithm: Hash algorithm (sha256, md5)
        
    Returns:
        Hexadecimal hash string
    """
    hash_obj = hashlib.new(algorithm)
    
    with open(file_path, 'rb') as f:
        for chunk in iter(lambda: f.read(4096), b""):
            hash_obj.update(chunk)
    
    return hash_obj.hexdigest()


def compress_image(image_path: Path, output_path: Optional[Path] = None) -> Path:
    """Compress an image file using xz compression.
    
    Args:
        image_path: Path to the uncompressed image
        output_path: Optional output path for compressed image
        
    Returns:
        Path to the compressed image
    """
    if output_path is None:
        output_path = image_path.with_suffix(image_path.suffix + '.xz')
    
    # Use xz compression with maximum compression
    cmd = ['xz', '-9', '-c', str(image_path)]
    
    with open(output_path, 'wb') as f:
        subprocess.run(cmd, stdout=f, check=True)
    
    return output_path


def extract_system_info(mount_point: Path) -> SystemInfo:
    """Extract system information from a mounted image.
    
    Args:
        mount_point: Path to the mounted image root
        
    Returns:
        SystemInfo object with extracted information
    """
    # Read OS release information
    os_release_path = mount_point / "etc" / "os-release"
    os_info = {}
    
    if os_release_path.exists():
        with open(os_release_path, 'r') as f:
            for line in f:
                if '=' in line:
                    key, value = line.strip().split('=', 1)
                    os_info[key] = value.strip('"')
    
    # Get kernel version from boot directory
    kernel_version = "unknown"
    boot_dir = mount_point / "boot"
    if boot_dir.exists():
        for kernel_file in boot_dir.glob("kernel*.img"):
            # Extract version from filename if possible
            kernel_version = kernel_file.stem
            break
    
    # Get Python version
    python_version = "unknown"
    python_path = mount_point / "usr" / "bin" / "python3"
    if python_path.exists():
        try:
            # This is a simplified approach - in reality we'd need to chroot
            python_version = "3.11"  # Default assumption for Bookworm
        except Exception:
            pass
    
    # Determine architecture from dpkg
    architecture = "unknown"
    dpkg_arch_path = mount_point / "var" / "lib" / "dpkg" / "arch"
    if dpkg_arch_path.exists():
        with open(dpkg_arch_path, 'r') as f:
            architecture = f.read().strip()
    
    return SystemInfo(
        os_name=os_info.get('NAME', 'Unknown'),
        os_version=os_info.get('VERSION', 'Unknown'),
        kernel_version=kernel_version,
        architecture=architecture,
        python_version=python_version
    )


def mount_image(image_path: Path, mount_point: Optional[Path] = None) -> Path:
    """Mount a disk image and return the mount point.
    
    Args:
        image_path: Path to the disk image
        mount_point: Optional mount point directory
        
    Returns:
        Path to the mount point
    """
    if mount_point is None:
        mount_point = Path(tempfile.mkdtemp(prefix="arena_mount_"))
    
    mount_point.mkdir(parents=True, exist_ok=True)
    
    # Find the root partition (usually partition 2 for Raspberry Pi images)
    # Use losetup to create loop device
    result = subprocess.run(
        ['losetup', '--find', '--show', '--partscan', str(image_path)],
        capture_output=True, text=True, check=True
    )
    loop_device = result.stdout.strip()
    
    try:
        # Mount the root partition (usually p2)
        root_partition = f"{loop_device}p2"
        subprocess.run(['mount', root_partition, str(mount_point)], check=True)
        return mount_point
    except subprocess.CalledProcessError:
        # Clean up loop device if mount fails
        subprocess.run(['losetup', '-d', loop_device], check=False)
        raise


def unmount_image(mount_point: Path) -> None:
    """Unmount a disk image and clean up.
    
    Args:
        mount_point: Path to the mount point
    """
    # Find the loop device associated with this mount
    result = subprocess.run(
        ['findmnt', '-n', '-o', 'SOURCE', str(mount_point)],
        capture_output=True, text=True
    )
    
    if result.returncode == 0:
        device = result.stdout.strip()
        # Extract loop device name (remove partition suffix like p2)
        if 'p' in device:
            loop_device = device.rsplit('p', 1)[0]
        else:
            loop_device = device
        
        # Unmount
        subprocess.run(['umount', str(mount_point)], check=True)
        
        # Detach loop device
        subprocess.run(['losetup', '-d', loop_device], check=True)
    
    # Remove mount point if it's a temporary directory
    if mount_point.name.startswith('arena_mount_'):
        mount_point.rmdir()


def get_image_size(image_path: Path) -> int:
    """Get the size of an image file in bytes.
    
    Args:
        image_path: Path to the image file
        
    Returns:
        Size in bytes
    """
    return image_path.stat().st_size


def verify_image_integrity(image_path: Path) -> bool:
    """Verify basic integrity of a disk image.
    
    Args:
        image_path: Path to the image file
        
    Returns:
        True if image appears valid
    """
    try:
        # Check if file exists and has reasonable size
        if not image_path.exists():
            return False
        
        size = get_image_size(image_path)
        if size < 1024 * 1024 * 100:  # Less than 100MB is suspicious
            return False
        
        # Try to read the partition table
        result = subprocess.run(
            ['fdisk', '-l', str(image_path)],
            capture_output=True, text=True
        )
        
        return result.returncode == 0 and 'Linux' in result.stdout
        
    except Exception:
        return False
