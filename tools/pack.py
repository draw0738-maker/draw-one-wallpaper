"""Package a wallpaper set without the host-specific helper (Python 3.9+)."""
import argparse
import hashlib
from pathlib import Path
import zipfile


def pack(folder, output):
    names = [f"{stem}.{ext}" for stem in ("Day", "Night") for ext in ("png", "mp4", "webp")]
    assets = []
    for name in names:
        path = folder / name
        if path.is_symlink():
            raise ValueError(f"Symlink rejected: {name}")
        if path.is_file():
            if path.stat().st_size == 0:
                raise ValueError(f"Empty file: {name}")
            assets.append(path)
    if not any(p.suffix == ".png" for p in assets):
        raise ValueError("Day.png or Night.png required")
    if output.suffix.lower() != ".zip":
        raise ValueError("Output must end in .zip")
    checks = []
    with zipfile.ZipFile(output, "x") as z:
        for path in assets:
            data = path.read_bytes()
            checks.append(f"{hashlib.sha256(data).hexdigest()}  {path.name}\n")
            z.writestr(path.name, data)
        z.writestr("SHA256SUMS.txt", "".join(checks))
    print(f"{output} · {len(assets)} media files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    pack(args.folder, args.output)
