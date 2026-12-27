try:
    from importlib.metadata import version
except ImportError:  # pragma: no cover - only for older Python runtimes
    version = None

from .store import DSStore, DSStoreEntry

try:
    __version__ = version("ds_store") if version else "1.3.4"
except Exception:
    # The library is vendored for the DMG build and may not have a dist-info
    # directory beside it.
    __version__ = "1.3.4"

__all__ = ["DSStore", "DSStoreEntry", "__version__"]
