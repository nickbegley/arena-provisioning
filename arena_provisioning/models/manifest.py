"""Image manifest models for tracking built system images."""

from datetime import datetime
from pathlib import Path
from typing import Dict, List, Optional

from pydantic import BaseModel, Field


class SystemInfo(BaseModel):
    """System information for the built image."""
    
    os_name: str = Field(..., description="Operating system name")
    os_version: str = Field(..., description="Operating system version")
    kernel_version: str = Field(..., description="Kernel version")
    architecture: str = Field(..., description="Target architecture (arm64, armhf)")
    python_version: str = Field(..., description="Python version installed")


class BuildInfo(BaseModel):
    """Build information and metadata."""
    
    build_date: datetime = Field(..., description="When the image was built")
    build_host: str = Field(..., description="Host that built the image")
    build_user: str = Field(..., description="User who built the image")
    git_commit: Optional[str] = Field(None, description="Git commit hash")
    git_branch: Optional[str] = Field(None, description="Git branch")
    build_duration_seconds: Optional[int] = Field(None, description="Build time in seconds")


class ImageManifest(BaseModel):
    """Complete manifest for a built system image."""
    
    # Basic image information
    name: str = Field(..., description="Image name")
    version: str = Field(..., description="Image version")
    variant: str = Field(default="base", description="Image variant (base, dev, prod)")
    description: str = Field(..., description="Human-readable description")
    
    # File information
    filename: str = Field(..., description="Image filename")
    compressed_filename: str = Field(..., description="Compressed image filename")
    size_bytes: int = Field(..., description="Uncompressed image size in bytes")
    compressed_size_bytes: int = Field(..., description="Compressed image size in bytes")
    
    # Checksums
    sha256_hash: str = Field(..., description="SHA256 hash of compressed image")
    md5_hash: Optional[str] = Field(None, description="MD5 hash of compressed image")
    
    # System and build information
    system_info: SystemInfo = Field(..., description="System information")
    build_info: BuildInfo = Field(..., description="Build information")
    
    # Package information
    installed_packages: List[str] = Field(default_factory=list, description="List of installed packages")
    custom_packages: List[str] = Field(default_factory=list, description="Custom packages added")
    
    # Configuration
    config_hash: Optional[str] = Field(None, description="Hash of configuration used to build")
    customizations: Dict[str, str] = Field(default_factory=dict, description="Applied customizations")
    
    # Arena-specific metadata
    arena_version: str = Field(..., description="Arena provisioning version used")
    compatible_orchestrator_versions: List[str] = Field(
        default_factory=list, 
        description="Compatible arena-orchestrator versions"
    )
    
    # Hardware compatibility
    supported_boards: List[str] = Field(
        default_factory=list,
        description="List of supported board types"
    )
    
    @classmethod
    def from_file(cls, manifest_path: Path) -> "ImageManifest":
        """Load manifest from JSON file."""
        import json
        
        with open(manifest_path, 'r') as f:
            data = json.load(f)
        return cls(**data)
    
    def to_file(self, manifest_path: Path) -> None:
        """Save manifest to JSON file."""
        import json
        
        with open(manifest_path, 'w') as f:
            json.dump(self.model_dump(), f, indent=2, default=str)
    
    def get_image_path(self, base_dir: Path) -> Path:
        """Get the full path to the compressed image file."""
        return base_dir / self.compressed_filename
    
    def verify_checksum(self, image_path: Path) -> bool:
        """Verify the SHA256 checksum of the image file."""
        import hashlib
        
        sha256_hash = hashlib.sha256()
        with open(image_path, 'rb') as f:
            for chunk in iter(lambda: f.read(4096), b""):
                sha256_hash.update(chunk)
        
        return sha256_hash.hexdigest() == self.sha256_hash
