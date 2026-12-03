"""Unit + API tests (pytest)."""
from src.app import add, app


def test_add():
    """Unit: pure function."""
    assert add(2, 3) == 5


def test_healthz():
    """API: health endpoint."""
    client = app.test_client()
    resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_api_sum():
    """API: sum endpoint."""
    client = app.test_client()
    assert client.get("/api/sum/2/40").get_json() == {"result": 42}
