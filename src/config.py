from pathlib import Path

BASE_DIR = Path(__file__).resolve().parents[1]

DATA_DIR = BASE_DIR / "data"
SQL_DIR = BASE_DIR / "sql"

DB_PATH = BASE_DIR / "project.duckdb"