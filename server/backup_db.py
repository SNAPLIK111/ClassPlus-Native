"""Backup a live SQLite database using SQLite's snapshot API, no overwrite."""
import sqlite3,sys
from pathlib import Path
if len(sys.argv)!=3:raise SystemExit("usage: python backup_db.py existing.sqlite3 backup.sqlite3")
src,dst=map(Path,sys.argv[1:])
if not src.is_file():raise SystemExit("Source database does not exist")
if dst.exists() or src.resolve()==dst.resolve():raise SystemExit("Backup destination already exists")
with sqlite3.connect(src.resolve().as_uri()+"?mode=ro",uri=True) as a, sqlite3.connect(dst) as b:
    a.backup(b)
    if b.execute("PRAGMA integrity_check").fetchone()[0]!="ok":raise SystemExit("Backup integrity failed")
print("OK: snapshot created and integrity verified")
