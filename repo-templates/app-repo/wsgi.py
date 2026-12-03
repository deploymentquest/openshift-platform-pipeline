"""S2I Python builder runs gunicorn against `wsgi:application` automatically."""
from src.app import app as application

__all__ = ["application"]
