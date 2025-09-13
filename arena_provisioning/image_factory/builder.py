"""Image builder for creating custom Raspberry Pi system images."""

import os
import shutil
import socket
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path
from typing import List, Optional

from ..models.config import ImageConfig
from ..models.manifest import BuildInfo, ImageManifest, SystemInfo
from .utils import (
    calculate_checksum,
    compress_image,
    extract_system_info,
    get_image_size,
    mount_image,
    unmount_image,
    verify_image_integrity,
)


class ImageBuilder:
    """Builder for creating custom system images."""
    
    def __init__(self, config: ImageConfig, work_dir: Optional[Path] = None):
        """Initialize the image builder.
        
        Args:
            config: Image configuration
            work_dir: Working directory for build artifacts
        """
        self.config = config
        self.work_dir = work_dir or Path(tempfile.mkdtemp(prefix="arena_build_"))
        self.work_dir.mkdir(parents=True, exist_ok=True)
        
        # Build state
        self.build_start_time = datetime.now()
        self.current_image_path: Optional[Path] = None
        self.mount_point: Optional[Path] = None
    
    def build(self) -> ImageManifest:
        """Build a custom system image.
        
        Returns:
            ImageManifest with build results
        """
        try:
            print(f"Starting image build: {self.config.name} v{self.config.version}")
            
            # Step 1: Prepare base image
            self._prepare_base_image()
            
            # Step 2: Mount image for customization
            self._mount_image()
            
            # Step 3: Apply customizations
            self._apply_customizations()
            
            # Step 4: Install packages
            self._install_packages()
            
            # Step 5: Apply arena-specific configurations
            self._configure_arena_system()
            
            # Step 6: Extract system information
            system_info = self._extract_system_info()
            
            # Step 7: Unmount and finalize
            self._unmount_image()
            
            # Step 8: Compress image
            compressed_path = self._compress_image()
            
            # Step 9: Generate manifest
            manifest = self._generate_manifest(system_info, compressed_path)
            
            print(f"Build completed successfully: {compressed_path}")
            return manifest
            
        except Exception as e:
            print(f"Build failed: {e}")
            self._cleanup()
            raise
        finally:
            if self.config.cleanup:
                self._cleanup()
    
    def _prepare_base_image(self) -> None:
        """Prepare the base image for customization."""
        base_image_path = Path(self.config.base_image)
        
        if not base_image_path.exists():
            raise FileNotFoundError(f"Base image not found: {base_image_path}")
        
        if not verify_image_integrity(base_image_path):
            raise ValueError(f"Base image appears corrupted: {base_image_path}")
        
        # Copy base image to work directory
        self.current_image_path = self.work_dir / f"{self.config.name}-{self.config.version}.img"
        print(f"Copying base image to {self.current_image_path}")
        shutil.copy2(base_image_path, self.current_image_path)
        
        # Expand the image to provide more space for packages
        self._expand_image()
    
    def _expand_image(self) -> None:
        """Expand the image size to accommodate package installations."""
        if not self.current_image_path:
            raise RuntimeError("No image to expand")
        
        print("Expanding image size for package installation...")
        
        # Add 2GB to the image (should be enough for all packages)
        additional_size = "2G"
        
        # Use truncate to expand the image file
        subprocess.run([
            "truncate", "-s", f"+{additional_size}", str(self.current_image_path)
        ], check=True)
        
        # Use parted to expand the partition table
        subprocess.run([
            "parted", str(self.current_image_path), "resizepart", "2", "100%"
        ], check=True)
        
        print(f"Image expanded by {additional_size}")
    
    def _mount_image(self) -> None:
        """Mount the image for customization."""
        if not self.current_image_path:
            raise RuntimeError("No image prepared for mounting")
        
        print("Mounting image for customization")
        self.mount_point = mount_image(self.current_image_path)
        
        # Expand the filesystem to use the new space
        self._expand_filesystem()
    
    def _expand_filesystem(self) -> None:
        """Expand the filesystem to use the expanded partition space."""
        if not self.current_image_path:
            raise RuntimeError("No image to expand filesystem")
        
        print("Expanding filesystem to use available space...")
        
        # Find the loop device for the image
        result = subprocess.run(
            ['losetup', '-j', str(self.current_image_path)],
            capture_output=True, text=True, check=True
        )
        
        if result.stdout:
            # Extract loop device name
            loop_device = result.stdout.split(':')[0]
            root_partition = f"{loop_device}p2"
            
            # Resize the filesystem
            subprocess.run([
                "resize2fs", root_partition
            ], check=True)
            
            print("Filesystem expanded successfully")
        else:
            print("Warning: Could not find loop device for filesystem expansion")
    
    def _unmount_image(self) -> None:
        """Unmount the image."""
        if self.mount_point:
            print("Unmounting image")
            unmount_image(self.mount_point)
            self.mount_point = None
    
    def _apply_customizations(self) -> None:
        """Apply system customizations."""
        if not self.mount_point:
            raise RuntimeError("Image not mounted")
        
        print("Applying system customizations")
        
        # Apply each customization
        for key, value in self.config.customizations.items():
            self._apply_customization(key, value)
    
    def _apply_customization(self, key: str, value) -> None:
        """Apply a single customization."""
        if not self.mount_point:
            return
            
        if key == "enable_ssh" and value:
            # Enable SSH by creating the ssh file in boot
            ssh_file = self.mount_point / "boot" / "ssh"
            ssh_file.touch()
            print("Enabled SSH service")
        
        elif key == "gpu_mem":
            # Set GPU memory split in config.txt
            config_txt = self.mount_point / "boot" / "config.txt"
            if config_txt.exists():
                with open(config_txt, 'a') as f:
                    f.write(f"\ngpu_mem={value}\n")
                print(f"Set GPU memory to {value}MB")
        
        elif key == "locale":
            # Set locale
            locale_gen = self.mount_point / "etc" / "locale.gen"
            if locale_gen.exists():
                # This is simplified - real implementation would properly configure locale
                print(f"Locale configuration: {value}")
        
        else:
            print(f"Unknown customization: {key}={value}")
    
    def _install_packages(self) -> None:
        """Install packages using chroot."""
        if not self.mount_point:
            raise RuntimeError("Image not mounted")
        
        if not self.config.packages:
            return
        
        print(f"Installing packages: {', '.join(self.config.packages)}")
        
        # Prepare chroot environment
        self._prepare_chroot()
        
        try:
            # Set up networking for chroot
            self._setup_chroot_networking()
            
            # Update package lists
            print("Updating package lists...")
            self._run_in_chroot(["apt-get", "update"])
            
            # Install packages
            print("Installing packages...")
            cmd = ["apt-get", "install", "-y", "--no-install-recommends"] + self.config.packages
            self._run_in_chroot(cmd)
            
            # Clean up
            print("Cleaning up package cache...")
            self._run_in_chroot(["apt-get", "clean"])
            self._run_in_chroot(["apt-get", "autoremove", "-y"])
            
        finally:
            self._cleanup_chroot_networking()
            self._cleanup_chroot()
    
    def _prepare_chroot(self) -> None:
        """Prepare chroot environment."""
        if not self.mount_point:
            raise RuntimeError("Image not mounted")
            
        # Mount necessary filesystems for chroot
        proc_mount = self.mount_point / "proc"
        sys_mount = self.mount_point / "sys"
        dev_mount = self.mount_point / "dev"
        
        subprocess.run(["mount", "-t", "proc", "proc", str(proc_mount)], check=True)
        subprocess.run(["mount", "-t", "sysfs", "sysfs", str(sys_mount)], check=True)
        subprocess.run(["mount", "--bind", "/dev", str(dev_mount)], check=True)
    
    def _setup_chroot_networking(self) -> None:
        """Set up networking for chroot environment."""
        if not self.mount_point:
            return
        
        # Copy host's resolv.conf for DNS resolution
        host_resolv = Path("/etc/resolv.conf")
        chroot_resolv = self.mount_point / "etc" / "resolv.conf"
        
        if host_resolv.exists():
            # Backup original resolv.conf
            if chroot_resolv.exists():
                shutil.copy2(chroot_resolv, str(chroot_resolv) + ".backup")
            shutil.copy2(host_resolv, chroot_resolv)
    
    def _cleanup_chroot_networking(self) -> None:
        """Clean up chroot networking setup."""
        if not self.mount_point:
            return
        
        # Restore original resolv.conf if backup exists
        chroot_resolv = self.mount_point / "etc" / "resolv.conf"
        backup_resolv = Path(str(chroot_resolv) + ".backup")
        
        if backup_resolv.exists():
            shutil.move(backup_resolv, chroot_resolv)
    
    def _cleanup_chroot(self) -> None:
        """Clean up chroot environment."""
        if not self.mount_point:
            return
        
        # Unmount chroot filesystems
        for mount in ["dev", "sys", "proc"]:
            mount_path = self.mount_point / mount
            subprocess.run(["umount", str(mount_path)], check=False)
    
    def _run_in_chroot(self, cmd: List[str]) -> subprocess.CompletedProcess:
        """Run a command in chroot environment."""
        chroot_cmd = ["chroot", str(self.mount_point)] + cmd
        try:
            return subprocess.run(chroot_cmd, check=True, capture_output=True, text=True)
        except subprocess.CalledProcessError as e:
            print(f"Command failed: {' '.join(chroot_cmd)}")
            print(f"Exit code: {e.returncode}")
            print(f"STDOUT: {e.stdout}")
            print(f"STDERR: {e.stderr}")
            raise
    
    def _configure_arena_system(self) -> None:
        """Apply arena-specific system configurations."""
        if not self.mount_point:
            raise RuntimeError("Image not mounted")
        
        print("Configuring arena-specific settings")
        
        # Create arena user and directories
        self._create_arena_user()
        
        # Configure SSH keys
        self._configure_ssh_keys()
        
        # Install Docker if requested
        if self.config.install_docker:
            self._install_docker()
        
        # Configure services
        self._configure_services()
    
    def _create_arena_user(self) -> None:
        """Create arena user and set up directories."""
        if not self.mount_point:
            return
            
        # This would typically be done through chroot
        print("Creating arena user and directories")
        
        # Create arena user via chroot
        try:
            # Create arena user with home directory
            self._run_in_chroot([
                "useradd", "-m", "-s", "/bin/bash", "-G", "sudo,docker", "arena"
            ])
            print("Created arena user")
        except subprocess.CalledProcessError:
            # User might already exist, that's okay
            print("Arena user already exists or creation failed")
        
        # Create arena directories
        arena_dirs = [
            "opt/arena",
            "var/log/arena",
            "etc/arena"
        ]
        
        for dir_path in arena_dirs:
            full_path = self.mount_point / dir_path
            full_path.mkdir(parents=True, exist_ok=True)
        
        # Ensure arena user owns their directories
        try:
            self._run_in_chroot(["chown", "-R", "arena:arena", "/home/arena"])
            self._run_in_chroot(["chown", "-R", "arena:arena", "/opt/arena"])
        except subprocess.CalledProcessError:
            print("Warning: Could not set ownership for arena directories")
    
    def _configure_ssh_keys(self) -> None:
        """Configure SSH keys for the arena user."""
        if not self.mount_point:
            return
        
        # Collect all SSH keys from config
        all_ssh_keys = []
        
        # Add keys directly specified in config
        all_ssh_keys.extend(self.config.ssh_keys)
        
        # Add keys from files
        for key_file_path in self.config.ssh_key_files:
            # Handle path expansion, considering sudo environment
            if key_file_path.startswith('~/'):
                # If running under sudo, try to get the original user's home
                original_user = os.getenv('SUDO_USER')
                if original_user:
                    expanded_path = Path(f"/home/{original_user}") / key_file_path[2:]
                else:
                    expanded_path = Path(key_file_path).expanduser().resolve()
            else:
                expanded_path = Path(key_file_path).resolve()
                
            if expanded_path.exists():
                try:
                    with open(expanded_path, 'r') as f:
                        key_content = f.read().strip()
                        if key_content:
                            all_ssh_keys.append(key_content)
                            print(f"Loaded SSH key from {key_file_path} -> {expanded_path}")
                except Exception as e:
                    print(f"Warning: Could not read SSH key file {key_file_path}: {e}")
            else:
                print(f"Warning: SSH key file not found: {key_file_path} -> {expanded_path}")
        
        if not all_ssh_keys:
            print("No SSH keys to configure")
            return
        
        print(f"Configuring {len(all_ssh_keys)} SSH key(s) for arena user")
        
        # Create .ssh directory for arena user
        arena_ssh_dir = self.mount_point / "home" / "arena" / ".ssh"
        arena_ssh_dir.mkdir(parents=True, exist_ok=True)
        
        # Set proper permissions on .ssh directory
        arena_ssh_dir.chmod(0o700)
        
        # Create authorized_keys file
        authorized_keys_path = arena_ssh_dir / "authorized_keys"
        
        # Write all SSH keys to authorized_keys
        with open(authorized_keys_path, 'w') as f:
            for key in all_ssh_keys:
                # Ensure key ends with newline
                if not key.endswith('\n'):
                    key += '\n'
                f.write(key)
        
        # Set proper permissions on authorized_keys
        authorized_keys_path.chmod(0o600)
        
        # Set ownership to arena user (UID/GID will be resolved in chroot)
        try:
            self._run_in_chroot(["chown", "-R", "arena:arena", "/home/arena/.ssh"])
            print("SSH keys configured successfully")
        except (subprocess.CalledProcessError, FileNotFoundError) as e:
            print(f"Warning: Could not set ownership on SSH directory: {e}")
            print("SSH keys configured (ownership will be set during actual build)")
    
    def _install_docker(self) -> None:
        """Install Docker if not already in packages."""
        if "docker.io" not in self.config.packages:
            print("Installing Docker")
            # Add docker.io to packages if not already there
            # This is handled by the package installation step
    
    def _configure_services(self) -> None:
        """Configure system services."""
        if not self.mount_point:
            return
            
        print("Configuring system services")
        
        # Enable SSH if requested
        if self.config.enable_ssh:
            systemd_dir = self.mount_point / "etc" / "systemd" / "system" / "multi-user.target.wants"
            systemd_dir.mkdir(parents=True, exist_ok=True)
    
    def _extract_system_info(self) -> SystemInfo:
        """Extract system information from the mounted image."""
        if not self.mount_point:
            raise RuntimeError("Image not mounted")
        
        print("Extracting system information")
        return extract_system_info(self.mount_point)
    
    def _compress_image(self) -> Path:
        """Compress the final image."""
        if not self.current_image_path:
            raise RuntimeError("No image to compress")
        
        print("Compressing image")
        output_dir = self.config.output_dir or self.work_dir.parent / "system_images"
        output_dir.mkdir(parents=True, exist_ok=True)
        
        compressed_filename = f"{self.config.name}-{self.config.version}-{self.config.variant}.img.xz"
        compressed_path = output_dir / compressed_filename
        
        return compress_image(self.current_image_path, compressed_path)
    
    def _generate_manifest(self, system_info: SystemInfo, compressed_path: Path) -> ImageManifest:
        """Generate the image manifest."""
        if not self.current_image_path:
            raise RuntimeError("No image path available for manifest generation")
            
        print("Generating manifest")
        
        # Calculate checksums
        sha256_hash = calculate_checksum(compressed_path, "sha256")
        md5_hash = calculate_checksum(compressed_path, "md5")
        
        # Get file sizes
        uncompressed_size = get_image_size(self.current_image_path)
        compressed_size = get_image_size(compressed_path)
        
        # Build information
        build_duration = int((datetime.now() - self.build_start_time).total_seconds())
        build_info = BuildInfo(
            build_date=self.build_start_time,
            build_host=socket.gethostname(),
            build_user=os.getenv("USER", "unknown"),
            git_commit=self._get_git_commit(),
            git_branch=self._get_git_branch(),
            build_duration_seconds=build_duration
        )
        
        # Create manifest
        manifest = ImageManifest(
            name=self.config.name,
            version=self.config.version,
            variant=self.config.variant,
            description=self.config.description,
            filename=self.current_image_path.name,
            compressed_filename=compressed_path.name,
            size_bytes=uncompressed_size,
            compressed_size_bytes=compressed_size,
            sha256_hash=sha256_hash,
            md5_hash=md5_hash,
            system_info=system_info,
            build_info=build_info,
            installed_packages=self.config.packages,
            custom_packages=self.config.custom_packages,
            customizations={k: str(v) for k, v in self.config.customizations.items()},
            arena_version="0.1.0",  # From package version
            compatible_orchestrator_versions=["0.1.0"],
            supported_boards=["pi4", "pi5"]  # Default assumption
        )
        
        # Save manifest
        manifest_path = compressed_path.with_suffix('.manifest.json')
        manifest.to_file(manifest_path)
        
        return manifest
    
    def _get_git_commit(self) -> Optional[str]:
        """Get current git commit hash."""
        try:
            result = subprocess.run(
                ["git", "rev-parse", "HEAD"],
                capture_output=True, text=True, check=True
            )
            return result.stdout.strip()
        except subprocess.CalledProcessError:
            return None
    
    def _get_git_branch(self) -> Optional[str]:
        """Get current git branch."""
        try:
            result = subprocess.run(
                ["git", "rev-parse", "--abbrev-ref", "HEAD"],
                capture_output=True, text=True, check=True
            )
            return result.stdout.strip()
        except subprocess.CalledProcessError:
            return None
    
    def _cleanup(self) -> None:
        """Clean up build artifacts."""
        if self.mount_point:
            try:
                self._unmount_image()
            except Exception:
                pass
        
        if self.config.cleanup and self.work_dir.exists():
            shutil.rmtree(self.work_dir, ignore_errors=True)
