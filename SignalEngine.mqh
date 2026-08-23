//+------------------------------------------------------------------+
//|  SignalEngine.mqh - multi-timeframe trend + structure + momentum  |
//|  Produces a BUY/SELL direction with a 0-100 quality score.       |
//|  Conservative profiles require a higher minimum score.            |
//+------------------------------------------------------------------+
#property strict

enum EAProfile
{
   PROFILE_SCALP,              // Conservative scalp (M1/M5)
   PROFILE_AGGRESSIVE_SCALP,   // Aggressive scalp (M1/M5, more trades)
   PROFILE_SWING               // Swing (M15/H1/H4)
};

enum EA_TradeSignal { SIGNAL_NONE, SIGNAL_BUY, SIGNAL_SELL };

class CSignalEngine
{
private:
   // Indices for the higher timeframe trend read.
   ENUM_TIMEFRAMES   m_trendTF;
   ENUM_TIMEFRAMES   m_confirmTF;
   EAProfile         m_profile;

   double            m_minScore;
   int               m_fastEma;     // e.g. 20
   int               m_slowEma;     // e.g. 50
   int               m_trendEma;    // e.g. 200
   int               m_rsiPeriod;   // e.g. 14
   int               m_atrPeriod;   // e.g. 14

   double            mAtr;
   double            mSpread;

   // session filter
   string            m_sessionStart;  // "HH:MM"
   string            m_sessionEnd;
   int               m_sessionStartMin;
   int               m_sessionEndMin;
   bool              m_newsFilterOn;
   datetime          m_newsNextEvent;  // next high-impact news time (0 = none known)

   bool InSession();
   bool IsNewsLockout();
   double TrendScore();
   double StructureScore();
   double MomentumScore();
   double VolatilityScore();

public:
   void              Configure(const EAProfile profile, const string sStart, const string sEnd,
                               const bool newsFilter, const int fastEma, const int slowEma,
                               const int trendEma, const int rsiPeriod, const int atrPeriod);
   double            GetAtr() const { return mAtr; }
   void              OnNewBar();
   EA_TradeSignal    Evaluate(const string symbol);
};

void CSignalEngine::Configure(const EAProfile profile, const string sStart, const string sEnd,
                              const bool newsFilter, const int fastEma, const int slowEma,
                              const int trendEma, const int rsiPeriod, const int atrPeriod)
{
   m_profile = profile;
   m_fastEma = fastEma;
   m_slowEma = slowEma;
   m_trendEma = trendEma;
   m_rsiPeriod = rsiPeriod;
   m_atrPeriod = atrPeriod;

   m_newsFilterOn = newsFilter;
   m_newsNextEvent = 0;

   switch(profile)
   {
      case PROFILE_SCALP:
         m_trendTF  = PERIOD_M15;     // scalp: confirm short-term trend on M15
         m_confirmTF = PERIOD_M5;
         m_minScore = 60.0;
         m_sessionStart = "07:00"; m_sessionEnd = "19:00";
         break;
      case PROFILE_AGGRESSIVE_SCALP:
         m_trendTF  = PERIOD_M5;      // faster entries, looser confirmation
         m_confirmTF = PERIOD_M5;
         m_minScore = 45.0;
         m_sessionStart = "06:00"; m_sessionEnd = "20:00";
         break;
      case PROFILE_SWING:
         m_trendTF  = PERIOD_H1;
         m_confirmTF = PERIOD_H4;
         m_minScore = 55.0;
         m_sessionStart = "00:00"; m_sessionEnd = "23:59";
         break;
   }
   // Allow dashboard/input overrides
   if(StringLen(sStart) > 0) m_sessionStart = sStart;
   if(StringLen(sEnd) > 0)   m_sessionEnd = sEnd;

   m_sessionStartMin = StringToInteger(StringSubstr(m_sessionStart,0,2))*60
                     + StringToInteger(StringSubstr(m_sessionStart,3,2));
   m_sessionEndMin   = StringToInteger(StringSubstr(m_sessionEnd,0,2))*60
                     + StringToInteger(StringSubstr(m_sessionEnd,3,2));
}

void CSignalEngine::OnNewBar()
{
   // refresh ATR on the trade TF
   int atrHandle = iATR(_Symbol, _Period, m_atrPeriod);
   if(atrHandle == INVALID_HANDLE) return;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(atrHandle, 0, 0, 1, buf) > 0)
      mAtr = buf[0];
}

bool CSignalEngine::InSession()
{
   int nowMin = TimeHour(TimeCurrent())*60 + TimeMinute(TimeCurrent());
   if(m_sessionEndMin >= m_sessionStartMin)
      return (nowMin >= m_sessionStartMin && nowMin <= m_sessionEndMin);
   else // overnight session (start > end)
      return (nowMin >= m_sessionStartMin || nowMin <= m_sessionEndMin);
}

bool CSignalEngine::IsNewsLockout()
{
   if(!m_newsFilterOn) return false;
   if(m_newsNextEvent == 0) return false;
   // lockout window: 15 min before, 10 min after high-impact event
   datetime now = TimeCurrent();
   if(now >= m_newsNextEvent - 900 && now <= m_newsNextEvent + 600)
      return true;
   return false;
}

double CSignalEngine::TrendScore()
{
   double emaFast[]; double emaSlow[]; double emaTrend[];
   ArraySetAsSeries(emaFast, true); ArraySetAsSeries(emaSlow, true); ArraySetAsSeries(emaTrend, true);
   int hf = iMA(_Symbol, m_trendTF, m_fastEma, 0, MODE_EMA, PRICE_CLOSE);
   int hs = iMA(_Symbol, m_trendTF, m_slowEma, 0, MODE_EMA, PRICE_CLOSE);
   int ht = iMA(_Symbol, m_trendTF, m_trendEma, 0, MODE_EMA, PRICE_CLOSE);
   if(hf == INVALID_HANDLE || hs == INVALID_HANDLE || ht == INVALID_HANDLE) return 0.0;
   if(CopyBuffer(hf,0,0,3,emaFast) < 1 || CopyBuffer(hs,0,0,3,emaSlow) < 1 || CopyBuffer(ht,0,0,3,emaTrend) < 1)
      return 0.0;

   double score = 0.0;
   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   // price above/below 200 (trend bias)
   if(price > emaTrend[0]) score += 20.0; else score -= 20.0;
   // fast above slow (short-term alignment)
   if(emaFast[0] > emaSlow[0]) score += 20.0; else score -= 20.0;
   // EMAs stacking (fast > slow > trend) - strongest trend
   if(emaFast[0] > emaSlow[0] && emaSlow[0] > emaTrend[0]) score += 15.0;
   if(emaFast[0] < emaSlow[0] && emaSlow[0] < emaTrend[0]) score -= 15.0;
   // momentum of fast EMA (rising/falling)
   if(emaFast[0] > emaFast[1]) score += 5.0; else score -= 5.0;

   return score; // -60 .. +60
}

double CSignalEngine::StructureScore()
{
   // Market-structure: compare to recent swing highs/lows on confirm TF.
   double high[]; double low[];
   ArraySetAsSeries(high, true); ArraySetAsSeries(low, true);
   int bars = 20;
   if(CopyHigh(_Symbol, m_confirmTF, 0, bars, high) < bars) return 0.0;
   if(CopyLow(_Symbol, m_confirmTF, 0, bars, low) < bars) return 0.0;

   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double recentHigh = high[ArrayMaximum(high, 0, bars)];
   double recentLow  = low[ArrayMinimum(low, 0, bars)];

   double score = 0.0;
   if(price > recentHigh) score += 20.0;      // breakout above structure
   else if(price > (recentHigh + recentLow)/2.0) score += 8.0;
   else score -= 8.0;
   if(price < recentLow) score -= 20.0;       // breakdown below structure
   return score;
}

double CSignalEngine::MomentumScore()
{
   int rsiHandle = iRSI(_Symbol, _Period, m_rsiPeriod, PRICE_CLOSE);
   if(rsiHandle == INVALID_HANDLE) return 0.0;
   double rsi[]; double rsiPrev[];
   ArraySetAsSeries(rsi, true); ArraySetAsSeries(rsiPrev, true);
   if(CopyBuffer(rsiHandle,0,0,3,rsi) < 2) return 0.0;

   double score = 0.0;
   if(rsi[0] > 50.0) score += 10.0; else score -= 10.0;
   if(rsi[0] > rsi[1]) score += 10.0; else score -= 10.0;   // momentum rising
   return score; // -20 .. +20
}

double CSignalEngine::VolatilityScore()
{
   // Require ATR above a minimum threshold to avoid dead markets (relative to spread).
   if(mAtr <= 0.0) return 0.0;
   double avgRange = mAtr;
   // Skip if market too thin: ATR < 3x typical spread -> penalize
   if(mSpread > 0.0 && avgRange < 3.0 * mSpread)
      return -15.0;
   return 0.0;
}

EA_TradeSignal CSignalEngine::Evaluate(const string symbol)
{
   mSpread = (SymbolInfoDouble(symbol, SYMBOL_ASK) - SymbolInfoDouble(symbol, SYMBOL_BID));

   if(!InSession())         return SIGNAL_NONE;
   if(IsNewsLockout())      return SIGNAL_NONE;
   if(mAtr <= 0.0)          return SIGNAL_NONE;  // not initialized yet

   double score = 0.0;
   double t = TrendScore();
   double s = StructureScore();
   double m = MomentumScore();
   double v = VolatilityScore();
   score = t + s + m + v;   // range roughly -95 .. +95

   // Normalize to 0-100 quality magnitude.
   double quality = MathAbs(score);

   // Determine direction by combined sign.
   EA_TradeSignal sig = SIGNAL_NONE;
   if(score > 0) sig = SIGNAL_BUY;
   else if(score < 0) sig = SIGNAL_SELL;

   // Confidence gate: require trend & structure agreement for BUY/SELL.
   bool trendUp = t > 0;  bool trendDn = t < 0;
   bool structUp = s > 0; bool structDn = s < 0;
   if(sig == SIGNAL_BUY && !(trendUp && structUp))  sig = SIGNAL_NONE;
   if(sig == SIGNAL_SELL && !(trendDn && structDn)) sig = SIGNAL_NONE;

   if(sig != SIGNAL_NONE && quality >= m_minScore)
      return sig;

   return SIGNAL_NONE;
}
