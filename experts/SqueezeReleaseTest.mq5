//+------------------------------------------------------------------+
//|                                           SqueezeReleaseTest.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Test EA for the volatility squeeze (Bollinger band inside the Keltner channel)."
#property description "Enters on the bar after a squeeze release, in the direction of the momentum."
#property description "Closed bars only, one position, hard stop on every trade, fixed lot."
#property description "Control mode runs the same rules without the squeeze condition."
#include <Trade/Trade.mqh>

//--- entry condition
enum ENUM_SIGNAL_MODE
  {
   SIGNAL_RELEASE = 0, // Enter on squeeze release only
   SIGNAL_CONTROL = 1  // Control: enter on any bar (no squeeze condition)
  };

//--- input parameters
input ENUM_SIGNAL_MODE InpSignalMode     = SIGNAL_RELEASE; // Entry condition
input int              InpBBPeriod       = 20;             // Bollinger period
input double           InpBBDev          = 2.0;            // Bollinger deviation
input int              InpKCPeriod       = 20;             // Keltner period (EMA)
input double           InpKCMultATR      = 1.5;            // Keltner width (ATR multiple)
input int              InpATRPeriod      = 14;             // ATR period
input int              InpMomLookback    = 4;              // Momentum lookback (bars) for direction
input int              InpMinSqueezeBars = 1;              // Minimum squeeze length (bars)
input double           InpSL_ATR         = 2.0;            // Hard stop loss (ATR multiple)
input double           InpTP_ATR         = 2.0;            // Take profit (ATR multiple, 0 = none)
input int              InpHoldBars       = 24;             // Close after this many bars
input double           InpFixedLot       = 0.10;           // Fixed lot
input long             InpMagicNumber    = 20261130;       // Magic number

CTrade   ExtTrade;
int      ExtBBHandle  = INVALID_HANDLE;
int      ExtEMAHandle = INVALID_HANDLE;
int      ExtATRHandle = INVALID_HANDLE;
datetime ExtLastBar   = 0;
//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
//--- check the input parameters
   if(InpBBPeriod<2 || InpKCPeriod<2 || InpATRPeriod<1 || InpMomLookback<1 ||
      InpMinSqueezeBars<1 || InpBBDev<=0.0 || InpKCMultATR<=0.0 || InpSL_ATR<=0.0 ||
      InpTP_ATR<0.0 || InpHoldBars<1 || InpFixedLot<=0.0)
     {
      Print("Invalid input parameters");
      return(INIT_PARAMETERS_INCORRECT);
     }
   ExtTrade.SetExpertMagicNumber(InpMagicNumber);
   ExtTrade.SetDeviationInPoints(20);
//--- create the indicator handles
   ExtBBHandle =iBands(_Symbol,_Period,InpBBPeriod,0,InpBBDev,PRICE_CLOSE);
   ExtEMAHandle=iMA(_Symbol,_Period,InpKCPeriod,0,MODE_EMA,PRICE_CLOSE);
   ExtATRHandle=iATR(_Symbol,_Period,InpATRPeriod);
   if(ExtBBHandle==INVALID_HANDLE || ExtEMAHandle==INVALID_HANDLE || ExtATRHandle==INVALID_HANDLE)
     {
      Print("Failed to create indicator handles");
      return(INIT_FAILED);
     }
   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(ExtBBHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtBBHandle);
   if(ExtEMAHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtEMAHandle);
   if(ExtATRHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtATRHandle);
  }
//+------------------------------------------------------------------+
//| Returns true once per new bar                                    |
//+------------------------------------------------------------------+
bool IsNewBar()
  {
   datetime t=iTime(_Symbol,_Period,0);
   if(t==0 || t==ExtLastBar)
      return(false);
   ExtLastBar=t;
   return(true);
  }
//+------------------------------------------------------------------+
//| One indicator value at a closed bar (shift >= 1)                 |
//| Returns false if the data is not ready yet                       |
//+------------------------------------------------------------------+
bool Value(const int handle,const int buffer,const int shift,double &v)
  {
   double b[1];
   if(CopyBuffer(handle,buffer,shift,1,b)!=1)
      return(false);
   v=b[0];
   return(true);
  }
//+------------------------------------------------------------------+
//| Squeeze state of a closed bar: 1 = on, 0 = off, -1 = not ready   |
//| On: the Bollinger band sits fully inside the Keltner channel     |
//+------------------------------------------------------------------+
int Squeeze(const int shift)
  {
   double bb_up,bb_dn,mid,atr;
   if(!Value(ExtBBHandle,1,shift,bb_up) || !Value(ExtBBHandle,2,shift,bb_dn) ||
      !Value(ExtEMAHandle,0,shift,mid) || !Value(ExtATRHandle,0,shift,atr))
      return(-1);
   double kc_up=mid+InpKCMultATR*atr;
   double kc_dn=mid-InpKCMultATR*atr;
   return((bb_up<kc_up && bb_dn>kc_dn) ? 1 : 0);
  }
//+------------------------------------------------------------------+
//| Release: bar 1 is out of the squeeze and the bars before it      |
//| (2 .. InpMinSqueezeBars+1) were all inside it                    |
//+------------------------------------------------------------------+
bool Released()
  {
   if(Squeeze(1)!=0)
      return(false);
   for(int k=2; k<=InpMinSqueezeBars+1; k++)
      if(Squeeze(k)!=1)
         return(false);
   return(true);
  }
//+------------------------------------------------------------------+
//| Finds the position of this EA on the chart symbol                |
//+------------------------------------------------------------------+
bool FindPosition(ulong &ticket)
  {
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong tk=PositionGetTicket(i);
      if(tk==0)
         continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)
         continue;
      ticket=tk;
      return(true);
     }
   return(false);
  }
//+------------------------------------------------------------------+
//| Fits the fixed lot to the volume limits of the symbol            |
//+------------------------------------------------------------------+
double NormalizeLot(const double lot)
  {
   double vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(vmin<=0.0 || vmax<=0.0 || step<=0.0)
      return(0.0);
   double v=MathFloor(lot/step+1e-9)*step;
   if(v<vmin)
      v=vmin;
   if(v>vmax)
      v=vmax;
   return(NormalizeDouble(v,8));
  }
//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(!IsNewBar())
      return;
//--- manage: close after InpHoldBars bars (stop and target sit at the broker)
   ulong tk=0;
   if(FindPosition(tk))
     {
      datetime opened=(datetime)PositionGetInteger(POSITION_TIME);
      if(iBarShift(_Symbol,_Period,opened)>=InpHoldBars)
         ExtTrade.PositionClose(tk);
      return;
     }
//--- signal, from closed bars only
   if(InpSignalMode==SIGNAL_RELEASE && !Released())
      return;
   double mom=iClose(_Symbol,_Period,1)-iClose(_Symbol,_Period,1+InpMomLookback);
   double atr;
   if(mom==0.0 || !Value(ExtATRHandle,0,1,atr) || atr<=0.0)
      return;
//--- order: stop and target are attached when the position opens
   bool   buy  =(mom>0.0);
   double price=buy ? SymbolInfoDouble(_Symbol,SYMBOL_ASK) : SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double sl   =buy ? price-InpSL_ATR*atr : price+InpSL_ATR*atr;
   double tp   =(InpTP_ATR>0.0) ? (buy ? price+InpTP_ATR*atr : price-InpTP_ATR*atr) : 0.0;
//--- the stops must be farther than the stops level and the freeze level
   double level=(double)MathMax(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
                                SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL))*_Point;
   double spread=SymbolInfoDouble(_Symbol,SYMBOL_ASK)-SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(InpSL_ATR*atr<=level+spread || (InpTP_ATR>0.0 && InpTP_ATR*atr<=level+spread))
      return;
//--- volume and free margin checks
   double lot=NormalizeLot(InpFixedLot);
   if(lot<=0.0)
      return;
   double margin;
   if(!OrderCalcMargin(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,lot,price,margin))
      return;
   if(margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE))
      return;
   sl=NormalizeDouble(sl,_Digits);
   tp=NormalizeDouble(tp,_Digits);
   if(buy)
      ExtTrade.Buy(lot,_Symbol,0.0,sl,tp);
   else
      ExtTrade.Sell(lot,_Symbol,0.0,sl,tp);
  }
//+------------------------------------------------------------------+
