"""Sample service deployed by the platform pipeline."""
from flask import Flask, jsonify

app = Flask(__name__)


def add(a: int, b: int) -> int:
    """Tiny pure function so the unit-test lesson has something real to test."""
    return a + b


@app.get("/healthz")
def healthz():
    """Readiness / liveness endpoint."""
    return jsonify(status="ok")


@app.get("/api/sum/<int:a>/<int:b>")
def api_sum(a: int, b: int):
    """Example API endpoint."""
    return jsonify(result=add(a, b))
