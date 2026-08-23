import crypto from "crypto";

const NOWPAYMENTS_API = "https://api.nowpayments.io/v1";

// Creates a NowPayments invoice and returns the deposit address the client
// sends USDT to. Requires CRYPTO_API_KEY (NowPayments API key). If no key is
// configured we fall back to a placeholder address so the flow can still be
// tested end-to-end in dev.
export async function createNowPaymentsPayment(args: {
  priceUsd: number;     // price in USD
  orderId: string;      // our correlation id (returned in the IPN webhook)
  payCurrency?: string; // e.g. "usdt"
}): Promise<{
  paymentId: string;
  address: string;
  network: string;
  asset: string;
  status: string;
}> {
  const apiKey = process.env.CRYPTO_API_KEY;
  const payCurrency = args.payCurrency || "usdt";

  if (!apiKey) {
    // DEV fallback: fake address (matches previous stub behaviour).
    const rand = crypto.randomBytes(8).toString("hex");
    return {
      paymentId: `dev-${rand}`,
      address: "0x" + crypto.randomBytes(20).toString("hex"),
      network: "ERC20",
      asset: payCurrency.toUpperCase(),
      status: "waiting",
    };
  }

  const res = await fetch(`${NOWPAYMENTS_API}/payment`, {
    method: "POST",
    headers: {
      "x-api-key": apiKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      price_amount: args.priceUsd,
      price_currency: "usd",
      pay_currency: payCurrency,
      order_id: args.orderId,
      ipn_callback_url: process.env.NEXT_PUBLIC_APP_URL
        ? `${process.env.NEXT_PUBLIC_APP_URL}/api/webhooks/crypto`
        : undefined,
    }),
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`nowpayments_error_${res.status}: ${text}`);
  }
  const data = await res.json();
  return {
    paymentId: String(data.payment_id),
    address: data.pay_address,
    network: data.pay_currency?.toUpperCase() || payCurrency.toUpperCase(),
    asset: data.pay_currency?.toUpperCase() || payCurrency.toUpperCase(),
    status: data.payment_status || "waiting",
  };
}

// NowPayments IPN webhook signs the RAW request body with HMAC-SHA512 using
// the IPN secret. Verify before trusting any confirmation.
export function verifyNowPaymentsSignature(rawBody: string, signature: string): boolean {
  const secret = process.env.CRYPTO_PROVIDER_SECRET || "";
  if (!secret) return false;
  const expected = crypto
    .createHmac("sha512", secret)
    .update(rawBody, "utf8")
    .digest("hex");
  try {
    return crypto.timingSafeEqual(
      Buffer.from(expected),
      Buffer.from(signature)
    );
  } catch {
    return false;
  }
}
