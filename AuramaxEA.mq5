//+------------------------------------------------------------------+
//|                                                   AuramaxEA.mq5  |
//|  EA AURAMAX - multi-profile Forex/BTC/Index Expert Advisor       |
//|  Profiles: SCALP, AGGRESSIVE SCALP, SWING                        |
//|  Pairs: XAUUSD, GBPUSD, EURUSD, GBPJPY, BTCUSD, USDJPY, DE30,    |
//|         USTECm, US30 (works on any symbol)                        |
//|  Requires an active license from ea-auramax.com.                 |
//|                                                                  |
//|  MT5 setup:                                                      |
//|   1. Copy to MQL5/Experts/AuramaxEA.mq5 (and Include/ files).   |
//|   2. Tools > Options > Expert Advisors > Allow WebRequest to     |
//|      the license server host (default api.ea-auramax.com).       |
//|   3. Attach to any of the supported charts.                      |
//+------------------------------------------------------------------+
#property copyright "EA Auramax"
#property version   "1.00"
#property strict
#property description "EA Auramax - licensed multi-profile trading system"

#include <Include/LicenseClient.mqh>
#include <Include/SignalEngine.mqh>
#include <Include/RiskManager.mqh>

//------------------------------------------------------------------
//  INPUTS
//------------------------------------------------------------------
input group "=== License ==="
input string InpLicenseKey       = "YOUR-LICENSE-KEY"; // License Key
input string InpServerURL        = "https://api.ea-auramax.com/api/license/verify"; // License server URL
input int    InpVerifyInterval   = 1800;               // Re-verify every (sec), min 30
input bool   InpRequireLicense   = true;               // Require license to trade

input group "=== Profile ==="
input EAProfile InpProfile = PROFILE_SCALP;            // Trading profile

input group "=== Signal Engine ==="
input int    InpFastEma      = 20;    // Fast EMA period
input int    InpSlowEma      = 50;    // Slow EMA period
input int    InpTrendEma     = 200;   // Trend EMA period
input int    InpRsiPeriod    = 14;    // RSI period
input int    InpAtrPeriod    = 14;    // ATR period
input string InpSessionStart = "";    // Session start (HH:MM) - empty = profile default
input string InpSessionEnd   = "";    // Session end (HH:MM) - empty = profile default
input bool   InpNewsFilter   = false; // Block trading around high-impact news

input group "=== Risk ==="
input double InpRiskPerTrade   = 1.0;  // Risk per trade (% of balance) 0.25-2
input double InpMaxDailyLoss   = 3.0;  // Max daily loss (%) 1-5
input double InpMaxDrawdown    = 10.0; // Max account drawdown (%) 5-15
input int    InpMaxPositions   = 1;    // Max simultaneous positions
input int    InpMaxPerSymbol   = 1;    // Max trades per symbol
input double InpMaxSpread      = 50;   // Max spread (points), 0 = unlimited
input bool   InpEmergencyStop  = false;// EMERGENCY KILL SWITCH: stop new trades

input group "=== TP/SL System ==="
input TPSLMode InpTPSLMode     = TPSL_ATR; // TP/SL mode
input double InpFixedSLPoints  = 300;  // Fixed SL (points) - FIXED mode
input double InpFixedTPPoints  = 600;  // Fixed TP (points) - FIXED mode
input double InpATRSLMult      = 1.5;  // SL = ATR * mult
input double InpATRTPMult      = 3.0;  // TP = ATR * mult
input double InpRR             = 2.0;  // Risk:Reward for TP (RR / ATR modes)
input double InpBreakEvenAtR   = 1.0;  // Move SL to break-even at this R (0=off)
input double InpPartialAtR     = 1.5;  // Partial close at this R (0=off)
input double InpPartialPercent = 50;   // Partial close amount (%)
input double InpTrailStartR    = 2.0;  // Activate trailing at this R (0=off)
input double InpTrailATRMult   = 1.0;  // Trailing distance (ATR mult)

input group "=== Behaviour ==="
input bool   InpShowStatus     = true; // Show on-chart status panel

//------------------------------------------------------------------
//  GLOBALS
//------------------------------------------------------------------
CLicenseClient  license;
CSignalEngine   signal;
CRiskManager    risk;

int   g_magic = 7470001;
bool  g_licenseOk = false;
bool  g_wasValid = false;
datetime g_lastBarTime = 0;
bool  g_firstTick = true;

//------------------------------------------------------------------
int OnInit()
{
   g_magic = 7470000 + (int)InpProfile;

   license.Init(InpLicenseKey, InpServerURL, InpVerifyInterval);
   signal.Configure(InpProfile, InpSessionStart, InpSessionEnd, InpNewsFilter,
                    InpFastEma, InpSlowEma, InpTrendEma, InpRsiPeriod, InpAtrPeriod);
   risk.Configure(InpRiskPerTrade, InpMaxDailyLoss, InpMaxDrawdown,
                  InpMaxPositions, InpMaxPerSymbol, InpMaxSpread, g_magic,
                  InpTPSLMode, InpFixedSLPoints, InpFixedTPPoints,
                  InpATRSLMult, InpATRTPMult, InpRR,
                  InpBreakEvenAtR, InpPartialAtR, InpPartialPercent,
                  InpTrailStartR, InpTrailATRMult);
   risk.Init();
   risk.EmergencyStop(InpEmergencyStop);

   // Initial license verification (blocking, once).
   g_licenseOk = license.Verify();
   g_wasValid = g_licenseOk;
   if(InpRequireLicense && !g_licenseOk)
      Print("[Auramax] License check failed: ", license.GetError());

   Print("[Auramax] Initialized on ", _Symbol, " profile=", ProfileName(InpProfile));
   return(INIT_SUCCEEDED);
}

//------------------------------------------------------------------
void OnDeinit(const int reason)
{
   Comment("");
}

//------------------------------------------------------------------
void OnTick()
{
   // Throttled re-verification of license in background.
   if(InpRequireLicense)
   {
      license.OnTickCheck();
      bool valid = license.IsValid();
      if(!valid && g_wasValid)
      {
         Print("[Auramax] License no longer valid: ", license.GetError());
         g_wasValid = false;
      }
      if(!g_licenseOk && valid) { g_licenseOk = true; g_wasValid = true; }
      g_licenseOk = valid;
   }

   // Block trading entirely if license required but invalid.
   if(InpRequireLicense && !g_licenseOk)
   {
      if(InpShowStatus) DrawPanel(false);
      return;
   }

   risk.OnNewDay();
   signal.OnNewBar();

   // Run lifecycle management on every tick for open positions.
   risk.ManageOpenPositions();

   // Detect new bar to evaluate signals once per bar (avoids re-entry spam).
   datetime curBarTime = iTime(_Symbol, _Period, 0);
   if(curBarTime != g_lastBarTime)
   {
      g_lastBarTime = curBarTime;
      EA_TradeSignal sig = signal.Evaluate(_Symbol);
      if(sig != SIGNAL_NONE)
         risk.TryOpen(_Symbol, sig, signal.GetAtr());
   }

   if(InpShowStatus) DrawPanel(true);
}

//------------------------------------------------------------------
void DrawPanel(const bool active)
{
   string ln = "\n";
   string status = active ? "ACTIVE" : "LICENSE INVALID";
   color c = active ? clrLime : clrTomato;
   string txt = "EA AURAMAX" + ln;
   txt += "Profile: " + ProfileName(InpProfile) + "   Status: ";
   txt += status + ln;
   txt += "Magic: " + IntegerToString(g_magic) + "  Stop: " +
          (risk.IsStopped() ? "ON" : "off") + ln;
   txt += StringFormat("Equity: %.2f   DD: %.2f%%\n", AccountInfoDouble(ACCOUNT_EQUITY),
                       risk.CurrentDrawdownPercent());
   txt += "License: " + (g_licenseOk ? "valid" : "invalid/checking");
   Comment(txt);
}

//------------------------------------------------------------------
string ProfileName(const EAProfile p)
{
   switch(p)
   {
      case PROFILE_SCALP: return "SCALP";
      case PROFILE_AGGRESSIVE_SCALP: return "AGGRESSIVE SCALP";
      case PROFILE_SWING: return "SWING";
   }
   return "?";
}
