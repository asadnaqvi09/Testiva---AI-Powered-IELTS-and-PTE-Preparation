import Joi from "joi";

// Redirect URLs are never accepted from clients (open-redirect risk); the server builds them.
export const createCheckoutSchema = Joi.object({
  plan: Joi.string().valid("basic_ielts", "basic_pte", "premium").required(),
});

export const confirmSchema = Joi.object({
  session_id: Joi.string().trim().max(200),
  tracker: Joi.string().trim().max(200),
  order_id: Joi.string().guid({ version: ["uuidv4", "uuidv5"] }),
}).or("session_id", "tracker", "order_id");
