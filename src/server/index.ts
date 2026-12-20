import { loadEnv } from "./config/env.js";
import { buildServer } from "./app.js";
import { runMigrations } from "./db/migrations.js";
import { closeDatabase, openDatabase } from "./db/sqlite.js";

const env = loadEnv();
const database = openDatabase(env.DATABASE_PATH);
const migrations = runMigrations(database);
const trustProxy = env.TRUST_PROXY.split(",").map((entry) => entry.trim()).filter(Boolean);
const app = buildServer({
  database,
  sessionDays: env.SESSION_DAYS,
  allowRegistration: env.ALLOW_REGISTRATION,
  trustProxy: trustProxy.length ? trustProxy : false,
  logger: {
    level: env.LOG_LEVEL
  }
});

app.log.info({ appliedMigrations: migrations.applied }, "database migrated");

async function shutdown() {
  app.log.info("server shutting down");
  await app.close();
  await closeDatabase(database);
}

process.on("SIGINT", () => {
  void shutdown().then(() => process.exit(0));
});

process.on("SIGTERM", () => {
  void shutdown().then(() => process.exit(0));
});

await app.listen({ host: env.HOST, port: env.PORT });
