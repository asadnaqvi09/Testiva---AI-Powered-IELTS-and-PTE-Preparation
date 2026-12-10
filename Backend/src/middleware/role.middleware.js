export const authorizeRoles = (...allowedRoles) => {
  return (req, res, next) => {
    if (!req.user) {
      return res.status(401).json({ success: false, message: "Unauthorized" });
    }
    // Normalize role — missing/legacy tokens default to student "user"
    const role = String(req.user.role || "user").toLowerCase().trim();
    const allowed = allowedRoles.map((r) => String(r).toLowerCase().trim());
    if (!allowed.includes(role)) {
      return res.status(403).json({ success: false, message: "Access denied" });
    }
    next();
  };
};