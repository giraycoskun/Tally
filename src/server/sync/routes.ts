import type { FastifyInstance, FastifyRequest } from "fastify";
import type { DatabaseHandle } from "../db/sqlite.js";
import { AuthError, authenticateToken } from "../auth/service.js";
import { syncBodySchema } from "./schemas.js";
import { syncRecords } from "./service.js";

function bearerToken(request: FastifyRequest): string | undefined {
  const header = request.headers.authorization;
  if (!header?.startsWith("Bearer ")) return undefined;
  return header.slice("Bearer ".length).trim();
}

export async function registerSyncRoutes(app: FastifyInstance, options: { database: DatabaseHandle }) {
  app.post("/api/sync", { bodyLimit: 8 * 1024 * 1024 }, async (request, reply) => {
    const token = bearerToken(request);
    if (!token) return reply.status(401).send({ error: "authentication_failed" });
    const parsed = syncBodySchema.safeParse(request.body);
    if (!parsed.success) return reply.status(400).send({ error: "invalid_request" });
    try {
      const auth = await authenticateToken(options.database, token);
      const result = await syncRecords(options.database, auth.user.id, parsed.data);
      return result;
    } catch (error) {
      if (error instanceof AuthError) return reply.status(error.statusCode).send({ error: "authentication_failed" });
      throw error;
    }
  });
}
