"""Configuration models for image building and device provisioning."""

from pathlib import Path
from typing import Dict, List, Optional, Union

from pydantic import BaseModel, Field, validator


class ImageConfig(BaseModel):
    """Configuration for building system images."""
    
    # Base image information
    base_image: str = Field(..., description="Base image filename or URL")
    target_arch: str = Field(..., description="Target architecture (arm64, armhf)")
    
    # Image metadata
    name: str = Field(..., description="Image name")
    version: str = Field(..., description="Image version")
    variant: str = Field(default="base", description="Image variant")
    description: str = Field(..., description="Image description")
    
    # System configuration
    packages: List[str] = Field(default_factory=list, description="Packages to install")
    custom_packages: List[str] = Field(default_factory=list, description="Custom .deb packages")
    
    # Customizations
    customizations: Dict[str, Union[str, bool, int]] = Field(
        default_factory=dict, 
        description="System customizations"
    )
    
    # Build settings
    build_dir: Optional[Path] = Field(None, description="Build directory")
    output_dir: Optional[Path] = Field(None, description="Output directory")
    cleanup: bool = Field(default=True, description="Clean up build artifacts")
    
    # Arena-specific settings
    enable_ssh: bool = Field(default=True, description="Enable SSH service")
    install_docker: bool = Field(default=True, description="Install Docker")
    install_arena_tools: bool = Field(default=True, description="Install arena toolchain")
    
    # SSH key configuration
    ssh_keys: List[str] = Field(default_factory=list, description="SSH public keys to inject")
    ssh_key_files: List[str] = Field(default_factory=list, description="Paths to SSH public key files")
    
    @validator('target_arch')
    def validate_arch(cls, v):
        """Validate target architecture."""
        valid_archs = ['arm64', 'armhf', 'amd64']
        if v not in valid_archs:
            raise ValueError(f'target_arch must be one of {valid_archs}')
        return v
    
    @classmethod
    def from_yaml(cls, config_path: Path) -> "ImageConfig":
        """Load configuration from YAML file."""
        import yaml
        
        with open(config_path, 'r') as f:
            data = yaml.safe_load(f)
        return cls(**data)


class DeviceConfig(BaseModel):
    """Configuration for device provisioning."""
    
    # Device identification
    device_id: str = Field(..., description="Unique device identifier")
    device_type: str = Field(..., description="Device type (pi4, pi5, etc.)")
    hostname: str = Field(..., description="Device hostname")
    
    # Network configuration
    ip_address: Optional[str] = Field(None, description="Static IP address")
    wifi_ssid: Optional[str] = Field(None, description="WiFi SSID")
    wifi_password: Optional[str] = Field(None, description="WiFi password")
    
    # Hardware configuration
    gpio_config: Dict[str, str] = Field(default_factory=dict, description="GPIO pin configuration")
    usb_devices: List[str] = Field(default_factory=list, description="Expected USB devices")
    
    # Software configuration
    required_packages: List[str] = Field(default_factory=list, description="Required packages")
    services: List[str] = Field(default_factory=list, description="Services to enable")
    
    # Arena-specific configuration
    orchestrator_url: Optional[str] = Field(None, description="Arena orchestrator URL")
    device_role: str = Field(default="worker", description="Device role in arena")


class AnsibleConfig(BaseModel):
    """Configuration for Ansible provisioning."""
    
    # Inventory settings
    inventory_file: Path = Field(..., description="Ansible inventory file")
    playbook_file: Path = Field(..., description="Ansible playbook file")
    
    # Connection settings
    remote_user: str = Field(default="pi", description="Remote user for SSH")
    private_key_file: Optional[Path] = Field(None, description="SSH private key file")
    
    # Execution settings
    verbose: bool = Field(default=False, description="Verbose output")
    check_mode: bool = Field(default=False, description="Run in check mode")
    diff: bool = Field(default=True, description="Show diffs")
    
    # Variables
    extra_vars: Dict[str, str] = Field(default_factory=dict, description="Extra variables")
    
    @classmethod
    def from_yaml(cls, config_path: Path) -> "AnsibleConfig":
        """Load configuration from YAML file."""
        import yaml
        
        with open(config_path, 'r') as f:
            data = yaml.safe_load(f)
        return cls(**data)
