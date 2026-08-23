import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "EA Auramax — Licensed Forex Expert Advisors",
  description:
    "EA Auramax is a licensing platform where mentors publish MT5 strategies (scalp, aggressive scalp, swing) and clients subscribe to get a license key.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <nav className="topnav">
          <a href="/" className="brand">⚡ EA AURAMAX</a>
          <div className="navlinks">
            <a href="/">Marketplace</a>
            <a href="/mentor">Mentor</a>
            <a href="/client">My Account</a>
            <a href="/login">Login</a>
          </div>
        </nav>
        <main>{children}</main>
      </body>
    </html>
  );
}
