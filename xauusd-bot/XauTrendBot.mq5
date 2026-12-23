//+------------------------------------------------------------------+
//| XauTrendBot.mq5 - bot trend breakout untuk XAUUSD (MT5)          |
//| Satu position pada satu masa. Tiada martingale, tiada grid.      |
//| Semua waktu ialah waktu server broker.                           |
//+------------------------------------------------------------------+
#property version "1.00"
#property strict
#include <Trade/Trade.mqh>

input group "Keselamatan"
input bool   InpAllowReal      = false;  // Benarkan akaun REAL (default: demo sahaja)
input double InpRiskPct        = 0.5;    // Risiko setiap trade (% equity)
input double InpDailyLossPct   = 2.0;    // Had rugi harian (%), berhenti sampai esok
input double InpMaxDrawdownPct = 10.0;   // Had drawdown dari puncak (%), berhenti terus
input double InpMaxSpread      = 0.60;   // Spread maksimum (dalam USD harga emas)
input ulong  InpMagic          = 260801; // ID bot, mesti unik setiap chart

input group "Signal"
input ENUM_TIMEFRAMES InpTF      = PERIOD_H1; // Timeframe entry
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_H4; // Timeframe trend besar
input int    InpFastEMA        = 50;     // EMA laju
input int    InpSlowEMA        = 200;    // EMA perlahan
input int    InpBreakoutBars   = 20;     // Breakout high/low N candle
input int    InpATRPeriod      = 14;     // ATR
input int    InpADXPeriod      = 14;     // ADX
input double InpMinADX         = 20.0;   // ADX minimum (elak market sideway)

input group "Exit (gandaan ATR)"
input double InpSL_ATR         = 2.0;    // Stop loss
input double InpTP_ATR         = 4.0;    // Take profit
input double InpTrailStartATR  = 1.5;    // Mula trailing bila untung sebanyak ini
input double InpTrailATR       = 1.0;    // Jarak trailing di belakang harga (mesti < mula trailing)
input double InpCloseProfit    = 0.0;    // Close terus bila untung cecah jumlah ini (mata wang akaun, 0 = tutup)

input group "Masa (waktu server)"
input int    InpStartHour      = 8;      // Mula cari entry
input int    InpEndHour        = 21;     // Henti cari entry
input int    InpFridayClose    = 21;     // Jumaat: close semua mulai jam ini

CTrade   trade;
int      hFast, hSlow, hTrend, hATR, hADX;
datetime lastBar   = 0;
datetime lastClose = 0;      // hadkan cubaan close kalau broker menolak
double   dayStart  = 0;
double   peak      = 0;
bool     halted    = false;
string   keyBase;

//+------------------------------------------------------------------+
int OnInit()
  {
   bool tester = (bool)MQLInfoInteger(MQL_TESTER);
   if(!tester && !InpAllowReal &&
      AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL)
     {
      Alert("XauTrendBot: ini akaun REAL. Uji di demo dulu, atau set InpAllowReal=true.");
      return INIT_FAILED;
     }
   if(StringFind(_Symbol, "XAU") < 0 && StringFind(_Symbol, "GOLD") < 0)
     {
      Alert("XauTrendBot: pasang pada chart XAUUSD/GOLD sahaja.");
      return INIT_FAILED;
     }
   if(InpRiskPct <= 0 || InpRiskPct > 5 || InpSL_ATR <= 0 || InpTP_ATR <= 0 ||
      InpTrailATR <= 0 || InpTrailATR >= InpTrailStartATR || InpCloseProfit < 0 || InpFastEMA >= InpSlowEMA ||
      InpBreakoutBars < 2 || InpDailyLossPct <= 0 || InpMaxDrawdownPct <= 0)
     {
      Alert("XauTrendBot: input tidak sah (risiko mesti antara 0 dan 5%).");
      return INIT_PARAMETERS_INCORRECT;
     }

   hFast  = iMA(_Symbol, InpTF, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   hSlow  = iMA(_Symbol, InpTF, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   hTrend = iMA(_Symbol, InpTrendTF, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   hATR   = iATR(_Symbol, InpTF, InpATRPeriod);
   hADX   = iADX(_Symbol, InpTF, InpADXPeriod);
   if(hFast == INVALID_HANDLE || hSlow == INVALID_HANDLE || hTrend == INVALID_HANDLE ||
      hATR == INVALID_HANDLE || hADX == INVALID_HANDLE)
      return INIT_FAILED;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetDeviationInPoints(50);

   // Keadaan had rugi disimpan supaya restart MT5 tidak memadamkannya
   keyBase = "XTB_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" +
             IntegerToString((long)InpMagic) + "_";
   if(tester)
     {
      GlobalVariableDel(keyBase + "peak");
      GlobalVariableDel(keyBase + "halt");
      GlobalVariableDel(keyBase + "day");
      GlobalVariableDel(keyBase + "dayeq");
      GlobalVariableDel(keyBase + "daystop");
     }
   if(GlobalVariableCheck(keyBase + "peak"))
      peak = GlobalVariableGet(keyBase + "peak");
   halted = GlobalVariableCheck(keyBase + "halt");
   if(halted)
      Alert("XauTrendBot: masih BERHENTI kerana had drawdown. Lihat README untuk reset.");

   lastBar = iTime(_Symbol, InpTF, 0);  // tunggu candle baru, jangan kejar signal lama
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(hFast);
   IndicatorRelease(hSlow);
   IndicatorRelease(hTrend);
   IndicatorRelease(hATR);
   IndicatorRelease(hADX);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   bool blocked = UpdateGuards();

   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   bool weekend = (t.day_of_week == 5 && t.hour >= InpFridayClose);

   if(blocked || weekend)
     {
      CloseMine();
      lastBar = iTime(_Symbol, InpTF, 0);
      return;
     }

   if(InpCloseProfit > 0 && MyProfit() >= InpCloseProfit)
     {
      CloseMine();
      return;
     }
   ManageTrailing();

   datetime bar = iTime(_Symbol, InpTF, 0);
   if(bar == 0 || bar == lastBar)
      return;

   double fast, slow, trend, atr, adx;
   if(!Value(hFast, fast) || !Value(hSlow, slow) || !Value(hTrend, trend) ||
      !Value(hATR, atr) || !Value(hADX, adx) || atr <= 0)
      return;                           // data belum siap, cuba tick seterusnya
   lastBar = bar;

   if(t.hour < InpStartHour || t.hour >= InpEndHour || HasPosition())
      return;

   int dir = Signal(fast, slow, trend, adx);
   if(dir != 0)
      OpenTrade(dir, atr);
  }

//+------------------------------------------------------------------+
//| Nilai indikator pada candle terakhir yang sudah tutup            |
//+------------------------------------------------------------------+
bool Value(const int handle, double &v)
  {
   double b[1];
   if(CopyBuffer(handle, 0, 1, 1, b) != 1 || b[0] == EMPTY_VALUE)
      return false;
   v = b[0];
   return true;
  }

//+------------------------------------------------------------------+
//| 1 = buy, -1 = sell, 0 = tiada signal                             |
//+------------------------------------------------------------------+
int Signal(const double fast, const double slow, const double trend, const double adx)
  {
   if(adx < InpMinADX)
      return 0;
   int hi = iHighest(_Symbol, InpTF, MODE_HIGH, InpBreakoutBars, 2);
   int lo = iLowest(_Symbol, InpTF, MODE_LOW, InpBreakoutBars, 2);
   double c = iClose(_Symbol, InpTF, 1);
   double cTrend = iClose(_Symbol, InpTrendTF, 1);
   if(hi < 0 || lo < 0 || c <= 0 || cTrend <= 0)
      return 0;
   if(fast > slow && cTrend > trend && c > iHigh(_Symbol, InpTF, hi))
      return 1;
   if(fast < slow && cTrend < trend && c < iLow(_Symbol, InpTF, lo))
      return -1;
   return 0;
  }

//+------------------------------------------------------------------+
void OpenTrade(const int dir, const double atr)
  {
   MqlTick q;
   if(!SymbolInfoTick(_Symbol, q) || q.ask <= 0 || q.bid <= 0)
      return;
   if(q.ask - q.bid > InpMaxSpread)
     {
      PrintFormat("Skip: spread %.2f melebihi %.2f", q.ask - q.bid, InpMaxSpread);
      return;
     }

   ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (dir > 0) ? q.ask : q.bid;
   double sl = NormPrice(price - dir * InpSL_ATR * atr);
   double tp = NormPrice(price + dir * InpTP_ATR * atr);

   double lots = LotsForRisk(type, price, sl);
   if(lots <= 0)
      return;

   bool ok = (dir > 0) ? trade.Buy(lots, _Symbol, price, sl, tp, "XauTrendBot")
                       : trade.Sell(lots, _Symbol, price, sl, tp, "XauTrendBot");
   if(!ok || trade.ResultRetcode() != TRADE_RETCODE_DONE)
      PrintFormat("Order ditolak: %u %s", trade.ResultRetcode(),
                  trade.ResultRetcodeDescription());
  }

//+------------------------------------------------------------------+
//| Saiz lot supaya rugi di SL = InpRiskPct. Pulang 0 jika tak boleh |
//+------------------------------------------------------------------+
double LotsForRisk(const ENUM_ORDER_TYPE type, const double price, const double sl)
  {
   double pl = 0;
   if(!OrderCalcProfit(type, _Symbol, 1.0, price, sl, pl) || pl >= 0)
      return 0;
   double risk = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPct / 100.0;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0)
      return 0;

   double lots = MathFloor(risk / -pl / step + 1e-7) * step;
   lots = NormalizeDouble(MathMin(lots, maxL), 8);
   if(lots < minL)
     {
      PrintFormat("Skip: lot minimum %.2f berisiko %.2f, had risiko cuma %.2f",
                  minL, -pl * minL, risk);
      return 0;                         // jangan paksa lot minimum
     }

   double margin = 0;
   if(!OrderCalcMargin(type, _Symbol, lots, price, margin) ||
      margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.8)
     {
      Print("Skip: margin tidak cukup");
      return 0;
     }
   return lots;
  }

//+------------------------------------------------------------------+
//| SL hanya bergerak ke arah untung                                 |
//+------------------------------------------------------------------+
void ManageTrailing()
  {
   double atr;
   MqlTick q;
   if(!HasPosition() || !Value(hATR, atr) || atr <= 0 || !SymbolInfoTick(_Symbol, q))
      return;
   double minDist = _Point * (double)MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                                             SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   double dist = MathMax(InpTrailATR * atr, minDist);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(!IsMine(ticket))
         continue;
      int dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double price = (dir > 0) ? q.bid : q.ask;
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl    = PositionGetDouble(POSITION_SL);
      if((price - open) * dir < InpTrailStartATR * atr)
         continue;
      double newSL = NormPrice(price - dir * dist);
      // langkah minimum 0.1 ATR supaya broker tak dibanjiri modify
      if(sl > 0 && (newSL - sl) * dir < 0.1 * atr)
         continue;
      if(!trade.PositionModify(ticket, newSL, PositionGetDouble(POSITION_TP)))
         PrintFormat("Trailing gagal: %s", trade.ResultRetcodeDescription());
     }
  }

//+------------------------------------------------------------------+
//| Had rugi harian dan drawdown. true = jangan trade                |
//+------------------------------------------------------------------+
bool UpdateGuards()
  {
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq <= 0)
      return true;

   double today = (double)((long)TimeCurrent() / 86400);
   if(!GlobalVariableCheck(keyBase + "day") || GlobalVariableGet(keyBase + "day") != today)
     {
      GlobalVariableSet(keyBase + "day", today);
      GlobalVariableSet(keyBase + "dayeq", eq);
      GlobalVariableDel(keyBase + "daystop");
     }
   dayStart = GlobalVariableGet(keyBase + "dayeq");

   if(eq > peak)
     {
      peak = eq;
      GlobalVariableSet(keyBase + "peak", peak);
     }
   if(!halted && eq <= peak * (1.0 - InpMaxDrawdownPct / 100.0))
     {
      halted = true;
      GlobalVariableSet(keyBase + "halt", 1);
      GlobalVariablesFlush();
      Alert("XauTrendBot: BERHENTI. Drawdown cecah had maksimum.");
     }
   if(!GlobalVariableCheck(keyBase + "daystop") &&
      eq <= dayStart * (1.0 - InpDailyLossPct / 100.0))
     {
      GlobalVariableSet(keyBase + "daystop", 1);
      GlobalVariablesFlush();
      Print("Had rugi harian dicapai, sambung esok.");
     }
   return halted || GlobalVariableCheck(keyBase + "daystop");
  }

//+------------------------------------------------------------------+
void CloseMine()
  {
   if(TimeCurrent() - lastClose < 5)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(!IsMine(ticket))
         continue;
      lastClose = TimeCurrent();
      if(!trade.PositionClose(ticket))
         PrintFormat("Close gagal: %s", trade.ResultRetcodeDescription());
     }
  }

//| Untung terapung position bot, termasuk swap                      |
//+------------------------------------------------------------------+
double MyProfit()
  {
   double sum = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(IsMine(PositionGetTicket(i)))
         sum += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   return sum;
  }

//+------------------------------------------------------------------+
bool IsMine(const ulong ticket)
  {
   return ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol &&
          PositionGetInteger(POSITION_MAGIC) == (long)InpMagic;
  }

//+------------------------------------------------------------------+
//| Akaun netting: position manual pada simbol sama turut dikira,    |
//| sebab order bot akan bergabung dengannya                         |
//+------------------------------------------------------------------+
bool HasPosition()
  {
   bool hedging = AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(IsMine(ticket) || (!hedging && ticket > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol))
         return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
double NormPrice(const double p)
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0)
      return NormalizeDouble(p, _Digits);
   return NormalizeDouble(MathRound(p / tick) * tick, _Digits);
  }
//+------------------------------------------------------------------+
