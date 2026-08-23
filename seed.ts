import { PrismaClient } from "@prisma/client";
import { hashPassword } from "../src/lib/auth";
import { generateLicenseKey } from "../src/lib/license";

const prisma = new PrismaClient();

async function main() {
  // Demo mentor
  const mentorUser = await prisma.user.upsert({
    where: { email: "mentor@auramax.demo" },
    update: {},
    create: {
      email: "mentor@auramax.demo",
      passwordHash: await hashPassword("password123"),
      name: "Alpha Mentor",
      role: "MENTOR",
    },
  });

  const mentor = await prisma.mentorProfile.upsert({
    where: { userId: mentorUser.id },
    update: { isApproved: true },
    create: {
      userId: mentorUser.id,
      displayName: "Alpha Mentor",
      handle: "alpha-mentor",
      isApproved: true,
    },
  });

  const strategy = await prisma.strategy.upsert({
    where: { id: "demo-swing-gold" },
    update: { isPublished: true, isActive: true },
    create: {
      id: "demo-swing-gold",
      mentorId: mentor.id,
      name: "Auramax Gold Swing",
      description: "H4 trend-following swing on XAUUSD with ATR trailing.",
      instruments: ["XAUUSD"],
      profile: "SWING",
      isPublished: true,
      priceUsd: 59.99,
      tpslMode: "ATR",
      rr: 2.5,
      trailStartR: 2.0,
      maxPositions: 1,
      maxDailyLoss: 3,
      maxDrawdown: 10,
    },
  });

  // Demo client + license
  const clientUser = await prisma.user.upsert({
    where: { email: "client@auramax.demo" },
    update: {},
    create: {
      email: "client@auramax.demo",
      passwordHash: await hashPassword("password123"),
      name: "Demo Client",
      role: "CLIENT",
    },
  });

  const existingSub = await prisma.subscription.findFirst({
    where: { clientId: clientUser.id, strategyId: strategy.id },
  });
  if (!existingSub) {
    const renews = new Date(); renews.setMonth(renews.getMonth() + 1);
    const sub = await prisma.subscription.create({
      data: {
        clientId: clientUser.id,
        strategyId: strategy.id,
        mentorId: mentor.id,
        status: "ACTIVE",
        priceUsd: strategy.priceUsd,
        billingCycle: "MONTHLY",
        paymentMethod: "crypto",
        startsAt: new Date(),
        renewsAt: renews,
      },
    });
    await prisma.license.create({
      data: {
        key: generateLicenseKey(strategy.id, clientUser.id),
        clientId: clientUser.id,
        strategyId: strategy.id,
        subscriptionId: sub.id,
        status: "ACTIVE",
        expiresAt: renews,
      },
    });
  }

  console.log("Seeded: mentor + strategy + client + license. Logins:");
  console.log("  mentor@auramax.demo / password123  (Mentor)");
  console.log("  client@auramax.demo / password123  (Client)");
}

main().finally(() => prisma.$disconnect());
