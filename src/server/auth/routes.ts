import type { FastifyInstance, FastifyRequest } from "fastify";
import type { DatabaseHandle } from "../db/sqlite.js";
import type { RegistrationLimits } from "../app.js";
import { AuthError, authenticateToken, loginUser, registerUser, revokeSession } from "./service.js";
import { loginBodySchema, registerBodySchema } from "./schemas.js";

export interface AuthRouteOptions {
  database: DatabaseHandle;
  sessionDays: number;
  allowRegistration?: boolean;
  registrationLimits?: Partial<RegistrationLimits>;
}

const defaultRegistrationLimits: RegistrationLimits = {
  maxPerWindow: 10,
  windowMs: 60 * 60 * 1000,
  maxConcurrent: 2
};

function clientIp(request: FastifyRequest): string {
  // Fastify's request.ip only honors X-Forwarded-For for configured trusted proxies.
  return request.ip || "unknown";
}

function bearerToken(request: FastifyRequest): string | undefined {
  const header = request.headers.authorization;
  if (!header?.startsWith("Bearer ")) return undefined;
  return header.slice("Bearer ".length).trim();
}

function authErrorPayload(error: AuthError) {
  return { error: error.code === "duplicate_username" ? "username_unavailable" : error.code === "rate_limited" ? "rate_limited" : "authentication_failed" };
}

export async function registerAuthRoutes(app: FastifyInstance, options: AuthRouteOptions) {
  const allowRegistration = options.allowRegistration ?? true;
  const limits: RegistrationLimits = {
    ...defaultRegistrationLimits,
    ...options.registrationLimits
  };
  const registrationAttempts = new Map<string, number[]>();
  let activeRegistrations = 0;

  const consumeRegistrationAttempt = (ipAddress: string): boolean => {
    const now = Date.now();
    const windowStart = now - limits.windowMs;
    const recent = (registrationAttempts.get(ipAddress) ?? []).filter((timestamp) => timestamp > windowStart);
    if (recent.length >= limits.maxPerWindow) {
      registrationAttempts.set(ipAddress, recent);
      return false;
    }
    recent.push(now);
    registrationAttempts.set(ipAddress, recent);
    if (registrationAttempts.size > 1024) {
      for (const [ip, timestamps] of registrationAttempts) {
        if (timestamps.every((timestamp) => timestamp <= windowStart)) {
          registrationAttempts.delete(ip);
        }
      }
    }
    return true;
  };

  app.post("/api/auth/register", async (request, reply) => {
    if (!allowRegistration) return reply.status(403).send({ error: "registration_disabled" });
    const parsed = registerBodySchema.safeParse(request.body);
    if (!parsed.success) return reply.status(400).send({ error: "invalid_request" });
    if (activeRegistrations >= limits.maxConcurrent) {
      return reply.status(429).send({ error: "rate_limited" });
    }
    if (!consumeRegistrationAttempt(clientIp(request))) {
      return reply.status(429).send({ error: "rate_limited" });
    }
    activeRegistrations += 1;
    try {
      const result = await registerUser(options.database, parsed.data, options.sessionDays);
      request.log.info({ userId: result.user.id }, "user registered");
      return reply.status(201).send(result);
    } catch (error) {
      if (error instanceof AuthError) return reply.status(error.statusCode).send(authErrorPayload(error));
      throw error;
    } finally {
      activeRegistrations -= 1;
    }
  });

  app.post("/api/auth/login", async (request, reply) => {
    const parsed = loginBodySchema.safeParse(request.body);
    if (!parsed.success) return reply.status(400).send({ error: "invalid_request" });
    try {
      const result = await loginUser(options.database, parsed.data, options.sessionDays, clientIp(request));
      request.log.info({ userId: result.user.id }, "login succeeded");
      return result;
    } catch (error) {
      if (error instanceof AuthError) {
        request.log.warn({ username: parsed.data.username, reason: error.code }, "login failed");
        return reply.status(error.statusCode).send(authErrorPayload(error));
      }
      throw error;
    }
  });

  app.post("/api/auth/logout", async (request, reply) => {
    const token = bearerToken(request);
    if (!token) return reply.status(401).send({ error: "authentication_failed" });
    try {
      const auth = await authenticateToken(options.database, token);
      await revokeSession(options.database, auth.session.id, auth.user.id);
      return { ok: true };
    } catch (error) {
      if (error instanceof AuthError) return reply.status(error.statusCode).send(authErrorPayload(error));
      throw error;
    }
  });

  app.get("/api/auth/sessions", async (request, reply) => {
    const token = bearerToken(request);
    if (!token) return reply.status(401).send({ error: "authentication_failed" });
    try {
      const auth = await authenticateToken(options.database, token);
      const sessions = await options.database.db
        .selectFrom("sessions")
        .select(["id", "device_id", "device_name", "created_at", "last_used_at", "expires_at", "revoked_at"])
        .where("user_id", "=", auth.user.id)
        .orderBy("last_used_at", "desc")
        .execute();
      return { sessions, currentSessionId: auth.session.id };
    } catch (error) {
      if (error instanceof AuthError) return reply.status(error.statusCode).send(authErrorPayload(error));
      throw error;
    }
  });

  app.delete("/api/auth/sessions/:id", async (request, reply) => {
    const token = bearerToken(request);
    if (!token) return reply.status(401).send({ error: "authentication_failed" });
    try {
      const auth = await authenticateToken(options.database, token);
      const sessionId = (request.params as { id: string }).id;
      await revokeSession(options.database, sessionId, auth.user.id);
      return { ok: true };
    } catch (error) {
      if (error instanceof AuthError) return reply.status(error.statusCode).send(authErrorPayload(error));
      throw error;
    }
  });
}
