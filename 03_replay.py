"""Run the saved investigation queries on synthetic flows in memory."""
from pathlib import Path
import sqlite3


def fixture():
    # Documentation addresses and an example UTC partition matching the SQL.
    source, target = "192.0.2.10", "198.51.100.20"
    start = 1786579200
    partition = ("2026", "08", "13", "00")
    for port in range(1000, 1016):
        yield (source, target, port, 6, 60, start, start + 1, "REJECT", "ingress", *partition)
    for minute in range(11):
        time = start + minute * 60
        yield (source, target, 22, 6, 100, time, time + 1, "ACCEPT", "ingress", *partition)
    yield (target, source, 443, 6, 2048, start, start + 3, "ACCEPT", "egress", *partition)


def main():
    db = sqlite3.connect(":memory:")
    db.execute("""
        CREATE TABLE vpc_flow_logs (
            srcaddr TEXT, dstaddr TEXT, dstport INTEGER, protocol INTEGER,
            bytes INTEGER, start INTEGER, "end" INTEGER, action TEXT,
            flow_direction TEXT, year TEXT, month TEXT, day TEXT, hour TEXT
        )
    """)
    db.executemany("INSERT INTO vpc_flow_logs VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", fixture())
    sql = Path(__file__).with_name("05_detection_queries.sql").read_text(encoding="utf-8")
    statements = [line for line in sql.splitlines() if not line.lstrip().startswith("--")]
    for number, query in enumerate("\n".join(statements).split(";"), 1):
        if not query.strip():
            continue
        result = db.execute(query)
        print(f"\nQuery {number}")
        print(" | ".join(column[0] for column in result.description))
        for row in result:
            print(" | ".join(str(value) for value in row))
    db.close()


if __name__ == "__main__":
    main()
