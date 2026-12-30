import Fastify, { type FastifyInstance } from "fastify";
import type { DatabaseHandle } from "./db/sqlite.js";
import { registerAuthRoutes } from "./auth/routes.js";
import { registerSyncRoutes } from "./sync/routes.js";

export interface RegistrationLimits {
  maxPerWindow: number;
  windowMs: number;
  maxConcurrent: number;
}

export interface BuildServerOptions {
  database: DatabaseHandle;
  sessionDays?: number;
  logger?: boolean | object;
  allowRegistration?: boolean;
  registrationLimits?: Partial<RegistrationLimits>;
  trustProxy?: boolean | string | string[];
}

export function buildServer(options: BuildServerOptions): FastifyInstance {
  const app = Fastify({
    logger: options.logger ?? true,
    trustProxy: options.trustProxy ?? false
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
    sessionDays: options.sessionDays ?? 60,
    allowRegistration: options.allowRegistration ?? true,
    registrationLimits: options.registrationLimits
  });
  void registerSyncRoutes(app, { database: options.database });

  return app;
}
