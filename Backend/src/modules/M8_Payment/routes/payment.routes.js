import express from "express";
import { authenticate } from "../../../middleware/auth.middleware.js";
import { authorizeRoles } from "../../../middleware/role.middleware.js";
import * as paymentController from "../controller/payment.controller.js";

const router = express.Router();

// Public landing pages Safepay redirects the browser to (no data, no auth)
router.get("/return", paymentController.paymentReturnPage);
router.get("/cancel", paymentController.paymentCancelPage);

router.get("/plans", authenticate, paymentController.listPlans);
router.post("/checkout", authenticate, paymentController.createCheckoutSession);
router.get("/confirm", authenticate, paymentController.confirmCheckoutSession);
router.post("/confirm", authenticate, paymentController.confirmCheckoutSession);
router.get("/me", authenticate, paymentController.getMyEntitlements);
router.get("/invoices", authenticate, paymentController.listMyInvoices);

// Admin refund (email-based process: admin verifies the request, then refunds)
router.get("/admin/:id/refund-preview", authenticate, authorizeRoles("admin"), paymentController.adminRefundPreview);
router.post("/admin/:id/refund", authenticate, authorizeRoles("admin"), paymentController.adminRefundPayment);

export default router;
