#!/usr/bin/env python3
import argparse
import datetime
import json
import os


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate/update SideStore source.json")
    parser.add_argument("--output", required=True)
    parser.add_argument("--existing", default="")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", required=True)
    parser.add_argument("--download-url", required=True)
    parser.add_argument("--icon-url", required=True)
    parser.add_argument("--size", type=int, required=True)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--developer", required=True)
    parser.add_argument("--changelog", default="Nueva compilación de JustANotesApp")
    args = parser.parse_args()

    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    previous_versions = []
    if args.existing and os.path.exists(args.existing):
        try:
            with open(args.existing, "r", encoding="utf-8") as f:
                old = json.load(f)
            apps = old.get("apps", [])
            if apps and isinstance(apps[0].get("versions"), list):
                previous_versions = [
                    v for v in apps[0]["versions"] if v.get("version") != args.version
                ]
        except Exception:
            previous_versions = []

    new_version_entry = {
        "version": args.version,
        "buildVersion": str(args.build_number),
        "date": now_iso,
        "downloadURL": args.download_url,
        "size": args.size,
        "sha256": args.sha256,
        "minOSVersion": "26.0",
        "localizedDescription": args.changelog.strip() or f"Versión {args.version}",
    }

    versions = [new_version_entry] + previous_versions[:19]

    source = {
        "name": "JustANotesApp Source",
        "identifier": "com.justanotesapp.source",
        "apiVersion": "v2",
        "subtitle": "Compilaciones automáticas de JustANotesApp para iPad Pro",
        "description": "Fuente personal de SideStore con actualizaciones automáticas de JustANotesApp.",
        "iconURL": args.icon_url,
        "tintColor": "#0A84FF",
        "apps": [
            {
                "name": "JustANotesApp",
                "bundleIdentifier": "com.justanotesapp.ipad",
                "developerName": args.developer,
                "subtitle": "Cuadernos minimalistas con Liquid Glass y Apple Pencil Pro",
                "localizedDescription": (
                    "App nativa de notas para iPadOS 26 con Liquid Glass, fondo negro puro OLED, "
                    "carpetas anidadas con colores, pestañas tipo Chrome, Apple Pencil Pro (hover, "
                    "apretón y giroscopio), fotos con modo dibujar encima, lazo unificado y exportación a PDF."
                ),
                "iconURL": args.icon_url,
                "tintColor": "#0A84FF",
                "category": "productivity",
                "version": args.version,
                "versionDate": now_iso,
                "versionDescription": new_version_entry["localizedDescription"],
                "downloadURL": args.download_url,
                "size": args.size,
                "versions": versions,
                "appPermissions": {
                    "entitlements": [],
                    "privacy": {
                        "NSCameraUsageDescription": "Tomar fotos e insertarlas en tus cuadernos.",
                        "NSPhotoLibraryUsageDescription": "Insertar imágenes de tu galería en tus cuadernos.",
                    },
                },
            }
        ],
        "news": [],
    }

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(source, f, indent=2, ensure_ascii=False)
        f.write("\n")


if __name__ == "__main__":
    main()
