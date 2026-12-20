import { loadEnv } from "../config/env.js";
import { runMigrations } from "./migrations.js";
import { closeDatabase, openDatabase } from "./sqlite.js";

const env = loadEnv();
const database = openDatabase(env.DATABASE_PATH);
const result = runMigrations(database);

console.log(JSON.stringify({ event: "database_migrated", applied: result.applied }));
await closeDatabase(database);
