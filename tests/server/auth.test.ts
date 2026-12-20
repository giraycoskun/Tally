import { afterEach, beforeEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildServer } from "../../src/server/app.js";
import { normalizeUsername, validateSyncCode } from "../../src/server/auth/credentials.js";
import { runMigrations } from "../../src/server/db/migrations.js";
import { closeDatabase, openDatabase, type DatabaseHandle } from "../../src/server/db/sqlite.js";

describe("auth", () => {
  let database: DatabaseHandle;
  let app: FastifyInstance;

  beforeEach(() => {
    database = openDatabase(":memory:");
    runMigrations(database);
    app = buildServer({ database, logger: false, sessionDays: 60 });
  });

  afterEach(async () => {
    await app.close();
    await closeDatabase(database);
  });

  it("normalizes usernames conservatively", () => {
    expect(normalizeUsername(" Giray ")).toBe("giray");
  });

  it("registers a user, returns a sync code once, and does not store the raw code", async () => {
    const response = await app.inject({
      method: "POST",
      url: "/api/auth/register",
      payload: {
        username: "Giray",
        deviceId: "11111111-1111-4111-8111-111111111111",
        deviceName: "MacBook"
      }
    });

    expect(response.statusCode).toBe(201);
    const body = response.json();
    expect(body.user.username).toBe("giray");
    expect(validateSyncCode(body.syncCode)).toBe(true);
    expect(body.session.token).toMatch(/^[0-9ABCDEFGHJKMNPQRSTVWXYZ]+$/);

    const user = await database.db.selectFrom("users").selectAll().where("id", "=", body.user.id).executeTakeFirstOrThrow();
    expect(user.sync_code_hash).not.toContain(body.syncCode);
    expect(user.sync_code_hash).toContain("$argon2id$");
  });

  it("rejects duplicate usernames case-insensitively", async () => {
    const payload = { username: "giray", deviceId: "11111111-1111-4111-8111-111111111111" };
    expect((await app.inject({ method: "POST", url: "/api/auth/register", payload })).statusCode).toBe(201);
    expect((await app.inject({ method: "POST", url: "/api/auth/register", payload: { ...payload, username: "GIRAY" } })).statusCode).toBe(409);
  });

  it("returns 409 when concurrent registrations race on the same username", async () => {
    const deviceId = "11111111-1111-4111-8111-111111111111";
    const responses = await Promise.all([
      app.inject({ method: "POST", url: "/api/auth/register", payload: { username: "race", deviceId } }),
      app.inject({ method: "POST", url: "/api/auth/register", payload: { username: "RACE", deviceId } })
    ]);

    const statuses = responses.map((response) => response.statusCode).sort();
    expect(statuses).toEqual([201, 409]);
    const users = await database.db.selectFrom("users").selectAll().where("normalized_username", "=", "race").execute();
    expect(users).toHaveLength(1);
  });

  it("logs in with username plus sync code and supports authenticated session operations", async () => {
    const registered = (await app.inject({
      method: "POST",
      url: "/api/auth/register",
      payload: { username: "giray", deviceId: "11111111-1111-4111-8111-111111111111" }
    })).json();

    const wrongCode = `${registered.syncCode.slice(0, -1)}${registered.syncCode.endsWith("A") ? "B" : "A"}`;
    expect((await app.inject({
      method: "POST",
      url: "/api/auth/login",
      payload: {
        username: "giray",
        syncCode: wrongCode,
        deviceId: "22222222-2222-4222-8222-222222222222"
      }
    })).statusCode).toBe(401);

    const login = await app.inject({
      method: "POST",
      url: "/api/auth/login",
      payload: {
        username: "GIRAY",
        syncCode: registered.syncCode,
        deviceId: "22222222-2222-4222-8222-222222222222",
        deviceName: "iPhone"
      }
    });
    expect(login.statusCode).toBe(200);

    const token = login.json().session.token;
    const sessions = await app.inject({
      method: "GET",
      url: "/api/auth/sessions",
      headers: { authorization: `Bearer ${token}` }
    });
    expect(sessions.statusCode).toBe(200);
    expect(sessions.json().sessions.length).toBe(2);

    const logout = await app.inject({
      method: "POST",
      url: "/api/auth/logout",
      headers: { authorization: `Bearer ${token}` },
      payload: {}
    });
    expect(logout.statusCode).toBe(200);

    const afterLogout = await app.inject({
      method: "GET",
      url: "/api/auth/sessions",
      headers: { authorization: `Bearer ${token}` }
    });
    expect(afterLogout.statusCode).toBe(401);
  });
});
