import { redisClient } from "../config/redis.js";

const withTimeout = (p) =>
  Promise.race([p, new Promise((_, reject) => setTimeout(() => reject(new Error("redis timeout")), 500))]);

// Access tokens outlive a token_version bump, so remember the minimum valid version (24h >= any access TTL).
export const markTokenVersion = async (userId, version) => {
  try {
    await redisClient.set(`tv:${userId}`, String(version), "EX", 86400);
  } catch (err) {
    console.error("Failed to record token version:", err.message);
  }
};

// shortcut: fails open when Redis is down (same as the old blacklist check); make it fail closed once Redis is mandatory.
export const isAccessRevoked = async (token, decoded) => {
  try {
    const [blacklisted, minVersion] = await withTimeout(
      Promise.all([redisClient.get(`bl:${token}`), redisClient.get(`tv:${decoded.id}`)]),
    );
    return Boolean(blacklisted) || (minVersion !== null && Number(decoded.tokenVersion ?? 0) < Number(minVersion));
  } catch {
    return false;
  }
};
