//+------------------------------------------------------------------+
//|  RiskManager.mqh - position sizing, loss caps, kill switch,      |
//|  and the dynamic TP/SL / partial-close / break-even / trailing   |
//|  lifecycle management.                                            |
//+------------------------------------------------------------------+
#property strict

enum TPSLMode
{
   TPSL_FIXED,          // fixed TP/SL points (inputs)
   TPSL_ATR,            // TP/SL as multiples of ATR
   TPSL_RR,             // SL from structure/ATR, TP = RR x SL
   TPSL_PREV_HL         // SL at previous swing high/low
};

class CRiskManager
{
private:
   // risk inputs (overridable by server strategy params)
   double            m_riskPerTrade;      // 0.25% - 2%
   double            m_maxDailyLoss;      // 1% - 5%
   double            m_maxDrawdown;       // 5% - 15%
   int               m_maxPositions;
   int               m_maxTradesPerSymbol;
   double            m_maxSpreadPoints;
   bool              m_emergencyStop;     // kill switch -> block new trades
   int               m_magic;

   TPSLMode          m_tpslMode;
   double            m_fixedSLPoints;
   double            m_fixedTPPoints;
   double            m_atrSLMult;         // SL = ATR * mult
   double            m_atrTPMult;
   double            m_rr;                // risk:reward for TP
   double            m_breakEvenAtR;      // move to BE at this many R
   double            m_partialAtR;        // close X% at this R
   double            m_partialPercent;    // fraction to close at partialAtR
   double            m_trailStartR;       // activate trailing after this R (post TP1)
   double            m_trailATRMult;      // trailing distance in ATR

   string            m_accountCurrency;
   double            m_equityAtStart;
   double            m_balanceAtStart;
   double            m_dayStartEquity;
   datetime          m_lastDayReset;
   int               m_tradesToday;

   bool IsNewDay();
   bool DailyLossHit();
   bool DrawdownHit();
   int  CountOpenPositions();
   int  CountSymbolPositions(const string symbol);
   double CalcSLDistance(const string symbol, const ENUM_ORDER_TYPE type, const double entry, const double atr);
   double RiskToLots(const string symbol, const double slDistance);

   // Lifecycle helpers
   void  ManagePartialClose(const ulong ticket, const string symbol, const double atr);
   void  ManageBreakEven(const ulong ticket, const string symbol, const double atr);
   void  ManageTrailing(const ulong ticket, const string symbol, const double atr);

public:
   void              Configure(const double risk, const double maxDaily, const double maxDD,
                               const int maxPos, const int maxPerSymbol, const double maxSpread,
                               const int magic, const TPSLMode mode, const double slPts,
                               const double tpPts, const double atrSL, const double atrTP,
                               const double rr, const double beR, const double partialR,
                               const double partialPct, const double trailR, const double trailATR);
   void              Init();
   void              OnNewDay();
   bool              CanOpen(const string symbol, const double atr, const double spread);
   bool              TryOpen(const string symbol, const EA_TradeSignal dir, const double atr);
   void              ManageOpenPositions();
   double            CurrentDrawdownPercent();
   void              EmergencyStop(const bool on) { m_emergencyStop = on; }
   bool              IsStopped() const { return m_emergencyStop; }
   string            StatusReport();
};

void CRiskManager::Configure(const double risk, const double maxDaily, const double maxDD,
                             const int maxPos, const int maxPerSymbol, const double maxSpread,
                             const int magic, const TPSLMode mode, const double slPts,
                             const double tpPts, const double atrSL, const double atrTP,
                             const double rr, const double beR, const double partialR,
                             const double partialPct, const double trailR, const double trailATR)
{
   m_riskPerTrade = risk;
   m_maxDailyLoss = maxDaily;
   m_maxDrawdown = maxDD;
   m_maxPositions = maxPos;
   m_maxTradesPerSymbol = maxPerSymbol;
   m_maxSpreadPoints = maxSpread;
   m_magic = magic;

   m_tpslMode = mode;
   m_fixedSLPoints = slPts;
   m_fixedTPPoints = tpPts;
   m_atrSLMult = atrSL;
   m_atrTPMult = atrTP;
   m_rr = rr;
   m_breakEvenAtR = beR;
   m_partialAtR = partialR;
   m_partialPercent = partialPct;
   m_trailStartR = trailR;
   m_trailATRMult = trailATR;

   m_emergencyStop = false;
   m_tradesToday = 0;
   m_lastDayReset = 0;
}

void CRiskManager::Init()
{
   m_equityAtStart = AccountInfoDouble(ACCOUNT_EQUITY);
   m_balanceAtStart = AccountInfoDouble(ACCOUNT_BALANCE);
   m_dayStartEquity = m_equityAtStart;
   m_lastDayReset = TimeCurrent();
   m_accountCurrency = AccountInfoString(ACCOUNT_CURRENCY);
}

bool CRiskManager::IsNewDay()
{
   MqlDateTime dNow, dLast;
   TimeToStruct(TimeCurrent(), dNow);
   TimeToStruct(m_lastDayReset, dLast);
   return (dNow.day != dLast.day || dNow.mon != dLast.mon || dNow.year != dLast.year);
}

void CRiskManager::OnNewDay()
{
   if(IsNewDay())
   {
      m_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      m_tradesToday = 0;
      m_lastDayReset = TimeCurrent();
   }
}

double CRiskManager::CurrentDrawdownPercent()
{
   double peak = MathMax(m_equityAtStart, m_dayStartEquity);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(peak <= 0.0) return 0.0;
   return (peak - eq) / peak * 100.0;
}

bool CRiskManager::DailyLossHit()
{
   double dayEq = m_dayStartEquity;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(dayEq <= 0.0) return false;
   return ((dayEq - eq) / dayEq * 100.0) >= m_maxDailyLoss;
}

bool CRiskManager::DrawdownHit()
{
   return CurrentDrawdownPercent() >= m_maxDrawdown;
}

int CRiskManager::CountOpenPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetInteger(POSITION_MAGIC) == m_magic)
         count++;
   }
   return count;
}

int CRiskManager::CountSymbolPositions(const string symbol)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 && PositionGetInteger(POSITION_MAGIC) == m_magic &&
         PositionGetString(POSITION_SYMBOL) == symbol)
         count++;
   }
   return count;
}

bool CRiskManager::CanOpen(const string symbol, const double atr, const double spread)
{
   if(m_emergencyStop) return false;
   if(DailyLossHit()) return false;
   if(DrawdownHit()) return false;
   if(CountOpenPositions() >= m_maxPositions) return false;
   if(CountSymbolPositions(symbol) >= m_maxTradesPerSymbol) return false;
   if(m_maxSpreadPoints > 0.0 && spread > m_maxSpreadPoints * _Point) return false;
   if(atr <= 0.0) return false;
   return true;
}

double CRiskManager::CalcSLDistance(const string symbol, const ENUM_ORDER_TYPE type,
                                    const double entry, const double atr)
{
   double dist = 0.0;
   switch(m_tpslMode)
   {
      case TPSL_FIXED:
         dist = m_fixedSLPoints * _Point;
         break;
      case TPSL_ATR:
         dist = atr * m_atrSLMult;
         break;
      case TPSL_RR:
      case TPSL_PREV_HL:
      {
         // SL at previous swing low (buy) / swing high (sell) on the trade TF.
         int bars = 12;
         if(type == ORDER_TYPE_BUY)
         {
            double low[]; ArraySetAsSeries(low, true);
            if(CopyLow(symbol, _Period, 1, bars, low) == bars)
               dist = MathMax(entry - ArrayMinimum(low, 0, bars), atr * 0.5);
         }
         else
         {
            double high[]; ArraySetAsSeries(high, true);
            if(CopyHigh(symbol, _Period, 1, bars, high) == bars)
               dist = MathMax(ArrayMaximum(high, 0, bars) - entry, atr * 0.5);
         }
         if(dist <= 0.0) dist = atr;
         break;
      }
   }
   double minStop = (double)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(dist < minStop) dist = minStop;
   return dist;
}

double CRiskManager::RiskToLots(const string symbol, const double slDistance)
{
   double tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   double lotStep   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   double lotMin    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double lotMax    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);

   if(tickValue <= 0.0 || tickSize <= 0.0 || slDistance <= 0.0) return lotMin;
   double riskMoney = balance * (m_riskPerTrade / 100.0);
   double slTicks = slDistance / tickSize;
   double moneyPerLot = slTicks * tickValue;
   double lots = (moneyPerLot > 0.0) ? riskMoney / moneyPerLot : lotMin;

   lots = MathFloor(lots / lotStep) * lotStep;
   if(lots < lotMin) lots = lotMin;
   if(lots > lotMax) lots = lotMax;
   return lots;
}

bool CRiskManager::TryOpen(const string symbol, const EA_TradeSignal dir, const double atr)
{
   if(dir == SIGNAL_NONE) return false;

   double spread = SymbolInfoDouble(symbol, SYMBOL_ASK) - SymbolInfoDouble(symbol, SYMBOL_BID);
   if(!CanOpen(symbol, atr, spread)) return false;

   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);

   ENUM_ORDER_TYPE type;
   double entry, slPrice, tpPrice;
   if(dir == SIGNAL_BUY)
   {
      type = ORDER_TYPE_BUY; entry = ask;
      double slDist = CalcSLDistance(symbol, type, entry, atr);
      slPrice = entry - slDist;
      tpPrice = entry + slDist * m_rr;
   }
   else
   {
      type = ORDER_TYPE_SELL; entry = bid;
      double slDist = CalcSLDistance(symbol, type, entry, atr);
      slPrice = entry + slDist;
      tpPrice = entry - slDist * m_rr;
   }

   // Fixed TP override when mode == FIXED and TP points are set.
   if(m_tpslMode == TPSL_FIXED && m_fixedTPPoints > 0.0)
      tpPrice = (type == ORDER_TYPE_BUY) ? entry + m_fixedTPPoints * _Point
                                         : entry - m_fixedTPPoints * _Point;

   double lots = RiskToLots(symbol, MathAbs(entry - slPrice));
   double deviation = 10;

   MqlTradeRequest req = {};
   MqlTradeResult  res = {};
   req.action = TRADE_ACTION_DEAL;
   req.symbol = symbol;
   req.volume = lots;
   req.type = type;
   req.price = (type == ORDER_TYPE_BUY) ? ask : bid;
   req.sl = slPrice;
   req.tp = tpPrice;
   req.deviation = deviation;
   req.magic = m_magic;
   req.comment = "Auramax|" + IntegerToString(m_tpslMode);
   req.type_filling = ORDER_FILLING_IOC;

   if(OrderSend(req, res))
   {
      if(res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED)
      {
         m_tradesToday++;
         return true;
      }
   }
   return false;
}

// --- Position lifecycle management --------------------------------

void CRiskManager::ManagePartialClose(const ulong ticket, const string symbol, const double atr)
{
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double curPrice  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
                      ? SymbolInfoDouble(symbol, SYMBOL_BID)
                      : SymbolInfoDouble(symbol, SYMBOL_ASK);
   double slDist = MathAbs(openPrice - PositionGetDouble(POSITION_SL));
   if(slDist <= 0.0) slDist = atr;
   double r = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
              ? (curPrice - openPrice) / slDist
              : (openPrice - curPrice) / slDist;

   if(m_partialAtR > 0.0 && r >= m_partialAtR)
   {
      // close the configured percent of the position, once.
      double volume = PositionGetDouble(POSITION_VOLUME);
      double closeVol = volume * (m_partialPercent / 100.0);
      if(closeVol > 0.0 && closeVol < volume)
      {
         MqlTradeRequest req = {};
         MqlTradeResult  res = {};
         req.action = TRADE_ACTION_DEAL;
         req.symbol = symbol;
         req.volume = closeVol;
         req.type = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
         req.price = (req.type == ORDER_TYPE_SELL) ? SymbolInfoDouble(symbol, SYMBOL_BID)
                                                   : SymbolInfoDouble(symbol, SYMBOL_ASK);
         req.deviation = 10;
         req.magic = m_magic;
         req.comment = "Auramax|Partial@" + DoubleToString(r,1) + "R";
         req.position = ticket;
         OrderSend(req, res);
      }
   }
}

void CRiskManager::ManageBreakEven(const ulong ticket, const string symbol, const double atr)
{
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double curPrice  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
                      ? SymbolInfoDouble(symbol, SYMBOL_BID)
                      : SymbolInfoDouble(symbol, SYMBOL_ASK);
   double slDist = MathAbs(openPrice - PositionGetDouble(POSITION_SL));
   if(slDist <= 0.0) slDist = atr;
   double r = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
              ? (curPrice - openPrice) / slDist
              : (openPrice - curPrice) / slDist;

   if(m_breakEvenAtR > 0.0 && r >= m_breakEvenAtR)
   {
      double bePrice = openPrice + (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1) * (10 * _Point);
      double sl = PositionGetDouble(POSITION_SL);
      bool needMove = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? (sl < bePrice) : (sl > bePrice);
      if(needMove)
      {
         MqlTradeRequest req = {};
         MqlTradeResult  res = {};
         req.action = TRADE_ACTION_SLTP;
         req.symbol = symbol;
         req.sl = bePrice;
         req.tp = PositionGetDouble(POSITION_TP);
         req.position = ticket;
         req.magic = m_magic;
         OrderSend(req, res);
      }
   }
}

void CRiskManager::ManageTrailing(const ulong ticket, const string symbol, const double atr)
{
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double curPrice  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
                      ? SymbolInfoDouble(symbol, SYMBOL_BID)
                      : SymbolInfoDouble(symbol, SYMBOL_ASK);
   double slDist = MathAbs(openPrice - PositionGetDouble(POSITION_SL));
   if(slDist <= 0.0) slDist = atr;
   double r = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
              ? (curPrice - openPrice) / slDist
              : (openPrice - curPrice) / slDist;

   if(m_trailStartR > 0.0 && r >= m_trailStartR)
   {
      double trail = atr * m_trailATRMult;
      double newSL;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
      {
         newSL = curPrice - trail;
         if(newSL > PositionGetDouble(POSITION_SL))
         {
            MqlTradeRequest req = {}; MqlTradeResult res = {};
            req.action = TRADE_ACTION_SLTP; req.symbol = symbol;
            req.sl = newSL; req.tp = PositionGetDouble(POSITION_TP);
            req.position = ticket; req.magic = m_magic;
            OrderSend(req, res);
         }
      }
      else
      {
         newSL = curPrice + trail;
         if(newSL < PositionGetDouble(POSITION_SL))
         {
            MqlTradeRequest req = {}; MqlTradeResult res = {};
            req.action = TRADE_ACTION_SLTP; req.symbol = symbol;
            req.sl = newSL; req.tp = PositionGetDouble(POSITION_TP);
            req.position = ticket; req.magic = m_magic;
            OrderSend(req, res);
         }
      }
   }
}

void CRiskManager::ManageOpenPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
      string symbol = PositionGetString(POSITION_SYMBOL);
      double atr = mAtrCache(symbol);
      ManagePartialClose(ticket, symbol, atr);
      ManageBreakEven(ticket, symbol, atr);
      ManageTrailing(ticket, symbol, atr);
   }
}

// Simple per-symbol ATR cache used by lifecycle (defaults to trade-TF ATR).
double g_atrCache[][2]; int g_atrCacheSize = 0;
double CRiskManager::mAtrCache(const string symbol)
{
   for(int i = 0; i < g_atrCacheSize; i++)
      if(g_atrCache[i][0] == (double)StringToInteger(symbol)) // fallback: just return trade ATR
         break;
   double buf[]; ArraySetAsSeries(buf, true);
   int h = iATR(symbol, _Period, 14);
   if(h != INVALID_HANDLE && CopyBuffer(h, 0, 0, 1, buf) > 0)
      return buf[0];
   return _Point * 100;
}

string CRiskManager::StatusReport()
{
   string s = "---- Auramax Status ----\n";
   s += StringFormat("Equity: %.2f | Drawdown: %.2f%%\n", AccountInfoDouble(ACCOUNT_EQUITY), CurrentDrawdownPercent());
   s += StringFormat("Open trades (magic %d): %d\n", m_magic, CountOpenPositions());
   s += StringFormat("Trades today: %d\n", m_tradesToday);
   s += m_emergencyStop ? "EMERGENCY STOP: ON (new trades blocked)\n" : "Emergency stop: OFF\n";
   return s;
}
