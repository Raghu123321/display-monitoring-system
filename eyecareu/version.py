"""Version and provenance metadata for SysCare for Linux."""

from __future__ import annotations

__all__ = ["__version__", "WINDOWS_SOURCE_VERSION", "APP_NAME", "APP_ID", "ORG_NAME"]

#: Version of SysCare.
__version__ = "2.0.0"

#: Legacy reference version.
WINDOWS_SOURCE_VERSION = "1.5.5.0"

APP_NAME = "SysCare"
APP_ID = "io.github.syscare.Linux"
ORG_NAME = "SysCare"

#: Legacy provenance path (not used at runtime).
WINDOWS_BUILD_PATH = "D:/01_program/EyeCare/setup/win64/build/bin"
