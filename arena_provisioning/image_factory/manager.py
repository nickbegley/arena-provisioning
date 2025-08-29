"""Image manager for handling built system images."""

from pathlib import Path
from typing import List, Optional

from ..models.manifest import ImageManifest


class ImageManager:
    """Manager for built system images and manifests."""
    
    def __init__(self, images_dir: Path):
        """Initialize the image manager.
        
        Args:
            images_dir: Directory containing built images
        """
        self.images_dir = Path(images_dir)
        self.images_dir.mkdir(parents=True, exist_ok=True)
    
    def list_images(self) -> List[ImageManifest]:
        """List all available images.
        
        Returns:
            List of image manifests
        """
        manifests = []
        
        for manifest_file in self.images_dir.glob("*.manifest.json"):
            try:
                manifest = ImageManifest.from_file(manifest_file)
                manifests.append(manifest)
            except Exception as e:
                print(f"Warning: Failed to load manifest {manifest_file}: {e}")
        
        return sorted(manifests, key=lambda m: m.build_info.build_date, reverse=True)
    
    def get_image(self, name: str, version: Optional[str] = None, variant: str = "base") -> Optional[ImageManifest]:
        """Get a specific image manifest.
        
        Args:
            name: Image name
            version: Image version (latest if None)
            variant: Image variant
            
        Returns:
            Image manifest if found
        """
        images = self.list_images()
        
        # Filter by name and variant
        filtered = [img for img in images if img.name == name and img.variant == variant]
        
        if not filtered:
            return None
        
        if version:
            # Find specific version
            for img in filtered:
                if img.version == version:
                    return img
            return None
        else:
            # Return latest version
            return filtered[0]
    
    def verify_image(self, manifest: ImageManifest) -> bool:
        """Verify an image's integrity.
        
        Args:
            manifest: Image manifest to verify
            
        Returns:
            True if image is valid
        """
        image_path = manifest.get_image_path(self.images_dir)
        
        if not image_path.exists():
            print(f"Image file not found: {image_path}")
            return False
        
        return manifest.verify_checksum(image_path)
    
    def delete_image(self, manifest: ImageManifest) -> bool:
        """Delete an image and its manifest.
        
        Args:
            manifest: Image manifest to delete
            
        Returns:
            True if deletion was successful
        """
        try:
            # Delete image file
            image_path = manifest.get_image_path(self.images_dir)
            if image_path.exists():
                image_path.unlink()
            
            # Delete manifest file
            manifest_path = image_path.with_suffix('.manifest.json')
            if manifest_path.exists():
                manifest_path.unlink()
            
            # Delete checksum file if it exists
            checksum_path = image_path.with_suffix('.sha256')
            if checksum_path.exists():
                checksum_path.unlink()
            
            return True
            
        except Exception as e:
            print(f"Failed to delete image: {e}")
            return False
    
    def get_image_stats(self) -> dict:
        """Get statistics about stored images.
        
        Returns:
            Dictionary with image statistics
        """
        images = self.list_images()
        
        if not images:
            return {
                "total_images": 0,
                "total_size_bytes": 0,
                "variants": [],
                "latest_build": None
            }
        
        total_size = sum(img.compressed_size_bytes for img in images)
        variants = list(set(img.variant for img in images))
        latest_build = max(images, key=lambda img: img.build_info.build_date)
        
        return {
            "total_images": len(images),
            "total_size_bytes": total_size,
            "variants": sorted(variants),
            "latest_build": latest_build.build_info.build_date
        }
    
    def cleanup_old_images(self, keep_count: int = 5) -> int:
        """Clean up old image versions, keeping only the most recent.
        
        Args:
            keep_count: Number of versions to keep per image/variant combination
            
        Returns:
            Number of images deleted
        """
        images = self.list_images()
        deleted_count = 0
        
        # Group by name and variant
        groups = {}
        for img in images:
            key = (img.name, img.variant)
            if key not in groups:
                groups[key] = []
            groups[key].append(img)
        
        # For each group, keep only the most recent versions
        for group_images in groups.values():
            # Sort by build date (newest first)
            group_images.sort(key=lambda img: img.build_info.build_date, reverse=True)
            
            # Delete old versions
            for img in group_images[keep_count:]:
                if self.delete_image(img):
                    deleted_count += 1
                    print(f"Deleted old image: {img.name} v{img.version} ({img.variant})")
        
        return deleted_count
