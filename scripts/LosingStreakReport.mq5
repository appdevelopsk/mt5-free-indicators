//+------------------------------------------------------------------+
//|                                           LosingStreakReport.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Reads the closed trades of the account and counts the series of consecutive losses."
#property description "Prints the win rate, the longest losing and winning series, how often each length of"
#property description "losing series occurred, and the longest losing series that the same win rate would"
#property description "give by chance alone. Optional CSV output."
#property script_show_inputs

//--- input parameters
input datetime InpFrom     = D'2000.01.01'; // Read deals from this date
input datetime InpTo       = 0;             // Read deals up to this date (0 = now)
input string   InpSymbol   = "";            // Symbol filter ("" = all symbols)
input long     InpMagic    = -1;            // Magic number filter (-1 = all)
input bool     InpWriteCsv = true;          // Write the table to a CSV file in MQL5\Files

#define MAX_LEN 15
//+------------------------------------------------------------------+
//| True if the deal is a closing buy or sell deal that passes       |
//| the symbol and magic filters                                     |
//+------------------------------------------------------------------+
bool IsCountedExit(const ulong ticket)
  {
   long type=HistoryDealGetInteger(ticket,DEAL_TYPE);
   if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)
      return(false);
   long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
   if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT && entry!=DEAL_ENTRY_OUT_BY)
      return(false);
   if(InpSymbol!="" && HistoryDealGetString(ticket,DEAL_SYMBOL)!=InpSymbol)
      return(false);
   if(InpMagic>=0 && HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagic)
      return(false);
   return(true);
  }
//+------------------------------------------------------------------+
//| Script program start function                                    |
//+------------------------------------------------------------------+
void OnStart()
  {
   datetime to=(InpTo==0 ? TimeCurrent()+86400 : InpTo);
   if(!HistorySelect(InpFrom,to))
     {
      Print("HistorySelect failed, error ",GetLastError());
      return;
     }
//--- series[k] = number of losing series with the length k (the last cell holds longer ones)
   int series[MAX_LEN+1];
   ArrayInitialize(series,0);
   int trades=0,wins=0;
   int cur_loss=0,cur_win=0,max_loss=0,max_win=0;
   int total=HistoryDealsTotal();
   for(int i=0; i<total; i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0 || !IsCountedExit(ticket))
         continue;
      double net=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+
                 HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_FEE);
      trades++;
      if(net>0.0)
        {
         wins++;
         cur_win++;
         max_win=MathMax(max_win,cur_win);
         if(cur_loss>0)
            series[MathMin(cur_loss,MAX_LEN)]++;
         cur_loss=0;
        }
      else
        {
         cur_loss++;
         max_loss=MathMax(max_loss,cur_loss);
         cur_win=0;
        }
     }
   if(cur_loss>0)
      series[MathMin(cur_loss,MAX_LEN)]++;
   if(trades==0)
     {
      Print("No closed trades found for the selected period and filters.");
      return;
     }
//--- the longest losing series expected by chance: log base 1/q of N*(1-q)
   double q=1.0-(double)wins/trades;
   double expected=0.0;
   if(q>0.0 && q<1.0)
      expected=MathLog(trades*(1.0-q))/MathLog(1.0/q);
   PrintFormat("Closed trades: %d, win rate: %.1f%%",trades,100.0*wins/trades);
   PrintFormat("Longest losing series: %d, longest winning series: %d",max_loss,max_win);
   PrintFormat("Longest losing series expected by chance for this win rate: about %.1f",expected);
   Print("Length  losing series");
   for(int k=1; k<=MAX_LEN; k++)
     {
      if(series[k]==0)
         continue;
      PrintFormat("%s%-5d  %6d",(k==MAX_LEN ? ">=" : "  "),k,series[k]);
     }
   if(InpWriteCsv)
      WriteCsv(series,trades,wins,max_loss,max_win,expected);
  }
//+------------------------------------------------------------------+
//| Write the result to MQL5\Files\LosingStreakReport.csv            |
//|                                                                  |
//+------------------------------------------------------------------+
void WriteCsv(const int &series[],const int trades,const int wins,const int max_loss,const int max_win,
              const double expected)
  {
   int h=FileOpen("LosingStreakReport.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
   if(h==INVALID_HANDLE)
     {
      Print("Cannot open the CSV file, error ",GetLastError());
      return;
     }
   FileWrite(h,"trades","wins","longest_losing","longest_winning","expected_longest_losing");
   FileWrite(h,trades,wins,max_loss,max_win,DoubleToString(expected,1));
   FileWrite(h,"");
   FileWrite(h,"length","losing_series");
   for(int k=1; k<=MAX_LEN; k++)
      FileWrite(h,k,series[k]);
   FileClose(h);
   Print("Saved to MQL5\\Files\\LosingStreakReport.csv");
  }
//+------------------------------------------------------------------+
