import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import SQLite from "better-sqlite3";
import { Kysely, SqliteDialect } from "kysely";
import type { ServerDatabase } from "./schema.js";

export interface DatabaseHandle {
  sqlite: SQLite.Database;
  db: Kysely<ServerDatabase>;
}

export function openDatabase(databasePath: string): DatabaseHandle {
  if (databasePath !== ":memory:") {
    mkdirSync(dirname(databasePath), { recursive: true });
  }

  const sqlite = new SQLite(databasePath);
  sqlite.pragma("journal_mode = WAL");
  sqlite.pragma("foreign_keys = ON");
  sqlite.pragma("busy_timeout = 5000");

  const db = new Kysely<ServerDatabase>({
    dialect: new SqliteDialect({ database: sqlite })
  });

  return { sqlite, db };
}

export async function closeDatabase(handle: DatabaseHandle): Promise<void> {
  await handle.db.destroy();
  handle.sqlite.close();
}
