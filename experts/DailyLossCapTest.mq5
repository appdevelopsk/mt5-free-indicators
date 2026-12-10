//+------------------------------------------------------------------+
//|                                             DailyLossCapTest.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Session range breakout with an optional daily realized-loss cap."
#property description "Tracks the bid range of the range hours, then trades a break of it."
#property description "SL = opposite side of the range, TP = range height multiple, all closed at CloseHour."
#property description "When today's realized loss reaches the cap, no new entries until the next day."
#include <Trade/Trade.mqh>

//--- input parameters
input int    InpRangeStartHour  = 0;        // Range start (server hour)
input int    InpRangeEndHour    = 7;        // Range end = first entry hour
input int    InpLastEntryHour   = 17;       // No new entries from this hour
input int    InpCloseHour       = 20;       // Close everything at this hour
input double InpTP_Range        = 1.0;      // Take profit in range heights
input double InpMinRangeATR     = 0.3;      // Skip the day if range < x * D1 ATR(14)
input double InpMaxRangeATR     = 1.5;      // Skip the day if range > x * D1 ATR(14)
input int    InpMaxTradesPerDay = 6;        // Hard limit of entries per day
input double InpRiskPct         = 0.5;      // Risk per trade, % of balance
input double InpDailyCapPct     = 0.0;      // Daily realized-loss cap, % (0 = off)
input long   InpMagicNumber     = 20261203; // Magic number

CTrade   ExtTrade;
int      ExtATRHandle   = INVALID_HANDLE;
datetime ExtCurDay      = 0;
double   ExtRangeHigh   = 0.0;
double   ExtRangeLow    = 0.0;
double   ExtDayStartBal = 0.0;
bool     ExtRangeBuilt  = false;
bool     ExtRangeOk     = false;
bool     ExtArmedUp     = false;
bool     ExtArmedDown   = false;
bool     ExtCapHit      = false;
int      ExtTradesToday = 0;
//+------------------------------------------------------------------+
//| Start of the server day of a time                                |
//|                                                                  |
//+------------------------------------------------------------------+
datetime DayOf(const datetime t)
  {
   return(t-(t%86400));
  }
//+------------------------------------------------------------------+
//| Server hour of a time                                            |
//|                                                                  |
//+------------------------------------------------------------------+
int HourOf(const datetime t)
  {
   MqlDateTime s;
   TimeToStruct(t,s);
   return(s.hour);
  }
//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
//--- check the input parameters
   if(!(InpRangeStartHour>=0 && InpRangeStartHour<InpRangeEndHour && InpRangeEndHour<InpLastEntryHour &&
        InpLastEntryHour<=InpCloseHour && InpCloseHour<=24) || InpTP_Range<=0.0 ||
      InpMinRangeATR<0.0 || InpMaxRangeATR<=InpMinRangeATR || InpMaxTradesPerDay<1 ||
      InpRiskPct<=0.0 || InpDailyCapPct<0.0)
     {
      Print("Invalid input parameters");
      return(INIT_PARAMETERS_INCORRECT);
     }
   ExtTrade.SetExpertMagicNumber(InpMagicNumber);
   ExtATRHandle=iATR(_Symbol,PERIOD_D1,14);
   if(ExtATRHandle==INVALID_HANDLE)
     {
      Print("Failed to create the ATR handle");
      return(INIT_FAILED);
     }
   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(ExtATRHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtATRHandle);
  }
//+------------------------------------------------------------------+
//| True if this EA has an open position on the chart symbol         |
//|                                                                  |
//+------------------------------------------------------------------+
bool HasPosition()
  {
   for(int i=PositionsTotal()-1; i>=0; i--)
      if(PositionGetTicket(i)>0 && PositionGetString(POSITION_SYMBOL)==_Symbol &&
         PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)
         return(true);
   return(false);
  }
//+------------------------------------------------------------------+
//| Closes all positions of this EA on the chart symbol              |
//|                                                                  |
//+------------------------------------------------------------------+
void CloseAll()
  {
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong tk=PositionGetTicket(i);
      if(tk>0 && PositionGetString(POSITION_SYMBOL)==_Symbol &&
         PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)
         ExtTrade.PositionClose(tk);
     }
  }
//+------------------------------------------------------------------+
//| Realized P/L of this EA since the start of the server day        |
//| (profit + swap + commission)                                     |
//+------------------------------------------------------------------+
double RealizedToday()
  {
   double sum=0.0;
   if(!HistorySelect(ExtCurDay,TimeCurrent()+1))
      return(0.0);
   for(int i=HistoryDealsTotal()-1; i>=0; i--)
     {
      ulong d=HistoryDealGetTicket(i);
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol)
         continue;
      if(HistoryDealGetInteger(d,DEAL_MAGIC)!=InpMagicNumber)
         continue;
      sum+=HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_SWAP)+
           HistoryDealGetDouble(d,DEAL_COMMISSION);
     }
   return(sum);
  }
//+------------------------------------------------------------------+
//| Checks today's range (tracked tick by tick) against D1 ATR       |
//|                                                                  |
//+------------------------------------------------------------------+
void BuildRange()
  {
   ExtRangeOk=false;
//--- no ticks seen during the range hours
   if(ExtRangeHigh<=0.0 || ExtRangeLow<=0.0)
      return;
   double atr[];
   if(CopyBuffer(ExtATRHandle,0,1,1,atr)!=1)
      return;
   double h=ExtRangeHigh-ExtRangeLow;
   if(h<=0.0 || h<InpMinRangeATR*atr[0] || h>InpMaxRangeATR*atr[0])
      return;
   ExtRangeOk=true;
  }
//+------------------------------------------------------------------+
//| Lot for a given stop distance and InpRiskPct of the balance      |
//| Returns 0 when even the minimum lot would risk too much          |
//+------------------------------------------------------------------+
double LotFor(const double sl_dist)
  {
   double tv  =SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double ts  =SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(tv<=0.0 || ts<=0.0 || step<=0.0 || sl_dist<=0.0)
      return(0.0);
   double risk=AccountInfoDouble(ACCOUNT_BALANCE)*InpRiskPct/100.0;
   double lot =MathFloor(risk/(sl_dist/ts*tv)/step)*step;
//--- skip rather than over-risk
   if(lot<vmin)
      return(0.0);
   return(NormalizeDouble(MathMin(lot,vmax),8));
  }
//+------------------------------------------------------------------+
//| True if the stops are valid and the free margin is enough        |
//|                                                                  |
//+------------------------------------------------------------------+
bool CanOpen(const ENUM_ORDER_TYPE type,const double lot,const double price,const double sl,const double tp)
  {
   double level=(double)MathMax(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
                                SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL))*_Point;
   double spread=SymbolInfoDouble(_Symbol,SYMBOL_ASK)-SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(MathAbs(price-sl)<=level+spread || MathAbs(tp-price)<=level+spread)
      return(false);
   double margin;
   if(!OrderCalcMargin(type,_Symbol,lot,price,margin))
      return(false);
   return(margin<AccountInfoDouble(ACCOUNT_MARGIN_FREE));
  }
//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   datetime now=TimeCurrent();
   datetime d  =DayOf(now);
   int      hr =HourOf(now);
//--- reset the state at the start of a new server day
   if(d!=ExtCurDay)
     {
      ExtCurDay     =d;
      ExtRangeOk    =false;
      ExtCapHit     =false;
      ExtTradesToday=0;
      ExtArmedUp    =false;
      ExtArmedDown  =false;
      ExtDayStartBal=AccountInfoDouble(ACCOUNT_BALANCE);
      ExtRangeBuilt =false;
      ExtRangeHigh  =0.0;
      ExtRangeLow   =0.0;
     }
   if(hr>=InpCloseHour)
     {
      CloseAll();
      return;
     }
//--- track the bid high/low of the range hours
   if(hr<InpRangeEndHour)
     {
      if(hr>=InpRangeStartHour)
        {
         double b=SymbolInfoDouble(_Symbol,SYMBOL_BID);
         if(ExtRangeHigh==0.0 || b>ExtRangeHigh)
            ExtRangeHigh=b;
         if(ExtRangeLow==0.0 || b<ExtRangeLow)
            ExtRangeLow=b;
        }
      return;
     }
   if(!ExtRangeBuilt)
     {
      BuildRange();
      ExtRangeBuilt=true;
      ExtArmedUp   =ExtRangeOk;
      ExtArmedDown =ExtRangeOk;
     }
   if(!ExtRangeOk || HasPosition())
      return;
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
//--- re-arm once the price is back inside the range
   if(bid<ExtRangeHigh)
      ExtArmedUp=true;
   if(ask>ExtRangeLow)
      ExtArmedDown=true;
//--- daily realized-loss cap
   if(InpDailyCapPct>0.0 && !ExtCapHit && RealizedToday()<=-InpDailyCapPct/100.0*ExtDayStartBal)
      ExtCapHit=true;
   if(ExtCapHit || hr>=InpLastEntryHour || ExtTradesToday>=InpMaxTradesPerDay)
      return;
//--- entry on a break of the range
   double h=ExtRangeHigh-ExtRangeLow;
   if(ExtArmedUp && ask>ExtRangeHigh)
     {
      double lot=LotFor(ask-ExtRangeLow);
      double sl =NormalizeDouble(ExtRangeLow,_Digits);
      double tp =NormalizeDouble(ask+InpTP_Range*h,_Digits);
      ExtArmedUp=false;
      if(lot>0.0 && CanOpen(ORDER_TYPE_BUY,lot,ask,sl,tp) && ExtTrade.Buy(lot,_Symbol,ask,sl,tp,"brk"))
         ExtTradesToday++;
     }
   else
      if(ExtArmedDown && bid<ExtRangeLow)
        {
         double lot=LotFor(ExtRangeHigh-bid);
         double sl =NormalizeDouble(ExtRangeHigh,_Digits);
         double tp =NormalizeDouble(bid-InpTP_Range*h,_Digits);
         ExtArmedDown=false;
         if(lot>0.0 && CanOpen(ORDER_TYPE_SELL,lot,bid,sl,tp) && ExtTrade.Sell(lot,_Symbol,bid,sl,tp,"brk"))
            ExtTradesToday++;
        }
  }
//+------------------------------------------------------------------+
