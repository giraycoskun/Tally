import { readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import type { DatabaseHandle } from "./sqlite.js";

export interface MigrationResult {
  applied: string[];
}

export function runMigrations(handle: DatabaseHandle, migrationsDir = resolve(process.cwd(), "src/server/migrations")): MigrationResult {
  handle.sqlite.exec(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      id TEXT PRIMARY KEY,
      applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
    );
  `);

  const files = readdirSync(migrationsDir)
    .filter((file) => file.endsWith(".sql"))
    .sort();
  const applied: string[] = [];
  const alreadyApplied = new Set(
    handle.sqlite.prepare("SELECT id FROM schema_migrations").all().map((row) => (row as { id: string }).id)
  );

  const apply = handle.sqlite.transaction((file: string) => {
    const sql = readFileSync(join(migrationsDir, file), "utf8");
    handle.sqlite.exec(sql);
    handle.sqlite.prepare("INSERT INTO schema_migrations (id) VALUES (?)").run(file);
  });

  for (const file of files) {
    if (alreadyApplied.has(file)) continue;
    apply(file);
    applied.push(file);
  }

  return { applied };
}
