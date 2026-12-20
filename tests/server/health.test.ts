import { afterEach, beforeEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildServer } from "../../src/server/app.js";
import { runMigrations } from "../../src/server/db/migrations.js";
import { closeDatabase, openDatabase, type DatabaseHandle } from "../../src/server/db/sqlite.js";

describe("health endpoint", () => {
  let database: DatabaseHandle;
  let app: FastifyInstance;

  beforeEach(() => {
    database = openDatabase(":memory:");
    runMigrations(database);
    app = buildServer({ database, logger: false });
  });

  afterEach(async () => {
    if (app) await app.close();
    if (database) await closeDatabase(database);
  });

  it("reports server and database health", async () => {
    const response = await app.inject({ method: "GET", url: "/api/health" });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toEqual({ ok: true, database: "ok" });
  });
});
