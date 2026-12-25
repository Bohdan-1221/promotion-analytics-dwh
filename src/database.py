import duckdb
from src.config import DB_PATH


def get_connection(read_only=False):
    return duckdb.connect(str(DB_PATH), read_only=read_only)


def query_df(sql, params=None):
    with get_connection(read_only=True) as conn:
        return conn.execute(sql, params or []).df()