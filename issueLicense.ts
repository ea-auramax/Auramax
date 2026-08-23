import { prisma } from "@/lib/prisma";
import { generateLicenseKey } from "@/lib/license";

// Shared helper used by BOTH payment webhooks (Stripe + crypto).
// Given a confirmed payment for a strategy, it atomically:
//   1. Creates the ACTIVE Subscription
//   2. Creates the ACTIVE License (with the client's key)
//   3. Records the COMPLETED Payment
// Returns the created { subscription, licenseKey } or throws on failure.
export async function issueLicense(args: {
  strategyId: string;
  clientId: string;
  mentorId: string;
  method: "stripe" | "crypto";
  amountUsd: number;
  billingCycle: string;
  // provider-specific identifiers (optional)
  stripeSubId?: string;
  stripePaymentIntentId?: string;
  cryptoNetwork?: string;
  cryptoAddress?: string;
  cryptoAmount?: number;
  providerTx?: string;
}): Promise<{ subscriptionId: string; licenseKey: string }> {
  const now = new Date();
  const renews = billingRenew(args.billingCycle);
  const strategyId = args.strategyId;
  const clientId = args.clientId;

  // Run in a transaction so a partial failure can't leave a half-active account.
  const result = await prisma.$transaction(async (tx) => {
    const subscription = await tx.subscription.create({
      data: {
        clientId,
        strategyId,
        mentorId: args.mentorId,
        status: "ACTIVE",
        priceUsd: args.amountUsd,
        billingCycle: args.billingCycle as any,
        paymentMethod: args.method,
        stripeSubId: args.stripeSubId,
        startsAt: now,
        renewsAt: renews,
      },
    });

    const licenseKey = generateLicenseKey(strategyId, clientId);
    await tx.license.create({
      data: {
        key: licenseKey,
        clientId,
        strategyId,
        subscriptionId: subscription.id,
        status: "ACTIVE",
        expiresAt: renews,
      },
    });

    await tx.payment.create({
      data: {
        subscriptionId: subscription.id,
        clientId,
        strategyId,
        mentorId: args.mentorId,
        amountUsd: args.amountUsd,
        method: args.method,
        status: "COMPLETED",
        stripePaymentIntentId: args.stripePaymentIntentId,
        cryptoNetwork: args.cryptoNetwork,
        cryptoAddress: args.cryptoAddress,
        cryptoAmount: args.cryptoAmount,
        providerTx: args.providerTx,
      },
    });

    return { subscriptionId: subscription.id, licenseKey };
  });

  return result;
}

// Convert a billing-cycle string into the renewal DateTime.
export function billingRenew(cycle: string): Date {
  const d = new Date();
  if (cycle === "YEARLY") d.setFullYear(d.getFullYear() + 1);
  else if (cycle === "QUARTERLY") d.setMonth(d.getMonth() + 3);
  else d.setMonth(d.getMonth() + 1);
  return d;
}
