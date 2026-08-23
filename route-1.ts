import { NextRequest, NextResponse } from "next/server";
import { prisma } from "@/lib/prisma";
import { issueLicense } from "@/lib/issueLicense";
import { verifyNowPaymentsSignature } from "@/lib/crypto";

// POST /api/webhooks/crypto  (NowPayments IPN)
// The crypto payment provider calls this when the client's USDT payment is
// confirmed on-chain. We verify the HMAC signature, match the pending payment
// intent by order_id, then activate the subscription + issue the license via
// the same issueLicense() helper the Stripe webhook uses.
export async function POST(req: NextRequest) {
  const rawBody = await req.text();
  const signature = req.headers.get("x-nowpayments-sig") || "";

  if (!verifyNowPaymentsSignature(rawBody, signature)) {
    return NextResponse.json({ error: "invalid_signature" }, { status: 401 });
  }

  let body: any;
  try {
    body = JSON.parse(rawBody);
  } catch {
    return NextResponse.json({ error: "bad_json" }, { status: 400 });
  }

  // NowPayments statuses: "waiting" -> "confirming" -> "partially_paid" | "finished"
  if (body.payment_status !== "finished") {
    // Not fully paid yet — acknowledge and wait for the confirmation event.
    return NextResponse.json({ received: true });
  }

  const orderId = String(body.order_id || "");
  const paymentId = String(body.payment_id || "");
  if (!orderId) {
    return NextResponse.json({ error: "missing_order_id" }, { status: 400 });
  }

  // Find the pending crypto payment intent we created in /api/subscribe.
  const intent = await prisma.payment.findFirst({
    where: {
      method: "crypto",
      status: "PENDING",
      providerTx: orderId, // order_id acts as the correlation id
    },
  });
  if (!intent) {
    // Already processed, or unknown — treat as idempotent success.
    return NextResponse.json({ received: true });
  }

  const strategyId = intent.strategyId!;
  const clientId = intent.clientId;
  const mentorId = intent.mentorId;

  const strategy = await prisma.strategy.findUnique({ where: { id: strategyId } });
  if (!strategy) {
    return NextResponse.json({ error: "strategy_not_found" }, { status: 404 });
  }

  // Activate the subscription + create license + record completed payment.
  await issueLicense({
    strategyId,
    clientId,
    mentorId,
    method: "crypto",
    amountUsd: Number(intent.amountUsd),
    billingCycle: strategy.billingCycle,
    cryptoNetwork: intent.cryptoNetwork || undefined,
    cryptoAddress: intent.cryptoAddress || undefined,
    cryptoAmount: intent.cryptoAmount || undefined,
    providerTx: paymentId,
  });

  // Mark the original pending intent as matched (idempotency guard above
  // prevents reprocessing). The authoritative COMPLETED payment + subscription
  // were created by issueLicense().
  await prisma.payment.update({
    where: { id: intent.id },
    data: { status: "COMPLETED", providerTx: paymentId },
  });

  return NextResponse.json({ received: true });
}
