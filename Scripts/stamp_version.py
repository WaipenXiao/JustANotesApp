#!/usr/bin/env python3
import os
import re
import sys


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("Usage: stamp_version.py <marketing_version> <build_number>")
    version = sys.argv[1]
    build_number = sys.argv[2]

    with open("project.yml", "r", encoding="utf-8") as f:
        text = f.read()

    text = re.sub(r'MARKETING_VERSION:\s*"[^"]+"', f'MARKETING_VERSION: "{version}"', text)
    text = re.sub(r'CURRENT_PROJECT_VERSION:\s*"[^"]+"', f'CURRENT_PROJECT_VERSION: "{build_number}"', text)

    with open("project.yml", "w", encoding="utf-8") as f:
        f.write(text)

    print(f"Stamped project.yml -> version={version}, build={build_number}")


if __name__ == "__main__":
    main()
