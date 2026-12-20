import { z } from "zod";
import { normalizeSyncCode, normalizeUsername, validateNormalizedUsername, validateSyncCode } from "./credentials.js";

export const authBodySchema = z.object({
  username: z.string().trim().min(3).max(32).transform(normalizeUsername).refine(validateNormalizedUsername, {
    message: "Username must be 3-32 lowercase letters, numbers, or underscores and start with a letter or number."
  }),
  deviceId: z.string().uuid(),
  deviceName: z.string().trim().min(1).max(80).optional()
});

export const registerBodySchema = authBodySchema;

export const loginBodySchema = authBodySchema.extend({
  syncCode: z.string().transform(normalizeSyncCode).refine(validateSyncCode, {
    message: "Invalid sync code format."
  })
});

export type RegisterBody = z.infer<typeof registerBodySchema>;
export type LoginBody = z.infer<typeof loginBodySchema>;
