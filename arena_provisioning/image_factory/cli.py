"""Command-line interface for the image factory."""

import sys
from pathlib import Path
from typing import Optional

import click

from ..models.config import ImageConfig
from .builder import ImageBuilder
from .manager import ImageManager


@click.group()
@click.option('--images-dir', default='system_images', help='Directory for built images')
@click.pass_context
def cli(ctx: click.Context, images_dir: str) -> None:
    """Arena Image Factory - Build and manage system images."""
    ctx.ensure_object(dict)
    ctx.obj['images_dir'] = Path(images_dir)


@cli.command()
@click.option('--config', '-c', required=True, help='Image configuration file')
@click.option('--output', '-o', help='Output directory for built image')
@click.option('--work-dir', help='Working directory for build artifacts')
@click.option('--no-cleanup', is_flag=True, help='Keep build artifacts')
@click.pass_context
def build(ctx: click.Context, config: str, output: Optional[str], 
          work_dir: Optional[str], no_cleanup: bool) -> None:
    """Build a system image from configuration."""
    try:
        # Load configuration
        config_path = Path(config)
        if not config_path.exists():
            click.echo(f"Error: Configuration file not found: {config_path}", err=True)
            sys.exit(1)
        
        image_config = ImageConfig.from_yaml(config_path)
        
        # Override settings from command line
        if output:
            image_config.output_dir = Path(output)
        if no_cleanup:
            image_config.cleanup = False
        
        # Build the image
        work_dir_path = Path(work_dir) if work_dir else None
        builder = ImageBuilder(image_config, work_dir_path)
        
        click.echo(f"Building image: {image_config.name} v{image_config.version}")
        manifest = builder.build()
        
        click.echo(f"✅ Build completed successfully!")
        click.echo(f"Image: {manifest.compressed_filename}")
        click.echo(f"Size: {manifest.compressed_size_bytes / (1024*1024):.1f} MB")
        click.echo(f"SHA256: {manifest.sha256_hash}")
        
    except Exception as e:
        click.echo(f"❌ Build failed: {e}", err=True)
        sys.exit(1)


@cli.command()
@click.pass_context
def list(ctx: click.Context) -> None:
    """List available system images."""
    images_dir = ctx.obj['images_dir']
    manager = ImageManager(images_dir)
    
    images = manager.list_images()
    
    if not images:
        click.echo("No images found.")
        return
    
    click.echo(f"Found {len(images)} images in {images_dir}:")
    click.echo()
    
    for img in images:
        size_mb = img.compressed_size_bytes / (1024 * 1024)
        build_date = img.build_info.build_date.strftime('%Y-%m-%d %H:%M')
        
        click.echo(f"📦 {img.name} v{img.version} ({img.variant})")
        click.echo(f"   Size: {size_mb:.1f} MB")
        click.echo(f"   Built: {build_date}")
        click.echo(f"   File: {img.compressed_filename}")
        click.echo()


@cli.command()
@click.argument('image_file')
@click.pass_context
def verify(ctx: click.Context, image_file: str) -> None:
    """Verify an image's integrity."""
    images_dir = ctx.obj['images_dir']
    manager = ImageManager(images_dir)
    
    # Try to find manifest for the image
    image_path = Path(image_file)
    if not image_path.is_absolute():
        image_path = images_dir / image_path
    
    manifest_path = image_path.with_suffix('.manifest.json')
    
    if not manifest_path.exists():
        click.echo(f"❌ Manifest not found: {manifest_path}", err=True)
        sys.exit(1)
    
    try:
        from ..models.manifest import ImageManifest
        manifest = ImageManifest.from_file(manifest_path)
        
        if manager.verify_image(manifest):
            click.echo(f"✅ Image verification passed: {image_file}")
        else:
            click.echo(f"❌ Image verification failed: {image_file}", err=True)
            sys.exit(1)
            
    except Exception as e:
        click.echo(f"❌ Verification error: {e}", err=True)
        sys.exit(1)


@cli.command()
@click.pass_context
def stats(ctx: click.Context) -> None:
    """Show statistics about stored images."""
    images_dir = ctx.obj['images_dir']
    manager = ImageManager(images_dir)
    
    stats = manager.get_image_stats()
    
    click.echo("📊 Image Statistics:")
    click.echo(f"Total images: {stats['total_images']}")
    
    if stats['total_size_bytes'] > 0:
        total_size_gb = stats['total_size_bytes'] / (1024 * 1024 * 1024)
        click.echo(f"Total size: {total_size_gb:.2f} GB")
        click.echo(f"Variants: {', '.join(stats['variants'])}")
        
        if stats['latest_build']:
            latest = stats['latest_build'].strftime('%Y-%m-%d %H:%M')
            click.echo(f"Latest build: {latest}")


@cli.command()
@click.option('--keep', default=5, help='Number of versions to keep per image')
@click.option('--dry-run', is_flag=True, help='Show what would be deleted without deleting')
@click.pass_context
def cleanup(ctx: click.Context, keep: int, dry_run: bool) -> None:
    """Clean up old image versions."""
    images_dir = ctx.obj['images_dir']
    manager = ImageManager(images_dir)
    
    if dry_run:
        click.echo(f"🔍 Dry run: showing what would be deleted (keeping {keep} versions per image)")
        # This would require modifying the cleanup method to support dry run
        click.echo("Dry run mode not yet implemented")
        return
    
    click.echo(f"🧹 Cleaning up old images (keeping {keep} versions per image)")
    deleted_count = manager.cleanup_old_images(keep)
    
    if deleted_count > 0:
        click.echo(f"✅ Deleted {deleted_count} old images")
    else:
        click.echo("No old images to delete")


@cli.command()
@click.argument('name')
@click.option('--version', help='Specific version to delete')
@click.option('--variant', default='base', help='Image variant')
@click.option('--force', is_flag=True, help='Force deletion without confirmation')
@click.pass_context
def delete(ctx: click.Context, name: str, version: Optional[str], 
           variant: str, force: bool) -> None:
    """Delete a specific image."""
    images_dir = ctx.obj['images_dir']
    manager = ImageManager(images_dir)
    
    # Find the image
    manifest = manager.get_image(name, version, variant)
    if not manifest:
        if version:
            click.echo(f"❌ Image not found: {name} v{version} ({variant})", err=True)
        else:
            click.echo(f"❌ Image not found: {name} ({variant})", err=True)
        sys.exit(1)
    
    # Confirm deletion
    if not force:
        image_info = f"{manifest.name} v{manifest.version} ({manifest.variant})"
        if not click.confirm(f"Delete image {image_info}?"):
            click.echo("Deletion cancelled")
            return
    
    # Delete the image
    if manager.delete_image(manifest):
        click.echo(f"✅ Deleted image: {manifest.name} v{manifest.version} ({manifest.variant})")
    else:
        click.echo(f"❌ Failed to delete image", err=True)
        sys.exit(1)


def main() -> None:
    """Main entry point for the CLI."""
    cli()


if __name__ == '__main__':
    main()
