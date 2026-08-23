import Stripe from "stripe";

let stripe: Stripe | null = null;
if (process.env.STRIPE_SECRET_KEY) {
  stripe = new Stripe(process.env.STRIPE_SECRET_KEY);
}

// Creates a Stripe Checkout session for a subscription. On successful payment
// the webhook (/api/webhooks/stripe) creates the Subscription + License.
export async function createStripeCheckoutSession(args: {
  strategyId: string;
  clientId: string;
  mentorId: string;
  priceUsd: number;
  billingCycle: string;
  successUrl: string;
  cancelUrl: string;
}): Promise<string> {
  if (!stripe) throw new Error("stripe_not_configured");

  const session = await stripe.checkout.sessions.create({
    mode: "subscription",
    line_items: [
      {
        quantity: 1,
        price_data: {
          currency: "usd",
          product_data: {
            name: `EA Auramax Strategy Subscription`,
            description: `Mentor ${args.mentorId}`,
          },
          recurring: {
            interval:
              args.billingCycle === "YEARLY"
                ? "year"
                : args.billingCycle === "QUARTERLY"
                ? "month"
                : "month",
            interval_count: args.billingCycle === "QUARTERLY" ? 3 : 1,
          },
          unit_amount: Math.round(args.priceUsd * 100),
        },
      },
    ],
    metadata: {
      strategyId: args.strategyId,
      clientId: args.clientId,
      mentorId: args.mentorId,
    },
    success_url: args.successUrl,
    cancel_url: args.cancelUrl,
  });
  return session.url!;
}
