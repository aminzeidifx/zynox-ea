//+------------------------------------------------------------------+
//| ZYNOX.mq5  v2.00                                                  |
//| Hedge (step) + EMA-cross strategies on one basket                 |
//| Every new position is sized so that the WHOLE basket reaches      |
//| BasketTPMoney after the strategy's own target distance (points).  |
//+------------------------------------------------------------------+
#property copyright "Amin"
#property version   "2.10"
#property strict
#include <Trade\Trade.mqh>

enum ENUM_LOT_MODE
{
   LOT_MANUAL     = 0, // دستی (لات ثابت)
   LOT_BY_BALANCE = 1  // خودکار بر اساس بالانس
};

enum ENUM_DD_PERIOD
{
   DD_DAY   = 0, // روزانه
   DD_WEEK  = 1, // هفتگی
   DD_MONTH = 2  // ماهانه
};

enum ENUM_FIRST_DIR
{
   FIRST_AGAINST_EMA = 0, // خلاف جهت EMA (قیمت بالای EMA = SELL)
   FIRST_WITH_EMA    = 1  // در جهت EMA (قیمت بالای EMA = BUY)
};

enum ENUM_TRADE_MODE
{
   MODE_MANUAL     = 1, // ۱) دستی: ورود با دکمه + هج خودکار
   MODE_AUTO_HEDGE = 2, // ۲) هج خودکار: ورود اول بر اساس EMA + هج
   MODE_CROSS      = 3, // ۳) کراس خودکار (بدون هج)
   MODE_BOTH       = 4  // ۴) هج خودکار (ورود اول EMA) + کراس خودکار
};

//=== تنظیمات ربات ===
ENUM_TRADE_MODE TradeMode    = MODE_MANUAL;      // حالت ربات (۱ تا ۴)

ENUM_LOT_MODE LotMode    = LOT_MANUAL; // روش تعیین لات اول
double LotsInit          = 0.01;   // لات اول (روش دستی)
double BalancePerStep    = 2000.0; // روش بالانس: به ازای هر این مقدار بالانس
double LotPerStep        = 0.01;   // روش بالانس: این مقدار لات
bool   ScaleByFirstLot   = true;   // مبالغ و سقف لات متناسب با لات اول

double BasketTPMoney     = 1.5;    // بستن سبد در این سود (واحد حساب)
int    MaxLayers         = 12;     // حداکثر تعداد پوزیشن
double MaxTotalLots      = 1.00;   // حداکثر مجموع لات
bool   UseMarginBoost    = false;  // با افت مارجین لول، تارگت هج و کراس بزرگ‌تر شود
double MarginBoostLevel  = 2000.0; // وقتی مارجین لول برابر یا کمتر از این (%) شد
double MarginBoostFactor = 2.0;    // تارگت (پوینت) در این ضریب ضرب شود تا بسته شدن سبد
bool   UseHedgeStopOnMargin = false; // حالت ۴: با افت مارجین لول، هج متوقف و فقط کراس ادامه دهد
double HedgeStopMarginLevel = 2000.0; // وقتی مارجین لول برابر یا کمتر از این (%) شد

ENUM_FIRST_DIR FirstPosDir = FIRST_AGAINST_EMA; // جهت ورود اول نسبت به EMA
ENUM_TIMEFRAMES HedgeEMATF = PERIOD_CURRENT;    // تایم‌فریم EMA (جاری = تایم‌فریم چارت)
int    HedgeEMAPeriod    = 20;     // دوره EMA

int    Step1_Layers      = 6;      // پله ۱ تا پوزیشن شماره
int    Step1_Distance    = 200;    // فاصله پله ۱ (پوینت)
int    Step2_Layers      = 8;      // پله ۲ تا پوزیشن شماره
int    Step2_Distance    = 300;    // فاصله پله ۲ (پوینت)
int    Step3_Distance    = 500;    // فاصله پوزیشن‌های بعدی (پوینت)
int    HedgeTargetPoint  = 450;    // لات هر هج طوری که با این حرکت (پوینت) کل سبد به سود هدف برسد

ENUM_TIMEFRAMES CrossTF  = PERIOD_M5; // تایم‌فریم کراس
int    CrossEMAPeriod    = 20;     // دوره EMA
bool   UseCrossTrendFilter = true; // فقط کراس هم‌جهت با روند مجاز باشد
ENUM_TIMEFRAMES CrossTrendTF = PERIOD_M15; // تایم‌فریم روند
int    CrossTrendPeriod  = 200;    // دوره EMA روند (قیمت بالای آن = فقط BUY)
int    CrossTargetPoint  = 300;    // لات هر کراس طوری که با این حرکت (پوینت) کل سبد به سود هدف برسد
bool   UseCrossMinDistance = false; // فیلتر فاصله قیمت روشن باشد
int    CrossMinDistance  = 100;    // حداقل فاصله با آخرین پوزیشن سبد (پوینت)
bool   UseCrossMinTime   = false;  // فیلتر فاصله زمانی روشن باشد
int    CrossMinMinutes   = 5;      // حداقل دقیقه از آخرین ورود کراس

bool   UseSessionFilter  = false;  // فیلتر ساعت روشن باشد
int    Session1StartHour = 8;      // بازه ۱: ساعت شروع
int    Session1StartMin  = 0;      // بازه ۱: دقیقه شروع
int    Session1EndHour   = 13;     // بازه ۱: ساعت پایان
int    Session1EndMin    = 0;      // بازه ۱: دقیقه پایان
int    Session2StartHour = 16;     // بازه ۲: ساعت شروع
int    Session2StartMin  = 0;      // بازه ۲: دقیقه شروع
int    Session2EndHour   = 20;     // بازه ۲: ساعت پایان
int    Session2EndMin    = 0;      // بازه ۲: دقیقه پایان

double DailyProfitMoney     = 0.0;  // هدف روزانه (مبلغ)
double DailyProfitPercent   = 0.0;  // هدف روزانه (درصد بالانس اول روز)
bool   HaltAfterDailyTarget = true; // بعد از هدف، تا فردا متوقف شود

double MaxLossMoney         = 0.0;   // ضرر شناور سبد (مبلغ)
double MaxLossPercent       = 20.0;  // ضرر شناور سبد (درصد بالانس)
double DailyLossLimit       = 0.0;   // ضرر امروز، بسته و باز (مبلغ)
double MinEquity            = 0.0;   // اکوییتی برابر یا کمتر از
bool   UseEmergencyClose   = false; // بستن اضطراری: با افت مارجین لول همه پوزیشن‌ها (با ضرر) بسته شوند
double EmergencyMarginLevel = 120.0; // سطح بستن اضطراری: مارجین لول برابر یا کمتر از (%)
bool   HaltAfterRiskClose   = true;  // بعد از بستن ریسکی تا فردا متوقف
double MaxDrawdownPercent   = 0.0;   // افت اکوییتی از سقف (%)
ENUM_DD_PERIOD MaxDrawdownPeriod = DD_WEEK; // بازه افت (توقف تا پایان بازه)
bool   SaveDDReport         = true;  // ذخیره گزارش افت در CSV

bool   UseMarginLock     = true;   // با افت مارجین لول، سود و زیان سبد قفل شود
double MarginLockLevel   = 150.0;  // مارجین لول برابر یا کمتر از این (%): پوزیشن مخالف هم‌حجم + توقف کامل (باید بالاتر از سطح بستن اضطراری باشد)

int    MaxSpreadPoints   = 60;     // اسپرد بیشتر: توقف ورود خودکار و هج
double MinMarginLevel    = 300.0;  // مارجین لول کمتر: توقف افزودن پوزیشن
int    Slippage          = 30;     // حداکثر لغزش (پوینت)
int    ID                = 2201;   // مجیک نامبر سفارش‌ها

bool   UseAlert          = true;    // هشدار در ترمینال
bool   UsePush           = true;    // نوتیفیکیشن موبایل
bool   AutoNotify        = false;   // حالت ۲ تا ۴: هشدار باز و بسته شدن
int    PanelX            = 10;      // موقعیت افقی اولیه پنل
int    PanelY            = 20;      // موقعیت عمودی اولیه پنل
color  BELineColor       = clrGold; // رنگ خط سر به سر

const string CommentStr = "ZX"; // order comment prefix (internal)
bool AutoCounterMode = false, CrossMode = false, EnableStepHedge = true; // از TradeMode

CTrade trade;
int      g_emaHandle = INVALID_HANDLE;
int      g_hedgeEmaHandle = INVALID_HANDLE;
int      g_trendHandle = INVALID_HANDLE;
datetime g_crossBar = 0;
datetime g_lastCrossTime = 0;
string P = "ZYNOX_";
string K;

// basket state
int      g_count, g_maxLayer;
double   g_lots, g_profit, g_buyLots, g_sellLots, g_sumBuyVO, g_sumSellVO;
long     g_firstTime, g_lastTime, g_firstType, g_lastType;
double   g_firstPrice, g_firstVol, g_lastVol, g_lastPrice;
double   g_scale = 1.0;
double   g_beBid;
bool     g_beValid;
double   g_closedToday = 0;
double   g_closedSnap  = 0;
double   g_dayStartBal = 0;
string   g_status = "Waiting for first position";
string   g_nextInfo = "-";
string   g_blockSent = "";

// protection state
int      g_layerCnt[64];
bool     g_dup = false;
bool     g_dupNotified = false;
ulong    g_lockUntil = 0;
int      g_prevPend = 0;
int      g_prevCount = -1;
bool     g_riskClosing = false;
bool     g_marginBlock = false;
bool     g_marginBoost = false; // stays on until the basket closes
bool     g_hedgeStopped = false; // stays on until the basket closes
bool     g_locked = false;       // margin lock, saved in a global variable

// drawdown monitor
datetime g_ddStart[3];
double   g_ddPeak[3];
double   g_ddMoney[3];
double   g_ddPct[3];
bool     g_ddDirty  = false;
bool     g_ddLoaded = false;
double   g_ctlPeak  = 0;
datetime g_ctlStart = 0;
double   g_curDDPct = 0;
datetime g_autoBar = 0;
string   g_autoMsg = "AUTO: waiting for M1 close";
string   g_autoDirInfo = "-";

// panel
int      g_px, g_py;
string   g_names[];
int      g_ox[];
int      g_oy[];
int      g_page[];
int      g_tab = 0;
int      g_rebuildPage = 0;
string   CPFX = "";
int      g_tfList[9];
color    g_clrList[7];
string   g_clrName[7];

//+------------------------------------------------------------------+
int OnInit()
{
   CPFX = "ZYNOX_CFG_" + _Symbol + "_";
   LoadSettings();
   AutoCounterMode = (TradeMode == MODE_AUTO_HEDGE || TradeMode == MODE_BOTH);
   CrossMode       = (TradeMode == MODE_CROSS || TradeMode == MODE_BOTH);
   EnableStepHedge = (TradeMode != MODE_CROSS);
   
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Alert("This EA needs a HEDGING account.");
      return INIT_FAILED;
   }
   
   trade.SetExpertMagicNumber(ID);
   trade.SetDeviationInPoints(Slippage);
   trade.SetTypeFilling(ORDER_FILLING_IOC);
   K = "ZYNOX_" + _Symbol + "_" + IntegerToString(ID) + "_";
   
   LoadDD();
   g_px = PanelX; g_py = PanelY;
   if(GlobalVariableCheck(K+"X")) g_px = (int)GlobalVariableGet(K+"X");
   if(GlobalVariableCheck(K+"Y")) g_py = (int)GlobalVariableGet(K+"Y");
   
   if(AutoCounterMode)
   {
      g_hedgeEmaHandle = iMA(_Symbol, HedgeEMATF, HedgeEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(g_hedgeEmaHandle == INVALID_HANDLE) return INIT_FAILED;
   }
   if(CrossMode)
   {
      g_emaHandle = iMA(_Symbol, CrossTF, CrossEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(g_emaHandle == INVALID_HANDLE) return INIT_FAILED;
      if(UseCrossTrendFilter)
      {
         g_trendHandle = iMA(_Symbol, CrossTrendTF, CrossTrendPeriod, 0, MODE_EMA, PRICE_CLOSE);
         if(g_trendHandle == INVALID_HANDLE) return INIT_FAILED;
      }
      g_autoMsg = "CROSS: waiting for cross";
   }
   
   if(UseMarginLock && UseEmergencyClose && EmergencyMarginLevel > 0 && MarginLockLevel <= EmergencyMarginLevel)
   { Alert("MarginLockLevel must be above EmergencyMarginLevel."); return INIT_PARAMETERS_INCORRECT; }
   g_locked = GlobalVariableCheck(K + "LOCK");
   
   if(EnableStepHedge && HedgeTargetPoint <= 0) { Alert("HedgeTargetPoint must be > 0."); return INIT_PARAMETERS_INCORRECT; }
   if(CrossMode && CrossTargetPoint <= 0)      { Alert("CrossTargetPoint must be > 0.");  return INIT_PARAMETERS_INCORRECT; }
   
   CreatePanel();
   EventSetTimer(1);
   CalcClosedToday();
   Run();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_emaHandle != INVALID_HANDLE) IndicatorRelease(g_emaHandle);
   if(g_hedgeEmaHandle != INVALID_HANDLE) IndicatorRelease(g_hedgeEmaHandle);
   if(g_trendHandle != INVALID_HANDLE) IndicatorRelease(g_trendHandle);
   if(g_ddLoaded) SaveDD();
   ObjectsDeleteAll(0, P);
}

void Notify(string msg)
{
   string m = "ZYNOX " + _Symbol + ": " + msg;
   Print(m);
   if(UseAlert) Alert(m);
   if(UsePush && !SendNotification(m)) Print("Push failed ", GetLastError());
}

void Say(string msg)
{
   if((AutoCounterMode || CrossMode) && !AutoNotify) Print("ZYNOX: ", msg);
   else Notify(msg);
}

bool   Locked()        { return GetTickCount64() < g_lockUntil; }
void   SetLock(int ms) { g_lockUntil = GetTickCount64() + (ulong)ms; }

datetime DayStart()
{
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

datetime PeriodStart(int i)
{
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   if(i == 2) d.day = 1;
   datetime t = StructToTime(d);
   if(i == 1) t = (datetime)((long)t - (long)((d.day_of_week + 6) % 7) * 86400);
   return t;
}

string DDName(int i) { return (i == 0) ? "Day" : ((i == 1) ? "Week" : "Month"); }
string DK(int i, string f) { return K + "DD" + f + IntegerToString(i); }

void LoadDD()
{
   for(int i = 0; i < 3; i++)
   {
      g_ddStart[i] = 0; g_ddPeak[i] = 0; g_ddMoney[i] = 0; g_ddPct[i] = 0;
      if(GlobalVariableCheck(DK(i, "S")))
      {
         g_ddStart[i] = (datetime)(long)GlobalVariableGet(DK(i, "S"));
         g_ddPeak[i]  = GlobalVariableGet(DK(i, "P"));
         g_ddMoney[i] = GlobalVariableGet(DK(i, "M"));
         g_ddPct[i]   = GlobalVariableGet(DK(i, "X"));
      }
   }
   if(GlobalVariableCheck(K + "CPS"))
   {
      g_ctlStart = (datetime)(long)GlobalVariableGet(K + "CPS");
      g_ctlPeak  = GlobalVariableGet(K + "CPK");
   }
   g_ddLoaded = true;
}

void SaveDD()
{
   if(!g_ddLoaded) return;
   for(int i = 0; i < 3; i++)
   {
      GlobalVariableSet(DK(i, "S"), (double)g_ddStart[i]);
      GlobalVariableSet(DK(i, "P"), g_ddPeak[i]);
      GlobalVariableSet(DK(i, "M"), g_ddMoney[i]);
      GlobalVariableSet(DK(i, "X"), g_ddPct[i]);
   }
   GlobalVariableSet(K + "CPS", (double)g_ctlStart);
   GlobalVariableSet(K + "CPK", g_ctlPeak);
   g_ddDirty = false;
}

void ReportDD(int i)
{
   if(i == 0 && g_ddPct[i] <= 0) return;
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   Print("Max DD ", DDName(i), " ", TimeToString(g_ddStart[i], TIME_DATE), ": ", DoubleToString(g_ddPct[i], 2), "%");
   if(!SaveDDReport) return;
   string fn = "ZYNOX_DD_" + _Symbol + "_" + IntegerToString(ID) + ".csv";
   int h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ, ',');
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0) FileWrite(h, "period", "start", "max_dd_percent", "max_dd_money", "peak_equity", "balance_now", "equity_now");
   FileSeek(h, 0, SEEK_END);
   FileWrite(h, DDName(i), TimeToString(g_ddStart[i], TIME_DATE), DoubleToString(g_ddPct[i], 2), DoubleToString(g_ddMoney[i], 2),
             DoubleToString(g_ddPeak[i], 2), DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2), DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
   FileClose(h);
}

void UpdateDD()
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq <= 0 || !TerminalInfoInteger(TERMINAL_CONNECTED)) return;
   for(int i = 0; i < 3; i++)
   {
      datetime st = PeriodStart(i);
      if(g_ddStart[i] != st)
      {
         if(g_ddStart[i] != 0) ReportDD(i);
         g_ddStart[i] = st; g_ddPeak[i] = eq; g_ddMoney[i] = 0; g_ddPct[i] = 0; g_ddDirty = true;
      }
      if(eq > g_ddPeak[i]) { g_ddPeak[i] = eq; g_ddDirty = true; }
      double dd = g_ddPeak[i] - eq;
      double pct = (g_ddPeak[i] > 0) ? dd / g_ddPeak[i] * 100.0 : 0.0;
      if(pct > g_ddPct[i] + 1e-9) { g_ddPct[i] = pct; g_ddMoney[i] = dd; g_ddDirty = true; }
   }
   datetime cst = PeriodStart((int)MaxDrawdownPeriod);
   if(g_ctlStart != cst) { g_ctlStart = cst; g_ctlPeak = eq; g_ddDirty = true; }
   if(eq > g_ctlPeak)    { g_ctlPeak = eq; g_ddDirty = true; }
   g_curDDPct = (g_ctlPeak > 0) ? (g_ctlPeak - eq) / g_ctlPeak * 100.0 : 0.0;
}

bool DDHalted()
{
   if(!GlobalVariableCheck(K + "DDHALT")) return false;
   return ((datetime)(long)GlobalVariableGet(K + "DDHALT") == PeriodStart((int)MaxDrawdownPeriod));
}

string HaltText()
{
   return DDHalted() ? "HALTED: DD limit (RESUME)" : "HALTED until next day (RESUME)";
}

bool Halted()
{
   if(DDHalted()) return true;
   if(!GlobalVariableCheck(K + "HALT")) return false;
   return ((datetime)(long)GlobalVariableGet(K + "HALT") == DayStart());
}

// --- Dual Session Logic ---
bool IsInRange(int nowMin, int stH, int stM, int enH, int enM)
{
   int st = stH * 60 + stM;
   int en = enH * 60 + enM;
   if(st == en) return true;
   if(st < en) return (nowMin >= st && nowMin < en);
   return (nowMin >= st || nowMin < en);
}

bool InSession()
{
   if(!UseSessionFilter) return true;
   MqlDateTime d; TimeToStruct(TimeLocal(), d); // system clock
   int now = d.hour * 60 + d.min;
   return (IsInRange(now, Session1StartHour, Session1StartMin, Session1EndHour, Session1EndMin) ||
           IsInRange(now, Session2StartHour, Session2StartMin, Session2EndHour, Session2EndMin));
}

string SessionStatusText()
{
   if(!UseSessionFilter) return "";
   return InSession() ? "Active" : "Outside";
}

// checked live on every call, so trading resumes by itself in each window
bool CanOpenNewBasket()
{
   if(Halted()) return false;
   return InSession();
}

//+------------------------------------------------------------------+
double NormLot(double lot, bool roundUp)
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double n    = lot / step;
   n = roundUp ? MathCeil(n - 1e-9) : MathFloor(n + 1e-9);
   lot = n * step;
   if(lot < mn) lot = mn;
   if(lot > mx) lot = mx;
   int d = (int)MathMax(0, MathRound(-MathLog10(step)));
   return NormalizeDouble(lot, d);
}

double CalcInitLot()
{
   double lot = LotsInit;
   if(LotMode == LOT_BY_BALANCE && BalancePerStep > 0)
      lot = AccountInfoDouble(ACCOUNT_BALANCE) / BalancePerStep * LotPerStep;
   return NormLot(lot, false);
}

double CalcScale()
{
   if(!ScaleByFirstLot) return 1.0;
   double ref = (LotMode == LOT_BY_BALANCE) ? LotPerStep : LotsInit;
   if(ref <= 0) return 1.0;
   double fv = (g_count > 0 && g_firstVol > 0) ? g_firstVol : CalcInitLot();
   return fv / ref;
}

bool IsMine(long magic) { return true; }

void Scan()
{
   g_count = 0; g_maxLayer = 0; g_lots = 0; g_profit = 0;
   g_buyLots = 0; g_sellLots = 0; g_sumBuyVO = 0; g_sumSellVO = 0;
   g_firstTime = LONG_MAX; g_lastTime = 0;
   g_firstPrice = 0; g_firstVol = 0; g_firstType = -1;
   g_lastType = -1; g_lastVol = 0; g_lastPrice = 0;
   ArrayInitialize(g_layerCnt, 0);
   g_dup = false;
   string pre = CommentStr + "#";
   
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!IsMine(PositionGetInteger(POSITION_MAGIC))) continue;
      
      g_count++;
      double vol = PositionGetDouble(POSITION_VOLUME);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      long type  = PositionGetInteger(POSITION_TYPE);
      
      g_lots += vol;
      g_profit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      
      string cm = PositionGetString(POSITION_COMMENT);
      if(StringFind(cm, pre) == 0)
      {
         int k = (int)StringToInteger(StringSubstr(cm, StringLen(pre)));
         if(k >= 0 && k < 64) g_layerCnt[k]++;
         if(k > g_maxLayer) g_maxLayer = k;
      }
      
      if(type == POSITION_TYPE_BUY) { g_buyLots += vol; g_sumBuyVO += vol * op; }
      else { g_sellLots += vol; g_sumSellVO += vol * op; }
      
      long t = PositionGetInteger(POSITION_TIME_MSC);
      if(t < g_firstTime) { g_firstTime = t; g_firstPrice = op; g_firstVol = vol; g_firstType = type; }
      if(t >= g_lastTime) { g_lastTime = t; g_lastType = type; g_lastVol = vol; g_lastPrice = op; }
   }
   for(int k = 0; k < 64; k++) if(g_layerCnt[k] > 1) g_dup = true;
}

void CloseAll()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!IsMine(PositionGetInteger(POSITION_MAGIC))) continue;
      trade.PositionClose(tk);
   }
}

// --- Dynamic Step Logic ---
int GetDynamicStep(int currentLayerCount)
{
   int nextLayerIndex = currentLayerCount + 1;
   if(nextLayerIndex <= Step1_Layers) return Step1_Distance;
   if(nextLayerIndex <= Step2_Layers) return Step2_Distance;
   return Step3_Distance;
}

void CheckLotChange()
{
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoDouble(ACCOUNT_BALANCE) <= 0) return;
   double lot = CalcInitLot();
   string mode = (LotMode == LOT_BY_BALANCE) ? " (auto)" : " (manual)";
   if(!GlobalVariableCheck(K + "LOT")) Notify("First lot " + DoubleToString(lot, 2) + mode);
   else
   {
      double old = GlobalVariableGet(K + "LOT");
      if(MathAbs(lot - old) < 1e-8) return;
      Notify("First lot changed " + DoubleToString(old, 2) + " -> " + DoubleToString(lot, 2) + mode);
   }
   GlobalVariableSet(K + "LOT", lot);
}

double PointValuePerLot()
{
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0) return 0;
   return (tv / ts) * _Point;
}

double ProjectedPL(double atBid)
{
   double sp = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double atAsk = atBid + sp;
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0 || tv == 0) return g_profit;
   double k = tv / ts;
   double curBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double curAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double cur_pure = 0, proj_pure = 0;
   if(g_buyLots > 1e-8) { cur_pure += (g_buyLots * curBid - g_sumBuyVO) * k; proj_pure += (g_buyLots * atBid - g_sumBuyVO) * k; }
   if(g_sellLots > 1e-8) { cur_pure += (g_sumSellVO - g_sellLots * curAsk) * k; proj_pure += (g_sumSellVO - g_sellLots * atAsk) * k; }
   return g_profit + (proj_pure - cur_pure);
}

int CountPendings()
{
   int c = 0;
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != ID) continue;
      c++;
   }
   return c;
}

void DeletePendings()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != ID) continue;
      trade.OrderDelete(tk);
   }
}

void EnsurePending(ENUM_ORDER_TYPE type, double price, double lot, string cm, double tol)
{
   price = NormalizeDouble(price, _Digits);
   bool have = false;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != ID) continue;
      ENUM_ORDER_TYPE t = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      double pr = OrderGetDouble(ORDER_PRICE_OPEN);
      double vol = OrderGetDouble(ORDER_VOLUME_CURRENT);
      if(!have && t == type && MathAbs(pr - price) < _Point * 0.5 && vol >= lot - 1e-8 && vol <= lot * (1.0 + tol) + 1e-8) have = true;
      else trade.OrderDelete(tk);
   }
   if(have) return;
   bool ok;
   if(type == ORDER_TYPE_SELL_STOP) ok = trade.SellStop(lot, price, _Symbol, 0, 0, ORDER_TIME_GTC, 0, cm);
   else ok = trade.BuyStop(lot, price, _Symbol, 0, 0, ORDER_TIME_GTC, 0, cm);
   SetLock(1500);
   if(!ok)
   {
      g_status = "Pending failed: " + IntegerToString(trade.ResultRetcode());
      string why = g_status + " lot " + DoubleToString(lot, 2);
      if(g_blockSent != why) { g_blockSent = why; Notify(why); }
   }
}

bool FreshCheck(int expectCount, int layerNo, bool needNoPending)
{
   if(Locked()) return false;
   Scan();
   if(g_count != expectCount) return false;
   if(g_dup) return false;
   if(layerNo >= 0 && layerNo < 64 && g_layerCnt[layerNo] > 0) return false;
   if(needNoPending && (g_prevPend > 0 || CountPendings() > 0)) return false;
   return true;
}

void ComputeBE()
{
   g_beValid = false;
   double net = g_buyLots - g_sellLots;
   if(g_count == 0 || MathAbs(net) < 1e-8) return;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sp = ask - bid;
   double num = g_sumBuyVO - g_sumSellVO;
   if(net > 0) g_beBid = (num + g_sellLots * sp) / net;
   else g_beBid = (num + g_buyLots * sp) / net - sp;
   g_beBid = NormalizeDouble(g_beBid, _Digits);
   g_beValid = true;
}

void DrawBE()
{
   string n = P + "BE";
   if(!g_beValid) { ObjectDelete(0, n); return; }
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_HLINE, 0, 0, 0, g_beBid);
      ObjectSetInteger(0, n, OBJPROP_COLOR, BELineColor);
      ObjectSetInteger(0, n, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetString(0, n, OBJPROP_TOOLTIP, "Basket BE");
   }
   ObjectSetDouble(0, n, OBJPROP_PRICE, g_beBid);
}

void CalcClosedToday()
{
   datetime from = DayStart();
   if(!HistorySelect(from, TimeCurrent() + 60)) return;
   double sum = 0, allSum = 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      allSum += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE);
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      long en = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(en != DEAL_ENTRY_OUT && en != DEAL_ENTRY_OUT_BY && en != DEAL_ENTRY_INOUT) continue;
      if(!IsMine(HistoryDealGetInteger(tk, DEAL_MAGIC))) continue;
      sum += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE);
   }
   g_closedToday = sum;
   g_dayStartBal = AccountInfoDouble(ACCOUNT_BALANCE) - allSum;
}

void DetectEvents()
{
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   if(g_prevCount < 0) { g_prevCount = g_count; g_closedSnap = g_closedToday; return; }
   if(g_count > g_prevCount)
   {
      if(g_prevCount == 0) g_closedSnap = g_closedToday;
      string t = (g_lastType == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      Say("Opened " + t + " " + DoubleToString(g_lastVol, 2) + " @ " + DoubleToString(g_lastPrice, _Digits));
   }
   else if(g_count == 0 && g_prevCount > 0)
   {
      CalcClosedToday();
      double r = g_closedToday - g_closedSnap;
      Say("Basket closed. Result " + DoubleToString(r, 2) + " " + cur);
   }
   g_prevCount = g_count;
}

string RiskCheck()
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(MaxLossMoney > 0 && g_profit <= -MaxLossMoney * g_scale) return "Basket loss limit";
   if(MaxLossPercent > 0 && g_profit <= -bal * MaxLossPercent / 100.0) return "Basket loss % limit";
   if(MinEquity > 0 && eq <= MinEquity * g_scale) return "Equity min";
   if(DailyLossLimit > 0 && (g_closedToday + g_profit) <= -DailyLossLimit * g_scale) return "Daily loss limit";
   if(MaxDrawdownPercent > 0 && g_curDDPct >= MaxDrawdownPercent) return "Max DD limit";
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   if(UseEmergencyClose && EmergencyMarginLevel > 0 && ml > 0 && ml <= EmergencyMarginLevel) return "Margin emergency";
   return "";
}

void StartRiskClose(string why)
{
   g_riskClosing = true;
   Notify("RISK: " + why);
   CloseAll();
   DeletePendings();
   if(StringFind(why, "Max DD") == 0) GlobalVariableSet(K + "DDHALT", (double)PeriodStart((int)MaxDrawdownPeriod));
   else if(HaltAfterRiskClose) GlobalVariableSet(K + "HALT", (double)DayStart());
   g_status = "RISK: " + why;
}

double DailyTarget()
{
   double t = 0;
   if(DailyProfitMoney > 0) t = DailyProfitMoney * g_scale;
   if(DailyProfitPercent > 0 && g_dayStartBal > 0)
   {
      double p = g_dayStartBal * DailyProfitPercent / 100.0;
      t = (t <= 0) ? p : MathMin(t, p);
   }
   return t;
}

void CheckDailyTarget()
{
   double tg = DailyTarget();
   if(tg <= 0) return;
   if(GlobalVariableCheck(K + "DT") && (datetime)(long)GlobalVariableGet(K + "DT") == DayStart()) return;
   double dp = g_closedToday + (g_count > 0 ? g_profit : 0.0);
   if(dp < tg) return;
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   GlobalVariableSet(K + "DT", (double)DayStart());
   Notify("DAILY TARGET reached: " + DoubleToString(dp, 2) + " " + cur);
   if(HaltAfterDailyTarget) GlobalVariableSet(K + "HALT", (double)DayStart());
   if(g_count > 0) { g_riskClosing = true; CloseAll(); DeletePendings(); }
   g_status = "DAILY TARGET";
}

// Margin lock: open the opposite side with the net volume so the basket P/L stops moving
void DoMarginLock(double ml)
{
   if(Locked()) return;
   DeletePendings();
   Scan();
   double net  = g_buyLots - g_sellLots;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double left = MathAbs(net);
   bool ok = true;
   while(ok && left >= step * 0.5)
   {
      double v = NormLot(MathMin(left, mx), false);
      ok = (net > 0) ? trade.Sell(v, _Symbol, 0, 0, 0, CommentStr + "-L") : trade.Buy(v, _Symbol, 0, 0, 0, CommentStr + "-L");
      left -= v;
   }
   SetLock(2500);
   if(!ok)
   {
      g_status = "LOCK failed: " + IntegerToString(trade.ResultRetcode());
      if(g_blockSent != g_status) { g_blockSent = g_status; Notify("MARGIN LOCK FAILED (" + IntegerToString(trade.ResultRetcode()) + ") ML " + DoubleToString(ml, 0) + "%"); }
      return;
   }
   g_locked = true;
   GlobalVariableSet(K + "LOCK", 1);
   Notify("MARGIN LOCK at ML " + DoubleToString(ml, 0) + "% - basket locked, deposit then press UNLOCK");
}

void Block(string why)
{
   DeletePendings();
   g_status = "STOP: " + why;
   if(g_blockSent != why) { g_blockSent = why; Notify("NO NEXT HEDGE (" + why + ")"); }
}

int BoostedTarget(int pts)
{
   if(!g_marginBoost || MarginBoostFactor <= 1.0) return pts;
   return (int)MathRound(pts * MarginBoostFactor);
}

double SizeByTarget(bool wantSell, double lvl, double ask, double bid, int targetPts, bool &noSize)
{
   double entry = wantSell ? MathMin(lvl, bid) : MathMax(lvl, ask);
   double sp = ask - bid;
   double move = targetPts * _Point;
   double endBid = wantSell ? entry - move : entry - sp + move;
   double gain = targetPts - sp / _Point;
   double pv = PointValuePerLot();
   double lot = 0;
   if(gain > 0 && pv > 0)
   {
      double need = (BasketTPMoney * g_scale - ProjectedPL(endBid)) / (pv * gain);
      if(need > SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)) noSize = true;
      lot = NormLot(MathMax(need, 0.0), true);
   }
   else noSize = true;
   return lot;
}

//+------------------------------------------------------------------+
// Main Recovery Logic with Dynamic Steps
//+------------------------------------------------------------------+
void RunRecovery()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double stopLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   bool wantSell = (g_lastType == POSITION_TYPE_BUY);
   int nextLayer = (int)MathMax(g_count, g_maxLayer) + 1;
   
   double lvl, lot;
   double tol = 0.0;
   bool noSize = false;
   string cm = CommentStr + "#" + IntegerToString(nextLayer);
   
   // next hedge level: step distance from the LAST position (200 -> 300 -> 500 by layer)
   lvl = g_lastPrice + (wantSell ? -1 : 1) * GetDynamicStep(g_count) * _Point;
   
   // lot = what the whole basket needs to reach BasketTPMoney after HedgeTargetPoint
   tol = 0.10; // keeps an existing pending if up to 10% larger (avoids re-placing on spread changes)
   lot = SizeByTarget(wantSell, lvl, ask, bid, BoostedTarget(HedgeTargetPoint), noSize);
   
   lvl = NormalizeDouble(lvl, _Digits);
   int currentStep = GetDynamicStep(g_count);
   g_nextInfo = (wantSell ? "SELL STOP " : "BUY STOP ") + DoubleToString(lot, 2) + " @ " + DoubleToString(lvl, _Digits) + " (Step: " + IntegerToString(currentStep) + ")";
   
   if(g_dup) { DeletePendings(); g_status = "HALT: duplicate"; if(!g_dupNotified) { g_dupNotified = true; Notify("HALT: duplicate"); } return; }
   if(g_count >= MaxLayers) { Block("max layers"); return; }
   if(noSize) { Block("no size"); return; }
   if(g_lots + lot > MaxTotalLots * g_scale + 1e-9) { Block("max lots"); return; }
   if(MaxSpreadPoints > 0 && (ask - bid) / _Point > MaxSpreadPoints) { DeletePendings(); g_status = "Spread high"; return; }
   if(g_marginBlock) { Block("margin low"); return; }
   if(Locked()) { g_status = "Syncing..."; return; }
   if(CountPendings() > 0) g_blockSent = "";
   
   g_status = "Running (Step Hedge)";
   
   if(wantSell)
   {
      if(bid <= lvl)
      {
         if(FreshCheck(g_count, nextLayer, true))
         {
            if(trade.Sell(lot, _Symbol, 0, 0, 0, cm)) g_status = "Hedge market";
            SetLock(2500);
         }
      }
      else if(bid - lvl > stopLvl) EnsurePending(ORDER_TYPE_SELL_STOP, lvl, lot, cm, tol);
   }
   else
   {
      if(ask >= lvl)
      {
         if(FreshCheck(g_count, nextLayer, true))
         {
            if(trade.Buy(lot, _Symbol, 0, 0, 0, cm)) g_status = "Hedge market";
            SetLock(2500);
         }
      }
      else if(lvl - ask > stopLvl) EnsurePending(ORDER_TYPE_BUY_STOP, lvl, lot, cm, tol);
   }
}

//+------------------------------------------------------------------+
// AUTO MODES
//+------------------------------------------------------------------+
// EMA of the last closed candle on the chosen timeframe; 0 if not ready
double HedgeEMAValue()
{
   double e[1];
   if(g_hedgeEmaHandle == INVALID_HANDLE || CopyBuffer(g_hedgeEmaHandle, 0, 1, 1, e) != 1) return 0;
   return e[0];
}

// +1 = price above EMA, -1 = price below EMA, 0 = unknown/equal
int AutoDirection()
{
   double ema = HedgeEMAValue();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ema <= 0 || bid <= 0) return 0;
   if(bid > ema) return 1;
   if(bid < ema) return -1;
   return 0;
}

bool AutoCounterEntry(datetime bar)
{
   if(bar == g_autoBar || Locked()) return false;
   g_autoBar = bar;
   if(g_count > 0) return false;
   
   if(!CanOpenNewBasket()) { g_autoMsg = Halted() ? "AUTO: halted" : "AUTO: outside"; g_status = g_autoMsg; return false; }
   
   int dir = AutoDirection();
   if(dir == 0) { g_autoMsg = "AUTO: flat"; g_status = g_autoMsg; return false; }
   
   int openDir = (FirstPosDir == FIRST_WITH_EMA) ? dir : -dir;
   double lot = CalcInitLot();
   
   if(MaxLayers > 0 && g_count >= MaxLayers) { g_autoMsg = "AUTO: max pos"; g_status = g_autoMsg; return false; }
   if(MaxTotalLots > 0 && g_lots + lot > MaxTotalLots * g_scale + 1e-9) { g_autoMsg = "AUTO: max lots"; g_status = g_autoMsg; return false; }
   if(g_marginBlock) { g_autoMsg = "AUTO: margin"; g_status = g_autoMsg; return false; }
   
   double sp = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID)) / _Point;
   if(MaxSpreadPoints > 0 && sp > MaxSpreadPoints) { g_autoMsg = "AUTO: spread"; g_status = g_autoMsg; return false; }
   
   bool ok = (openDir > 0) ? trade.Buy(lot, _Symbol, 0, 0, 0, CommentStr + "#1") : trade.Sell(lot, _Symbol, 0, 0, 0, CommentStr + "#1");
   g_autoMsg = ok ? ("AUTO: " + (openDir > 0 ? "BUY " : "SELL ") + DoubleToString(lot, 2)) : ("AUTO: fail " + IntegerToString(trade.ResultRetcode()));
   g_status = g_autoMsg;
   if(ok) SetLock(1000);
   return ok;
}

void RunCounter()
{
   datetime bar = iTime(_Symbol, PERIOD_M1, 0);
   if(bar == 0) return;
   if(g_autoBar == 0) g_autoBar = bar;
   
   int d = AutoDirection();
   bool withEma = (FirstPosDir == FIRST_WITH_EMA);
   g_autoDirInfo = (d > 0) ? "Price>EMA" : ((d < 0) ? "Price<EMA" : "EMA ?");
   int act = withEma ? d : -d;
   g_nextInfo = g_autoDirInfo + (act > 0 ? " -> BUY" : (act < 0 ? " -> SELL" : "")) + (withEma ? " (with EMA)" : " (against EMA)") + " at M1 close";
   g_status = g_autoMsg;
   
   if(g_count == 0) AutoCounterEntry(bar);
}

//+------------------------------------------------------------------+
// EMA CROSS MODE
//+------------------------------------------------------------------+
int CrossSignal()
{
   double ema[2];
   if(CopyBuffer(g_emaHandle, 0, 1, 2, ema) != 2) return 0;
   double cPrev = iClose(_Symbol, CrossTF, 2);
   double cLast = iClose(_Symbol, CrossTF, 1);
   if(cPrev <= 0 || cLast <= 0) return 0;
   if(cPrev <= ema[0] && cLast > ema[1]) return 1;
   if(cPrev >= ema[0] && cLast < ema[1]) return -1;
   return 0;
}

// +1 = last closed candle above the trend EMA, -1 = below, 0 = unknown
int TrendDir()
{
   double e[1];
   if(g_trendHandle == INVALID_HANDLE || CopyBuffer(g_trendHandle, 0, 1, 1, e) != 1) return 0;
   double c = iClose(_Symbol, CrossTrendTF, 1);
   if(c <= 0 || e[0] <= 0) return 0;
   if(c > e[0]) return 1;
   if(c < e[0]) return -1;
   return 0;
}

void CrossSay(string msg)
{
   g_autoMsg = "CROSS: " + msg;
   g_status = g_autoMsg;
}

bool RunCross()
{
   if(!EnableStepHedge || g_hedgeStopped || g_count == 0) DeletePendings();
   g_nextInfo = "EMA" + IntegerToString(CrossEMAPeriod) + " cross at candle close";
   g_status = g_autoMsg;
   
   datetime bar = iTime(_Symbol, CrossTF, 0);
   if(bar == 0) return false;
   if(g_crossBar == 0) { g_crossBar = bar; return false; }
   if(bar == g_crossBar || Locked()) return false;
   g_crossBar = bar;
   
   int dir = CrossSignal();
   if(dir == 0) return false;
   
   if(UseCrossTrendFilter)
   {
      int td = TrendDir();
      if(td == 0)   { CrossSay("trend unknown"); return false; }
      if(td != dir) { CrossSay("skipped: against trend"); return false; }
   }
   
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(MaxSpreadPoints > 0 && (ask - bid) / _Point > MaxSpreadPoints) { CrossSay("spread high"); return false; }
   
   double lot;
   if(g_count == 0)
   {
      if(!CanOpenNewBasket()) { CrossSay("halted/outside"); return false; }
      lot = CalcInitLot();
   }
   else
   {
      if(g_marginBlock) { CrossSay("margin low"); return false; }
      if(UseCrossMinDistance && MathAbs(bid - g_lastPrice) / _Point < CrossMinDistance) { CrossSay("too close"); return false; }
      if(UseCrossMinTime && g_lastCrossTime > 0 && TimeCurrent() - g_lastCrossTime < CrossMinMinutes * 60) { CrossSay("too soon"); return false; }
      bool noSize = false;
      bool wantSell = (dir < 0);
      lot = SizeByTarget(wantSell, wantSell ? bid : ask, ask, bid, BoostedTarget(CrossTargetPoint), noSize);
      if(noSize) { CrossSay("no size"); return false; }
   }
   
   if(MaxLayers > 0 && g_count >= MaxLayers) { CrossSay("max pos"); return false; }
   if(MaxTotalLots > 0 && g_lots + lot > MaxTotalLots * g_scale + 1e-9) { CrossSay("max lots, need " + DoubleToString(lot, 2)); return false; }
   
   string cm = CommentStr + "#" + IntegerToString((int)MathMax(g_count, g_maxLayer) + 1);
   DeletePendings(); // remove the hedge stop first so both cannot fill
   bool ok = (dir > 0) ? trade.Buy(lot, _Symbol, 0, 0, 0, cm) : trade.Sell(lot, _Symbol, 0, 0, 0, cm);
   if(ok) { g_lastCrossTime = TimeCurrent(); CrossSay((dir > 0 ? "BUY " : "SELL ") + DoubleToString(lot, 2)); }
   else CrossSay("fail " + IntegerToString(trade.ResultRetcode()));
   SetLock(2500);
   return true;
}

//+------------------------------------------------------------------+
void Run()
{
   Scan();
   g_scale = CalcScale();
   UpdateDD();
   ComputeBE();
   DrawBE();
   g_nextInfo = "-";
   CheckLotChange();
   
   int pc = CountPendings();
   if(g_prevPend > 0 && pc == 0) SetLock(2500);
   g_prevPend = pc;
   
   DetectEvents();
   CheckDailyTarget();
   
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   g_marginBlock = (MinMarginLevel > 0 && g_count > 0 && ml > 0 && ml < MinMarginLevel);
   if(g_count == 0) { g_marginBoost = false; g_hedgeStopped = false; }
   else if(UseHedgeStopOnMargin && CrossMode && EnableStepHedge && !g_hedgeStopped && ml > 0 && ml <= HedgeStopMarginLevel)
   {
      g_hedgeStopped = true;
      DeletePendings();
      Notify("Margin level " + DoubleToString(ml, 0) + "% - hedge stopped, cross only");
   }
   if(g_count > 0 && UseMarginBoost && !g_marginBoost && ml > 0 && ml <= MarginBoostLevel)
   {
      g_marginBoost = true;
      Notify("Margin level " + DoubleToString(ml, 0) + "% - targets x" + DoubleToString(MarginBoostFactor, 1));
   }
   
   if(g_count == 0)
   {
      DeletePendings();
      g_blockSent = "";
      if(g_locked) { g_locked = false; GlobalVariableDel(K + "LOCK"); }
      g_riskClosing = false;
      g_dupNotified = false;
      
      if(Halted()) g_status = HaltText();
      else if(AutoCounterMode || CrossMode) g_status = g_autoMsg;
      else g_status = "Waiting";
      
      if(!Halted())
      {
         bool crossOpened = false;
         if(CrossMode) crossOpened = RunCross();
         if(AutoCounterMode && !crossOpened) RunCounter();
      }
      UpdatePanel();
      return;
   }
   
   if(g_riskClosing) { CloseAll(); DeletePendings(); UpdatePanel(); return; }
   
   if(g_locked)
   {
      // locked: only the emergency margin exit stays active; nothing is opened or closed otherwise
      if(UseEmergencyClose && EmergencyMarginLevel > 0 && ml > 0 && ml <= EmergencyMarginLevel) { StartRiskClose("Margin emergency"); UpdatePanel(); return; }
      DeletePendings();
      g_status = "LOCKED (ML " + DoubleToString(ml, 0) + "%) - deposit, then press UNLOCK";
      UpdatePanel();
      return;
   }
   
   string why = RiskCheck();
   if(why != "") { StartRiskClose(why); UpdatePanel(); return; }
   
   if(UseMarginLock && ml > 0 && ml <= MarginLockLevel) { DoMarginLock(ml); UpdatePanel(); return; }
   
   if(Halted()) { DeletePendings(); g_status = HaltText(); UpdatePanel(); return; }
   
   double exitMoney = BasketTPMoney * g_scale;
   if(g_profit >= exitMoney)
   {
      g_status = "Target hit";
      CloseAll();
      DeletePendings();
      UpdatePanel();
      return;
   }
   
   if(CrossMode)
   {
      bool opened = RunCross();
      if(!opened && EnableStepHedge && !g_hedgeStopped) RunRecovery();
   }
   else if(EnableStepHedge) RunRecovery();
   else { DeletePendings(); g_status = "Running (hedge OFF)"; }
   
   UpdatePanel();
}

void OnTick() { Run(); }
void OnTimer()
{
   CalcClosedToday();
   Run();
   if(g_ddDirty) SaveDD();
   if(g_rebuildPage > 0) { int pg = g_rebuildPage; g_rebuildPage = 0; RebuildPage(pg); }
}

//+------------------------------------------------------------------+
// SETTINGS + PANEL: runtime-editable parameters with tabbed UI
// Trading logic is unchanged; parameters are stored in terminal global variables.
//+------------------------------------------------------------------+
const int PANEL_W = 560;
const int PANEL_H = 444;
const int TAB_COUNT = 9;

//+------------------------------------------------------------------+
// Settings storage
//+------------------------------------------------------------------+
double GVGetD(string name, double def)
{
   string k = CPFX + name;
   if(GlobalVariableCheck(k)) return GlobalVariableGet(k);
   GlobalVariableSet(k, def);
   return def;
}
long GVGetL(string name, long def)
{
   string k = CPFX + name;
   if(GlobalVariableCheck(k)) return (long)GlobalVariableGet(k);
   GlobalVariableSet(k, (double)def);
   return def;
}
bool GVGetB(string name, bool def) { return GVGetL(name, def ? 1 : 0) != 0; }
void GVSetD(string name, double v) { GlobalVariableSet(CPFX + name, v); }
void GVSetL(string name, long v)   { GlobalVariableSet(CPFX + name, (double)v); }
void GVSetB(string name, bool v)   { GVSetL(name, v ? 1 : 0); }

void LoadSettings()
{
   TradeMode = (ENUM_TRADE_MODE)GVGetL("TradeMode", (long)TradeMode);
   LotMode = (ENUM_LOT_MODE)GVGetL("LotMode", (long)LotMode);
   LotsInit = GVGetD("LotsInit", LotsInit);
   BalancePerStep = GVGetD("BalancePerStep", BalancePerStep);
   LotPerStep = GVGetD("LotPerStep", LotPerStep);
   ScaleByFirstLot = GVGetB("ScaleByFirstLot", ScaleByFirstLot);
   BasketTPMoney = GVGetD("BasketTPMoney", BasketTPMoney);
   MaxLayers = (int)GVGetL("MaxLayers", MaxLayers);
   MaxTotalLots = GVGetD("MaxTotalLots", MaxTotalLots);
   UseMarginBoost = GVGetB("UseMarginBoost", UseMarginBoost);
   MarginBoostLevel = GVGetD("MarginBoostLevel", MarginBoostLevel);
   MarginBoostFactor = GVGetD("MarginBoostFactor", MarginBoostFactor);
   UseHedgeStopOnMargin = GVGetB("UseHedgeStopOnMargin", UseHedgeStopOnMargin);
   HedgeStopMarginLevel = GVGetD("HedgeStopMarginLevel", HedgeStopMarginLevel);
   FirstPosDir = (ENUM_FIRST_DIR)GVGetL("FirstPosDir", (long)FirstPosDir);
   HedgeEMATF = (ENUM_TIMEFRAMES)GVGetL("HedgeEMATF", (long)HedgeEMATF);
   HedgeEMAPeriod = (int)GVGetL("HedgeEMAPeriod", HedgeEMAPeriod);
   Step1_Layers = (int)GVGetL("Step1_Layers", Step1_Layers);
   Step1_Distance = (int)GVGetL("Step1_Distance", Step1_Distance);
   Step2_Layers = (int)GVGetL("Step2_Layers", Step2_Layers);
   Step2_Distance = (int)GVGetL("Step2_Distance", Step2_Distance);
   Step3_Distance = (int)GVGetL("Step3_Distance", Step3_Distance);
   HedgeTargetPoint = (int)GVGetL("HedgeTargetPoint", HedgeTargetPoint);
   CrossTF = (ENUM_TIMEFRAMES)GVGetL("CrossTF", (long)CrossTF);
   CrossEMAPeriod = (int)GVGetL("CrossEMAPeriod", CrossEMAPeriod);
   UseCrossTrendFilter = GVGetB("UseCrossTrendFilter", UseCrossTrendFilter);
   CrossTrendTF = (ENUM_TIMEFRAMES)GVGetL("CrossTrendTF", (long)CrossTrendTF);
   CrossTrendPeriod = (int)GVGetL("CrossTrendPeriod", CrossTrendPeriod);
   CrossTargetPoint = (int)GVGetL("CrossTargetPoint", CrossTargetPoint);
   UseCrossMinDistance = GVGetB("UseCrossMinDistance", UseCrossMinDistance);
   CrossMinDistance = (int)GVGetL("CrossMinDistance", CrossMinDistance);
   UseCrossMinTime = GVGetB("UseCrossMinTime", UseCrossMinTime);
   CrossMinMinutes = (int)GVGetL("CrossMinMinutes", CrossMinMinutes);
   UseSessionFilter = GVGetB("UseSessionFilter", UseSessionFilter);
   Session1StartHour = (int)GVGetL("Session1StartHour", Session1StartHour);
   Session1StartMin = (int)GVGetL("Session1StartMin", Session1StartMin);
   Session1EndHour = (int)GVGetL("Session1EndHour", Session1EndHour);
   Session1EndMin = (int)GVGetL("Session1EndMin", Session1EndMin);
   Session2StartHour = (int)GVGetL("Session2StartHour", Session2StartHour);
   Session2StartMin = (int)GVGetL("Session2StartMin", Session2StartMin);
   Session2EndHour = (int)GVGetL("Session2EndHour", Session2EndHour);
   Session2EndMin = (int)GVGetL("Session2EndMin", Session2EndMin);
   DailyProfitMoney = GVGetD("DailyProfitMoney", DailyProfitMoney);
   DailyProfitPercent = GVGetD("DailyProfitPercent", DailyProfitPercent);
   HaltAfterDailyTarget = GVGetB("HaltAfterDailyTarget", HaltAfterDailyTarget);
   MaxLossMoney = GVGetD("MaxLossMoney", MaxLossMoney);
   MaxLossPercent = GVGetD("MaxLossPercent", MaxLossPercent);
   DailyLossLimit = GVGetD("DailyLossLimit", DailyLossLimit);
   MinEquity = GVGetD("MinEquity", MinEquity);
   UseEmergencyClose = GVGetB("UseEmergencyClose", UseEmergencyClose);
   EmergencyMarginLevel = GVGetD("EmergencyMarginLevel", EmergencyMarginLevel);
   HaltAfterRiskClose = GVGetB("HaltAfterRiskClose", HaltAfterRiskClose);
   MaxDrawdownPercent = GVGetD("MaxDrawdownPercent", MaxDrawdownPercent);
   MaxDrawdownPeriod = (ENUM_DD_PERIOD)GVGetL("MaxDrawdownPeriod", (long)MaxDrawdownPeriod);
   SaveDDReport = GVGetB("SaveDDReport", SaveDDReport);
   UseMarginLock = GVGetB("UseMarginLock", UseMarginLock);
   MarginLockLevel = GVGetD("MarginLockLevel", MarginLockLevel);
   MaxSpreadPoints = (int)GVGetL("MaxSpreadPoints", MaxSpreadPoints);
   MinMarginLevel = GVGetD("MinMarginLevel", MinMarginLevel);
   Slippage = (int)GVGetL("Slippage", Slippage);
   ID = (int)GVGetL("ID", ID);
   UseAlert = GVGetB("UseAlert", UseAlert);
   UsePush = GVGetB("UsePush", UsePush);
   AutoNotify = GVGetB("AutoNotify", AutoNotify);
   PanelX = (int)GVGetL("PanelX", PanelX);
   PanelY = (int)GVGetL("PanelY", PanelY);
   BELineColor = (color)GVGetL("BELineColor", (long)BELineColor);
}

//+------------------------------------------------------------------+
// UI helpers
//+------------------------------------------------------------------+
void RegItem(string name, int ox, int oy, int page)
{
   int n = ArraySize(g_names);
   ArrayResize(g_names, n + 1);
   ArrayResize(g_ox, n + 1);
   ArrayResize(g_oy, n + 1);
   ArrayResize(g_page, n + 1);
   g_names[n] = name; g_ox[n] = ox; g_oy[n] = oy; g_page[n] = page;
}

void MakeLabel(string name, int ox, int oy, int page)
{
   string n = P + name;
   ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, g_px + ox);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, g_py + oy);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, n, OBJPROP_TEXT, "");
   RegItem(n, ox, oy, page);
}

void MakeButton(string name, string text, int ox, int oy, int w, int h, color bg, int page)
{
   string n = P + name;
   ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, g_px + ox);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, g_py + oy);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   RegItem(n, ox, oy, page);
}

void MakeEdit(string name, int ox, int oy, int w, int page)
{
   string n = P + name;
   ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, g_px + ox);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, g_py + oy);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, 20);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'45,45,60');
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, true);
   ObjectSetString(0, n, OBJPROP_TEXT, "");
   RegItem(n, ox, oy, page);
}

void SetStatus(string msg, color c)
{
   ObjectSetString(0, P + "status", OBJPROP_TEXT, msg);
   ObjectSetInteger(0, P + "status", OBJPROP_COLOR, c);
}

string NumText(double v)
{
   string s = DoubleToString(v, 8);
   while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == '0')
      s = StringSubstr(s, 0, StringLen(s) - 1);
   if(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == '.')
      s = StringSubstr(s, 0, StringLen(s) - 1);
   return (s == "") ? "0" : s;
}

//+------------------------------------------------------------------+
// Original dashboard labels (unchanged)
//+------------------------------------------------------------------+
void SetText(string name, string text, color c = clrWhite)
{
   ObjectSetString(0, P + name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, P + name, OBJPROP_COLOR, c);
}

void UpdatePanel()
{
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double initLot = CalcInitLot();
   double scaledMax = MaxTotalLots * g_scale;
   double scaledTP = BasketTPMoney * g_scale;
   
   SetText("l1", "Pos: " + IntegerToString(g_count) + " | Lot: " + DoubleToString(initLot, 2) + (LotMode == LOT_BY_BALANCE ? " (auto)" : " (man)"));
   SetText("l2", "Lots: " + DoubleToString(g_lots, 2) + " / " + DoubleToString(scaledMax, 2) + " (x" + DoubleToString(g_scale, 2) + ")");
   SetText("l3", "P/L: " + DoubleToString(g_profit, 2) + " " + cur + " (TP " + DoubleToString(scaledTP, 2) + ")", g_profit >= 0 ? clrLime : clrTomato);
   
   double dtg = DailyTarget();
   double dailyDone = g_closedToday + (g_count > 0 ? g_profit : 0.0);
   if(dtg > 0)
   {
      double left = dtg - dailyDone;
      string ls = (left >= 0) ? ("left " + DoubleToString(left, 2)) : ("over +" + DoubleToString(-left, 2));
      SetText("l4", "Daily: " + DoubleToString(dailyDone, 2) + " / " + DoubleToString(dtg, 2) + " (" + ls + ")", dailyDone >= dtg ? clrLime : (dailyDone >= 0 ? clrKhaki : clrTomato));
   }
   else SetText("l4", "Closed: " + DoubleToString(g_closedToday, 2) + " " + cur, g_closedToday >= 0 ? clrLime : clrTomato);
   
   if(g_beValid)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double dist = (g_beBid - bid) / _Point;
      SetText("l5", "BE: " + DoubleToString(g_beBid, _Digits) + " (" + DoubleToString(dist, 0) + " pts)", BELineColor);
   }
   else SetText("l5", "BE: -", clrSilver);
   
   if(CrossMode) SetText("l6", (EnableStepHedge ? "CROSS+HEDGE " : "CROSS ") + IntegerToString(g_count) + "/" + IntegerToString(MaxLayers) + " | " + g_autoMsg, clrAqua);
   else if(AutoCounterMode)
   {
      if(g_count == 0) SetText("l6", "AUTO | " + g_autoDirInfo + " | wait", clrAqua);
      else SetText("l6", "AUTO HEDGE | " + IntegerToString(g_count) + "/" + IntegerToString(MaxLayers), clrAqua);
   }
   else if(!EnableStepHedge) SetText("l6", "Step Hedge: OFF", clrSilver);
   else SetText("l6", "Step Hedge | Next: " + IntegerToString(GetDynamicStep(g_count)) + " pts", clrSilver);
   
   SetText("l7", "Next: " + g_nextInfo + (g_hedgeStopped ? " [Hedge OFF]" : "") + (g_marginBoost ? " [Target x" + DoubleToString(MarginBoostFactor, 1) + "]" : ""));
   
   color sc = clrKhaki;
   if(StringFind(g_status, "HALT") >= 0 || StringFind(g_status, "RISK") >= 0 || StringFind(g_status, "STOP") >= 0 || StringFind(g_status, "LOCK") >= 0) sc = clrTomato;
   SetText("l8", g_status, sc);
   
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   double sp = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID)) / _Point;
   SetText("l9", "Eq " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2) + " | ML " + (ml > 0 ? DoubleToString(ml, 0) + "%" : "-") + " | Sp " + DoubleToString(sp, 0), clrSilver);
   
   for(int i = 0; i < 3; i++)
   {
      color dc = clrSilver;
      if(MaxDrawdownPercent > 0 && i == (int)MaxDrawdownPeriod)
      {
         if(g_ddPct[i] >= MaxDrawdownPercent) dc = clrTomato;
         else if(g_ddPct[i] >= MaxDrawdownPercent * 0.7) dc = clrOrange;
      }
      SetText("l" + IntegerToString(10 + i), "DD " + DDName(i) + ": " + DoubleToString(g_ddPct[i], 2) + "% (" + DoubleToString(g_ddMoney[i], 2) + " " + cur + ")", dc);
   }
   
   string limTxt = (MaxDrawdownPercent > 0) ? "DD lim " + DoubleToString(MaxDrawdownPercent, 1) + "% / " + DDName((int)MaxDrawdownPeriod) : "DD lim: OFF";
   color lc = clrSilver;
   if(MaxDrawdownPercent > 0 && g_curDDPct >= MaxDrawdownPercent * 0.7) lc = clrOrange;
   SetText("l13", limTxt + " | now " + DoubleToString(g_curDDPct, 2) + "%", lc);
   
   if(UseSessionFilter && (AutoCounterMode || CrossMode))
   {
      string s1 = StringFormat("%02d:%02d-%02d:%02d", Session1StartHour, Session1StartMin, Session1EndHour, Session1EndMin);
      string s2 = StringFormat("%02d:%02d-%02d:%02d", Session2StartHour, Session2StartMin, Session2EndHour, Session2EndMin);
      string st = SessionStatusText();
      color scc = clrSilver;
      if(InSession()) scc = clrLime;
      else scc = clrKhaki;
      SetText("l14", "Sess [" + s1 + "] [" + s2 + "] | " + st, scc);
   }
   else SetText("l14", "Session: OFF", clrSilver);
   
   SetText("l15", "Broker: " + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + " | Local: " + TimeToString(TimeLocal(), TIME_SECONDS), clrSilver);
   long left = (long)iTime(_Symbol, PERIOD_CURRENT, 0) + PeriodSeconds(PERIOD_CURRENT) - (long)TimeCurrent();
   if(left < 0) left = 0;
   string lt = (left >= 3600) ? StringFormat("%02d:%02d:%02d", (int)(left / 3600), (int)((left % 3600) / 60), (int)(left % 60))
                              : StringFormat("%02d:%02d", (int)(left / 60), (int)(left % 60));
   SetText("l16", "Candle " + StringSubstr(EnumToString((ENUM_TIMEFRAMES)Period()), 7) + " closes in " + lt, clrKhaki);
   
   ChartRedraw();
}

//+------------------------------------------------------------------+
// Tab and value helpers
//+------------------------------------------------------------------+
string TabName(int i)
{
   if(i == 0) return "Main";
   if(i == 1) return "Strategy";
   if(i == 2) return "Lots";
   if(i == 3) return "Basket";
   if(i == 4) return "Hedge";
   if(i == 5) return "Cross";
   if(i == 6) return "Session";
   if(i == 7) return "Risk";
   return "System";
}

string TradeModeText()
{
   int m = (int)GVGetL("TradeMode", (long)TradeMode);
   if(m == MODE_MANUAL) return "1 - Manual";
   if(m == MODE_AUTO_HEDGE) return "2 - Auto Hedge";
   if(m == MODE_CROSS) return "3 - Cross";
   return "4 - Both";
}
string LotModeText()      { return (LotMode == LOT_MANUAL) ? "Manual" : "By Balance"; }
string FirstPosDirText()  { return (FirstPosDir == FIRST_AGAINST_EMA) ? "Against EMA" : "With EMA"; }
string DDPeriodText()
{
   if(MaxDrawdownPeriod == DD_DAY) return "Day";
   if(MaxDrawdownPeriod == DD_WEEK) return "Week";
   return "Month";
}

void InitLists()
{
   g_tfList[0] = PERIOD_CURRENT; g_tfList[1] = PERIOD_M1;  g_tfList[2] = PERIOD_M5;
   g_tfList[3] = PERIOD_M15;     g_tfList[4] = PERIOD_M30; g_tfList[5] = PERIOD_H1;
   g_tfList[6] = PERIOD_H4;      g_tfList[7] = PERIOD_D1;  g_tfList[8] = PERIOD_W1;
   g_clrList[0] = clrGold;       g_clrName[0] = "Gold";
   g_clrList[1] = clrRed;        g_clrName[1] = "Red";
   g_clrList[2] = clrLime;       g_clrName[2] = "Lime";
   g_clrList[3] = clrAqua;       g_clrName[3] = "Aqua";
   g_clrList[4] = clrWhite;      g_clrName[4] = "White";
   g_clrList[5] = clrYellow;     g_clrName[5] = "Yellow";
   g_clrList[6] = clrDodgerBlue; g_clrName[6] = "Blue";
}

int NextTF(int cur)
{
   int idx = -1;
   for(int i = 0; i < 9; i++) if(g_tfList[i] == cur) { idx = i; break; }
   return g_tfList[(idx + 1) % 9];
}

string TFText(int tf)
{
   string s = EnumToString((ENUM_TIMEFRAMES)tf);
   return StringSubstr(s, 7);
}

color NextColor(color cur)
{
   int idx = -1;
   for(int i = 0; i < 7; i++) if(g_clrList[i] == cur) { idx = i; break; }
   return g_clrList[(idx + 1) % 7];
}

string ColorText(color c)
{
   for(int i = 0; i < 7; i++) if(g_clrList[i] == c) return g_clrName[i];
   return "Custom";
}

//+------------------------------------------------------------------+
// Settings page rows
//+------------------------------------------------------------------+
void RowEdit(string name, string val, int y, int pg, bool rst = false)
{
   MakeLabel("l_" + name, 12, y, pg);
   ObjectSetString(0, P + "l_" + name, OBJPROP_TEXT, name + (rst ? " *" : ""));
   MakeEdit("e_" + name, 320, y - 2, 160, pg);
   ObjectSetString(0, P + "e_" + name, OBJPROP_TEXT, val);
}

void RowButton(string name, string val, int y, int pg, bool rst = false)
{
   MakeLabel("l_" + name, 12, y, pg);
   ObjectSetString(0, P + "l_" + name, OBJPROP_TEXT, name + (rst ? " *" : ""));
   MakeButton("e_" + name, val, 320, y - 2, 160, 20, C'50,50,65', pg);
}

void RowBool(string name, bool v, int y, int pg, bool rst = false)
{
   RowButton(name, v ? "ON" : "OFF", y, pg, rst);
   ObjectSetInteger(0, P + "e_" + name, OBJPROP_BGCOLOR, v ? C'30,110,60' : C'70,70,80');
}

void Legend(int y, int pg)
{
   string n = "legend" + IntegerToString(pg);
   MakeLabel(n, 12, y, pg);
   ObjectSetString(0, P + n, OBJPROP_TEXT, "* = restart EA to apply");
   ObjectSetInteger(0, P + n, OBJPROP_COLOR, clrOrange);
}

//+------------------------------------------------------------------+
// Pages
//+------------------------------------------------------------------+
void PageMain()
{
   int pg = 1;
   MakeButton("buy", "BUY", 10, 58, 60, 24, clrSeaGreen, pg);
   MakeButton("sell", "SELL", 76, 58, 60, 24, clrFireBrick, pg);
   MakeButton("close", "CLOSE", 142, 58, 70, 24, clrDimGray, pg);
   MakeButton("resume", "RESUME", 218, 58, 75, 24, clrSteelBlue, pg);
   MakeButton("unlock", "UNLOCK", 301, 58, 75, 24, clrDarkOrange, pg);
   for(int i = 1; i <= 16; i++)
      MakeLabel("l" + IntegerToString(i), 10, 92 + (i - 1) * 20, pg);
}

void PageStrategy()
{
   int pg = 2;
   RowButton("TradeMode", TradeModeText(), 60, pg, true);
   RowButton("FirstPosDir", FirstPosDirText(), 84, pg);
   Legend(114, pg);
}

void PageLots()
{
   int pg = 3;
   RowButton("LotMode", LotModeText(), 60, pg);
   RowEdit("LotsInit", NumText(LotsInit), 84, pg);
   RowEdit("BalancePerStep", NumText(BalancePerStep), 108, pg);
   RowEdit("LotPerStep", NumText(LotPerStep), 132, pg);
   RowBool("ScaleByFirstLot", ScaleByFirstLot, 156, pg);
}

void PageBasket()
{
   int pg = 4;
   RowEdit("BasketTPMoney", NumText(BasketTPMoney), 60, pg);
   RowEdit("MaxLayers", IntegerToString(MaxLayers), 84, pg);
   RowEdit("MaxTotalLots", NumText(MaxTotalLots), 108, pg);
   RowBool("UseMarginBoost", UseMarginBoost, 132, pg);
   RowEdit("MarginBoostLevel", NumText(MarginBoostLevel), 156, pg);
   RowEdit("MarginBoostFactor", NumText(MarginBoostFactor), 180, pg);
   RowBool("UseHedgeStopOnMargin", UseHedgeStopOnMargin, 204, pg);
   RowEdit("HedgeStopMarginLevel", NumText(HedgeStopMarginLevel), 228, pg);
}

void PageHedge()
{
   int pg = 5;
   RowButton("HedgeEMATF", TFText((int)GVGetL("HedgeEMATF", (long)HedgeEMATF)), 60, pg, true);
   RowEdit("HedgeEMAPeriod", IntegerToString((int)GVGetL("HedgeEMAPeriod", HedgeEMAPeriod)), 84, pg, true);
   RowEdit("Step1_Layers", IntegerToString(Step1_Layers), 108, pg);
   RowEdit("Step1_Distance", IntegerToString(Step1_Distance), 132, pg);
   RowEdit("Step2_Layers", IntegerToString(Step2_Layers), 156, pg);
   RowEdit("Step2_Distance", IntegerToString(Step2_Distance), 180, pg);
   RowEdit("Step3_Distance", IntegerToString(Step3_Distance), 204, pg);
   RowEdit("HedgeTargetPoint", IntegerToString(HedgeTargetPoint), 228, pg);
   Legend(258, pg);
}

void PageCross()
{
   int pg = 6;
   RowButton("CrossTF", TFText((int)GVGetL("CrossTF", (long)CrossTF)), 60, pg, true);
   RowEdit("CrossEMAPeriod", IntegerToString((int)GVGetL("CrossEMAPeriod", CrossEMAPeriod)), 84, pg, true);
   RowBool("UseCrossTrendFilter", GVGetB("UseCrossTrendFilter", UseCrossTrendFilter), 108, pg, true);
   RowButton("CrossTrendTF", TFText((int)GVGetL("CrossTrendTF", (long)CrossTrendTF)), 132, pg, true);
   RowEdit("CrossTrendPeriod", IntegerToString((int)GVGetL("CrossTrendPeriod", CrossTrendPeriod)), 156, pg, true);
   RowEdit("CrossTargetPoint", IntegerToString(CrossTargetPoint), 180, pg);
   RowBool("UseCrossMinDistance", UseCrossMinDistance, 204, pg);
   RowEdit("CrossMinDistance", IntegerToString(CrossMinDistance), 228, pg);
   RowBool("UseCrossMinTime", UseCrossMinTime, 252, pg);
   RowEdit("CrossMinMinutes", IntegerToString(CrossMinMinutes), 276, pg);
   Legend(306, pg);
}

void PageSession()
{
   int pg = 7;
   RowBool("UseSessionFilter", UseSessionFilter, 60, pg);
   RowEdit("Session1StartHour", IntegerToString(Session1StartHour), 84, pg);
   RowEdit("Session1StartMin", IntegerToString(Session1StartMin), 108, pg);
   RowEdit("Session1EndHour", IntegerToString(Session1EndHour), 132, pg);
   RowEdit("Session1EndMin", IntegerToString(Session1EndMin), 156, pg);
   RowEdit("Session2StartHour", IntegerToString(Session2StartHour), 180, pg);
   RowEdit("Session2StartMin", IntegerToString(Session2StartMin), 204, pg);
   RowEdit("Session2EndHour", IntegerToString(Session2EndHour), 228, pg);
   RowEdit("Session2EndMin", IntegerToString(Session2EndMin), 252, pg);
}

void PageRisk()
{
   int pg = 8;
   RowEdit("DailyProfitMoney", NumText(DailyProfitMoney), 60, pg);
   RowEdit("DailyProfitPercent", NumText(DailyProfitPercent), 84, pg);
   RowBool("HaltAfterDailyTarget", HaltAfterDailyTarget, 108, pg);
   RowEdit("MaxLossMoney", NumText(MaxLossMoney), 132, pg);
   RowEdit("MaxLossPercent", NumText(MaxLossPercent), 156, pg);
   RowEdit("DailyLossLimit", NumText(DailyLossLimit), 180, pg);
   RowEdit("MinEquity", NumText(MinEquity), 204, pg);
   RowBool("UseEmergencyClose", UseEmergencyClose, 228, pg);
   RowEdit("EmergencyMarginLevel", NumText(EmergencyMarginLevel), 252, pg);
   RowBool("HaltAfterRiskClose", HaltAfterRiskClose, 276, pg);
   RowEdit("MaxDrawdownPercent", NumText(MaxDrawdownPercent), 300, pg);
   RowButton("MaxDrawdownPeriod", DDPeriodText(), 324, pg);
   RowBool("SaveDDReport", SaveDDReport, 348, pg);
   RowBool("UseMarginLock", UseMarginLock, 372, pg);
   RowEdit("MarginLockLevel", NumText(MarginLockLevel), 396, pg);
}

void PageSystem()
{
   int pg = 9;
   RowEdit("MaxSpreadPoints", IntegerToString(MaxSpreadPoints), 60, pg);
   RowEdit("MinMarginLevel", NumText(MinMarginLevel), 84, pg);
   RowEdit("Slippage", IntegerToString(Slippage), 108, pg);
   RowEdit("ID", IntegerToString((int)GVGetL("ID", ID)), 132, pg, true);
   RowBool("UseAlert", UseAlert, 156, pg);
   RowBool("UsePush", UsePush, 180, pg);
   RowBool("AutoNotify", AutoNotify, 204, pg);
   RowEdit("PanelX", IntegerToString(PanelX), 228, pg);
   RowEdit("PanelY", IntegerToString(PanelY), 252, pg);
   RowButton("BELineColor", ColorText(BELineColor), 276, pg);
   Legend(306, pg);
}

void CreatePage(int pg)
{
   if(pg == 1) PageMain();
   else if(pg == 2) PageStrategy();
   else if(pg == 3) PageLots();
   else if(pg == 4) PageBasket();
   else if(pg == 5) PageHedge();
   else if(pg == 6) PageCross();
   else if(pg == 7) PageSession();
   else if(pg == 8) PageRisk();
   else if(pg == 9) PageSystem();
}

void RebuildPage(int pg)
{
   for(int i = 0; i < ArraySize(g_names); i++)
   {
      if(g_page[i] == pg)
      {
         ObjectDelete(0, g_names[i]);
         int n = ArraySize(g_names);
         for(int j = i; j < n - 1; j++)
         {
            g_names[j] = g_names[j + 1]; g_ox[j] = g_ox[j + 1];
            g_oy[j] = g_oy[j + 1];       g_page[j] = g_page[j + 1];
         }
         ArrayResize(g_names, n - 1);
         ArrayResize(g_ox, n - 1);
         ArrayResize(g_oy, n - 1);
         ArrayResize(g_page, n - 1);
         i--;
      }
   }
   CreatePage(pg);
   MoveAll();
}

//+------------------------------------------------------------------+
// Panel creation, tabs, dragging
//+------------------------------------------------------------------+
void CreatePanel()
{
   ArrayResize(g_names, 0);
   ArrayResize(g_ox, 0);
   ArrayResize(g_oy, 0);
   ArrayResize(g_page, 0);
   InitLists();

   string bg = P + "bg";
   ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, g_px);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, g_py);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, PANEL_W);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, PANEL_H);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'30,30,40');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, bg, OBJPROP_SELECTED, false);
   ObjectSetString(0, bg, OBJPROP_TOOLTIP, "Drag me");
   RegItem(bg, 0, 0, 0);

   MakeLabel("title", 10, 6, 0);
   ObjectSetString(0, P + "title", OBJPROP_TEXT, "ZYNOX v2.10 | Mode " + IntegerToString((int)TradeMode));
   ObjectSetInteger(0, P + "title", OBJPROP_COLOR, clrSilver);

   int tw = (PANEL_W - 16) / TAB_COUNT;
   for(int i = 0; i < TAB_COUNT; i++)
      MakeButton("tab" + IntegerToString(i), TabName(i), 8 + i * tw, 28, tw - 2, 22, C'50,50,65', 0);

   MakeLabel("status", 10, PANEL_H - 20, 0);
   ObjectSetInteger(0, P + "status", OBJPROP_COLOR, clrSilver);

   for(int pg = 1; pg <= 9; pg++) CreatePage(pg);
   SwitchTab(0);
}

void SwitchTab(int t)
{
   g_tab = t;
   for(int i = 0; i < TAB_COUNT; i++)
   {
      string n = P + "tab" + IntegerToString(i);
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, (i == t) ? C'70,110,180' : C'50,50,65');
   }
   MoveAll();
}

void MoveAll()
{
   for(int i = 0; i < ArraySize(g_names); i++)
   {
      bool vis = (g_page[i] == 0 || g_page[i] == g_tab + 1);
      ObjectSetInteger(0, g_names[i], OBJPROP_XDISTANCE, g_px + g_ox[i]);
      ObjectSetInteger(0, g_names[i], OBJPROP_YDISTANCE, vis ? g_py + g_oy[i] : -10000);
   }
   ChartRedraw();
}

//+------------------------------------------------------------------+
// Settings event handlers
//+------------------------------------------------------------------+
void OnControlClick(string name)
{
   ObjectSetInteger(0, P + "e_" + name, OBJPROP_STATE, false);
   bool restart = false;
   bool known = true;
   if(name=="TradeMode") { int cur = (int)GVGetL("TradeMode", (long)TradeMode); GVSetL("TradeMode", (cur % 4) + 1); restart = true; }
   else if(name=="FirstPosDir") { FirstPosDir = (FirstPosDir == FIRST_AGAINST_EMA) ? FIRST_WITH_EMA : FIRST_AGAINST_EMA; GVSetL("FirstPosDir", (long)FirstPosDir); }
   else if(name=="LotMode") { LotMode = (LotMode == LOT_MANUAL) ? LOT_BY_BALANCE : LOT_MANUAL; GVSetL("LotMode", (long)LotMode); }
   else if(name=="ScaleByFirstLot") { ScaleByFirstLot = !ScaleByFirstLot; GVSetB("ScaleByFirstLot", ScaleByFirstLot); }
   else if(name=="UseMarginBoost") { UseMarginBoost = !UseMarginBoost; GVSetB("UseMarginBoost", UseMarginBoost); }
   else if(name=="UseHedgeStopOnMargin") { UseHedgeStopOnMargin = !UseHedgeStopOnMargin; GVSetB("UseHedgeStopOnMargin", UseHedgeStopOnMargin); }
   else if(name=="HedgeEMATF") { int cur = (int)GVGetL("HedgeEMATF", (long)HedgeEMATF); GVSetL("HedgeEMATF", NextTF(cur)); restart = true; }
   else if(name=="CrossTF") { int cur = (int)GVGetL("CrossTF", (long)CrossTF); GVSetL("CrossTF", NextTF(cur)); restart = true; }
   else if(name=="UseCrossTrendFilter") { bool cur = GVGetB("UseCrossTrendFilter", UseCrossTrendFilter); GVSetB("UseCrossTrendFilter", !cur); restart = true; }
   else if(name=="CrossTrendTF") { int cur = (int)GVGetL("CrossTrendTF", (long)CrossTrendTF); GVSetL("CrossTrendTF", NextTF(cur)); restart = true; }
   else if(name=="UseCrossMinDistance") { UseCrossMinDistance = !UseCrossMinDistance; GVSetB("UseCrossMinDistance", UseCrossMinDistance); }
   else if(name=="UseCrossMinTime") { UseCrossMinTime = !UseCrossMinTime; GVSetB("UseCrossMinTime", UseCrossMinTime); }
   else if(name=="UseSessionFilter") { UseSessionFilter = !UseSessionFilter; GVSetB("UseSessionFilter", UseSessionFilter); }
   else if(name=="HaltAfterDailyTarget") { HaltAfterDailyTarget = !HaltAfterDailyTarget; GVSetB("HaltAfterDailyTarget", HaltAfterDailyTarget); }
   else if(name=="UseEmergencyClose") { UseEmergencyClose = !UseEmergencyClose; GVSetB("UseEmergencyClose", UseEmergencyClose); }
   else if(name=="HaltAfterRiskClose") { HaltAfterRiskClose = !HaltAfterRiskClose; GVSetB("HaltAfterRiskClose", HaltAfterRiskClose); }
   else if(name=="MaxDrawdownPeriod") { MaxDrawdownPeriod = (ENUM_DD_PERIOD)(((int)MaxDrawdownPeriod + 1) % 3); GVSetL("MaxDrawdownPeriod", (long)MaxDrawdownPeriod); }
   else if(name=="SaveDDReport") { SaveDDReport = !SaveDDReport; GVSetB("SaveDDReport", SaveDDReport); }
   else if(name=="UseMarginLock") { UseMarginLock = !UseMarginLock; GVSetB("UseMarginLock", UseMarginLock); }
   else if(name=="UseAlert") { UseAlert = !UseAlert; GVSetB("UseAlert", UseAlert); }
   else if(name=="UsePush") { UsePush = !UsePush; GVSetB("UsePush", UsePush); }
   else if(name=="AutoNotify") { AutoNotify = !AutoNotify; GVSetB("AutoNotify", AutoNotify); }
   else if(name=="BELineColor") { BELineColor = NextColor(BELineColor); GVSetL("BELineColor", (long)BELineColor); ObjectSetInteger(0, P + "BE", OBJPROP_COLOR, BELineColor); }
   else known = false;
   if(!known) return;
   g_rebuildPage = g_tab + 1;
   SetStatus("Saved: " + name + (restart ? "  * restart EA to apply" : ""), restart ? clrOrange : clrLime);
}

void OnControlEdit(string name)
{
   string txt = ObjectGetString(0, P + "e_" + name, OBJPROP_TEXT);
   double v = StringToDouble(txt);
   int iv = (int)v;
   bool restart = false;
   bool known = true;
   bool ok = true;
   if(name=="LotsInit") { ok = v > 0; if(ok) { LotsInit = v; GVSetD("LotsInit", v); } }
   else if(name=="BalancePerStep") { ok = v > 0; if(ok) { BalancePerStep = v; GVSetD("BalancePerStep", v); } }
   else if(name=="LotPerStep") { ok = v > 0; if(ok) { LotPerStep = v; GVSetD("LotPerStep", v); } }
   else if(name=="BasketTPMoney") { ok = v > 0; if(ok) { BasketTPMoney = v; GVSetD("BasketTPMoney", v); } }
   else if(name=="MaxLayers") { ok = iv >= 0; if(ok) { MaxLayers = iv; GVSetL("MaxLayers", iv); } }
   else if(name=="MaxTotalLots") { ok = v >= 0; if(ok) { MaxTotalLots = v; GVSetD("MaxTotalLots", v); } }
   else if(name=="MarginBoostLevel") { ok = v > 0; if(ok) { MarginBoostLevel = v; GVSetD("MarginBoostLevel", v); } }
   else if(name=="MarginBoostFactor") { ok = v > 0; if(ok) { MarginBoostFactor = v; GVSetD("MarginBoostFactor", v); } }
   else if(name=="HedgeStopMarginLevel") { ok = v > 0; if(ok) { HedgeStopMarginLevel = v; GVSetD("HedgeStopMarginLevel", v); } }
   else if(name=="HedgeEMAPeriod") { ok = iv > 0; if(ok) { GVSetL("HedgeEMAPeriod", iv); restart = true; } }
   else if(name=="Step1_Layers") { ok = iv >= 0; if(ok) { Step1_Layers = iv; GVSetL("Step1_Layers", iv); } }
   else if(name=="Step1_Distance") { ok = iv > 0; if(ok) { Step1_Distance = iv; GVSetL("Step1_Distance", iv); } }
   else if(name=="Step2_Layers") { ok = iv >= 0; if(ok) { Step2_Layers = iv; GVSetL("Step2_Layers", iv); } }
   else if(name=="Step2_Distance") { ok = iv > 0; if(ok) { Step2_Distance = iv; GVSetL("Step2_Distance", iv); } }
   else if(name=="Step3_Distance") { ok = iv > 0; if(ok) { Step3_Distance = iv; GVSetL("Step3_Distance", iv); } }
   else if(name=="HedgeTargetPoint") { ok = iv > 0; if(ok) { HedgeTargetPoint = iv; GVSetL("HedgeTargetPoint", iv); } }
   else if(name=="CrossEMAPeriod") { ok = iv > 0; if(ok) { GVSetL("CrossEMAPeriod", iv); restart = true; } }
   else if(name=="CrossTrendPeriod") { ok = iv > 0; if(ok) { GVSetL("CrossTrendPeriod", iv); restart = true; } }
   else if(name=="CrossTargetPoint") { ok = iv > 0; if(ok) { CrossTargetPoint = iv; GVSetL("CrossTargetPoint", iv); } }
   else if(name=="CrossMinDistance") { ok = iv >= 0; if(ok) { CrossMinDistance = iv; GVSetL("CrossMinDistance", iv); } }
   else if(name=="CrossMinMinutes") { ok = iv >= 0; if(ok) { CrossMinMinutes = iv; GVSetL("CrossMinMinutes", iv); } }
   else if(name=="Session1StartHour") { ok = iv >= 0 && iv <= 23; if(ok) { Session1StartHour = iv; GVSetL("Session1StartHour", iv); } }
   else if(name=="Session1StartMin") { ok = iv >= 0 && iv <= 59; if(ok) { Session1StartMin = iv; GVSetL("Session1StartMin", iv); } }
   else if(name=="Session1EndHour") { ok = iv >= 0 && iv <= 23; if(ok) { Session1EndHour = iv; GVSetL("Session1EndHour", iv); } }
   else if(name=="Session1EndMin") { ok = iv >= 0 && iv <= 59; if(ok) { Session1EndMin = iv; GVSetL("Session1EndMin", iv); } }
   else if(name=="Session2StartHour") { ok = iv >= 0 && iv <= 23; if(ok) { Session2StartHour = iv; GVSetL("Session2StartHour", iv); } }
   else if(name=="Session2StartMin") { ok = iv >= 0 && iv <= 59; if(ok) { Session2StartMin = iv; GVSetL("Session2StartMin", iv); } }
   else if(name=="Session2EndHour") { ok = iv >= 0 && iv <= 23; if(ok) { Session2EndHour = iv; GVSetL("Session2EndHour", iv); } }
   else if(name=="Session2EndMin") { ok = iv >= 0 && iv <= 59; if(ok) { Session2EndMin = iv; GVSetL("Session2EndMin", iv); } }
   else if(name=="DailyProfitMoney") { ok = v >= 0; if(ok) { DailyProfitMoney = v; GVSetD("DailyProfitMoney", v); } }
   else if(name=="DailyProfitPercent") { ok = v >= 0; if(ok) { DailyProfitPercent = v; GVSetD("DailyProfitPercent", v); } }
   else if(name=="MaxLossMoney") { ok = v >= 0; if(ok) { MaxLossMoney = v; GVSetD("MaxLossMoney", v); } }
   else if(name=="MaxLossPercent") { ok = v >= 0; if(ok) { MaxLossPercent = v; GVSetD("MaxLossPercent", v); } }
   else if(name=="DailyLossLimit") { ok = v >= 0; if(ok) { DailyLossLimit = v; GVSetD("DailyLossLimit", v); } }
   else if(name=="MinEquity") { ok = v >= 0; if(ok) { MinEquity = v; GVSetD("MinEquity", v); } }
   else if(name=="EmergencyMarginLevel") { ok = v > 0 && (!UseMarginLock || !UseEmergencyClose || MarginLockLevel > v); if(ok) { EmergencyMarginLevel = v; GVSetD("EmergencyMarginLevel", v); } }
   else if(name=="MaxDrawdownPercent") { ok = v >= 0; if(ok) { MaxDrawdownPercent = v; GVSetD("MaxDrawdownPercent", v); } }
   else if(name=="MarginLockLevel") { ok = v > 0 && (!UseMarginLock || !UseEmergencyClose || v > EmergencyMarginLevel); if(ok) { MarginLockLevel = v; GVSetD("MarginLockLevel", v); } }
   else if(name=="MaxSpreadPoints") { ok = iv >= 0; if(ok) { MaxSpreadPoints = iv; GVSetL("MaxSpreadPoints", iv); } }
   else if(name=="MinMarginLevel") { ok = v >= 0; if(ok) { MinMarginLevel = v; GVSetD("MinMarginLevel", v); } }
   else if(name=="Slippage") { ok = iv >= 0; if(ok) { Slippage = iv; GVSetL("Slippage", iv); trade.SetDeviationInPoints(Slippage); } }
   else if(name=="ID") { ok = iv > 0; if(ok) { GVSetL("ID", iv); restart = true; } }
   else if(name=="PanelX") { ok = iv >= 0; if(ok) { PanelX = iv; GVSetL("PanelX", iv); g_px = iv; GlobalVariableSet(K + "X", g_px); } }
   else if(name=="PanelY") { ok = iv >= 0; if(ok) { PanelY = iv; GVSetL("PanelY", iv); g_py = iv; GlobalVariableSet(K + "Y", g_py); } }
   else known = false;
   if(!known) return;
   if(!ok) SetStatus("Invalid value: " + name, clrTomato);
   else SetStatus("Saved: " + name + (restart ? "  * restart EA to apply" : ""), restart ? clrOrange : clrLime);
   g_rebuildPage = g_tab + 1;
}

//+------------------------------------------------------------------+
// Chart events
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_DRAG)
   {
      if(StringFind(sparam, P) != 0) return;
      if(sparam != P + "bg") { MoveAll(); return; }
      g_px = (int)ObjectGetInteger(0, P + "bg", OBJPROP_XDISTANCE);
      g_py = (int)ObjectGetInteger(0, P + "bg", OBJPROP_YDISTANCE);
      ObjectSetInteger(0, P + "bg", OBJPROP_SELECTED, false);
      GlobalVariableSet(K + "X", g_px);
      GlobalVariableSet(K + "Y", g_py);
      PanelX = g_px; PanelY = g_py;
      GVSetL("PanelX", g_px); GVSetL("PanelY", g_py);
      MoveAll();
      return;
   }
   if(id == CHARTEVENT_OBJECT_END_EDIT)
   {
      if(StringFind(sparam, P + "e_") == 0)
         OnControlEdit(StringSubstr(sparam, StringLen(P + "e_")));
      return;
   }
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(StringFind(sparam, P + "tab") == 0)
   {
      int t = (int)StringToInteger(StringSubstr(sparam, StringLen(P + "tab")));
      if(t >= 0 && t < TAB_COUNT) SwitchTab(t);
      return;
   }
   if(StringFind(sparam, P + "e_") == 0)
   {
      OnControlClick(StringSubstr(sparam, StringLen(P + "e_")));
      return;
   }
   if(sparam == P + "buy" || sparam == P + "sell")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      if(AutoCounterMode || CrossMode) { g_status = "AUTO: manual disabled"; UpdatePanel(); return; }
      if(Halted()) { g_status = "HALTED - RESUME first"; UpdatePanel(); return; }
      if(Locked()) { g_status = "Wait..."; UpdatePanel(); return; }
      
      Scan();
      if(g_count > 0) { g_status = "Basket open"; UpdatePanel(); return; }
      
      double lot = CalcInitLot();
      bool ok;
      if(sparam == P + "buy") ok = trade.Buy(lot, _Symbol, 0, 0, 0, CommentStr + "#1");
      else ok = trade.Sell(lot, _Symbol, 0, 0, 0, CommentStr + "#1");
      
      SetLock(2500);
      g_status = ok ? "First pos opened" : "Fail: " + IntegerToString(trade.ResultRetcode());
      Run();
   }
   else if(sparam == P + "close")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      CloseAll();
      DeletePendings();
      g_status = "Closed all";
      Run();
   }
   else if(sparam == P + "unlock")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      double mlu = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
      if(!g_locked) { g_status = "Not locked"; UpdatePanel(); return; }
      if(mlu > 0 && mlu <= MarginLockLevel)
      {
         g_status = "UNLOCK refused: ML " + DoubleToString(mlu, 0) + "% - deposit first";
         UpdatePanel();
         return;
      }
      g_locked = false;
      GlobalVariableDel(K + "LOCK");
      g_status = "Unlocked";
      Notify("UNLOCKED - trading continues");
      Run();
   }
   else if(sparam == P + "resume")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      GlobalVariableDel(K + "HALT");
      GlobalVariableDel(K + "DDHALT");
      g_ctlPeak = AccountInfoDouble(ACCOUNT_EQUITY);
      g_ddDirty = true;
      g_riskClosing = false;
      g_dupNotified = false;
      g_status = "Resumed";
      Run();
   }
}
//+------------------------------------------------------------------+
