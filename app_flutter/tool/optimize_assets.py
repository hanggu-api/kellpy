from pathlib import Path

from PIL import Image, ImageOps


PROJECT_DIR = Path(__file__).resolve().parents[1]
ASSETS_DIR = PROJECT_DIR / "assets"
QUALITY = 82
LOCAL_ONLY = {
    "branding/flowai_app_icon.png",
    "branding/flowai_logo.png",
    "branding/flowai_splash_logo.png",
    "branding/keep_launcher_icon.png",
    "icon/icon-1024.png",
}
EXTENSIONLESS_IMAGES = {"icon/smille", "icon/vittafarma"}
MAX_SIZES = {
    "branding": (1024, 1024),
    "icon": (512, 512),
    "login": (1280, 1280),
    "map_markers": (128, 128),
}
SPECIAL_SIZES = {"icon/image_9965be09.jpg": (768, 256)}
RASTER_EXTENSIONS = {".jpeg", ".jpg", ".png"}


def optimize_image(source: Path) -> tuple[Path | None, str | None]:
    relative = source.relative_to(ASSETS_DIR).as_posix()
    if relative in LOCAL_ONLY:
        return None, "preservado localmente"

    destination = source.with_suffix(".webp")
    temporary = destination.with_name(f".{destination.name}.tmp")
    category = source.relative_to(ASSETS_DIR).parts[0]
    max_size = SPECIAL_SIZES.get(relative, MAX_SIZES.get(category, (512, 512)))

    try:
        with Image.open(source) as original:
            if getattr(original, "is_animated", False):
                return None, "animação preservada"
            image = ImageOps.exif_transpose(original)
            has_alpha = "A" in image.getbands() or "transparency" in image.info
            image = image.convert("RGBA" if has_alpha else "RGB")
            image.thumbnail(max_size, Image.Resampling.LANCZOS)
            image.save(
                temporary,
                format="WEBP",
                quality=QUALITY,
                method=6,
                lossless=has_alpha,
            )
        temporary.replace(destination)
        return destination, None
    except (OSError, ValueError) as error:
        temporary.unlink(missing_ok=True)
        return None, str(error)


def main() -> int:
    sources = sorted(
        path
        for path in ASSETS_DIR.rglob("*")
        if path.is_file()
        and (
            path.suffix.lower() in RASTER_EXTENSIONS
            or path.relative_to(ASSETS_DIR).as_posix() in EXTENSIONLESS_IMAGES
        )
    )
    errors: list[tuple[Path, str]] = []
    converted: list[tuple[Path, int, int]] = []
    preserved = 0

    for source in sources:
        destination, reason = optimize_image(source)
        if destination is None:
            if reason == "preservado localmente":
                preserved += 1
                continue
            if reason and reason != "animação preservada":
                errors.append((source, reason))
                print(f"ERRO {source.relative_to(ASSETS_DIR)}: {reason}")
            else:
                preserved += 1
            continue

        original_size = source.stat().st_size
        optimized_size = destination.stat().st_size
        converted.append((destination, original_size, optimized_size))
        print(
            f"OK {destination.relative_to(ASSETS_DIR)} "
            f"{original_size:,} -> {optimized_size:,} bytes"
        )

    original_total = sum(original for _, original, _ in converted)
    optimized_total = sum(optimized for _, _, optimized in converted)
    savings = original_total - optimized_total
    percentage = savings / original_total * 100 if original_total else 0
    print(
        f"\nConvertidas: {len(converted)}; preservadas: {preserved}; "
        f"falhas: {len(errors)}"
    )
    print(
        f"Total: {original_total:,} -> {optimized_total:,} bytes "
        f"({savings:,} bytes economizados; {percentage:.1f}%)"
    )
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
