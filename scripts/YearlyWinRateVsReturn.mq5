//+------------------------------------------------------------------+
//|                                        YearlyWinRateVsReturn.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Groups the closed trades of the account by calendar year and prints, for every year,"
#property description "the number of trades, the win rate, the net profit, the return on the balance at the"
#property description "start of the year and the result of January. Shows whether the lowest win-rate year"
#property description "was also the lowest-return year, and how often a losing January ended a losing year."
#property script_show_inputs

//--- input parameters
input datetime InpFrom     = D'2000.01.01'; // Read deals from this date
input datetime InpTo       = 0;             // Read deals up to this date (0 = now)
input string   InpSymbol   = "";            // Symbol filter ("" = all symbols)
input long     InpMagic    = -1;            // Magic number filter (-1 = all)
input bool     InpWriteCsv = true;          // Write the table to a CSV file in MQL5\Files

//--- one row per calendar year
struct YearRow
  {
   int               year;
   int               trades;
   int               wins;
   double            net;
   double            january;
   double            start_balance;
  };
YearRow ExtRows[];
//+------------------------------------------------------------------+
//| Index of the row of a year; adds the row when it is missing      |
//|                                                                  |
//+------------------------------------------------------------------+
int RowOf(const int year,const double balance)
  {
   int n=ArraySize(ExtRows);
   for(int i=0; i<n; i++)
      if(ExtRows[i].year==year)
         return(i);
   ArrayResize(ExtRows,n+1);
   ExtRows[n].year=year;
   ExtRows[n].trades=0;
   ExtRows[n].wins=0;
   ExtRows[n].net=0.0;
   ExtRows[n].january=0.0;
   ExtRows[n].start_balance=balance;
   return(n);
  }
//+------------------------------------------------------------------+
//| True if the deal passes the symbol and magic filters             |
//|                                                                  |
//+------------------------------------------------------------------+
bool DealPasses(const ulong ticket)
  {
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
//--- read the whole history so that the balance at the start of each year is known
   if(!HistorySelect(0,to))
     {
      Print("HistorySelect failed, error ",GetLastError());
      return;
     }
   double balance=0.0;
   int total=HistoryDealsTotal();
   for(int i=0; i<total; i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0)
         continue;
      double net=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+
                 HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_FEE);
      datetime t=(datetime)HistoryDealGetInteger(ticket,DEAL_TIME);
      long type=HistoryDealGetInteger(ticket,DEAL_TYPE);
      bool trade=(type==DEAL_TYPE_BUY || type==DEAL_TYPE_SELL);
      if(t>=InpFrom && trade && DealPasses(ticket))
        {
         MqlDateTime s;
         TimeToStruct(t,s);
         int r=RowOf(s.year,balance);
         ExtRows[r].net+=net;
         if(s.mon==1)
            ExtRows[r].january+=net;
         long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
         if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY)
           {
            ExtRows[r].trades++;
            if(net>0.0)
               ExtRows[r].wins++;
           }
        }
      //--- every deal (also deposits and other symbols) changes the account balance
      balance+=net;
     }
   int n=ArraySize(ExtRows);
   if(n==0)
     {
      Print("No closed trades found for the selected period and filters.");
      return;
     }
   PrintYears(n);
   if(InpWriteCsv)
      WriteCsv(n);
  }
//+------------------------------------------------------------------+
//| Return of a year in percent of the balance at its start          |
//|                                                                  |
//+------------------------------------------------------------------+
double ReturnPct(const int i)
  {
   if(ExtRows[i].start_balance<=0.0)
      return(0.0);
   return(100.0*ExtRows[i].net/ExtRows[i].start_balance);
  }
//+------------------------------------------------------------------+
//| Win rate of a year in percent                                    |
//|                                                                  |
//+------------------------------------------------------------------+
double WinPct(const int i)
  {
   if(ExtRows[i].trades==0)
      return(0.0);
   return(100.0*ExtRows[i].wins/ExtRows[i].trades);
  }
//+------------------------------------------------------------------+
//| Print the table and the January summary                          |
//|                                                                  |
//+------------------------------------------------------------------+
void PrintYears(const int n)
  {
   Print("Year  trades  win%   net profit   return%   January");
   int low_win=-1,low_ret=-1;
   int jan_loss=0,jan_loss_year_profit=0,year_loss=0,year_loss_jan_loss=0;
   for(int i=0; i<n; i++)
     {
      PrintFormat("%d  %6d  %5.1f  %11.2f  %8.2f  %9.2f",ExtRows[i].year,ExtRows[i].trades,WinPct(i),
                  ExtRows[i].net,ReturnPct(i),ExtRows[i].january);
      if(ExtRows[i].trades==0)
         continue;
      if(low_win<0 || WinPct(i)<WinPct(low_win))
         low_win=i;
      if(low_ret<0 || ReturnPct(i)<ReturnPct(low_ret))
         low_ret=i;
      if(ExtRows[i].january<0.0)
        {
         jan_loss++;
         if(ExtRows[i].net>0.0)
            jan_loss_year_profit++;
        }
      if(ExtRows[i].net<0.0)
        {
         year_loss++;
         if(ExtRows[i].january<0.0)
            year_loss_jan_loss++;
        }
     }
   if(low_win>=0)
      PrintFormat("Lowest win-rate year: %d, lowest-return year: %d",ExtRows[low_win].year,ExtRows[low_ret].year);
   PrintFormat("Years with a losing January: %d, of which ended in profit: %d",jan_loss,jan_loss_year_profit);
   PrintFormat("Losing years: %d, of which began with a losing January: %d",year_loss,year_loss_jan_loss);
   Print("Note: the first and the last year can be partial years.");
  }
//+------------------------------------------------------------------+
//| Write the table to MQL5\Files\YearlyWinRateVsReturn.csv          |
//|                                                                  |
//+------------------------------------------------------------------+
void WriteCsv(const int n)
  {
   int h=FileOpen("YearlyWinRateVsReturn.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
   if(h==INVALID_HANDLE)
     {
      Print("Cannot open the CSV file, error ",GetLastError());
      return;
     }
   FileWrite(h,"year","trades","win_pct","net_profit","return_pct","january_net","start_balance");
   for(int i=0; i<n; i++)
      FileWrite(h,ExtRows[i].year,ExtRows[i].trades,DoubleToString(WinPct(i),1),DoubleToString(ExtRows[i].net,2),
                DoubleToString(ReturnPct(i),2),DoubleToString(ExtRows[i].january,2),
                DoubleToString(ExtRows[i].start_balance,2));
   FileClose(h);
   Print("Saved to MQL5\\Files\\YearlyWinRateVsReturn.csv");
  }
//+------------------------------------------------------------------+
