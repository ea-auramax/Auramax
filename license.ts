import crypto from "crypto";

// Generates a license key: AURAMAX-XXXX-XXXX-XXXX-XXXX
// The embedded payload lets the server verify without a DB lookup in
// high-frequency cases, but we always cross-check the DB for status.
export function generateLicenseKey(strategyId: string, clientId: string): string {
  const rand = crypto.randomBytes(8).toString("hex").toUpperCase();
  const raw = `${strategyId.slice(0, 4)}-${clientId.slice(0, 4)}-${rand}`;
  return `AURAMAX-${raw.match(/.{1,4}/g)!.join("-")}`;
}

// Signed activation token so the EA cannot simply replay another user's key.
// HMAC over key + strategyId using a server-side secret.
export function signActivation(key: string, strategyId: string): string {
  return crypto
    .createHmac("sha256", process.env.LICENSE_HMAC_SECRET || "auramax-hmac")
    .update(`${key}:${strategyId}`)
    .digest("hex");
}

export function verifyActivation(key: string, strategyId: string, token: string): boolean {
  const expected = signActivation(key, strategyId);
  // constant-time compare
  return crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(token));
}

// Random crypto payment address placeholder generated per invoice.
// In production, connect to Coinbase Commerce / Binance Pay / NowPayments
// to get a real deposit address and watch for the on-chain confirmation.
export function generateCryptoPayment(): {
  address: string;
  network: string;
  asset: string;
} {
  const networks = ["BEP20", "ERC20", "TRC20"];
  const net = networks[crypto.randomInt(0, networks.length)];
  const asset = net === "TRC20" ? "USDT" : "USDT";
  // NOTE: replace with your provider's real address generation.
  const addr =
    net === "TRC20"
      ? "T" + crypto.randomBytes(16).toString("hex").toUpperCase()
      : "0x" + crypto.randomBytes(20).toString("hex");
  return { address: addr, network: net, asset };
}
