from src.config import SQL_DIR
from src.database import get_connection

LAYERS = ["01_raw", "02_stg", "03_dwh", "04_mart"]


def run_pipeline():
    with get_connection() as conn:
        for layer in LAYERS:
            files = sorted((SQL_DIR / layer).glob("*.sql"))
            for file in files:
                conn.execute(file.read_text(encoding="utf-8"))


if __name__ == "__main__":
    run_pipeline()