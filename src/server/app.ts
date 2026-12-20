import Fastify, { type FastifyInstance } from "fastify";
import type { DatabaseHandle } from "./db/sqlite.js";
import { registerAuthRoutes } from "./auth/routes.js";

export interface BuildServerOptions {
  database: DatabaseHandle;
  sessionDays?: number;
  logger?: boolean | object;
}

export function buildServer(options: BuildServerOptions): FastifyInstance {
  const app = Fastify({
    logger: options.logger ?? true
  });

  app.get("/api/health", async () => {
    const row = await options.database.db
      .selectFrom("app_metadata")
      .select(["key", "value"])
      .where("key", "=", "schema")
      .executeTakeFirst();

    return {
      ok: true,
      database: row?.value === "foundation" ? "ok" : "unknown"
    };
  });

  void registerAuthRoutes(app, {
    database: options.database,
    sessionDays: options.sessionDays ?? 60
  });

  return app;
}
