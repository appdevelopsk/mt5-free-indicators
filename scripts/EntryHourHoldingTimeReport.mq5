//+------------------------------------------------------------------+
//|                                   EntryHourHoldingTimeReport.mq5 |
//|                                                   app.develop.sk |
//+------------------------------------------------------------------+
#property copyright "app.develop.sk"
#property link      "https://www.mql5.com/en/users/app.develop.sk"
#property version   "1.00"
#property description "Groups the closed positions of the account by the server hour of the entry."
#property description "For every hour it prints the number of positions, the win rate, the net profit"
#property description "and the average holding time. Optional CSV output."
#property script_show_inputs

//--- input parameters
input datetime InpFrom     = D'2000.01.01'; // Read deals from this date
input datetime InpTo       = 0;             // Read deals up to this date (0 = now)
input string   InpSymbol   = "";            // Symbol filter ("" = all symbols)
input long     InpMagic    = -1;            // Magic number filter (-1 = all)
input bool     InpWriteCsv = true;          // Write the table to a CSV file in MQL5\Files

//--- one record per position
struct PositionRow
  {
   long              id;
   datetime          time_in;
   datetime          time_out;
   double            net;
   bool              closed;
  };
PositionRow ExtPos[];
//+------------------------------------------------------------------+
//| Index of the record of a position; adds it when it is missing    |
//| The search starts from the newest record                         |
//+------------------------------------------------------------------+
int RowOf(const long id,const datetime t)
  {
   int n=ArraySize(ExtPos);
   for(int i=n-1; i>=0; i--)
      if(ExtPos[i].id==id)
         return(i);
   ArrayResize(ExtPos,n+1,1024);
   ExtPos[n].id=id;
   ExtPos[n].time_in=t;
   ExtPos[n].time_out=t;
   ExtPos[n].net=0.0;
   ExtPos[n].closed=false;
   return(n);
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
   int total=HistoryDealsTotal();
   for(int i=0; i<total; i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0)
         continue;
      long type=HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)
         continue;
      if(InpSymbol!="" && HistoryDealGetString(ticket,DEAL_SYMBOL)!=InpSymbol)
         continue;
      if(InpMagic>=0 && HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagic)
         continue;
      datetime t=(datetime)HistoryDealGetInteger(ticket,DEAL_TIME);
      int r=RowOf(HistoryDealGetInteger(ticket,DEAL_POSITION_ID),t);
      ExtPos[r].net+=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+
                     HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_FEE);
      long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY)
        {
         ExtPos[r].time_out=t;
         ExtPos[r].closed=true;
        }
     }
//--- tables by the server hour of the entry
   int    count[24];
   int    wins[24];
   double net[24];
   double hold[24];
   ArrayInitialize(count,0);
   ArrayInitialize(wins,0);
   ArrayInitialize(net,0.0);
   ArrayInitialize(hold,0.0);
   int positions=0;
   int n=ArraySize(ExtPos);
   for(int i=0; i<n; i++)
     {
      //--- positions that are still open, or opened before InpFrom, have no complete record
      if(!ExtPos[i].closed || ExtPos[i].time_out<=ExtPos[i].time_in)
         continue;
      MqlDateTime s;
      TimeToStruct(ExtPos[i].time_in,s);
      count[s.hour]++;
      if(ExtPos[i].net>0.0)
         wins[s.hour]++;
      net[s.hour]+=ExtPos[i].net;
      hold[s.hour]+=(double)(ExtPos[i].time_out-ExtPos[i].time_in)/3600.0;
      positions++;
     }
   if(positions==0)
     {
      Print("No closed positions found for the selected period and filters.");
      return;
     }
   PrintFormat("Closed positions: %d",positions);
   Print("Hour  positions  win%   net profit  avg hours held");
   for(int h=0; h<24; h++)
     {
      if(count[h]==0)
         continue;
      PrintFormat("%02d    %9d  %5.1f  %11.2f  %14.1f",h,count[h],100.0*wins[h]/count[h],net[h],hold[h]/count[h]);
     }
   if(InpWriteCsv)
      WriteCsv(count,wins,net,hold);
  }
//+------------------------------------------------------------------+
//| Write the table to MQL5\Files\EntryHourHoldingTimeReport.csv     |
//|                                                                  |
//+------------------------------------------------------------------+
void WriteCsv(const int &count[],const int &wins[],const double &net[],const double &hold[])
  {
   int f=FileOpen("EntryHourHoldingTimeReport.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
   if(f==INVALID_HANDLE)
     {
      Print("Cannot open the CSV file, error ",GetLastError());
      return;
     }
   FileWrite(f,"entry_hour","positions","win_pct","net_profit","avg_hours_held");
   for(int h=0; h<24; h++)
      FileWrite(f,h,count[h],DoubleToString(count[h]>0 ? 100.0*wins[h]/count[h] : 0.0,1),
                DoubleToString(net[h],2),DoubleToString(count[h]>0 ? hold[h]/count[h] : 0.0,1));
   FileClose(f);
   Print("Saved to MQL5\\Files\\EntryHourHoldingTimeReport.csv");
  }
//+------------------------------------------------------------------+
