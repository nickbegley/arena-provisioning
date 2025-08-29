"""Tests for arena provisioning models."""

import json
import tempfile
from datetime import datetime
from pathlib import Path

import pytest

from arena_provisioning.models.config import ImageConfig
from arena_provisioning.models.manifest import BuildInfo, ImageManifest, SystemInfo


class TestImageManifest:
    """Test ImageManifest model."""
    
    def test_create_manifest(self):
        """Test creating a basic manifest."""
        system_info = SystemInfo(
            os_name="Raspberry Pi OS",
            os_version="11 (bullseye)",
            kernel_version="5.15.0",
            architecture="arm64",
            python_version="3.11.2"
        )
        
        build_info = BuildInfo(
            build_date=datetime.now(),
            build_host="ci-runner",
            build_user="github-actions",
            git_commit="abc123def456",
            git_branch="main",
            build_duration_seconds=1800
        )
        
        manifest = ImageManifest(
            name="arena-pi",
            version="20250829",
            variant="base",
            description="Test image",
            filename="arena-pi-20250829.img",
            compressed_filename="arena-pi-20250829-base.img.xz",
            size_bytes=2147483648,
            compressed_size_bytes=536870912,
            sha256_hash="a" * 64,
            system_info=system_info,
            build_info=build_info,
            arena_version="0.1.0"
        )
        
        assert manifest.name == "arena-pi"
        assert manifest.version == "20250829"
        assert manifest.variant == "base"
        assert manifest.system_info.architecture == "arm64"
    
    def test_manifest_serialization(self):
        """Test manifest JSON serialization."""
        system_info = SystemInfo(
            os_name="Raspberry Pi OS",
            os_version="11 (bullseye)",
            kernel_version="5.15.0",
            architecture="arm64",
            python_version="3.11.2"
        )
        
        build_info = BuildInfo(
            build_date=datetime.now(),
            build_host="test-host",
            build_user="test-user"
        )
        
        manifest = ImageManifest(
            name="test-image",
            version="1.0.0",
            description="Test image",
            filename="test.img",
            compressed_filename="test.img.xz",
            size_bytes=1000000,
            compressed_size_bytes=500000,
            sha256_hash="b" * 64,
            system_info=system_info,
            build_info=build_info,
            arena_version="0.1.0"
        )
        
        # Test serialization
        data = manifest.model_dump()
        assert data["name"] == "test-image"
        assert data["system_info"]["architecture"] == "arm64"
        
        # Test JSON serialization
        json_str = json.dumps(data, default=str)
        assert "test-image" in json_str
    
    def test_manifest_file_operations(self):
        """Test saving and loading manifest files."""
        system_info = SystemInfo(
            os_name="Raspberry Pi OS",
            os_version="11 (bullseye)",
            kernel_version="5.15.0",
            architecture="arm64",
            python_version="3.11.2"
        )
        
        build_info = BuildInfo(
            build_date=datetime.now(),
            build_host="test-host",
            build_user="test-user"
        )
        
        manifest = ImageManifest(
            name="file-test",
            version="1.0.0",
            description="File test image",
            filename="test.img",
            compressed_filename="test.img.xz",
            size_bytes=1000000,
            compressed_size_bytes=500000,
            sha256_hash="c" * 64,
            system_info=system_info,
            build_info=build_info,
            arena_version="0.1.0"
        )
        
        with tempfile.TemporaryDirectory() as temp_dir:
            manifest_path = Path(temp_dir) / "test.manifest.json"
            
            # Save manifest
            manifest.to_file(manifest_path)
            assert manifest_path.exists()
            
            # Load manifest
            loaded_manifest = ImageManifest.from_file(manifest_path)
            assert loaded_manifest.name == manifest.name
            assert loaded_manifest.version == manifest.version
            assert loaded_manifest.system_info.architecture == manifest.system_info.architecture


class TestImageConfig:
    """Test ImageConfig model."""
    
    def test_create_config(self):
        """Test creating a basic config."""
        config = ImageConfig(
            base_image="raspios-lite.img",
            target_arch="arm64",
            name="test-image",
            version="1.0.0",
            description="Test configuration",
            packages=["git", "python3"],
            customizations={"enable_ssh": True, "gpu_mem": 16}
        )
        
        assert config.name == "test-image"
        assert config.target_arch == "arm64"
        assert "git" in config.packages
        assert config.customizations["enable_ssh"] is True
    
    def test_config_validation(self):
        """Test config validation."""
        # Valid architecture
        config = ImageConfig(
            base_image="test.img",
            target_arch="arm64",
            name="test",
            version="1.0.0",
            description="Test"
        )
        assert config.target_arch == "arm64"
        
        # Invalid architecture should raise validation error
        with pytest.raises(ValueError, match="target_arch must be one of"):
            ImageConfig(
                base_image="test.img",
                target_arch="invalid",
                name="test",
                version="1.0.0",
                description="Test"
            )
    
    def test_config_yaml_loading(self):
        """Test loading config from YAML."""
        yaml_content = """
name: "test-image"
version: "1.0.0"
description: "Test YAML config"
base_image: "raspios.img"
target_arch: "arm64"
packages:
  - git
  - python3
customizations:
  enable_ssh: true
  gpu_mem: 16
"""
        
        with tempfile.TemporaryDirectory() as temp_dir:
            config_path = Path(temp_dir) / "test.yaml"
            config_path.write_text(yaml_content)
            
            config = ImageConfig.from_yaml(config_path)
            assert config.name == "test-image"
            assert config.target_arch == "arm64"
            assert "git" in config.packages
            assert config.customizations["enable_ssh"] is True
