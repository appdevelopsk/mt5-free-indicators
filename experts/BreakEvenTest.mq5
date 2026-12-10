//+------------------------------------------------------------------+
//|                                                BreakEvenTest.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Test EA: does moving the stop to break-even improve a simple EMA cross entry?"
#property description "SL = SL_ATR x ATR(14) = 1R, TP = TP_R x R. Optional break-even at BE_TriggerR."
#property description "Optional CSV journal (common Files folder): the maximum favourable excursion and,"
#property description "for 8 trigger levels, whether each was reached and whether price came back to entry."
#include <Trade/Trade.mqh>

//--- input parameters
input ENUM_TIMEFRAMES InpTF          = PERIOD_H1; // Signal timeframe
input int             InpFastEMA     = 20;        // Fast EMA period
input int             InpSlowEMA     = 50;        // Slow EMA period
input double          InpSL_ATR      = 1.5;       // Stop distance in ATR(14) = 1R
input double          InpTP_R        = 2.0;       // Take profit in R
input double          InpBE_TriggerR = 0.0;       // Move SL to break-even at this profit in R (0 = off)
input double          InpBE_LockR    = 0.0;       // New SL = entry + this many R (0 = exact entry)
input double          InpRiskPct     = 0.5;       // Risk per trade, % of balance
input string          InpLogTag      = "";        // CSV name suffix ("" = no journal)
input long            InpMagicNumber = 20261204;  // Magic number

#define NLV 8
const double ExtLevels[NLV]={0.25,0.5,0.75,1.0,1.25,1.5,1.75,2.0};

CTrade   ExtTrade;
int      ExtFastHandle=INVALID_HANDLE;
int      ExtSlowHandle=INVALID_HANDLE;
int      ExtATRHandle =INVALID_HANDLE;
datetime ExtLastBar   =0;
//--- state of the open trade
ulong    ExtPosId     =0;
int      ExtDir       =0;
double   ExtEntry     =0.0;
double   ExtRDist     =0.0;
double   ExtMfeR      =0.0;
bool     ExtBEDone    =false;
bool     ExtReached[NLV];
bool     ExtBack[NLV];
datetime ExtOpenTime  =0;
int      ExtFile      =INVALID_HANDLE;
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
//| Stops level or freeze level of the symbol, whichever is larger,  |
//| as a price distance                                              |
//+------------------------------------------------------------------+
double StopLevel()
  {
   return((double)MathMax(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
                          SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL))*_Point);
  }
//+------------------------------------------------------------------+
//| Finds the position of this EA on the chart symbol                |
//|                                                                  |
//+------------------------------------------------------------------+
bool FindPosition(ulong &ticket)
  {
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong tk=PositionGetTicket(i);
      if(tk>0 && PositionGetString(POSITION_SYMBOL)==_Symbol &&
         PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)
        {
         ticket=tk;
         return(true);
        }
     }
   return(false);
  }
//+------------------------------------------------------------------+
//| Writes one journal line once the tracked position has closed     |
//|                                                                  |
//+------------------------------------------------------------------+
void Journal()
  {
   if(ExtFile==INVALID_HANDLE || ExtPosId==0)
      return;
   if(!HistorySelectByPosition(ExtPosId))
      return;
   double pnl=0.0,exit_price=0.0;
   string why="";
   for(int i=0; i<HistoryDealsTotal(); i++)
     {
      ulong d=HistoryDealGetTicket(i);
      pnl+=HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_SWAP)+
           HistoryDealGetDouble(d,DEAL_COMMISSION);
      if(HistoryDealGetInteger(d,DEAL_ENTRY)==DEAL_ENTRY_OUT)
        {
         exit_price=HistoryDealGetDouble(d,DEAL_PRICE);
         long r=HistoryDealGetInteger(d,DEAL_REASON);
         why=(r==DEAL_REASON_SL ? "sl" : (r==DEAL_REASON_TP ? "tp" : "other"));
        }
     }
   double res_r=(exit_price-ExtEntry)*ExtDir/ExtRDist;
   string fl="",bk="";
   for(int k=0; k<NLV; k++)
     {
      fl+=(ExtReached[k] ? "1" : "0");
      bk+=(ExtBack[k] ? "1" : "0");
     }
   FileWrite(ExtFile,TimeToString(ExtOpenTime,TIME_DATE|TIME_MINUTES),ExtDir,DoubleToString(ExtEntry,_Digits),
             DoubleToString(ExtRDist,_Digits),DoubleToString(res_r,4),DoubleToString(pnl,2),why,
             DoubleToString(ExtMfeR,4),ExtBEDone ? 1 : 0,fl,bk);
  }
//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
//--- check the input parameters
   if(InpFastEMA<1 || InpFastEMA>=InpSlowEMA || InpSL_ATR<=0.0 || InpTP_R<=0.0 || InpRiskPct<=0.0 ||
      InpBE_TriggerR<0.0 || (InpBE_TriggerR>0.0 && InpBE_LockR>=InpBE_TriggerR))
     {
      Print("Invalid input parameters");
      return(INIT_PARAMETERS_INCORRECT);
     }
   ExtTrade.SetExpertMagicNumber(InpMagicNumber);
   ExtFastHandle=iMA(_Symbol,InpTF,InpFastEMA,0,MODE_EMA,PRICE_CLOSE);
   ExtSlowHandle=iMA(_Symbol,InpTF,InpSlowEMA,0,MODE_EMA,PRICE_CLOSE);
   ExtATRHandle =iATR(_Symbol,InpTF,14);
   if(ExtFastHandle==INVALID_HANDLE || ExtSlowHandle==INVALID_HANDLE || ExtATRHandle==INVALID_HANDLE)
     {
      Print("Failed to create indicator handles");
      return(INIT_FAILED);
     }
//--- optional journal in the common Files folder
   if(InpLogTag!="")
     {
      ExtFile=FileOpen("bev_"+InpLogTag+".csv",FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON,',');
      if(ExtFile!=INVALID_HANDLE)
         FileWrite(ExtFile,"open","dir","entry","rdist","R","pnl","exit","mfeR","be","reached","back");
     }
   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(ExtFile!=INVALID_HANDLE)
      FileClose(ExtFile);
   if(ExtFastHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtFastHandle);
   if(ExtSlowHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtSlowHandle);
   if(ExtATRHandle!=INVALID_HANDLE)
      IndicatorRelease(ExtATRHandle);
  }
//+------------------------------------------------------------------+
//| Tracks the excursion of the open trade and applies break-even    |
//|                                                                  |
//+------------------------------------------------------------------+
void ManageOpenTrade(const ulong ticket)
  {
//--- excursion on the exit side of the book: bid for longs, ask for shorts
   double px=(ExtDir>0) ? SymbolInfoDouble(_Symbol,SYMBOL_BID) : SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double now_r=(px-ExtEntry)*ExtDir/ExtRDist;
   if(now_r>ExtMfeR)
      ExtMfeR=now_r;
   for(int k=0; k<NLV; k++)
     {
      if(!ExtReached[k] && now_r>=ExtLevels[k])
         ExtReached[k]=true;
      else
         if(ExtReached[k] && !ExtBack[k] && now_r<=0.0)
            ExtBack[k]=true;
     }
//--- break-even: move the stop once, if the new stop is valid
   if(InpBE_TriggerR<=0.0 || ExtBEDone || now_r<InpBE_TriggerR)
      return;
   if(!PositionSelectByTicket(ticket))
      return;
   double nsl=NormalizeDouble(ExtEntry+ExtDir*InpBE_LockR*ExtRDist,_Digits);
   double cur_sl=PositionGetDouble(POSITION_SL);
   if(MathAbs(nsl-cur_sl)<_Point/2.0 || (ExtDir>0 && nsl<cur_sl) || (ExtDir<0 && cur_sl>0.0 && nsl>cur_sl))
     {
      ExtBEDone=true;
      return;
     }
   if(MathAbs(px-nsl)<=StopLevel())
      return;
   if(ExtTrade.PositionModify(ticket,nsl,PositionGetDouble(POSITION_TP)))
      ExtBEDone=true;
  }
//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   ulong tk=0;
   bool  open=FindPosition(tk);
   if(!open && ExtPosId!=0)
     {
      Journal();
      ExtPosId=0;
      ExtDir=0;
     }
   if(open && ExtPosId!=0)
      ManageOpenTrade(tk);
//--- new bar check
   datetime bt=iTime(_Symbol,InpTF,0);
   if(bt==0 || bt==ExtLastBar)
      return;
   ExtLastBar=bt;
   if(open)
      return;
//--- EMA cross on the last closed bar: f[0]/s[0] = bar 2, f[1]/s[1] = bar 1
   double f[2],s[2],a[1];
   if(CopyBuffer(ExtFastHandle,0,1,2,f)!=2 || CopyBuffer(ExtSlowHandle,0,1,2,s)!=2 ||
      CopyBuffer(ExtATRHandle,0,1,1,a)!=1)
      return;
   int sig=0;
   if(f[0]<=s[0] && f[1]>s[1])
      sig=1;
   else
      if(f[0]>=s[0] && f[1]<s[1])
         sig=-1;
   if(sig==0)
      return;
//--- stop distance, lot, stops level and margin checks
   double d=InpSL_ATR*a[0];
   double lot=LotFor(d);
   if(lot<=0.0)
      return;
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(d<=StopLevel()+(ask-bid))
      return;
   double margin;
   if(!OrderCalcMargin(sig>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,lot,sig>0 ? ask : bid,margin) ||
      margin>=AccountInfoDouble(ACCOUNT_MARGIN_FREE))
      return;
   bool ok=(sig>0) ? ExtTrade.Buy(lot,_Symbol,ask,NormalizeDouble(ask-d,_Digits),NormalizeDouble(ask+InpTP_R*d,_Digits),"x")
                   : ExtTrade.Sell(lot,_Symbol,bid,NormalizeDouble(bid+d,_Digits),NormalizeDouble(bid-InpTP_R*d,_Digits),"x");
   if(!ok || !FindPosition(tk))
      return;
//--- remember the state of the new trade
   ExtPosId   =PositionGetInteger(POSITION_IDENTIFIER);
   ExtDir     =sig;
   ExtEntry   =PositionGetDouble(POSITION_PRICE_OPEN);
   ExtRDist   =MathAbs(ExtEntry-PositionGetDouble(POSITION_SL));
   ExtOpenTime=(datetime)PositionGetInteger(POSITION_TIME);
   ExtMfeR    =0.0;
   ExtBEDone  =false;
   ArrayInitialize(ExtReached,false);
   ArrayInitialize(ExtBack,false);
   if(ExtRDist<=0.0)
      ExtPosId=0;
  }
//+------------------------------------------------------------------+
