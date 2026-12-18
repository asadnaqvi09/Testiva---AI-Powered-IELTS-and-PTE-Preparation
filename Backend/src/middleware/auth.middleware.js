import { verifyAccessToken } from "../utils/jwt.js";
import { isAccessRevoked } from "../utils/tokenRevocation.js";

export const authenticate = async (req, res, next) => {
  try {
    const authHeader = req.headers.authorization;
    if (!authHeader?.startsWith("Bearer ")) {
      return res.status(401).json({
        success: false,
        message: "Access token required",
      });
    }
    const token = authHeader.split(" ")[1];
    const decoded = verifyAccessToken(token);
    if (await isAccessRevoked(token, decoded)) {
      return res.status(401).json({
        success: false,
        message: "Token revoked",
      });
    }
    req.token = token;
    req.user = {
      id: decoded.id,
      role: decoded.role,
      subscription: decoded.subscription ?? "free",
      tokenVersion: decoded.tokenVersion ?? 0,
      preference: decoded.preference ?? null,
      unlocked_exam: decoded.unlocked_exam ?? null,
    };
    next();
  } catch {
    return res.status(401).json({
      success: false,
      message: "Invalid or expired token",
    });
  }
};