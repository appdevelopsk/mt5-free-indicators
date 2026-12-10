//+------------------------------------------------------------------+
//|                                      TradeHistorySeasonality.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Reads the closed deals of the account and groups the result by calendar month and by weekday."
#property description "Shows how many months of each calendar month (January..December) ended with a loss,"
#property description "and the number of trades and net profit for each weekday. Optional CSV output."
#property script_show_inputs

//--- input parameters
input datetime InpFrom     = D'2000.01.01'; // Read deals from this date
input datetime InpTo       = 0;             // Read deals up to this date (0 = now)
input string   InpSymbol   = "";            // Symbol filter ("" = all symbols)
input long     InpMagic    = -1;            // Magic number filter (-1 = all)
input bool     InpWriteCsv = true;          // Write the tables to a CSV file in MQL5\Files

string ExtMonthNames[12]={"Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"};
string ExtDayNames[7]={"Sun","Mon","Tue","Wed","Thu","Fri","Sat"};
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
//| True for a buy or sell deal (not balance, credit and so on)      |
//|                                                                  |
//+------------------------------------------------------------------+
bool IsTradeDeal(const ulong ticket)
  {
   long type=HistoryDealGetInteger(ticket,DEAL_TYPE);
   return(type==DEAL_TYPE_BUY || type==DEAL_TYPE_SELL);
  }
//+------------------------------------------------------------------+
//| True for a deal that closes a position (fully or partly)         |
//|                                                                  |
//+------------------------------------------------------------------+
bool IsExitDeal(const ulong ticket)
  {
   long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
   return(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY);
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
//--- net result of every calendar month, index = (year-1970)*12+month-1
   double month_net[];
   bool   month_used[];
   int    first_index=INT_MAX;
   int    last_index=-1;
//--- weekday tables
   int    day_trades[7];
   double day_net[7];
   ArrayInitialize(day_trades,0);
   ArrayInitialize(day_net,0.0);
   int total=HistoryDealsTotal();
   int exits=0;
   for(int i=0; i<total; i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0 || !IsTradeDeal(ticket) || !DealPasses(ticket))
         continue;
      double net=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+
                 HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_FEE);
      datetime t=(datetime)HistoryDealGetInteger(ticket,DEAL_TIME);
      MqlDateTime s;
      TimeToStruct(t,s);
      int index=(s.year-1970)*12+s.mon-1;
      if(index<0)
         continue;
      if(index>=ArraySize(month_net))
        {
         int old=ArraySize(month_net);
         ArrayResize(month_net,index+1);
         ArrayResize(month_used,index+1);
         for(int k=old; k<=index; k++)
           {
            month_net[k]=0.0;
            month_used[k]=false;
           }
        }
      month_net[index]+=net;
      month_used[index]=true;
      first_index=MathMin(first_index,index);
      last_index=MathMax(last_index,index);
      //--- weekdays use the closing deal only (day and result of the exit)
      if(IsExitDeal(ticket))
        {
         day_net[s.day_of_week]+=net;
         day_trades[s.day_of_week]++;
         exits++;
        }
     }
   if(exits==0)
     {
      Print("No closed trades found for the selected period and filters.");
      return;
     }
//--- count losing months per calendar month; months without any deal are skipped
   int counted[12];
   int losing[12];
   ArrayInitialize(counted,0);
   ArrayInitialize(losing,0);
   for(int k=first_index; k<=last_index; k++)
     {
      if(!month_used[k])
         continue;
      int m=k%12;
      counted[m]++;
      if(month_net[k]<0.0)
         losing[m]++;
     }
//--- print the tables
   PrintFormat("Closed trades: %d, from %s to %s",exits,TimeToString(InpFrom,TIME_DATE),TimeToString(to,TIME_DATE));
   Print("Month  traded  losing  losing%");
   for(int m=0; m<12; m++)
     {
      double pct=(counted[m]>0 ? 100.0*losing[m]/counted[m] : 0.0);
      PrintFormat("%-5s  %6d  %6d  %6.1f",ExtMonthNames[m],counted[m],losing[m],pct);
     }
   Print("Day    trades  net profit");
   for(int d=0; d<7; d++)
      PrintFormat("%-5s  %6d  %12.2f",ExtDayNames[d],day_trades[d],day_net[d]);
   if(InpWriteCsv)
      WriteCsv(counted,losing,day_trades,day_net);
  }
//+------------------------------------------------------------------+
//| Write both tables to MQL5\Files\TradeHistorySeasonality.csv      |
//|                                                                  |
//+------------------------------------------------------------------+
void WriteCsv(const int &counted[],const int &losing[],const int &day_trades[],const double &day_net[])
  {
   int h=FileOpen("TradeHistorySeasonality.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
   if(h==INVALID_HANDLE)
     {
      Print("Cannot open the CSV file, error ",GetLastError());
      return;
     }
   FileWrite(h,"month","traded_months","losing_months","losing_pct");
   for(int m=0; m<12; m++)
      FileWrite(h,ExtMonthNames[m],counted[m],losing[m],
                DoubleToString(counted[m]>0 ? 100.0*losing[m]/counted[m] : 0.0,1));
   FileWrite(h,"");
   FileWrite(h,"weekday","trades","net_profit");
   for(int d=0; d<7; d++)
      FileWrite(h,ExtDayNames[d],day_trades[d],DoubleToString(day_net[d],2));
   FileClose(h);
   Print("Saved to MQL5\\Files\\TradeHistorySeasonality.csv");
  }
//+------------------------------------------------------------------+
