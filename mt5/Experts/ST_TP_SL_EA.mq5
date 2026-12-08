//+------------------------------------------------------------------+
//|                                                  ST_TP_SL_EA.mq5 |
//|  Supertrend TP/SL Expert Advisor: one file, no indicator needed. |
//|  MT5 port of indicators/ST_with_TP_SL.pine (TradingView).        |
//|                                                                  |
//|  - Signal engine (class CEngine): Supertrend flip on a closed    |
//|    candle, ATR SL, TP1-TP3, optional ADX / higher-timeframe /    |
//|    EMA 200 filters, breakout and re-entry signals.               |
//|  - Two engines: one on the trade timeframe (orders), one on the  |
//|    chart timeframe (labels, lines, statistics), so any timeframe |
//|    can be viewed while the EA keeps trading its own. On a chart  |
//|    of the trade timeframe the labels are exactly where it trades.|
//|  - Orders: Entry/SL/TP of the signal candle, adjusted by the     |
//|    live spread (SL further away, TPs closer). Hedging: one       |
//|    position per TP. Netting: one position, the EA closes the     |
//|    TP1/TP2 parts.                                                |
//|  - Everything is drawn with chart objects (an EA cannot draw     |
//|    indicator plots), dashboards included.                        |
//|                                                                  |
//|  CEngine.Step() is mirrored in mt5/tools/verify_engine_math.py.  |
//+------------------------------------------------------------------+
#property copyright   "Trading-signals67"
#property link        "https://github.com/maung5678/Trading-signals67"
#property version     "2.02"
#property description "Supertrend TP/SL EA v2.02 (ไฟล์เดียว): ป้าย BUY/SELL บนกราฟ พร้อมเปิดออเดอร์ SL และ TP1–TP3"

#define EA_VERSION "2.02"

//+------------------------------------------------------------------+
//| Minimal trade class (no #include, so the EA compiles even when   |
//| the MT5 standard library is missing). Same method names as the   |
//| standard CTrade for the calls this EA uses.                      |
//+------------------------------------------------------------------+
class CTradeLite
  {
private:
   ulong                   m_magic;
   ulong                   m_deviation;
   ENUM_ORDER_TYPE_FILLING m_filling;
   MqlTradeResult          m_result;

   bool              Send(MqlTradeRequest &req)
     {
      ZeroMemory(m_result);
      req.magic = m_magic;
      req.deviation = m_deviation;
      if(req.action == TRADE_ACTION_DEAL)
         req.type_filling = m_filling;
      ResetLastError();
      bool sent = OrderSend(req, m_result);
      if(!sent && m_result.retcode == 0)
         m_result.retcode = TRADE_RETCODE_ERROR;
      return sent && (m_result.retcode == TRADE_RETCODE_DONE || m_result.retcode == TRADE_RETCODE_DONE_PARTIAL
                      || m_result.retcode == TRADE_RETCODE_PLACED);
     }

   bool              Market(const ENUM_ORDER_TYPE type, const double volume, const string symbol, const double price,
                            const double sl, const double tp, const string comment, const ulong position)
     {
      MqlTradeRequest req;
      ZeroMemory(req);
      req.action = TRADE_ACTION_DEAL;
      req.symbol = symbol;
      req.volume = volume;
      req.type = type;
      req.price = price > 0.0 ? price : SymbolInfoDouble(symbol, type == ORDER_TYPE_BUY ? SYMBOL_ASK : SYMBOL_BID);
      req.sl = sl;
      req.tp = tp;
      req.comment = comment;
      req.position = position;
      return Send(req);
     }

   bool              CloseVolume(const ulong ticket, const double volume)
     {
      if(!PositionSelectByTicket(ticket))
        {
         ZeroMemory(m_result);
         m_result.retcode = TRADE_RETCODE_INVALID;
         return false;
        }
      string symbol = PositionGetString(POSITION_SYMBOL);
      bool isBuy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double vol = volume > 0.0 ? volume : PositionGetDouble(POSITION_VOLUME);
      return Market(isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY, vol, symbol, 0.0, 0.0, 0.0, "", ticket);
     }

public:
                     CTradeLite(void) : m_magic(0), m_deviation(30), m_filling(ORDER_FILLING_FOK) { ZeroMemory(m_result); }
   void              SetExpertMagicNumber(const ulong magic) { m_magic = magic; }
   void              SetDeviationInPoints(const ulong points) { m_deviation = points; }
   // Same rule as the standard library: FOK if allowed, else IOC, else RETURN.
   bool              SetTypeFillingBySymbol(const string symbol)
     {
      long modes = SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);
      if((modes & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
         m_filling = ORDER_FILLING_FOK;
      else
         if((modes & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
            m_filling = ORDER_FILLING_IOC;
         else
            m_filling = ORDER_FILLING_RETURN;
      return true;
     }
   bool              Buy(const double volume, const string symbol, const double price, const double sl, const double tp, const string comment)
     { return Market(ORDER_TYPE_BUY, volume, symbol, price, sl, tp, comment, 0); }
   bool              Sell(const double volume, const string symbol, const double price, const double sl, const double tp, const string comment)
     { return Market(ORDER_TYPE_SELL, volume, symbol, price, sl, tp, comment, 0); }
   bool              PositionClose(const ulong ticket) { return CloseVolume(ticket, 0.0); }
   bool              PositionClosePartial(const ulong ticket, const double volume) { return CloseVolume(ticket, volume); }
   bool              PositionModify(const ulong ticket, const double sl, const double tp)
     {
      if(!PositionSelectByTicket(ticket))
        {
         ZeroMemory(m_result);
         m_result.retcode = TRADE_RETCODE_INVALID;
         return false;
        }
      MqlTradeRequest req;
      ZeroMemory(req);
      req.action = TRADE_ACTION_SLTP;
      req.symbol = PositionGetString(POSITION_SYMBOL);
      req.position = ticket;
      req.sl = sl;
      req.tp = tp;
      return Send(req);
     }
   uint              ResultRetcode(void)            { return m_result.retcode; }
   string            ResultRetcodeDescription(void) { return m_result.comment; }
   ulong             ResultDeal(void)               { return m_result.deal; }
   ulong             ResultOrder(void)              { return m_result.order; }
   double            ResultVolume(void)             { return m_result.volume; }
   double            ResultPrice(void)              { return m_result.price; }
  };

enum ENUM_LOT_MODE
  {
   LOT_RISK_PERCENT = 0, // ตามเงินทุน (เสี่ยง % ของบาลานซ์ต่อเทรด)
   LOT_FIXED = 1         // ล็อตคงที่ (รวมทุก TP)
  };

enum ENUM_OPPOSITE_MODE
  {
   OPPOSITE_ON_SIGNAL = 0, // ปิดเมื่อมีป้ายฝั่งตรงข้ามบนกราฟ (เหมือนอินดิเคเตอร์)
   OPPOSITE_ON_FLIP = 1,   // ปิดทุกครั้งที่ Supertrend กลับทิศ (แม้ไม่มีป้าย)
   OPPOSITE_NEVER = 2      // ไม่ปิด ปล่อยให้ชน SL / TP เอง
  };

enum ENUM_LOSS_LIMIT_TYPE
  {
   LOSS_PERCENT = 0, // % ของบาลานซ์
   LOSS_MONEY = 1    // จำนวนเงิน (สกุลเงินบัญชี)
  };

//--- Same enums as the indicator (values must match)
enum ENUM_DASH_MODE
  {
   DASH_FULL = 0,     // เต็ม
   DASH_COMPACT = 1,  // ย่อ
   DASH_HIDDEN = 2    // ซ่อน
  };

enum ENUM_STATS_PERIOD
  {
   STATS_1H = 0,   // 1 ชั่วโมงล่าสุด
   STATS_4H = 1,   // 4 ชั่วโมงล่าสุด
   STATS_1D = 2,   // 1 วันล่าสุด
   STATS_1W = 3,   // 1 สัปดาห์ล่าสุด
   STATS_1M = 4,   // 1 เดือนล่าสุด (30 วัน)
   STATS_ALL = 5   // ทั้งหมดที่คำนวณ
  };

enum ENUM_LOG_LEVEL
  {
   LOG_ERRORS = 0, // เฉพาะข้อผิดพลาด
   LOG_NORMAL = 1, // ปกติ
   LOG_DETAIL = 2  // ละเอียด (ใช้ตอนทดสอบ / ส่งให้ตรวจ)
  };

//--- Main settings
input group "ตั้งค่าหลัก"
input ENUM_TIMEFRAMES    InpTradeTf        = PERIOD_M15;         // TF ที่ใช้เทรด (ไม่ขึ้นกับ TF ของกราฟ)
input bool               InpEnableTrading  = true;               // เปิดเทรด (ปิด = แสดงสัญญาณ/แจ้งเตือนอย่างเดียว)
input ENUM_LOT_MODE      InpLotMode        = LOT_RISK_PERCENT;   // วิธีคิดล็อต
input double             InpRiskPercent    = 1.0;                // เสี่ยง % ต่อเทรด (โหมดตามเงินทุน)
input double             InpFixedLots      = 0.03;               // ล็อตรวม (โหมดล็อตคงที่)
input double             InpMaxTotalLots   = 0.0;                // ล็อตรวมสูงสุด (0 = ไม่จำกัด)
input double             InpPart1Pct       = 34.0;               // สัดส่วนปิดที่ TP1 (%)
input double             InpPart2Pct       = 33.0;               // สัดส่วนปิดที่ TP2 (%)
input double             InpPart3Pct       = 33.0;               // สัดส่วนปิดที่ TP3 (%)
input ENUM_OPPOSITE_MODE InpOppositeMode   = OPPOSITE_ON_SIGNAL; // ออเดอร์เดิมเมื่อเทรนด์กลับ
input ulong              InpMagic          = 0;                  // Magic number (0 = สร้างเองจากคู่เงิน + TF)
input int                InpSlippagePts    = 30;                 // Slippage สูงสุด (points)
input int                InpMaxDelayPct    = 50;                 // เข้าได้ภายในกี่ % ของแท่งหลังสัญญาณปิด
input bool               InpEaPush         = true;               // ส่งแจ้งเตือนเข้าแอป MT5 มือถือ
input bool               InpEaPopup        = false;              // แสดง Alert popup บนคอม
input bool               InpShowIndicator  = true;               // แสดงสัญญาณและเส้นบนกราฟ (ตาม TF ที่กราฟเปิด)
input bool               InpShowPanel      = true;               // แสดงแผงสถานะ EA
input ENUM_DASH_MODE     InpPanelMode      = DASH_COMPACT;       // ขนาดแผงสถานะ (ย่อ = เฉพาะที่ใช้บ่อย)
input bool               InpShowSentLevels = true;               // แสดงราคา SL/TP ที่ส่งจริง (ตัวเล็ก)
input ENUM_LOG_LEVEL     InpLogLevel       = LOG_NORMAL;         // ระดับ log (แท็บ Experts) ละเอียด = ใช้ส่งให้ตรวจ

//--- Signal
input group "สัญญาณ"
input double            InpFactor            = 2.5;   // Factor (ตัวคูณ Supertrend)
input int               InpAtrPeriod         = 14;    // ATR (จำนวนแท่ง)
input group "จุด SL / TP"
input double            InpSlAtrMult         = 1.5;   // SL = ATR ×
input double            InpTp1R              = 1.0;   // TP1 (R)
input double            InpTp2R              = 2.0;   // TP2 (R)
input double            InpTp3R              = 3.0;   // TP3 (R)
input group "การแสดงผลบนกราฟ"
input bool              InpShowSignals       = true;  // แสดงป้าย BUY / SELL
input bool              InpShowTrendLine     = true;  // แสดงเส้น Supertrend
input int               InpLineBars          = 500;   // วาดเส้น Supertrend ย้อนหลังกี่แท่ง
input bool              InpShowLevels        = true;  // แสดงเส้น Entry, TP1–TP3, SL
input bool              InpShowBoxes         = true;  // แสดงโซนกำไร / ขาดทุน
input bool              InpShowTpMarks       = true;  // ติดป้าย ✓ เมื่อถึง TP / ✗ เมื่อโดน SL
input bool              InpShowPriceLabels   = true;  // แสดงป้ายราคา
input int               InpPriceLabelOffset  = 3;     // ระยะป้ายราคาหลังแท่งล่าสุด (แท่ง)
input int               InpMaxBars           = 5000;  // จำนวนแท่งย้อนหลังที่คำนวณ
input int               InpObjectBars        = 1500;  // วาดป้ายย้อนหลังกี่แท่ง
input group "แดชบอร์ด"
input bool              InpHideAllDashboards = false;              // ซ่อนแดชบอร์ดทั้งหมด (ยกเว้นแผง EA)
input ENUM_DASH_MODE    InpStatsMode         = DASH_COMPACT;       // สถิติชนะ/แพ้ (TF ของกราฟ)
input ENUM_STATS_PERIOD InpStatsPeriod       = STATS_ALL;          // ช่วงเวลาของสถิติ
input ENUM_BASE_CORNER  InpStatsCorner       = CORNER_RIGHT_UPPER; // ตำแหน่งสถิติ
input ENUM_DASH_MODE    InpTfStatsMode       = DASH_FULL;          // ตารางเทียบอัตราชนะหลาย TF
input int               InpTfStatsDays       = 30;                 // ตารางเทียบ: นับย้อนหลังกี่วัน
input ENUM_BASE_CORNER  InpTfStatsCorner     = CORNER_LEFT_LOWER;  // ตำแหน่งตารางเทียบ
input ENUM_DASH_MODE    InpAdxMode           = DASH_COMPACT;       // แดชบอร์ด ADX
input ENUM_BASE_CORNER  InpAdxCorner         = CORNER_RIGHT_UPPER; // ตำแหน่ง ADX
input ENUM_DASH_MODE    InpMtfMode           = DASH_COMPACT;       // เทรนด์หลายไทม์เฟรม
input ENUM_BASE_CORNER  InpMtfCorner         = CORNER_RIGHT_LOWER; // ตำแหน่งเทรนด์หลายไทม์เฟรม
input ENUM_DASH_MODE    InpHistoryMode       = DASH_HIDDEN;        // ประวัติเทรด
input ENUM_BASE_CORNER  InpHistoryCorner     = CORNER_LEFT_LOWER;  // ตำแหน่งประวัติเทรด
input int               InpDashFontSize      = 8;                  // ขนาดตัวอักษรแดชบอร์ด

//--- Optional features (all off by default)
input group "ตัวเลือกเสริม: บริหารออเดอร์ (ค่าเริ่มต้นปิด)"
input bool              InpBeAfterTp1        = false; // ถึง TP1 แล้วเลื่อน SL ไปจุดเข้า (กันทุน)
input int               InpBeOffsetPts       = 0;     // กันทุนบวกเพิ่ม (points)
input bool              InpSlToTp1AfterTp2   = false; // ถึง TP2 แล้วเลื่อน SL ไป TP1
input bool              InpTrailSupertrend   = false; // Trailing stop ตามเส้น Supertrend
input bool              InpTrailNoTp3        = false; // ใช้ Trailing แล้วไม่ตั้ง TP3 (ปล่อยวิ่งตามเทรนด์)
input group "ตัวเลือกเสริม: ตัวกรองของ EA (ค่าเริ่มต้นปิด)"
input bool              InpUseSpreadFilter   = false;         // กรองสเปรด
input double            InpMaxSpreadPctOfSl  = 10.0;          // สเปรดไม่เกิน % ของระยะ SL
input bool              InpUseTradeHours     = false;         // เทรดเฉพาะช่วงเวลา
input string            InpTradeHours        = "08:00-22:00"; // ช่วงเวลา (เวลาเซิร์ฟเวอร์ HH:MM-HH:MM)
input bool              InpUseDailyLossLimit = false;         // จำกัดขาดทุนต่อวัน
input ENUM_LOSS_LIMIT_TYPE InpDailyLossType  = LOSS_PERCENT;  // หน่วยของขาดทุนต่อวัน
input double            InpDailyLossValue    = 3.0;           // ขาดทุนต่อวันสูงสุด
input bool              InpUseMaxTradesDay   = false;         // จำกัดจำนวนเทรดต่อวัน
input int               InpMaxTradesPerDay   = 5;             // จำนวนเทรดสูงสุดต่อวัน
input bool              InpUseCooldown       = false;         // พักหลังโดน SL
input int               InpCooldownBars      = 3;             // พักกี่แท่ง (ของ TF ที่เทรด)
input bool              InpUseNewsFilter     = false;         // หยุดเข้าช่วงข่าว (ปฏิทินของ MT5)
input int               InpNewsMinutesBefore = 30;            // หยุดก่อนข่าว (นาที)
input int               InpNewsMinutesAfter  = 30;            // หยุดหลังข่าว (นาที)
input bool              InpNewsIncludeMedium = false;         // รวมข่าวความสำคัญปานกลาง
input group "ตัวเลือกเสริม: ตัวกรองสัญญาณ (ค่าเริ่มต้นปิด)"
input bool              InpUseAdxFilter      = false;          // สัญญาณเฉพาะตอน ADX แรง
input double            InpAdxSignalMin      = 25.0;           // เกณฑ์ ADX ของสัญญาณ (ต้องสูงกว่า)
input ENUM_TIMEFRAMES   InpHtfFilterTf       = PERIOD_CURRENT; // กรองด้วยเทรนด์ TF ใหญ่ (CURRENT = ไม่ใช้)
input bool              InpUseEma200Filter   = false;          // กรองด้วย EMA 200
input group "ตัวเลือกเสริม: สัญญาณเพิ่ม (ค่าเริ่มต้นปิด)"
input bool              InpBreakoutSignals   = false; // สัญญาณเบรกเทรนด์ไลน์ / กรอบ
input bool              InpReentrySt         = false; // เข้าซ้ำหลัง TP3 (ย่อมาแตะ Supertrend)
input bool              InpReentryEma        = false; // เข้าซ้ำหลัง TP3 (ตัด EMA)
input bool              InpReentryEmaFast    = false; // เข้าซ้ำหลัง TP3 (แตะ EMA แบบเร็ว)
input int               InpReentryEmaLength  = 13;    // EMA สำหรับเข้าซ้ำ (13, 9 หรือ 5)
input group "ตัวเลือกเสริม: เส้นบนกราฟ (ค่าเริ่มต้นปิด)"
input bool              InpShowKeyLevels     = false; // แสดงแนวรับ / แนวต้านแนวนอน
input bool              InpShowTrendlines    = false; // แสดงเส้นเทรนด์ไลน์ทแยง
input bool              InpShowChannel       = false; // แสดงกรอบราคา (Channel)
input bool              InpOnlyCurrentSlope  = true;  // เฉพาะเส้นที่ตรงกับเทรนด์
input int               InpPivotLength       = 5;     // ความยาว Pivot (แท่งซ้าย/ขวา)
input int               InpKeyLevelsCount    = 3;     // จำนวนแนวรับ/แนวต้านต่อฝั่ง
input double            InpKeyLevelTolAtr    = 0.5;   // ระยะรวมแนว (× ATR)
input group "ตัวเลือกเสริม: แดชบอร์ดผลงานจริงของ EA (ค่าเริ่มต้นปิด)"
input ENUM_DASH_MODE    InpResultsMode       = DASH_HIDDEN;       // ผลงานจริง (เงินจากประวัติบัญชี)
input ENUM_BASE_CORNER  InpResultsCorner     = CORNER_LEFT_UPPER; // ตำแหน่งผลงานจริง
input group "ค่าคำนวณ ADX / หลายไทม์เฟรม"
input int               InpAdxLength         = 14;    // ADX: ความยาว DI
input int               InpAdxSmoothing      = 14;    // ADX: การปรับเรียบ
input double            InpAdxRangeLevel     = 20.0;  // ADX ต่ำกว่านี้ = ไซด์เวย์
input double            InpAdxStrongLevel    = 25.0;  // ADX ตั้งแต่นี้ = เทรนด์แรง
input double            InpNeutralZone       = 10.0;  // โซนกลาง ± (หลายไทม์เฟรม)
input group "สี"
input color             InpUpColor           = C'8,153,129';   // ขาขึ้น
input color             InpDownColor         = C'242,54,69';   // ขาลง
input color             InpEntryColor        = C'91,156,246';  // Entry
input color             InpTp1Color          = C'38,166,154';  // TP1
input color             InpTp2Color          = C'8,153,129';   // TP2
input color             InpTp3Color          = C'0,105,92';    // TP3
input color             InpSlColor           = C'242,54,69';   // SL
input color             InpSupportColor      = C'8,153,129';   // เส้นแนวรับ
input color             InpResistanceColor   = C'242,54,69';   // เส้นแนวต้าน
input color             InpChannelColor      = C'91,156,246';  // กรอบราคา

//--- Globals (the signal engines are declared after the class)
CTradeLite      g_trade;
long            g_prevChartShift = -1;
ENUM_TIMEFRAMES g_tf = PERIOD_M15;
ulong           g_magic = 0;
bool            g_netting = false;
string          g_prefix = "";
datetime        g_lastBarTime = 0;
datetime        g_viewBar = 0;
datetime        g_modifyBlockedUntil = 0;
datetime        g_waitSince = 0;
int             g_lastDir = 0;
string          g_lastEvent = "-";
string          g_filterState = "ปกติ";
bool            g_resultsDirty = true;
datetime        g_resultsTime = 0;
string          g_onceKeys[];
//--- Chart-timeframe candles used for drawing (index 0 = oldest)
datetime        g_vt[];
double          g_vh[], g_vl[], g_vc[];
int             g_vn = 0;
//--- Dashboard values
bool            g_haveData = false;
double          g_dashAdx = EMPTY_VALUE, g_dashPlusDi = EMPTY_VALUE, g_dashMinusDi = EMPTY_VALUE;
int             g_dashDir = 0;
datetime        g_dashNow = 0;
ENUM_TIMEFRAMES g_tfList[5] = {PERIOD_M5, PERIOD_M15, PERIOD_M30, PERIOD_H1, PERIOD_H4};
datetime        g_tfLast[5];
bool            g_tfOk[5];
int             g_tfSignals[5], g_tfWins[5], g_tfLosses[5];
double          g_tfSumR[5];
datetime        g_tfComputed = 0;
string          g_geoState = "";

//+------------------------------------------------------------------+
//| Small helpers                                                    |
//+------------------------------------------------------------------+
string TfName(const ENUM_TIMEFRAMES tf)
  {
   ENUM_TIMEFRAMES t = (tf == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)_Period : tf;
   return StringSubstr(EnumToString(t), 7);   // "PERIOD_M15" -> "M15"
  }

string Fmt(const double price) { return DoubleToString(price, _Digits); }

string DirText(const int dir)
  {
   return dir < 0 ? "ขาขึ้น ▲" : dir > 0 ? "ขาลง ▼" : "ไม่ทราบ";
  }

double NormPrice(double price)
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick > 0.0)
      price = MathRound(price / tick) * tick;
   return NormalizeDouble(price, _Digits);
  }

color Blend(const color a, const color b, const double weightA)
  {
   int ai = (int)a, bi = (int)b;
   int r = (int)((ai & 0xFF) * weightA + (bi & 0xFF) * (1.0 - weightA));
   int g = (int)(((ai >> 8) & 0xFF) * weightA + ((bi >> 8) & 0xFF) * (1.0 - weightA));
   int bl = (int)(((ai >> 16) & 0xFF) * weightA + ((bi >> 16) & 0xFF) * (1.0 - weightA));
   return (color)(r | (g << 8) | (bl << 16));
  }

color ChartBg() { return (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND); }
color ChartFg() { return (color)ChartGetInteger(0, CHART_COLOR_FOREGROUND); }

// Magic number from symbol + trade timeframe, so several charts never mix their orders.
ulong AutoMagic()
  {
   string s = _Symbol + "|" + IntegerToString(PeriodSeconds(g_tf));
   ulong h = 5381;
   for(int i = 0; i < StringLen(s); i++)
      h = ((h << 5) + h) + (ulong)StringGetCharacter(s, i);
   return 670000000 + (h % 1000000);
  }

string GvPrefix()               { return "ST67_" + IntegerToString((long)g_magic) + "_"; }
string GvPos(const ulong ticket) { return GvPrefix() + "P" + IntegerToString((long)ticket); }

double GvGet(const string name, const double fallback)
  {
   return GlobalVariableCheck(name) ? GlobalVariableGet(name) : fallback;
  }

long DayNumber()
  {
   return (long)TimeCurrent() / 86400;
  }

void Log(const ENUM_LOG_LEVEL level, const string msg)
  {
   if(level <= InpLogLevel)
      Print("[ST67][EA ", _Symbol, " ", TfName(g_tf), "] ", msg);
  }

// Log a message only the first time `key` is seen (avoids flooding the journal).
void LogOnce(const ENUM_LOG_LEVEL level, const string key, const string msg)
  {
   int n = ArraySize(g_onceKeys);
   for(int i = 0; i < n; i++)
      if(g_onceKeys[i] == key)
         return;
   if(n < 500)
     {
      ArrayResize(g_onceKeys, n + 1);
      g_onceKeys[n] = key;
     }
   Log(level, msg);
  }

void Notify(const string msg, const bool push = true)
  {
   string oneLog = msg;
   StringReplace(oneLog, "\n", " · ");
   Log(StringFind(msg, "❌") == 0 ? LOG_ERRORS : LOG_NORMAL, oneLog);
   g_lastEvent = TimeToString(TimeCurrent(), TIME_MINUTES) + " " + oneLog;
   if(!push)
      return;
   if(InpEaPopup)
      Alert(msg);
   if(InpEaPush && !MQLInfoInteger(MQL_TESTER))
      SendNotification(StringSubstr(msg, 0, 255));
  }

// Thai text for the trade server return codes seen most often.
string RetcodeTh(const uint rc)
  {
   switch(rc)
     {
      case TRADE_RETCODE_REQUOTE:            return "ราคาเปลี่ยน (requote) ลองใหม่";
      case TRADE_RETCODE_REJECT:             return "โบรกปฏิเสธคำสั่ง";
      case TRADE_RETCODE_CANCEL:             return "คำสั่งถูกยกเลิก";
      case TRADE_RETCODE_ERROR:              return "เกิดข้อผิดพลาดในการส่งคำสั่ง";
      case TRADE_RETCODE_TIMEOUT:            return "เซิร์ฟเวอร์ตอบช้าเกินเวลา";
      case TRADE_RETCODE_INVALID:            return "คำสั่งไม่ถูกต้อง";
      case TRADE_RETCODE_INVALID_VOLUME:     return "ล็อตไม่ถูกต้อง";
      case TRADE_RETCODE_INVALID_PRICE:      return "ราคาไม่ถูกต้อง";
      case TRADE_RETCODE_INVALID_STOPS:      return "SL/TP ใกล้ราคาเกินไปหรือไม่ถูกต้อง";
      case TRADE_RETCODE_TRADE_DISABLED:     return "บัญชีหรือคู่นี้ปิดการเทรด";
      case TRADE_RETCODE_MARKET_CLOSED:      return "ตลาดปิด";
      case TRADE_RETCODE_NO_MONEY:           return "มาร์จิ้นไม่พอ";
      case TRADE_RETCODE_PRICE_CHANGED:      return "ราคาเปลี่ยนระหว่างส่งคำสั่ง";
      case TRADE_RETCODE_PRICE_OFF:          return "ไม่มีราคาเสนอขณะนี้";
      case TRADE_RETCODE_TOO_MANY_REQUESTS:  return "ส่งคำสั่งถี่เกินไป";
      case TRADE_RETCODE_SERVER_DISABLES_AT: return "เซิร์ฟเวอร์ปิดการเทรดอัตโนมัติ";
      case TRADE_RETCODE_CLIENT_DISABLES_AT: return "ยังไม่ได้เปิดปุ่ม Algo Trading";
      case TRADE_RETCODE_INVALID_FILL:       return "โบรกไม่รองรับรูปแบบการจับคู่คำสั่ง (filling)";
      case TRADE_RETCODE_CONNECTION:         return "ไม่ได้เชื่อมต่อเซิร์ฟเวอร์";
      case TRADE_RETCODE_LIMIT_ORDERS:       return "จำนวนคำสั่งรอเกินที่โบรกกำหนด";
      case TRADE_RETCODE_LIMIT_VOLUME:       return "ล็อตรวมเกินที่โบรกกำหนด";
      case TRADE_RETCODE_LIMIT_POSITIONS:    return "จำนวนออเดอร์เกินที่โบรกกำหนด";
      case TRADE_RETCODE_CLOSE_ONLY:         return "คู่นี้อนุญาตให้ปิดออเดอร์ได้อย่างเดียว";
      case TRADE_RETCODE_FROZEN:             return "ออเดอร์อยู่ใกล้ราคาเกินไป แก้ไขไม่ได้ (freeze level)";
     }
   return "รหัส " + IntegerToString((int)rc) + " (" + g_trade.ResultRetcodeDescription() + ")";
  }

//+------------------------------------------------------------------+
//| Indicator math on MqlRates arrays (index 0 = oldest).            |
//| Used for the higher-timeframe filter and the MTF trend table.    |
//| Same formulas as TradingView ta.rma / ta.supertrend / ta.dmi.    |
//+------------------------------------------------------------------+
double RatesTr(const MqlRates &r[], const int i)
  {
   if(i == 0)
      return r[i].high - r[i].low;
   return MathMax(r[i].high - r[i].low, MathMax(MathAbs(r[i].high - r[i - 1].close), MathAbs(r[i].low - r[i - 1].close)));
  }

void Rma(const double &src[], const int period, double &out[])
  {
   int n = ArraySize(src);
   ArrayResize(out, n);
   bool seeded = false;
   double prev = 0.0;
   int run = 0;
   for(int i = 0; i < n; i++)
     {
      bool valid = src[i] != EMPTY_VALUE;
      if(!seeded)
        {
         run = valid ? run + 1 : 0;
         if(run >= period)
           {
            double sum = 0.0;
            for(int k = i - period + 1; k <= i; k++)
               sum += src[k];
            prev = sum / period;
            seeded = true;
            out[i] = prev;
           }
         else
            out[i] = EMPTY_VALUE;
        }
      else
        {
         if(valid)
            prev = (prev * (period - 1) + src[i]) / period;
         out[i] = prev;
        }
     }
  }

void RatesSupertrend(const MqlRates &r[], int &dir[])
  {
   int n = ArraySize(r);
   ArrayResize(dir, n);
   double tr[], atr[];
   ArrayResize(tr, n);
   for(int i = 0; i < n; i++)
      tr[i] = RatesTr(r, i);
   Rma(tr, InpAtrPeriod, atr);
   double upperPrev = 0.0, lowerPrev = 0.0, stPrev = 0.0;
   for(int i = 0; i < n; i++)
     {
      dir[i] = 0;
      if(atr[i] == EMPTY_VALUE)
         continue;
      double src = (r[i].high + r[i].low) / 2.0;
      double upper = src + InpFactor * atr[i];
      double lower = src - InpFactor * atr[i];
      double prevClose = i > 0 ? r[i - 1].close : r[i].close;
      lower = (lower > lowerPrev || prevClose < lowerPrev) ? lower : lowerPrev;
      upper = (upper < upperPrev || prevClose > upperPrev) ? upper : upperPrev;
      int d;
      if(i == 0 || atr[i - 1] == EMPTY_VALUE)
         d = 1;
      else
         if(stPrev == upperPrev)
            d = r[i].close > upper ? -1 : 1;
         else
            d = r[i].close < lower ? 1 : -1;
      double st = d == -1 ? lower : upper;
      dir[i] = d;
      upperPrev = upper;
      lowerPrev = lower;
      stPrev = st;
     }
  }

double RatesAdxLast(const MqlRates &r[])
  {
   int n = ArraySize(r);
   double tr[], pdm[], mdm[];
   ArrayResize(tr, n);
   ArrayResize(pdm, n);
   ArrayResize(mdm, n);
   for(int i = 0; i < n; i++)
     {
      tr[i] = RatesTr(r, i);
      if(i == 0)
        {
         pdm[i] = EMPTY_VALUE;
         mdm[i] = EMPTY_VALUE;
         continue;
        }
      double up = r[i].high - r[i - 1].high;
      double down = r[i - 1].low - r[i].low;
      pdm[i] = (up > down && up > 0.0) ? up : 0.0;
      mdm[i] = (down > up && down > 0.0) ? down : 0.0;
     }
   double trur[], ps[], ms[], dx[], sm[];
   Rma(tr, InpAdxLength, trur);
   Rma(pdm, InpAdxLength, ps);
   Rma(mdm, InpAdxLength, ms);
   ArrayResize(dx, n);
   for(int i = 0; i < n; i++)
     {
      dx[i] = EMPTY_VALUE;
      if(trur[i] == EMPTY_VALUE || trur[i] == 0.0 || ps[i] == EMPTY_VALUE || ms[i] == EMPTY_VALUE)
         continue;
      double p = 100.0 * ps[i] / trur[i], m = 100.0 * ms[i] / trur[i];
      double s = p + m;
      dx[i] = MathAbs(p - m) / (s != 0.0 ? s : 1.0);
     }
   Rma(dx, InpAdxSmoothing, sm);
   return (n == 0 || sm[n - 1] == EMPTY_VALUE) ? EMPTY_VALUE : 100.0 * sm[n - 1];
  }

//+------------------------------------------------------------------+
//| Signal engine: indicator values, signals and the virtual trade   |
//| (same model as the TradingView statistics). Arrays: index 0 =    |
//| oldest bar. Used for the chart and for each row of the win-rate  |
//| per timeframe table.                                             |
//+------------------------------------------------------------------+
struct TradeRec
  {
   datetime          time;       // signal candle open time
   int               side;       // 1 = BUY, -1 = SELL
   bool              resolved;   // win/loss known
   bool              win;
   double            statR;      // R for the statistics (TP1 = win, SL = -1, reversal = real R)
   bool              histDone;   // outcome for the history table recorded
   string            outcome;    // TP1 / TP2 / TP3 / TP2→SL / SL / REV
   double            histR;
   bool              slHit;
  };

// What happened on one closed candle (used for drawing and alerts).
struct BarEvents
  {
   bool              buy;
   bool              sell;
   bool              tpHit[3];
   double            tpPrice[3];
   bool              slHit;
   double            slPrice;
  };

void ClearEvents(BarEvents &ev)
  {
   ev.buy = false;
   ev.sell = false;
   for(int k = 0; k < 3; k++)
     {
      ev.tpHit[k] = false;
      ev.tpPrice[k] = 0.0;
     }
   ev.slHit = false;
   ev.slPrice = 0.0;
  }

class CEngine
  {
public:
   ENUM_TIMEFRAMES   tf;
   int               first;        // first calculated bar
   int               lastClosed;   // last closed bar run through Closed()
   bool              htfOn;
   datetime          htfTime[];
   int               htfDir[];
   //--- series
   double            atr[], upper[], lower[], st[], dir[], trur[], ps[], ms[], dx[], adxRaw[], adx[], ema200[], emaRe[];
   //--- virtual trade
   int               tDir;
   double            entry, sl, tp1, tp2, tp3;
   int               tradeBar;
   bool              tp1Reached, tp2Reached, tp3Reached, resolved, histRecorded;
   bool              reLongArmed, reShortArmed, emaLongPull, emaShortPull;
   //--- pivots (bar indexes, -1 = none)
   double            prevSupP, lastSupP, prevResP, lastResP;
   int               prevSupB, lastSupB, prevResB, lastResB;
   double            kSupPrice[], kResPrice[];
   int               kSupBar[], kResBar[];
   //--- records
   TradeRec          recs[];
   int               recCount;

   void              Init(const ENUM_TIMEFRAMES timeframe)
     {
      tf = timeframe;
      htfOn = InpHtfFilterTf != PERIOD_CURRENT && PeriodSeconds(InpHtfFilterTf) > PeriodSeconds(timeframe);
     }

   void              Resize(const int total)
     {
      ArrayResize(atr, total, 1000);
      ArrayResize(upper, total, 1000);
      ArrayResize(lower, total, 1000);
      ArrayResize(st, total, 1000);
      ArrayResize(dir, total, 1000);
      ArrayResize(trur, total, 1000);
      ArrayResize(ps, total, 1000);
      ArrayResize(ms, total, 1000);
      ArrayResize(dx, total, 1000);
      ArrayResize(adxRaw, total, 1000);
      ArrayResize(adx, total, 1000);
      ArrayResize(ema200, total, 1000);
      ArrayResize(emaRe, total, 1000);
     }

   void              Reset(const int total, const int firstBar)
     {
      Resize(total);
      first = firstBar;
      lastClosed = firstBar;   // the first bar has no previous bar for a signal
      tDir = 0;
      entry = EMPTY_VALUE;
      sl = EMPTY_VALUE;
      tp1 = EMPTY_VALUE;
      tp2 = EMPTY_VALUE;
      tp3 = EMPTY_VALUE;
      tradeBar = -1;
      tp1Reached = false;
      tp2Reached = false;
      tp3Reached = false;
      resolved = false;
      histRecorded = false;
      reLongArmed = false;
      reShortArmed = false;
      emaLongPull = false;
      emaShortPull = false;
      prevSupP = EMPTY_VALUE;
      lastSupP = EMPTY_VALUE;
      prevResP = EMPTY_VALUE;
      lastResP = EMPTY_VALUE;
      prevSupB = -1;
      lastSupB = -1;
      prevResB = -1;
      lastResB = -1;
      ArrayResize(kSupPrice, 0);
      ArrayResize(kResPrice, 0);
      ArrayResize(kSupBar, 0);
      ArrayResize(kResBar, 0);
      ArrayResize(recs, 0);
      recCount = 0;
      for(int i = 0; i < firstBar && i < total; i++)
        {
         atr[i] = EMPTY_VALUE;
         upper[i] = EMPTY_VALUE;
         lower[i] = EMPTY_VALUE;
         st[i] = EMPTY_VALUE;
         dir[i] = 0.0;
         trur[i] = EMPTY_VALUE;
         ps[i] = EMPTY_VALUE;
         ms[i] = EMPTY_VALUE;
         dx[i] = EMPTY_VALUE;
         adxRaw[i] = EMPTY_VALUE;
         adx[i] = EMPTY_VALUE;
         ema200[i] = EMPTY_VALUE;
         emaRe[i] = EMPTY_VALUE;
        }
     }

   //--- Higher-timeframe direction of the last HTF candle closed when `barOpen` started (no repaint).
   bool              LoadHtf(const datetime fromTime)
     {
      MqlRates h[];
      int secs = PeriodSeconds(InpHtfFilterTf);
      datetime from = (datetime)((long)fromTime - (long)secs * (InpAtrPeriod * 20 + 50));
      datetime to = (datetime)((long)TimeCurrent() + secs);
      int got = CopyRates(_Symbol, InpHtfFilterTf, from, to, h);
      if(got < InpAtrPeriod + 3)
        {
         Log(LOG_NORMAL, StringFormat("ข้อมูล TF ใหญ่ %s ยังไม่พร้อม (ได้ %d แท่ง, error %d) จะลองใหม่", TfName(InpHtfFilterTf), got, GetLastError()));
         return false;
        }
      int d[];
      RatesSupertrend(h, d);
      ArrayResize(htfTime, got);
      ArrayResize(htfDir, got);
      for(int j = 0; j < got; j++)
        {
         htfTime[j] = h[j].time;
         htfDir[j] = d[j];
        }
      return true;
     }

   int               HtfDirAt(const datetime barOpen)
     {
      int n = ArraySize(htfTime);
      int secs = PeriodSeconds(InpHtfFilterTf);
      int lo = 0, hi = n - 1, found = -1;
      while(lo <= hi)
        {
         int mid = (lo + hi) / 2;
         if((long)htfTime[mid] + secs <= (long)barOpen)
           {
            found = mid;
            lo = mid + 1;
           }
         else
            hi = mid - 1;
        }
      return found < 0 ? 0 : htfDir[found];
     }

   double            TrAt(const int i, const double &h[], const double &l[], const double &c[])
     {
      if(i <= first)
         return h[i] - l[i];
      return MathMax(h[i] - l[i], MathMax(MathAbs(h[i] - c[i - 1]), MathAbs(l[i] - c[i - 1])));
     }

   double            PlusDmAt(const int i, const double &h[], const double &l[])
     {
      double up = h[i] - h[i - 1], down = l[i - 1] - l[i];
      return (up > down && up > 0.0) ? up : 0.0;
     }

   double            MinusDmAt(const int i, const double &h[], const double &l[])
     {
      double up = h[i] - h[i - 1], down = l[i - 1] - l[i];
      return (down > up && down > 0.0) ? down : 0.0;
     }

   // TradingView ta.ema: seeded with an SMA of the first `len` closes.
   double            EmaAt(const int i, const int len, const double &c[], const double &buf[])
     {
      int k = i - first;
      if(k < len - 1)
         return EMPTY_VALUE;
      if(k == len - 1)
        {
         double s = 0.0;
         for(int j = i - len + 1; j <= i; j++)
            s += c[j];
         return s / len;
        }
      if(buf[i - 1] == EMPTY_VALUE)
         return EMPTY_VALUE;
      double alpha = 2.0 / (len + 1);
      return alpha * c[i] + (1.0 - alpha) * buf[i - 1];
     }

   //--- Indicator values of bar i from bar i-1 (also called on every tick for the open candle).
   void              Step(const int i, const double &h[], const double &l[], const double &c[])
     {
      int k = i - first;
      int p = InpAtrPeriod;
      double a = EMPTY_VALUE;
      if(k == p - 1)
        {
         double s = 0.0;
         for(int j = i - p + 1; j <= i; j++)
            s += TrAt(j, h, l, c);
         a = s / p;
        }
      else
         if(k >= p && atr[i - 1] != EMPTY_VALUE)
            a = (atr[i - 1] * (p - 1) + TrAt(i, h, l, c)) / p;
      atr[i] = a;

      //--- Supertrend (ta.supertrend)
      int d = 0;
      double s1 = EMPTY_VALUE;
      upper[i] = EMPTY_VALUE;
      lower[i] = EMPTY_VALUE;
      if(a != EMPTY_VALUE)
        {
         double upPrev = (k > 0 && upper[i - 1] != EMPTY_VALUE) ? upper[i - 1] : 0.0;
         double loPrev = (k > 0 && lower[i - 1] != EMPTY_VALUE) ? lower[i - 1] : 0.0;
         double src = (h[i] + l[i]) / 2.0;
         double up = src + InpFactor * a;
         double lo = src - InpFactor * a;
         double prevClose = k > 0 ? c[i - 1] : c[i];
         lo = (lo > loPrev || prevClose < loPrev) ? lo : loPrev;
         up = (up < upPrev || prevClose > upPrev) ? up : upPrev;
         if(k == 0 || atr[i - 1] == EMPTY_VALUE)
            d = 1;
         else
            if(st[i - 1] == upper[i - 1])
               d = c[i] > up ? -1 : 1;
            else
               d = c[i] < lo ? 1 : -1;
         s1 = d == -1 ? lo : up;
         upper[i] = up;
         lower[i] = lo;
        }
      st[i] = s1;
      dir[i] = d;

      //--- ADX (ta.dmi)
      int L = InpAdxLength, S = InpAdxSmoothing;
      double tr1 = EMPTY_VALUE, p1 = EMPTY_VALUE, m1 = EMPTY_VALUE;
      if(k == L - 1)
        {
         double s = 0.0;
         for(int j = i - L + 1; j <= i; j++)
            s += TrAt(j, h, l, c);
         tr1 = s / L;
        }
      else
         if(k >= L && trur[i - 1] != EMPTY_VALUE)
            tr1 = (trur[i - 1] * (L - 1) + TrAt(i, h, l, c)) / L;
      if(k == L)
        {
         double sp = 0.0, sm = 0.0;
         for(int j = i - L + 1; j <= i; j++)
           {
            sp += PlusDmAt(j, h, l);
            sm += MinusDmAt(j, h, l);
           }
         p1 = sp / L;
         m1 = sm / L;
        }
      else
         if(k > L && ps[i - 1] != EMPTY_VALUE)
           {
            p1 = (ps[i - 1] * (L - 1) + PlusDmAt(i, h, l)) / L;
            m1 = (ms[i - 1] * (L - 1) + MinusDmAt(i, h, l)) / L;
           }
      trur[i] = tr1;
      ps[i] = p1;
      ms[i] = m1;
      double x = EMPTY_VALUE;
      if(tr1 != EMPTY_VALUE && p1 != EMPTY_VALUE)
        {
         if(tr1 == 0.0)
            x = 0.0;
         else
           {
            double pdi = 100.0 * p1 / tr1, mdi = 100.0 * m1 / tr1;
            double sum = pdi + mdi;
            x = MathAbs(pdi - mdi) / (sum != 0.0 ? sum : 1.0);
           }
        }
      dx[i] = x;
      double ar = EMPTY_VALUE;
      if(k == L + S - 1)
        {
         double s = 0.0;
         bool ok = true;
         for(int j = i - S + 1; j <= i; j++)
           {
            if(dx[j] == EMPTY_VALUE)
               ok = false;
            else
               s += dx[j];
           }
         if(ok)
            ar = s / S;
        }
      else
         if(k > L + S - 1 && adxRaw[i - 1] != EMPTY_VALUE)
            ar = x == EMPTY_VALUE ? adxRaw[i - 1] : (adxRaw[i - 1] * (S - 1) + x) / S;
      adxRaw[i] = ar;
      adx[i] = ar == EMPTY_VALUE ? EMPTY_VALUE : 100.0 * ar;

      //--- EMAs
      ema200[i] = EmaAt(i, 200, c, ema200);
      emaRe[i] = EmaAt(i, MathMax(1, InpReentryEmaLength), c, emaRe);
     }

   double            PlusDi(const int i)  { return (trur[i] != EMPTY_VALUE && trur[i] > 0.0 && ps[i] != EMPTY_VALUE) ? 100.0 * ps[i] / trur[i] : EMPTY_VALUE; }
   double            MinusDi(const int i) { return (trur[i] != EMPTY_VALUE && trur[i] > 0.0 && ms[i] != EMPTY_VALUE) ? 100.0 * ms[i] / trur[i] : EMPTY_VALUE; }

   void              RecResolve(const double r, const bool win)
     {
      if(recCount == 0)
         return;
      recs[recCount - 1].resolved = true;
      recs[recCount - 1].win = win;
      recs[recCount - 1].statR = r;
     }

   void              RecHistory(const string outcome, const double r, const bool slTouched)
     {
      if(histRecorded || recCount == 0)
         return;
      recs[recCount - 1].histDone = true;
      recs[recCount - 1].outcome = outcome;
      recs[recCount - 1].histR = r;
      recs[recCount - 1].slHit = slTouched;
      histRecorded = true;
     }

   void              NewTrade(const int side, const int i, const datetime t, const double c, const double a)
     {
      entry = c;
      double risk = a * InpSlAtrMult;
      sl = c - side * risk;
      tp1 = c + side * risk * InpTp1R;
      tp2 = c + side * risk * InpTp2R;
      tp3 = c + side * risk * InpTp3R;
      tDir = side;
      tradeBar = i;
      tp1Reached = false;
      tp2Reached = false;
      tp3Reached = false;
      resolved = false;
      histRecorded = false;
      reLongArmed = false;
      reShortArmed = false;
      emaLongPull = false;
      emaShortPull = false;
      if(recCount >= ArraySize(recs))
         ArrayResize(recs, recCount + 256);
      recs[recCount].time = t;
      recs[recCount].side = side;
      recs[recCount].resolved = false;
      recs[recCount].win = false;
      recs[recCount].statR = 0.0;
      recs[recCount].histDone = false;
      recs[recCount].outcome = "";
      recs[recCount].histR = 0.0;
      recs[recCount].slHit = false;
      recCount++;
     }

   string            MaxTpText() { return tp3Reached ? "TP3" : tp2Reached ? "TP2" : "TP1"; }
   double            MaxTpR()    { return tp3Reached ? InpTp3R : tp2Reached ? InpTp2R : InpTp1R; }

   //--- Pivot confirmed on bar i (pivot bar = i - L). Left side strictly lower/higher.
   double            PivotHighAt(const int i, const double &h[])
     {
      int L = InpPivotLength, p = i - L;
      if(p - L < first)
         return EMPTY_VALUE;
      for(int j = p - L; j <= p + L; j++)
        {
         if(j == p)
            continue;
         if(j < p ? h[j] >= h[p] : h[j] > h[p])
            return EMPTY_VALUE;
        }
      return h[p];
     }

   double            PivotLowAt(const int i, const double &l[])
     {
      int L = InpPivotLength, p = i - L;
      if(p - L < first)
         return EMPTY_VALUE;
      for(int j = p - L; j <= p + L; j++)
        {
         if(j == p)
            continue;
         if(j < p ? l[j] <= l[p] : l[j] < l[p])
            return EMPTY_VALUE;
        }
      return l[p];
     }

   // Value of the line through two pivots at bar x (EMPTY if no line).
   double            LineAt(const int b1, const double p1, const int b2, const double p2, const int x)
     {
      if(b1 < 0 || b2 < 0 || b1 == b2 || p1 == EMPTY_VALUE || p2 == EMPTY_VALUE)
         return EMPTY_VALUE;
      return p1 + (p2 - p1) / (b2 - b1) * (x - b1);
     }

   // Upper / lower breakout boundaries at bar x (same construction as the TradingView script).
   void              BreakoutBounds(const int x, double &up, double &lo)
     {
      double supNow = LineAt(prevSupB, prevSupP, lastSupB, lastSupP, x);
      double resNow = LineAt(prevResB, prevResP, lastResB, lastResP, x);
      double supAtRes = lastResB >= 0 ? LineAt(prevSupB, prevSupP, lastSupB, lastSupP, lastResB) : EMPTY_VALUE;
      double resAtSup = lastSupB >= 0 ? LineAt(prevResB, prevResP, lastResB, lastResP, lastSupB) : EMPTY_VALUE;
      double upWidth = (supAtRes != EMPTY_VALUE && lastResP != EMPTY_VALUE) ? lastResP - supAtRes : EMPTY_VALUE;
      double downWidth = (resAtSup != EMPTY_VALUE && lastSupP != EMPTY_VALUE) ? resAtSup - lastSupP : EMPTY_VALUE;
      bool upValid = upWidth != EMPTY_VALUE && upWidth > 0.0 && supNow != EMPTY_VALUE;
      bool downValid = downWidth != EMPTY_VALUE && downWidth > 0.0 && resNow != EMPTY_VALUE;
      up = upValid ? supNow + upWidth : resNow;
      lo = downValid ? resNow - downWidth : supNow;
     }

   void              AddKeyLevel(double &prices[], int &bars[], const double price, const int bar, const double tol)
     {
      int n = ArraySize(prices);
      int match = -1;
      double best = 0.0;
      for(int j = 0; j < n; j++)
        {
         double dist = MathAbs(prices[j] - price);
         if(dist <= tol && (match < 0 || dist < best))
           {
            match = j;
            best = dist;
           }
        }
      if(match >= 0)
        {
         prices[match] = (prices[match] + price) / 2.0;
         return;
        }
      ArrayResize(prices, n + 1);
      ArrayResize(bars, n + 1);
      for(int j = n; j > 0; j--)
        {
         prices[j] = prices[j - 1];
         bars[j] = bars[j - 1];
        }
      prices[0] = price;
      bars[0] = bar;
      if(ArraySize(prices) > InpKeyLevelsCount)
        {
         ArrayResize(prices, InpKeyLevelsCount);
         ArrayResize(bars, InpKeyLevelsCount);
        }
     }

   //--- Signals and the virtual trade on closed bar i.
   void              Closed(const int i, const datetime &t[], const double &h[], const double &l[], const double &c[], BarEvents &ev)
     {
      ClearEvents(ev);
      lastClosed = i;
      int L = InpPivotLength;
      double pivHigh = PivotHighAt(i, h);
      double pivLow = PivotLowAt(i, l);
      if(pivLow != EMPTY_VALUE)
        {
         prevSupP = lastSupP;
         prevSupB = lastSupB;
         lastSupP = pivLow;
         lastSupB = i - L;
        }
      if(pivHigh != EMPTY_VALUE)
        {
         prevResP = lastResP;
         prevResB = lastResB;
         lastResP = pivHigh;
         lastResB = i - L;
        }

      int d0 = (int)dir[i];
      int d1 = (int)dir[i - 1];
      bool up = d0 < 0, dn = d0 > 0;
      double s0 = st[i];
      double ema = emaRe[i], emaPrev = emaRe[i - 1];
      bool emaOk = ema != EMPTY_VALUE && emaPrev != EMPTY_VALUE;
      bool emaCrossUp = emaOk && c[i] > ema && c[i - 1] <= emaPrev;
      bool emaCrossDown = emaOk && c[i] < ema && c[i - 1] >= emaPrev;

      bool stBuy = d0 < 0 && d1 > 0;
      bool stSell = d0 > 0 && d1 < 0;
      bool reBuy = InpReentrySt && reLongArmed && up && s0 != EMPTY_VALUE && l[i] <= s0 && c[i] > s0;
      bool reSell = InpReentrySt && reShortArmed && dn && s0 != EMPTY_VALUE && h[i] >= s0 && c[i] < s0;
      bool emaReBuy = InpReentryEma && reLongArmed && up && emaLongPull && emaCrossUp;
      bool emaReSell = InpReentryEma && reShortArmed && dn && emaShortPull && emaCrossDown;
      bool fastBuy = InpReentryEmaFast && reLongArmed && up && ema != EMPTY_VALUE && l[i] <= ema && c[i] > ema;
      bool fastSell = InpReentryEmaFast && reShortArmed && dn && ema != EMPTY_VALUE && h[i] >= ema && c[i] < ema;
      bool boBuy = false, boSell = false;
      if(InpBreakoutSignals)
        {
         double upNow = EMPTY_VALUE, loNow = EMPTY_VALUE, upPrev = EMPTY_VALUE, loPrev = EMPTY_VALUE;
         BreakoutBounds(i, upNow, loNow);
         BreakoutBounds(i - 1, upPrev, loPrev);
         boBuy = upNow != EMPTY_VALUE && upPrev != EMPTY_VALUE && c[i] > upNow && c[i - 1] <= upPrev;
         boSell = loNow != EMPTY_VALUE && loPrev != EMPTY_VALUE && c[i] < loNow && c[i - 1] >= loPrev;
        }

      bool adxOk = !InpUseAdxFilter || (adx[i] != EMPTY_VALUE && adx[i] > InpAdxSignalMin);
      bool emaLongOk = !InpUseEma200Filter || (ema200[i] != EMPTY_VALUE && c[i] > ema200[i]);
      bool emaShortOk = !InpUseEma200Filter || (ema200[i] != EMPTY_VALUE && c[i] < ema200[i]);
      bool htfLongOk = true, htfShortOk = true;
      if(htfOn)
        {
         int hd = HtfDirAt(t[i]);
         htfLongOk = hd < 0;
         htfShortOk = hd > 0;
        }
      bool buy = (stBuy || boBuy || reBuy || emaReBuy || fastBuy) && adxOk && emaLongOk && htfLongOk;
      bool sell = (stSell || boSell || reSell || emaReSell || fastSell) && adxOk && emaShortOk && htfShortOk;
      if(InpReentryEma && reLongArmed && up && emaCrossDown)
         emaLongPull = true;
      if(InpReentryEma && reShortArmed && dn && emaCrossUp)
         emaShortPull = true;

      //--- Open virtual trade: SL first, then TP1 (whole trade closed at TP1 / SL / reversal for the statistics)
      if(tDir != 0 && !resolved)
        {
         bool slTouch = tDir == 1 ? l[i] <= sl : h[i] >= sl;
         bool tp1Touch = tDir == 1 ? h[i] >= tp1 : l[i] <= tp1;
         if(slTouch)
           {
            ev.slHit = true;
            ev.slPrice = sl;
            RecResolve(-1.0, false);
            RecHistory("SL", -1.0, true);
            resolved = true;
            tDir = 0;
           }
         else
            if(tp1Touch)
              {
               RecResolve(InpTp1R, true);
               resolved = true;
              }
        }
      //--- After TP1 the trade runs toward TP2/TP3; back to the original SL ends it.
      if(tDir != 0 && tp1Reached)
        {
         bool slTouch = tDir == 1 ? l[i] <= sl : h[i] >= sl;
         if(slTouch)
           {
            ev.slHit = true;
            ev.slPrice = sl;
            RecHistory(MaxTpText() + "→SL", MaxTpR(), true);
            tDir = 0;
           }
        }
      if(tDir != 0)
        {
         bool isLong = tDir == 1;
         if(!tp1Reached && (isLong ? h[i] >= tp1 : l[i] <= tp1))
           {
            tp1Reached = true;
            ev.tpHit[0] = true;
            ev.tpPrice[0] = tp1;
           }
         if(!tp2Reached && (isLong ? h[i] >= tp2 : l[i] <= tp2))
           {
            tp2Reached = true;
            ev.tpHit[1] = true;
            ev.tpPrice[1] = tp2;
           }
         if(!tp3Reached && (isLong ? h[i] >= tp3 : l[i] <= tp3))
           {
            tp3Reached = true;
            ev.tpHit[2] = true;
            ev.tpPrice[2] = tp3;
            if(isLong)
              {
               reLongArmed = true;
               emaLongPull = false;
              }
            else
              {
               reShortArmed = true;
               emaShortPull = false;
              }
            RecHistory("TP3", InpTp3R, false);
           }
        }

      //--- A new signal while the previous trade is still open: close it at this candle's close.
      double risk = (entry != EMPTY_VALUE && sl != EMPTY_VALUE) ? MathAbs(entry - sl) : 0.0;
      double reversalR = (tDir != 0 && risk > 0.0) ? (c[i] - entry) * tDir / risk : 0.0;
      if((buy || sell) && tDir != 0 && !resolved)
        {
         RecResolve(reversalR, reversalR > 0.0);
         resolved = true;
        }
      if((buy || sell) && tDir != 0 && !histRecorded)
        {
         string outcome = tp3Reached ? "TP3" : tp2Reached ? "TP2" : tp1Reached ? "TP1" : "REV";
         double r = tp3Reached ? InpTp3R : tp2Reached ? InpTp2R : tp1Reached ? InpTp1R : reversalR;
         RecHistory(outcome, r, false);
        }

      if(buy && atr[i] != EMPTY_VALUE)
         NewTrade(1, i, t[i], c[i], atr[i]);
      if(sell && atr[i] != EMPTY_VALUE)
         NewTrade(-1, i, t[i], c[i], atr[i]);
      ev.buy = buy && atr[i] != EMPTY_VALUE;
      ev.sell = sell && atr[i] != EMPTY_VALUE;

      if(InpShowKeyLevels && atr[i] != EMPTY_VALUE)
        {
         double tol = atr[i] * InpKeyLevelTolAtr;
         if(pivLow != EMPTY_VALUE)
            AddKeyLevel(kSupPrice, kSupBar, pivLow, i - L, tol);
         if(pivHigh != EMPTY_VALUE)
            AddKeyLevel(kResPrice, kResBar, pivHigh, i - L, tol);
        }
     }

   // Statistics of the signals that started at or after `cutoff`.
   void              Stats(const datetime cutoff, int &signals, int &wins, int &losses, double &sumR)
     {
      signals = 0;
      wins = 0;
      losses = 0;
      sumR = 0.0;
      for(int k = 0; k < recCount; k++)
        {
         if(recs[k].time < cutoff)
            continue;
         signals++;
         if(!recs[k].resolved)
            continue;
         sumR += recs[k].statR;
         if(recs[k].win)
            wins++;
         else
            losses++;
        }
     }
  };

CEngine g_eng;    // chart timeframe: labels, lines, statistics
CEngine g_teng;   // trade timeframe: orders

//+------------------------------------------------------------------+
//| Chart objects                                                    |
//+------------------------------------------------------------------+
bool ObjEnsure(const string name, const ENUM_OBJECT type, const datetime t1, const double p1, const datetime t2 = 0, const double p2 = 0.0)
  {
   if(ObjectFind(0, name) >= 0)
      return true;
   bool ok = (type == OBJ_TREND || type == OBJ_RECTANGLE) ? ObjectCreate(0, name, type, 0, t1, p1, t2, p2)
                                                          : ObjectCreate(0, name, type, 0, t1, p1);
   if(!ok)
      LogOnce(LOG_ERRORS, "obj" + IntegerToString(GetLastError()) + EnumToString(type),
              StringFormat("วาดวัตถุ %s (%s) ไม่สำเร็จ error %d", name, EnumToString(type), GetLastError()));
   return ok;
  }

void ObjText(const string name, const datetime t, const double price, const string text, const color clr,
             const int size, const ENUM_ANCHOR_POINT anchor, const string tip = "")
  {
   if(!ObjEnsure(name, OBJ_TEXT, t, price))
      return;
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, price);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tip == "" ? text : tip);
  }

void ObjLine(const string name, const datetime t1, const double p1, const datetime t2, const double p2,
             const color clr, const ENUM_LINE_STYLE style, const int width, const bool rayRight)
  {
   if(!ObjEnsure(name, OBJ_TREND, t1, p1, t2, p2))
      return;
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, rayRight);
   ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
  }

void ObjBox(const string name, const datetime t1, const double p1, const datetime t2, const double p2, const color clr)
  {
   if(!ObjEnsure(name, OBJ_RECTANGLE, t1, p1, t2, p2))
      return;
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

void ObjDelete(const string name)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
  }

//+------------------------------------------------------------------+
//| Drawing of one closed bar, the latest trade and the patterns     |
//+------------------------------------------------------------------+
void DrawBarEvents(const int i, const datetime &time[], const double &h[], const double &l[], const double &c[], const BarEvents &ev)
  {
   string id = IntegerToString((long)time[i]);
   bool isLong = g_eng.tDir >= 0;
   if(InpShowTpMarks)
     {
      color tpClr[3];
      tpClr[0] = InpTp1Color;
      tpClr[1] = InpTp2Color;
      tpClr[2] = InpTp3Color;
      for(int k = 0; k < 3; k++)
         if(ev.tpHit[k])
            ObjText(g_prefix + "ev_tp" + IntegerToString(k + 1) + "_" + id, time[i], ev.tpPrice[k], "✓ TP" + IntegerToString(k + 1), tpClr[k], 7,
                    isLong ? ANCHOR_UPPER : ANCHOR_LOWER);
      if(ev.slHit)
         ObjText(g_prefix + "ev_sl_" + id, time[i], ev.slPrice, "✗ SL", InpSlColor, 7, ANCHOR_CENTER);
     }
   if(InpShowSignals)
     {
      if(ev.buy)
         ObjText(g_prefix + "ev_buy_" + id, time[i], l[i], "▲ BUY", InpUpColor, 7, ANCHOR_UPPER,
                 "BUY " + Fmt(c[i]) + " · " + TimeToString(time[i], TIME_DATE | TIME_MINUTES));
      if(ev.sell)
         ObjText(g_prefix + "ev_sell_" + id, time[i], h[i], "▼ SELL", InpDownColor, 7, ANCHOR_LOWER,
                 "SELL " + Fmt(c[i]) + " · " + TimeToString(time[i], TIME_DATE | TIME_MINUTES));
     }
  }

void DrawTradeObjects(const int ratesTotal, const datetime &time[])
  {
   string names[] = {"lvE", "lvT1", "lvT2", "lvT3", "lvS", "pxE", "pxT1", "pxT2", "pxT3", "pxS", "bxT1", "bxT2", "bxT3", "bxS"};
   if(g_eng.entry == EMPTY_VALUE || g_eng.tradeBar < 0)
     {
      for(int k = 0; k < ArraySize(names); k++)
         ObjDelete(g_prefix + names[k]);
      return;
     }
   int sec = PeriodSeconds();
   datetime t1 = time[g_eng.tradeBar];
   datetime tEnd = (datetime)((long)time[ratesTotal - 1] + (long)sec * InpPriceLabelOffset);
   double lv[5];
   lv[0] = g_eng.entry;
   lv[1] = g_eng.tp1;
   lv[2] = g_eng.tp2;
   lv[3] = g_eng.tp3;
   lv[4] = g_eng.sl;
   color cl[5];
   cl[0] = InpEntryColor;
   cl[1] = InpTp1Color;
   cl[2] = InpTp2Color;
   cl[3] = InpTp3Color;
   cl[4] = InpSlColor;
   string title[5] = {"Entry", "TP1", "TP2", "TP3", "SL"};
   for(int k = 0; k < 5; k++)
     {
      if(InpShowLevels)
         ObjLine(g_prefix + names[k], t1, lv[k], tEnd, lv[k], cl[k], (k == 0 || k == 4) ? STYLE_SOLID : STYLE_DASH, (k == 0 || k == 4) ? 2 : 1, false);
      else
         ObjDelete(g_prefix + names[k]);
      if(InpShowPriceLabels)
         ObjText(g_prefix + names[5 + k], tEnd, lv[k], " " + title[k] + " " + Fmt(lv[k]), cl[k], 9, ANCHOR_LEFT);
      else
         ObjDelete(g_prefix + names[5 + k]);
     }
   color bg = ChartBg();
   if(InpShowBoxes)
     {
      ObjBox(g_prefix + "bxT1", t1, g_eng.entry, tEnd, g_eng.tp1, Blend(InpTp1Color, bg, 0.18));
      ObjBox(g_prefix + "bxT2", t1, g_eng.tp1, tEnd, g_eng.tp2, Blend(InpTp2Color, bg, 0.13));
      ObjBox(g_prefix + "bxT3", t1, g_eng.tp2, tEnd, g_eng.tp3, Blend(InpTp3Color, bg, 0.10));
      ObjBox(g_prefix + "bxS", t1, g_eng.entry, tEnd, g_eng.sl, Blend(InpSlColor, bg, 0.15));
     }
   else
      for(int k = 10; k < 14; k++)
         ObjDelete(g_prefix + names[k]);
  }

void DrawPatternObjects(const int ratesTotal, const datetime &time[])
  {
   int sec = PeriodSeconds();
   int d0 = (int)g_eng.dir[ratesTotal - 1];
   //--- Key levels
   for(int j = 0; j < 5; j++)
     {
      string ns = g_prefix + "kS" + IntegerToString(j);
      string nr = g_prefix + "kR" + IntegerToString(j);
      if(InpShowKeyLevels && j < ArraySize(g_eng.kSupPrice) && g_eng.kSupBar[j] >= 0)
         ObjLine(ns, time[g_eng.kSupBar[j]], g_eng.kSupPrice[j], (datetime)((long)time[g_eng.kSupBar[j]] + sec), g_eng.kSupPrice[j], InpSupportColor, STYLE_DOT, 1, true);
      else
         ObjDelete(ns);
      if(InpShowKeyLevels && j < ArraySize(g_eng.kResPrice) && g_eng.kResBar[j] >= 0)
         ObjLine(nr, time[g_eng.kResBar[j]], g_eng.kResPrice[j], (datetime)((long)time[g_eng.kResBar[j]] + sec), g_eng.kResPrice[j], InpResistanceColor, STYLE_DOT, 1, true);
      else
         ObjDelete(nr);
     }
   //--- Diagonal trend lines through the last two pivots
   bool risingSupport = g_eng.prevSupB >= 0 && g_eng.lastSupB >= 0 && g_eng.lastSupP > g_eng.prevSupP;
   bool fallingResistance = g_eng.prevResB >= 0 && g_eng.lastResB >= 0 && g_eng.lastResP < g_eng.prevResP;
   bool allowSup = InpShowTrendlines && g_eng.prevSupB >= 0 && g_eng.lastSupB >= 0 && (!InpOnlyCurrentSlope || (d0 < 0 && risingSupport));
   bool allowRes = InpShowTrendlines && g_eng.prevResB >= 0 && g_eng.lastResB >= 0 && (!InpOnlyCurrentSlope || (d0 > 0 && fallingResistance));
   if(allowSup)
      ObjLine(g_prefix + "tlS", time[g_eng.prevSupB], g_eng.prevSupP, time[g_eng.lastSupB], g_eng.lastSupP, InpSupportColor, STYLE_SOLID, 2, true);
   else
      ObjDelete(g_prefix + "tlS");
   if(allowRes)
      ObjLine(g_prefix + "tlR", time[g_eng.prevResB], g_eng.prevResP, time[g_eng.lastResB], g_eng.lastResP, InpResistanceColor, STYLE_SOLID, 2, true);
   else
      ObjDelete(g_prefix + "tlR");
   //--- Parallel channel
   string chName = g_prefix + "chan";
   bool drawn = false;
   if(InpShowChannel)
     {
      double supAtRes = g_eng.lastResB >= 0 ? g_eng.LineAt(g_eng.prevSupB, g_eng.prevSupP, g_eng.lastSupB, g_eng.lastSupP, g_eng.lastResB) : EMPTY_VALUE;
      double resAtSup = g_eng.lastSupB >= 0 ? g_eng.LineAt(g_eng.prevResB, g_eng.prevResP, g_eng.lastResB, g_eng.lastResP, g_eng.lastSupB) : EMPTY_VALUE;
      bool supValid = supAtRes != EMPTY_VALUE && g_eng.lastResP != EMPTY_VALUE && g_eng.lastResP > supAtRes
                      && (!InpOnlyCurrentSlope || (d0 < 0 && g_eng.lastSupP > g_eng.prevSupP));
      bool resValid = resAtSup != EMPTY_VALUE && g_eng.lastSupP != EMPTY_VALUE && g_eng.lastSupP < resAtSup
                      && (!InpOnlyCurrentSlope || (d0 > 0 && g_eng.lastResP < g_eng.prevResP));
      if(supValid || resValid)
        {
         int b1, b2;
         double p1, p2, width;
         if(supValid)
           {
            b1 = g_eng.prevSupB;
            b2 = g_eng.lastSupB;
            p1 = g_eng.prevSupP;
            p2 = g_eng.lastSupP;
            width = g_eng.lastResP - supAtRes;
           }
         else
           {
            b1 = g_eng.prevResB;
            b2 = g_eng.lastResB;
            p1 = g_eng.prevResP;
            p2 = g_eng.lastResP;
            width = -(resAtSup - g_eng.lastSupP);
           }
         bool ok = ObjectFind(0, chName) >= 0 || ObjectCreate(0, chName, OBJ_CHANNEL, 0, time[b1], p1, time[b2], p2, time[b1], p1 + width);
         if(!ok)
            LogOnce(LOG_ERRORS, "chan" + IntegerToString(GetLastError()), StringFormat("วาดกรอบราคาไม่สำเร็จ error %d", GetLastError()));
         else
           {
            ObjectSetInteger(0, chName, OBJPROP_TIME, 0, time[b1]);
            ObjectSetDouble(0, chName, OBJPROP_PRICE, 0, p1);
            ObjectSetInteger(0, chName, OBJPROP_TIME, 1, time[b2]);
            ObjectSetDouble(0, chName, OBJPROP_PRICE, 1, p2);
            ObjectSetInteger(0, chName, OBJPROP_TIME, 2, time[b1]);
            ObjectSetDouble(0, chName, OBJPROP_PRICE, 2, p1 + width);
            ObjectSetInteger(0, chName, OBJPROP_COLOR, InpChannelColor);
            ObjectSetInteger(0, chName, OBJPROP_FILL, true);
            ObjectSetInteger(0, chName, OBJPROP_BACK, true);
            ObjectSetInteger(0, chName, OBJPROP_RAY_RIGHT, true);
            ObjectSetInteger(0, chName, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, chName, OBJPROP_HIDDEN, true);
            drawn = true;
            Log(LOG_DETAIL, StringFormat("กรอบราคา: %s %s → %s %s กว้าง %s", TimeToString(time[b1]), Fmt(p1), TimeToString(time[b2]), Fmt(p2), Fmt(width)));
           }
        }
     }
   if(!drawn)
      ObjDelete(chName);
  }

//+------------------------------------------------------------------+
//| Dashboards (tables made of labels, stacked per chart corner)     |
//+------------------------------------------------------------------+
string g_tTxt[];
color  g_tClr[];
string g_tTip[];
int    g_tCols = 1;
int    g_stack[4];
int    g_cornerW[4];
string g_geoNow = "";

void TBegin(const int cols)
  {
   g_tCols = cols;
   ArrayResize(g_tTxt, 0);
   ArrayResize(g_tClr, 0);
   ArrayResize(g_tTip, 0);
  }

void TCell(const string text, const color clr, const string tip = "")
  {
   int n = ArraySize(g_tTxt);
   ArrayResize(g_tTxt, n + 1);
   ArrayResize(g_tClr, n + 1);
   ArrayResize(g_tTip, n + 1);
   g_tTxt[n] = text;
   g_tClr[n] = clr;
   g_tTip[n] = tip;
  }

void TEnd(const string id, const ENUM_BASE_CORNER corner)
  {
   string pfx = g_prefix + "D" + id + "_";
   ObjectsDeleteAll(0, pfx);
   int n = ArraySize(g_tTxt);
   if(n == 0)
      return;
   int rows = (n + g_tCols - 1) / g_tCols;
   int fs = MathMax(6, InpDashFontSize);
   int rowH = fs * 2 + 3;
   double charW = fs * 0.85 + 0.5;
   int colW[];
   ArrayResize(colW, g_tCols);
   ArrayInitialize(colW, 0);
   for(int k = 0; k < n; k++)
     {
      int w = (int)(StringLen(g_tTxt[k]) * charW) + 12;
      if(w > colW[k % g_tCols])
         colW[k % g_tCols] = w;
     }
   int W = 8;
   for(int c = 0; c < g_tCols; c++)
      W += colW[c];
   int H = rows * rowH + 6;
   bool isRight = corner == CORNER_RIGHT_UPPER || corner == CORNER_RIGHT_LOWER;
   bool isLower = corner == CORNER_LEFT_LOWER || corner == CORNER_RIGHT_LOWER;
   int x0 = 10;
   int y0 = (isLower ? 10 : 20) + g_stack[(int)corner];
   g_stack[(int)corner] += H + 6;
   if(W + x0 > g_cornerW[(int)corner])
      g_cornerW[(int)corner] = W + x0;
   g_geoNow += StringFormat("%s:%s %dx%d y%d; ", id, EnumToString(corner), W, H, y0);

   color bg = Blend(ChartBg(), ChartFg(), 0.88);
   string bgName = pfx + "bg";
   if(ObjectCreate(0, bgName, OBJ_RECTANGLE_LABEL, 0, 0, 0))
     {
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, corner);
      ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, isRight ? x0 + W : x0);
      ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, isLower ? y0 + H : y0);
      ObjectSetInteger(0, bgName, OBJPROP_XSIZE, W);
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, H);
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, bgName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, bg);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bgName, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false);
     }
   else
      LogOnce(LOG_ERRORS, "tblbg" + IntegerToString(GetLastError()), StringFormat("วาดพื้นตาราง %s ไม่สำเร็จ error %d", id, GetLastError()));

   for(int k = 0; k < n; k++)
     {
      if(g_tTxt[k] == "")
         continue;
      int r = k / g_tCols, c = k % g_tCols;
      int colX = 6;
      for(int j = 0; j < c; j++)
         colX += colW[j];
      int rowY = 3 + r * rowH;
      string name = pfx + IntegerToString(k);
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
        {
         LogOnce(LOG_ERRORS, "tbl" + IntegerToString(GetLastError()), StringFormat("วาดข้อความตาราง %s ไม่สำเร็จ error %d", id, GetLastError()));
         continue;
        }
      ObjectSetInteger(0, name, OBJPROP_CORNER, corner);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, isRight ? x0 + W - colX : x0 + colX);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, isLower ? y0 + H - rowY : y0 + rowY);
      ObjectSetString(0, name, OBJPROP_TEXT, g_tTxt[k]);
      ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fs);
      ObjectSetInteger(0, name, OBJPROP_COLOR, g_tClr[k]);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, g_tTip[k] == "" ? g_tTxt[k] : g_tTip[k]);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
  }

// Warn (once per layout) when the tables do not fit on the chart or overlap.
void CheckLayout()
  {
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
   string warn = "";
   if(cw > 0 && ch > 0)
     {
      if(g_cornerW[CORNER_LEFT_UPPER] + g_cornerW[CORNER_RIGHT_UPPER] > cw)
         warn += "ตารางมุมซ้ายบนกับขวาบนกว้างรวมเกินจอ อาจทับกัน; ";
      if(g_cornerW[CORNER_LEFT_LOWER] + g_cornerW[CORNER_RIGHT_LOWER] > cw)
         warn += "ตารางมุมซ้ายล่างกับขวาล่างกว้างรวมเกินจอ อาจทับกัน; ";
      if(g_stack[CORNER_LEFT_UPPER] + g_stack[CORNER_LEFT_LOWER] + 30 > ch)
         warn += "ตารางฝั่งซ้ายสูงรวมเกินจอ อาจทับกัน; ";
      if(g_stack[CORNER_RIGHT_UPPER] + g_stack[CORNER_RIGHT_LOWER] + 30 > ch)
         warn += "ตารางฝั่งขวาสูงรวมเกินจอ อาจทับกัน; ";
     }
   string state = StringFormat("จอ %dx%d · %s", cw, ch, g_geoNow);
   if(state != g_geoState)
     {
      g_geoState = state;
      Log(LOG_DETAIL, "ตำแหน่งตาราง: " + state);
      if(warn != "")
         Log(LOG_NORMAL, "⚠ " + warn + "(ปรับมุมหรือซ่อนบางตารางใน Inputs) · " + state);
     }
  }

string ThState(const int state)
  {
   return state > 0 ? "ขาขึ้น" : state < 0 ? "ขาลง" : "กลาง";
  }

// TradingView trendScore: ADX below the range level = 50 (neutral), uptrend = 50 + ADX, downtrend = 50 - ADX.
double TrendScore(const int d, const double adx)
  {
   if(d == 0 || adx == EMPTY_VALUE || adx < InpAdxRangeLevel)
      return 50.0;
   double b = MathMin(adx, 50.0);
   return d < 0 ? 50.0 + b : 50.0 - b;
  }

// 1 = bullish, -1 = bearish, 0 = neutral
int TrendState(const int d, const double adx)
  {
   double s = TrendScore(d, adx);
   if(s >= 50.0 - InpNeutralZone && s <= 50.0 + InpNeutralZone)
      return 0;
   return d < 0 ? 1 : -1;
  }

string PeriodText()
  {
   switch(InpStatsPeriod)
     {
      case STATS_1H:
         return "1 ชม.";
      case STATS_4H:
         return "4 ชม.";
      case STATS_1D:
         return "1 วัน";
      case STATS_1W:
         return "1 สัปดาห์";
      case STATS_1M:
         return "1 เดือน";
      default:
         return "ทั้งหมด";
     }
  }

int PeriodSecondsOfStats()
  {
   switch(InpStatsPeriod)
     {
      case STATS_1H:
         return 3600;
      case STATS_4H:
         return 4 * 3600;
      case STATS_1D:
         return 86400;
      case STATS_1W:
         return 7 * 86400;
      case STATS_1M:
         return 30 * 86400;
      default:
         return 0;
     }
  }

//--- Win rate per timeframe: run the same engine on each timeframe over the same calendar window.
void ComputeTfTable(const bool force)
  {
   int days = MathMax(1, MathMin(InpTfStatsDays, 365));
   datetime now = TimeCurrent();
   datetime from = (datetime)((long)now - (long)days * 86400);
   for(int k = 0; k < 5; k++)
     {
      ENUM_TIMEFRAMES tf = g_tfList[k];
      int secs = PeriodSeconds(tf);
      int warm = MathMax(300, InpAtrPeriod + InpAdxLength + InpAdxSmoothing + 2 * InpPivotLength + 210);
      datetime start = (datetime)((long)from - (long)secs * warm);
      MqlRates r[];
      int got = CopyRates(_Symbol, tf, start, now, r);
      if(got < warm / 2)
        {
         g_tfOk[k] = false;
         Log(LOG_DETAIL, StringFormat("ตารางเทียบ TF: ข้อมูล %s ยังไม่พร้อม (ได้ %d แท่ง, error %d)", TfName(tf), got, GetLastError()));
         continue;
        }
      if(!force && g_tfOk[k] && r[got - 1].time == g_tfLast[k])
         continue;   // nothing new on this timeframe
      double h[], l[], c[];
      datetime t[];
      ArrayResize(h, got);
      ArrayResize(l, got);
      ArrayResize(c, got);
      ArrayResize(t, got);
      for(int i = 0; i < got; i++)
        {
         h[i] = r[i].high;
         l[i] = r[i].low;
         c[i] = r[i].close;
         t[i] = r[i].time;
        }
      CEngine e;
      e.Init(tf);
      if(e.htfOn && !e.LoadHtf(t[0]))
        {
         g_tfOk[k] = false;
         continue;
        }
      e.Reset(got, 0);
      BarEvents ev;
      for(int i = 0; i < got; i++)
         e.Step(i, h, l, c);
      for(int i = 1; i <= got - 2; i++)
         e.Closed(i, t, h, l, c, ev);
      int sigs = 0, wins = 0, losses = 0;
      double sumR = 0.0;
      e.Stats(from, sigs, wins, losses, sumR);
      g_tfSignals[k] = sigs;
      g_tfWins[k] = wins;
      g_tfLosses[k] = losses;
      g_tfSumR[k] = sumR;
      g_tfLast[k] = r[got - 1].time;
      g_tfOk[k] = true;
      Log(LOG_DETAIL, StringFormat("ตารางเทียบ TF %s: %d แท่ง สัญญาณ %d ชนะ %d แพ้ %d กำไร %.2fR", TfName(tf), got,
                                   g_tfSignals[k], g_tfWins[k], g_tfLosses[k], g_tfSumR[k]));
     }
   g_tfComputed = now;
  }

void DrawDashboards()
  {
   color fg = ChartFg();
   color headClr = InpEntryColor;
   bool hideAll = InpHideAllDashboards || !g_haveData;

   //--- Statistics of this chart's timeframe
   if(!hideAll && InpStatsMode != DASH_HIDDEN)
     {
      int secs = PeriodSecondsOfStats();
      datetime cutoff = secs > 0 ? (datetime)((long)g_dashNow - secs) : 0;
      int signals, wins, losses;
      double sumR;
      g_eng.Stats(cutoff, signals, wins, losses, sumR);
      int closed = wins + losses;
      string wr = closed > 0 ? DoubleToString(100.0 * wins / closed, 1) + " %" : "-";
      color pc = sumR >= 0.0 ? InpUpColor : InpDownColor;
      string tipWr = "ชนะ ÷ เทรดที่รู้ผล × 100 · สมมติปิดทั้งหมดที่ TP1 หรือ SL หรือเมื่อเกิดสัญญาณกลับทิศ";
      string tipR = "ผลรวมกำไร/ขาดทุนเป็นหน่วย R (1R = ระยะ SL) · ยังไม่หักสเปรด";
      TBegin(2);
      if(InpStatsMode == DASH_COMPACT)
        {
         TCell("อัตราชนะ " + TfName(PERIOD_CURRENT) + " (" + PeriodText() + ")", headClr, tipWr);
         TCell(wr, fg, tipWr);
         TCell("กำไร", pc, tipR);
         TCell(DoubleToString(sumR, 2) + " R", pc, tipR);
        }
      else
        {
         TCell("สถิติย้อนหลัง " + TfName(PERIOD_CURRENT) + " · " + PeriodText(), headClr, "นับสัญญาณที่เกิดในช่วงเวลาที่เลือก จากแท่งที่คำนวณบนกราฟนี้");
         TCell("", fg);
         TCell("สัญญาณ", fg, "จำนวน BUY + SELL");
         TCell(IntegerToString(signals), fg);
         TCell("รู้ผลแล้ว", fg, "ชนะ + แพ้ (เทรดที่ยังวิ่งอยู่ไม่นับ)");
         TCell(IntegerToString(closed), fg);
         TCell("ชนะ", InpUpColor, "ถึง TP1 ก่อนโดน SL หรือปิดตอนกลับทิศแล้วกำไร");
         TCell(IntegerToString(wins), InpUpColor);
         TCell("แพ้", InpDownColor, "โดน SL ก่อนถึง TP1 หรือปิดตอนกลับทิศแล้วขาดทุน");
         TCell(IntegerToString(losses), InpDownColor);
         TCell("อัตราชนะ", fg, tipWr);
         TCell(wr, fg);
         TCell("กำไร (R)", pc, tipR);
         TCell(DoubleToString(sumR, 2) + " R", pc);
        }
      TEnd("stats", InpStatsCorner);
     }
   else
      ObjectsDeleteAll(0, g_prefix + "Dstats_");

   //--- Win rate per timeframe
   if(!hideAll && InpTfStatsMode != DASH_HIDDEN)
     {
      int best = -1;
      for(int k = 0; k < 5; k++)
         if(g_tfOk[k] && g_tfWins[k] + g_tfLosses[k] > 0 && (best < 0 || g_tfSumR[k] > g_tfSumR[best]))
            best = k;
      string tip = StringFormat("ใช้สูตรและค่าตั้งเดียวกับกราฟนี้ นับสัญญาณใน %d วันล่าสุดของทุก TF · ★ = กำไร R รวมสูงสุด · ยังไม่หักสเปรด", InpTfStatsDays);
      if(InpTfStatsMode == DASH_COMPACT)
         TBegin(1);
      else
        {
         TBegin(5);
         TCell(StringFormat("เทียบ TF (%d วัน)", InpTfStatsDays), headClr, tip);
         TCell("สัญญาณ", headClr, tip);
         TCell("ชนะ/แพ้", headClr, tip);
         TCell("อัตราชนะ", headClr, tip);
         TCell("กำไร R", headClr, tip);
        }
      for(int k = 0; k < 5; k++)
        {
         string name = TfName(g_tfList[k]) + (k == best ? " ★" : "") + (g_tfList[k] == (ENUM_TIMEFRAMES)_Period ? " •" : "");
         int closed = g_tfWins[k] + g_tfLosses[k];
         string wr = (g_tfOk[k] && closed > 0) ? DoubleToString(100.0 * g_tfWins[k] / closed, 1) + "%" : "-";
         color rc = !g_tfOk[k] ? fg : g_tfSumR[k] >= 0.0 ? InpUpColor : InpDownColor;
         string rText = g_tfOk[k] ? StringFormat("%+.1fR", g_tfSumR[k]) : "รอข้อมูล";
         if(InpTfStatsMode == DASH_COMPACT)
            TCell(name + "  " + wr + "  " + rText, rc, tip);
         else
           {
            TCell(name, k == best ? headClr : fg, tip);
            TCell(g_tfOk[k] ? IntegerToString(g_tfSignals[k]) : "-", fg);
            TCell(g_tfOk[k] ? IntegerToString(g_tfWins[k]) + "/" + IntegerToString(g_tfLosses[k]) : "-", fg);
            TCell(wr, fg);
            TCell(rText, rc);
           }
        }
      TEnd("tfs", InpTfStatsCorner);
     }
   else
      ObjectsDeleteAll(0, g_prefix + "Dtfs_");

   //--- ADX
   if(!hideAll && InpAdxMode != DASH_HIDDEN)
     {
      double adx = g_dashAdx;
      string phase = adx == EMPTY_VALUE ? "รอข้อมูล" : adx < InpAdxRangeLevel ? "ไซด์เวย์" : adx < InpAdxStrongLevel ? "กำลังเปลี่ยน" : "เทรนด์แรง";
      color phaseClr = adx == EMPTY_VALUE ? fg : adx < InpAdxRangeLevel ? InpDownColor : adx < InpAdxStrongLevel ? fg : InpUpColor;
      bool diOk = g_dashPlusDi != EMPTY_VALUE && g_dashMinusDi != EMPTY_VALUE;
      bool active = adx != EMPTY_VALUE && adx >= InpAdxStrongLevel && diOk
                    && ((g_dashDir < 0 && g_dashPlusDi > g_dashMinusDi) || (g_dashDir > 0 && g_dashMinusDi > g_dashPlusDi));
      string adxText = adx == EMPTY_VALUE ? "-" : DoubleToString(adx, 2);
      string tipAdx = "ความแรงของเทรนด์ 0–100 (ไม่บอกทิศ) · < " + DoubleToString(InpAdxRangeLevel, 0) + " ไซด์เวย์, ≥ "
                      + DoubleToString(InpAdxStrongLevel, 0) + " เทรนด์แรง";
      string tipFilter = "เข้าได้ = ADX ≥ " + DoubleToString(InpAdxStrongLevel, 0) + " และแรงซื้อ/ขายไปทางเดียวกับ Supertrend · แสดงผลอย่างเดียว";
      TBegin(2);
      if(InpAdxMode == DASH_COMPACT)
        {
         TCell("ADX " + adxText, phaseClr, tipAdx);
         TCell(active ? "เข้าได้" : "รอ", active ? InpUpColor : InpDownColor, tipFilter);
        }
      else
        {
         string side = !diOk ? "-" : g_dashPlusDi > g_dashMinusDi ? "ขาขึ้น" : g_dashMinusDi > g_dashPlusDi ? "ขาลง" : "กลาง";
         TCell("ความแรงเทรนด์ (ADX)", headClr);
         TCell("", fg);
         TCell("ADX", fg, tipAdx);
         TCell(adxText, phaseClr);
         TCell("+DI แรงซื้อ", InpUpColor, "ยิ่งสูงยิ่งมีแรงซื้อ");
         TCell(diOk ? DoubleToString(g_dashPlusDi, 2) : "-", InpUpColor);
         TCell("−DI แรงขาย", InpDownColor, "ยิ่งสูงยิ่งมีแรงขาย");
         TCell(diOk ? DoubleToString(g_dashMinusDi, 2) : "-", InpDownColor);
         TCell("สภาวะตลาด", fg, "ไซด์เวย์ = ราคาแกว่งไม่มีทิศ สัญญาณหลอกเยอะ");
         TCell(phase, phaseClr);
         TCell("ฝั่งที่แรงกว่า", fg, "+DI > −DI = ขาขึ้น, −DI > +DI = ขาลง");
         TCell(side, side == "ขาขึ้น" ? InpUpColor : side == "ขาลง" ? InpDownColor : fg);
         TCell("Supertrend", fg, "ทิศของ Supertrend บนไทม์เฟรมนี้");
         TCell(g_dashDir < 0 ? "ขาขึ้น" : g_dashDir > 0 ? "ขาลง" : "-", g_dashDir < 0 ? InpUpColor : InpDownColor);
         TCell("สถานะ", fg, tipFilter);
         TCell(active ? "เข้าได้" : "รอ", active ? InpUpColor : InpDownColor);
        }
      TEnd("adx", InpAdxCorner);
     }
   else
      ObjectsDeleteAll(0, g_prefix + "Dadx_");

   //--- Multi-timeframe trend
   if(!hideAll && InpMtfMode != DASH_HIDDEN)
     {
      ENUM_TIMEFRAMES tfs[5] = {PERIOD_M5, PERIOD_M15, PERIOD_H1, PERIOD_H4, PERIOD_D1};
      string tipScore = "คะแนน 0–100: ADX < " + DoubleToString(InpAdxRangeLevel, 0) + " = 50 · ขาขึ้น = 50 + ADX · ขาลง = 50 − ADX";
      if(InpMtfMode == DASH_COMPACT)
         TBegin(5);
      else
        {
         TBegin(3);
         TCell("ไทม์เฟรม", headClr, "เทรนด์ของไทม์เฟรมอื่นบนสินทรัพย์เดียวกัน");
         TCell("คะแนน", headClr, tipScore);
         TCell("ทิศทาง", headClr, "จาก Supertrend + ADX ของไทม์เฟรมนั้น (แท่งปัจจุบัน)");
        }
      for(int k = 0; k < 5; k++)
        {
         MqlRates r[];
         int d = 0;
         double adx = EMPTY_VALUE;
         int got = CopyRates(_Symbol, tfs[k], 0, 400, r);
         if(got > InpAtrPeriod + InpAdxLength + InpAdxSmoothing)
           {
            int dd[];
            RatesSupertrend(r, dd);
            d = dd[ArraySize(dd) - 1];
            adx = RatesAdxLast(r);
           }
         else
            Log(LOG_DETAIL, StringFormat("เทรนด์หลาย TF: ข้อมูล %s ยังไม่พร้อม (ได้ %d แท่ง)", TfName(tfs[k]), got));
         double sc = TrendScore(d, adx);
         int state = TrendState(d, adx);
         color sclr = state > 0 ? InpUpColor : state < 0 ? InpDownColor : fg;
         string arrow = state > 0 ? "▲" : state < 0 ? "▼" : "•";
         if(InpMtfMode == DASH_COMPACT)
            TCell(TfName(tfs[k]) + " " + arrow, sclr, TfName(tfs[k]) + ": " + ThState(state) + " (คะแนน " + DoubleToString(sc, 0) + ") · ▲ ขึ้น ▼ ลง • กลาง");
         else
           {
            TCell(TfName(tfs[k]), fg);
            TCell(DoubleToString(sc, 1), sclr, tipScore);
            TCell(ThState(state), sclr);
           }
        }
      TEnd("mtf", InpMtfCorner);
     }
   else
      ObjectsDeleteAll(0, g_prefix + "Dmtf_");

   //--- Trade history
   if(!hideAll && InpHistoryMode != DASH_HIDDEN)
     {
      int maxRows = InpHistoryMode == DASH_COMPACT ? 3 : 10;
      string tipOutcome = "TP1/TP2/TP3 = TP สูงสุดที่ไปถึง · →SL = ถึง TP แล้วกลับมาโดน SL · SL = โดน SL ก่อน TP1 · กลับทิศ = มีสัญญาณตรงข้ามก่อน";
      TBegin(5);
      TCell("#", headClr, "1 = ล่าสุด");
      TCell("ฝั่ง", headClr);
      TCell("ผล", headClr, tipOutcome);
      TCell("R", headClr, "ผลเป็นหน่วย R ถ้าปิดที่ TP สูงสุดที่ไปถึง · SL = −1R · กลับทิศ = R จริงตอนปิดแท่ง");
      TCell("โดน SL", headClr, "ใช่ = ราคาแตะ SL (ก่อนหรือหลังถึง TP)");
      int shown = 0;
      for(int k = g_eng.recCount - 1; k >= 0 && shown < maxRows; k--)
        {
         if(!g_eng.recs[k].histDone)
            continue;
         shown++;
         string oc = g_eng.recs[k].outcome == "REV" ? "กลับทิศ" : g_eng.recs[k].outcome;
         TCell(IntegerToString(shown), fg);
         TCell(g_eng.recs[k].side > 0 ? "ซื้อ" : "ขาย", g_eng.recs[k].side > 0 ? InpUpColor : InpDownColor);
         TCell(oc, g_eng.recs[k].outcome == "SL" ? InpDownColor : g_eng.recs[k].outcome == "REV" ? fg : InpUpColor, tipOutcome);
         TCell(DoubleToString(g_eng.recs[k].histR, 2) + "R", g_eng.recs[k].histR >= 0.0 ? InpUpColor : InpDownColor);
         TCell(g_eng.recs[k].slHit ? "ใช่" : "ไม่", g_eng.recs[k].slHit ? InpDownColor : InpUpColor);
        }
      TEnd("hist", InpHistoryCorner);
     }
   else
      ObjectsDeleteAll(0, g_prefix + "Dhist_");
  }

//+------------------------------------------------------------------+
//| Positions                                                        |
//+------------------------------------------------------------------+
bool IsOurPosition()
  {
   return PositionGetString(POSITION_SYMBOL) == _Symbol && (ulong)PositionGetInteger(POSITION_MAGIC) == g_magic;
  }

// side: 1 = BUY, -1 = SELL
int CountPositions(const int side)
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      long type = PositionGetInteger(POSITION_TYPE);
      if((side > 0 && type == POSITION_TYPE_BUY) || (side < 0 && type == POSITION_TYPE_SELL))
         count++;
     }
   return count;
  }

void CloseSide(const int side, const string why)
  {
   int closed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      long type = PositionGetInteger(POSITION_TYPE);
      if(!((side > 0 && type == POSITION_TYPE_BUY) || (side < 0 && type == POSITION_TYPE_SELL)))
         continue;
      if(g_trade.PositionClose(ticket) && g_trade.ResultRetcode() == TRADE_RETCODE_DONE)
         closed++;
      else
         Notify(StringFormat("❌ ปิดออเดอร์ #%I64u ไม่สำเร็จ: %s", ticket, RetcodeTh(g_trade.ResultRetcode())));
     }
   if(closed > 0)
     {
      Notify(StringFormat("🔁 ปิด %s %d ออเดอร์ %s %s (%s)", side > 0 ? "BUY" : "SELL", closed, _Symbol, TfName(g_tf), why));
      g_resultsDirty = true;
     }
  }

// Total volume from the lot mode, rounded down to the volume step. 0 = do not trade.
double TotalLots(const int side, const double entry, const double sl)
  {
   double minV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      step = minV;
   double lots = InpFixedLots;
   if(InpLotMode == LOT_RISK_PERCENT)
     {
      double pl = 0.0;
      ENUM_ORDER_TYPE type = side > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(!OrderCalcProfit(type, _Symbol, 1.0, entry, sl, pl) || pl == 0.0)
        {
         double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         pl = tickSize > 0.0 ? MathAbs(entry - sl) / tickSize * tickValue : 0.0;
        }
      double lossPerLot = MathAbs(pl);
      if(lossPerLot <= 0.0)
        {
         Notify("⚠ คำนวณมูลค่าความเสี่ยงต่อล็อตไม่ได้ ข้ามเทรดนี้");
         return 0.0;
        }
      lots = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0 / lossPerLot;
     }
   if(InpMaxTotalLots > 0.0)
      lots = MathMin(lots, InpMaxTotalLots);
   lots = MathFloor(lots / step + 1e-9) * step;
   if(lots < minV - 1e-9)
     {
      Notify(StringFormat("⚠ ล็อตที่คำนวณได้ %.4f ต่ำกว่าขั้นต่ำของโบรก %.2f ข้ามเทรดนี้", lots, minV));
      return 0.0;
     }
   return lots;
  }

// Split the total volume into the TP1/TP2/TP3 parts (whole volume steps,
// every non-empty part >= the broker minimum). Leftover steps go to TP1 first.
bool SplitVolume(const double total, double &vols[])
  {
   double minV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      step = minV;
   long units = (long)MathFloor(total / step + 1e-9);
   long minUnits = MathMax((long)1, (long)MathCeil(minV / step - 1e-9));

   double pct[3];
   pct[0] = MathMax(InpPart1Pct, 0.0);
   pct[1] = MathMax(InpPart2Pct, 0.0);
   pct[2] = MathMax(InpPart3Pct, 0.0);
   double pctSum = pct[0] + pct[1] + pct[2];
   if(pctSum <= 0.0)
     {
      pct[2] = 100.0;
      pctSum = 100.0;
     }
   long u[3];
   long used = 0;
   for(int k = 0; k < 3; k++)
     {
      u[k] = (long)MathFloor(units * pct[k] / pctSum);
      used += u[k];
     }
   for(long left = units - used; left > 0;)
      for(int k = 0; k < 3 && left > 0; k++)
         if(pct[k] > 0.0)
           {
            u[k]++;
            left--;
           }
   // Parts below the broker minimum are merged into the next part (or the previous one).
   for(int k = 0; k < 3; k++)
     {
      if(u[k] <= 0 || u[k] >= minUnits)
         continue;
      int target = -1;
      for(int m = k + 1; m < 3 && target < 0; m++)
         if(pct[m] > 0.0)
            target = m;
      for(int m = k - 1; m >= 0 && target < 0; m--)
         if(u[m] > 0)
            target = m;
      if(target < 0)
         return false;
      u[target] += u[k];
      u[k] = 0;
     }
   ArrayResize(vols, 3);
   bool any = false;
   for(int k = 0; k < 3; k++)
     {
      vols[k] = NormalizeDouble(MathMin(u[k] * step, maxV), 8);
      if(vols[k] > 0.0)
         any = true;
     }
   return any;
  }

// Market order; returns the position ticket (0 on failure).
ulong SendMarket(const int side, const double vol, const double sl, const double tp, const string comment)
  {
   Log(LOG_DETAIL, StringFormat("ส่งคำสั่ง %s %.2f lot SL %s TP %s (%s) Ask %s Bid %s", side > 0 ? "BUY" : "SELL", vol, Fmt(sl),
                                tp > 0.0 ? Fmt(tp) : "ไม่ตั้ง", comment, Fmt(SymbolInfoDouble(_Symbol, SYMBOL_ASK)), Fmt(SymbolInfoDouble(_Symbol, SYMBOL_BID))));
   bool ok = side > 0 ? g_trade.Buy(vol, _Symbol, 0.0, sl, tp, comment)
                      : g_trade.Sell(vol, _Symbol, 0.0, sl, tp, comment);
   uint rc = g_trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_DONE_PARTIAL && rc != TRADE_RETCODE_PLACED))
     {
      Notify(StringFormat("❌ ส่งออเดอร์ %s %s ไม่สำเร็จ: %s", side > 0 ? "BUY" : "SELL", _Symbol, RetcodeTh(rc)));
      return 0;
     }
   ulong deal = g_trade.ResultDeal();
   Log(LOG_NORMAL, StringFormat("คำสั่งสำเร็จ %s %.2f lot ราคา %s · deal #%I64u order #%I64u · รหัส %u", side > 0 ? "BUY" : "SELL",
                                g_trade.ResultVolume(), Fmt(g_trade.ResultPrice()), deal, g_trade.ResultOrder(), rc));
   if(deal > 0 && HistoryDealSelect(deal))
     {
      long positionId = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      if(positionId > 0)
         return (ulong)positionId;
     }
   if(g_netting && PositionSelect(_Symbol))
      return (ulong)PositionGetInteger(POSITION_TICKET);
   return g_trade.ResultOrder();
  }

void StoreLevels(const ulong ticket, const double tp1, const double tp2, const double v1, const double v2, const double spread)
  {
   string key = GvPos(ticket);
   GlobalVariableSet(key + "_T1", tp1);
   GlobalVariableSet(key + "_T2", tp2);
   GlobalVariableSet(key + "_V1", v1);
   GlobalVariableSet(key + "_V2", v2);
   GlobalVariableSet(key + "_S", 0.0);
   GlobalVariableSet(key + "_SP", spread);
  }

// Levels from the signal candle (same as the chart), adjusted by the live spread.
bool OpenGroup(const int side, const double sigEntry, const double sigSl, const double &sigTp[])
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return false;
   string sideTxt = side > 0 ? "BUY" : "SELL";
   double spread = MathMax(0.0, tick.ask - tick.bid);
   double sl = NormPrice(sigSl - side * spread);
   double tp[3];
   for(int k = 0; k < 3; k++)
      tp[k] = NormPrice(sigTp[k] - side * spread);
   double fill = side > 0 ? tick.ask : tick.bid;
   double exitPx = side > 0 ? tick.bid : tick.ask;
   double stops = (double)MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;

   if(side > 0 ? exitPx >= tp[0] : exitPx <= tp[0])
     {
      Notify(StringFormat("⏭ %s %s: ราคาตอนนี้ %s ไปถึง TP1 (%s) แล้ว ไม่เข้า", sideTxt, _Symbol, Fmt(exitPx), Fmt(tp[0])));
      return false;
     }
   if(side > 0 ? exitPx - sl <= stops : sl - exitPx <= stops)
     {
      Notify(StringFormat("⏭ %s %s: ราคาตอนนี้ %s ชิดหรือเลย SL (%s) แล้ว ไม่เข้า", sideTxt, _Symbol, Fmt(exitPx), Fmt(sl)));
      return false;
     }
   if(side > 0 ? tp[0] - exitPx <= stops : exitPx - tp[0] <= stops)
     {
      Notify(StringFormat("⏭ %s %s: TP1 ใกล้ราคาเกินกว่าที่โบรกอนุญาต ไม่เข้า", sideTxt, _Symbol));
      return false;
     }

   double total = TotalLots(side, fill, sl);
   if(total <= 0.0)
      return false;
   double vols[];
   if(!SplitVolume(total, vols))
     {
      Notify("⚠ แบ่งล็อตไม่ได้ (ล็อตรวมต่ำกว่าขั้นต่ำ) ข้ามเทรดนี้");
      return false;
     }
   bool noTp3 = InpTrailSupertrend && InpTrailNoTp3;
   int opened = 0;
   if(g_netting)
     {
      int last = -1;
      double sum = 0.0;
      for(int k = 0; k < 3; k++)
         if(vols[k] > 0.0)
           {
            last = k;
            sum += vols[k];
           }
      double tpOrder = (last == 2 && noTp3) ? 0.0 : tp[last];
      ulong ticket = SendMarket(side, NormalizeDouble(sum, 8), sl, tpOrder, "ST67 " + sideTxt);
      if(ticket > 0)
        {
         StoreLevels(ticket, tp[0], tp[1], last > 0 ? vols[0] : 0.0, last > 1 ? vols[1] : 0.0, spread);
         opened = 1;
        }
     }
   else
     {
      for(int k = 0; k < 3; k++)
        {
         if(vols[k] <= 0.0)
            continue;
         double tpOrder = (k == 2 && noTp3) ? 0.0 : tp[k];
         ulong ticket = SendMarket(side, vols[k], sl, tpOrder, StringFormat("ST67 %s TP%d", sideTxt, k + 1));
         if(ticket > 0)
           {
            StoreLevels(ticket, tp[0], tp[1], 0.0, 0.0, spread);
            opened++;
           }
        }
     }
   if(opened == 0)
      return false;

   string countKey = GvPrefix() + "N" + IntegerToString(DayNumber());
   GlobalVariableSet(countKey, GvGet(countKey, 0.0) + 1.0);
   g_resultsDirty = true;

   string msg = StringFormat("%s %s %s %s\nEntry %s (เข้าจริง ~%s)\nSL %s → ส่ง %s",
                             side > 0 ? "🟢" : "🔴", sideTxt, _Symbol, TfName(g_tf),
                             Fmt(sigEntry), Fmt(fill), Fmt(sigSl), Fmt(sl));
   for(int k = 0; k < 3; k++)
      if(vols[k] > 0.0)
         msg += StringFormat("\nTP%d %s → ส่ง %s (%.2f lot)", k + 1, Fmt(sigTp[k]), (k == 2 && noTp3) ? "ไม่ตั้ง" : Fmt(tp[k]), vols[k]);
   msg += "\nสเปรด " + Fmt(spread);
   Notify(msg);
   return true;
  }

//+------------------------------------------------------------------+
//| Stop management                                                  |
//+------------------------------------------------------------------+
void TryMoveSl(const ulong ticket, const bool isBuy, const double curSl, const double tp, double newSl, const string why)
  {
   newSl = NormPrice(newSl);
   bool better = isBuy ? (curSl == 0.0 || newSl > curSl + _Point / 2.0)
                       : (curSl == 0.0 || newSl < curSl - _Point / 2.0);
   if(!better || TimeCurrent() < g_modifyBlockedUntil)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   double minDist = (double)MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   if(isBuy ? tick.bid - newSl <= minDist : newSl - tick.ask <= minDist)
      return;   // too close to the price right now, try again later
   if(g_trade.PositionModify(ticket, newSl, tp) && g_trade.ResultRetcode() == TRADE_RETCODE_DONE)
      Notify(StringFormat("🛡 #%I64u %s: SL → %s", ticket, why, Fmt(newSl)), false);
   else
     {
      Log(LOG_ERRORS, StringFormat("❌ เลื่อน SL #%I64u ไม่สำเร็จ: %s", ticket, RetcodeTh(g_trade.ResultRetcode())));
      g_modifyBlockedUntil = TimeCurrent() + 10;
     }
  }

// Every tick: netting partial closes, break-even, SL to TP1.
void ManagePositions()
  {
   if(!g_netting && !InpBeAfterTp1 && !InpSlToTp1AfterTp2)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      string key = GvPos(ticket);
      if(!GlobalVariableCheck(key + "_T1"))
         continue;
      double t1 = GlobalVariableGet(key + "_T1");
      double t2 = GvGet(key + "_T2", 0.0);
      bool isBuy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      double vol = PositionGetDouble(POSITION_VOLUME);
      double price = isBuy ? tick.bid : tick.ask;
      bool passTp1 = isBuy ? price >= t1 : price <= t1;
      bool passTp2 = t2 > 0.0 && (isBuy ? price >= t2 : price <= t2);

      if(g_netting && TimeCurrent() >= g_modifyBlockedUntil)
        {
         double stage = GvGet(key + "_S", 0.0);
         if(stage < 1.0 && passTp1)
           {
            double v1 = GvGet(key + "_V1", 0.0);
            if(v1 <= 0.0 || v1 >= vol)
               GlobalVariableSet(key + "_S", 1.0);
            else
               if(g_trade.PositionClosePartial(ticket, v1) && g_trade.ResultRetcode() == TRADE_RETCODE_DONE)
                 {
                  GlobalVariableSet(key + "_S", 1.0);
                  vol -= v1;
                  g_resultsDirty = true;
                  Notify(StringFormat("✅ TP1 %s %s ปิดบางส่วน %.2f lot ที่ ~%s", isBuy ? "BUY" : "SELL", _Symbol, v1, Fmt(price)));
                 }
               else
                 {
                  Notify("❌ ปิดบางส่วนที่ TP1 ไม่สำเร็จ: " + RetcodeTh(g_trade.ResultRetcode()), false);
                  g_modifyBlockedUntil = TimeCurrent() + 10;
                 }
            stage = GvGet(key + "_S", 0.0);
           }
         if(stage >= 1.0 && stage < 2.0 && passTp2)
           {
            double v2 = GvGet(key + "_V2", 0.0);
            if(v2 <= 0.0 || v2 >= vol)
               GlobalVariableSet(key + "_S", 2.0);
            else
               if(g_trade.PositionClosePartial(ticket, v2) && g_trade.ResultRetcode() == TRADE_RETCODE_DONE)
                 {
                  GlobalVariableSet(key + "_S", 2.0);
                  g_resultsDirty = true;
                  Notify(StringFormat("✅ TP2 %s %s ปิดบางส่วน %.2f lot ที่ ~%s", isBuy ? "BUY" : "SELL", _Symbol, v2, Fmt(price)));
                 }
               else
                 {
                  Notify("❌ ปิดบางส่วนที่ TP2 ไม่สำเร็จ: " + RetcodeTh(g_trade.ResultRetcode()), false);
                  g_modifyBlockedUntil = TimeCurrent() + 10;
                 }
           }
        }

      if(InpSlToTp1AfterTp2 && passTp2)
         TryMoveSl(ticket, isBuy, sl, tp, t1, "ถึง TP2 เลื่อน SL ไป TP1");
      else
         if(InpBeAfterTp1 && passTp1)
            TryMoveSl(ticket, isBuy, sl, tp, open + (isBuy ? 1.0 : -1.0) * InpBeOffsetPts * _Point, "ถึง TP1 กันทุน");
     }
  }

// New candle of the trade timeframe: SL follows the Supertrend line (minus the spread).
void TrailSupertrend(const int dir, const double st)
  {
   if(!InpTrailSupertrend || dir == 0 || st == EMPTY_VALUE || st <= 0.0)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   double spread = MathMax(0.0, tick.ask - tick.bid);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      bool isBuy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      if((isBuy && dir > 0) || (!isBuy && dir < 0))
         continue;   // line on the other side: the trend flipped, the opposite-signal rule handles it
      double newSl = isBuy ? st - spread : st + spread;
      TryMoveSl(ticket, isBuy, PositionGetDouble(POSITION_SL), PositionGetDouble(POSITION_TP), newSl, "Trailing ตาม Supertrend");
     }
  }

// Remove stored levels of positions that are no longer open.
void SweepGlobals()
  {
   string prefix = GvPrefix() + "P";
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string name = GlobalVariableName(i);
      if(StringFind(name, prefix) != 0)
         continue;
      string rest = StringSubstr(name, StringLen(prefix));
      int sep = StringFind(rest, "_");
      if(sep <= 0)
         continue;
      ulong ticket = (ulong)StringToInteger(StringSubstr(rest, 0, sep));
      if(!PositionSelectByTicket(ticket))
         GlobalVariableDel(name);
     }
  }

//+------------------------------------------------------------------+
//| EA filters (optional)                                            |
//+------------------------------------------------------------------+
int HmToMinutes(const string text)
  {
   string s = text;
   StringTrimLeft(s);
   StringTrimRight(s);
   string hm[];
   if(StringSplit(s, ':', hm) != 2)
      return -1;
   int h = (int)StringToInteger(hm[0]);
   int m = (int)StringToInteger(hm[1]);
   if(h < 0 || h > 24 || m < 0 || m > 59)
      return -1;
   return h * 60 + m;
  }

bool ParseHours(int &from, int &to)
  {
   string parts[];
   if(StringSplit(InpTradeHours, '-', parts) != 2)
      return false;
   from = HmToMinutes(parts[0]);
   to = HmToMinutes(parts[1]);
   return from >= 0 && to >= 0;
  }

bool InTradeHours()
  {
   int from, to;
   if(!ParseHours(from, to))
      return true;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int now = dt.hour * 60 + dt.min;
   if(from == to)
      return true;
   if(from < to)
      return now >= from && now < to;
   return now >= from || now < to;   // over midnight, e.g. 22:00-06:00
  }

datetime DayStart(const datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;
   return StructToTime(dt);
  }

// Net result (profit + swap + commission) of this EA's deals since `from`.
double ClosedNetSince(const datetime from)
  {
   double net = 0.0;
   if(!HistorySelect(from, TimeCurrent() + 86400))
      return 0.0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0 || (ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != g_magic || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol)
         continue;
      net += HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) + HistoryDealGetDouble(deal, DEAL_COMMISSION);
     }
   return net;
  }

double FloatingNet()
  {
   double net = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      net += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return net;
  }

string DailyLossReason()
  {
   if(!InpUseDailyLossLimit || InpDailyLossValue <= 0.0)
      return "";
   double today = ClosedNetSince(DayStart(TimeCurrent())) + FloatingNet();
   double limit = InpDailyLossType == LOSS_PERCENT ? AccountInfoDouble(ACCOUNT_BALANCE) * InpDailyLossValue / 100.0 : InpDailyLossValue;
   if(-today >= limit)
      return StringFormat("ขาดทุนวันนี้ %.2f ถึงขีดจำกัด %.2f %s", -today, limit, AccountInfoString(ACCOUNT_CURRENCY));
   return "";
  }

string NewsReason()
  {
   if(!InpUseNewsFilter || MQLInfoInteger(MQL_TESTER))
      return "";
   string cur[2];
   cur[0] = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
   cur[1] = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
   datetime now = TimeTradeServer();
   datetime from = (datetime)((long)now - InpNewsMinutesAfter * 60);
   datetime to = (datetime)((long)now + InpNewsMinutesBefore * 60);
   for(int c = 0; c < 2; c++)
     {
      if(cur[c] == "" || (c == 1 && cur[1] == cur[0]))
         continue;
      MqlCalendarValue values[];
      if(CalendarValueHistory(values, from, to, NULL, cur[c]) <= 0)
         continue;
      for(int j = 0; j < ArraySize(values); j++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[j].event_id, ev))
            continue;
         if(ev.importance == CALENDAR_IMPORTANCE_HIGH || (InpNewsIncludeMedium && ev.importance == CALENDAR_IMPORTANCE_MODERATE))
            return "ข่าว " + cur[c] + " \"" + ev.name + "\" เวลา " + TimeToString(values[j].time, TIME_MINUTES);
        }
     }
   return "";
  }

// Reasons that block a NEW entry (empty = allowed).
string EaFilterReasons(const double sigEntry, const double sigSl)
  {
   string r = "";
   if(InpUseSpreadFilter)
     {
      double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double risk = MathAbs(sigEntry - sigSl);
      double pct = risk > 0.0 ? 100.0 * spread / risk : 100.0;
      if(pct > InpMaxSpreadPctOfSl)
         r += StringFormat("สเปรด %s = %.1f%% ของระยะ SL (เกิน %.1f%%); ", Fmt(spread), pct, InpMaxSpreadPctOfSl);
     }
   if(InpUseTradeHours && !InTradeHours())
      r += "นอกช่วงเวลาเทรด " + InpTradeHours + "; ";
   string loss = DailyLossReason();
   if(loss != "")
      r += loss + "; ";
   if(InpUseMaxTradesDay && GvGet(GvPrefix() + "N" + IntegerToString(DayNumber()), 0.0) >= InpMaxTradesPerDay)
      r += StringFormat("เทรดครบ %d ครั้งของวันนี้แล้ว; ", InpMaxTradesPerDay);
   if(InpUseCooldown)
     {
      double lastSl = GvGet(GvPrefix() + "LASTSL", 0.0);
      if(lastSl > 0.0 && (double)TimeCurrent() - lastSl < (double)InpCooldownBars * PeriodSeconds(g_tf))
         r += StringFormat("พักหลังโดน SL (%d แท่ง); ", InpCooldownBars);
     }
   string news = NewsReason();
   if(news != "")
      r += news + "; ";
   return r;
  }

//+------------------------------------------------------------------+
//| Running the engines                                              |
//+------------------------------------------------------------------+
int MinBars()
  {
   return MathMax(InpAtrPeriod, InpAdxLength + InpAdxSmoothing) + 2 * InpPivotLength + 5;
  }

// Copy the latest candles (index 0 = oldest, last = the open candle). Returns the count.
int LoadCandles(const ENUM_TIMEFRAMES tf, datetime &t[], double &h[], double &l[], double &c[])
  {
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 0, MathMax(InpMaxBars, 300), r);
   if(got <= 0)
      return 0;
   ArrayResize(t, got);
   ArrayResize(h, got);
   ArrayResize(l, got);
   ArrayResize(c, got);
   for(int i = 0; i < got; i++)
     {
      t[i] = r[i].time;
      h[i] = r[i].high;
      l[i] = r[i].low;
      c[i] = r[i].close;
     }
   return got;
  }

// Full run of an engine over the candles. `last` gets the events of the last closed candle.
bool RunEngine(CEngine &e, const ENUM_TIMEFRAMES tf, const datetime &t[], const double &h[], const double &l[], const double &c[],
               const int n, const bool draw, BarEvents &last)
  {
   e.Init(tf);
   if(e.htfOn && !e.LoadHtf(t[0]))
      return false;
   e.Reset(n, 0);
   for(int i = 0; i < n; i++)
      e.Step(i, h, l, c);
   BarEvents ev;
   ClearEvents(last);
   for(int i = 1; i <= n - 2; i++)
     {
      e.Closed(i, t, h, l, c, ev);
      if(draw && i >= n - InpObjectBars)
         DrawBarEvents(i, t, h, l, c, ev);
      if(i == n - 2)
         last = ev;
     }
   return true;
  }

// Supertrend line drawn as short segments (an EA cannot draw indicator plots).
void DrawStLine()
  {
   ObjectsDeleteAll(0, g_prefix + "st_");
   if(!InpShowIndicator || !InpShowTrendLine || g_vn < 2)
      return;
   int from = MathMax(g_eng.first + 1, g_vn - 1 - MathMax(10, InpLineBars));
   for(int i = from; i < g_vn; i++)
     {
      int d0 = (int)g_eng.dir[i], d1 = (int)g_eng.dir[i - 1];
      if(d0 == 0 || d0 != d1 || g_eng.st[i] == EMPTY_VALUE || g_eng.st[i - 1] == EMPTY_VALUE)
         continue;
      ObjLine(g_prefix + "st_" + IntegerToString(i), g_vt[i - 1], g_eng.st[i - 1], g_vt[i], g_eng.st[i],
              d0 < 0 ? InpUpColor : InpDownColor, STYLE_SOLID, 2, false);
     }
  }

// New candle on the chart timeframe: recalculate the labels, lines and statistics.
bool RecomputeView()
  {
   int n = LoadCandles((ENUM_TIMEFRAMES)_Period, g_vt, g_vh, g_vl, g_vc);
   if(n < MinBars())
     {
      LogOnce(LOG_NORMAL, "viewbars" + IntegerToString(n), StringFormat("แท่งบนกราฟยังน้อยเกินไป (%d < %d) รอข้อมูล", n, MinBars()));
      return false;
     }
   ulong t0 = GetMicrosecondCount();
   ObjectsDeleteAll(0, g_prefix + "ev_");
   BarEvents last;
   if(!RunEngine(g_eng, (ENUM_TIMEFRAMES)_Period, g_vt, g_vh, g_vl, g_vc, n, InpShowIndicator, last))
      return false;
   g_vn = n;
   if(InpShowIndicator)
     {
      DrawStLine();
      DrawTradeObjects(n, g_vt);
      DrawPatternObjects(n, g_vt);
     }
   int lastBar = n - 1;
   g_dashAdx = g_eng.adx[lastBar];
   g_dashDir = (int)g_eng.dir[lastBar];
   g_dashPlusDi = g_eng.PlusDi(lastBar);
   g_dashMinusDi = g_eng.MinusDi(lastBar);
   g_dashNow = g_vt[lastBar];
   bool first = !g_haveData;
   g_haveData = true;
   if(!InpHideAllDashboards && InpTfStatsMode != DASH_HIDDEN && (first || (long)TimeCurrent() - (long)g_tfComputed >= 60))
      ComputeTfTable(first);
   Log(first ? LOG_NORMAL : LOG_DETAIL, StringFormat("คำนวณกราฟ %s: %d แท่ง (%s ถึง %s) สัญญาณ %d ครั้ง ใช้เวลา %.0f ms",
                                                     TfName(PERIOD_CURRENT), n, TimeToString(g_vt[0]), TimeToString(g_vt[lastBar]),
                                                     g_eng.recCount, (GetMicrosecondCount() - t0) / 1000.0));
   return true;
  }

//+------------------------------------------------------------------+
//| Signal on the candle that just closed (trade timeframe)          |
//+------------------------------------------------------------------+
// Returns false while the candles of the new bar are not available yet (retry next tick).
bool OnNewSignalBar(const datetime barOpen)
  {
   datetime t[];
   double h[], l[], c[];
   int n = LoadCandles(g_tf, t, h, l, c);
   if(n < MinBars() || t[n - 1] != barOpen)
     {
      if(g_waitSince == 0)
         g_waitSince = TimeCurrent();
      else
         if((long)TimeCurrent() - (long)g_waitSince > 30)
            LogOnce(LOG_NORMAL, "wait" + IntegerToString((long)barOpen),
                    StringFormat("⚠ ข้อมูลแท่งใหม่ของ %s ยังไม่มาเกิน 30 วินาที (ได้ %d แท่ง error %d)", TfName(g_tf), n, GetLastError()));
      return false;
     }
   g_waitSince = 0;
   BarEvents ev;
   if(!RunEngine(g_teng, g_tf, t, h, l, c, n, false, ev))
      return false;
   int s = n - 2;   // the candle that just closed
   int dir0 = (int)g_teng.dir[s], dir1 = (int)g_teng.dir[s - 1];
   double st0 = g_teng.st[s];
   int signal = ev.sell ? -1 : ev.buy ? 1 : 0;
   double entry = g_teng.entry, sl = g_teng.sl;
   double tps[3];
   tps[0] = g_teng.tp1;
   tps[1] = g_teng.tp2;
   tps[2] = g_teng.tp3;
   Log(LOG_DETAIL, StringFormat("แท่ง %s ปิด: ป้าย %s ทิศ %d→%d ST %s Entry %s SL %s TP %s/%s/%s สเปรด %s",
                                TimeToString(t[s]), signal > 0 ? "BUY" : signal < 0 ? "SELL" : "-", dir1, dir0,
                                st0 == EMPTY_VALUE ? "-" : Fmt(st0), entry == EMPTY_VALUE ? "-" : Fmt(entry),
                                sl == EMPTY_VALUE ? "-" : Fmt(sl), tps[0] == EMPTY_VALUE ? "-" : Fmt(tps[0]),
                                tps[1] == EMPTY_VALUE ? "-" : Fmt(tps[1]), tps[2] == EMPTY_VALUE ? "-" : Fmt(tps[2]),
                                Fmt(SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID))));

   g_lastDir = dir0;
   if(InpEnableTrading)
      TrailSupertrend(dir0, st0);

   int flip = (dir0 < 0 && dir1 > 0) ? 1 : (dir0 > 0 && dir1 < 0) ? -1 : 0;
   if(signal == 0 && flip == 0)
      return true;

   // Never act twice on the same candle (also after a terminal restart).
   string lastKey = GvPrefix() + "LAST";
   if(GlobalVariableCheck(lastKey) && (datetime)GlobalVariableGet(lastKey) >= t[s])
     {
      Log(LOG_DETAIL, "แท่งนี้ทำไปแล้ว (เปิด EA ใหม่) ข้าม");
      return true;
     }
   GlobalVariableSet(lastKey, (double)t[s]);

   string sideTxt = signal > 0 ? "BUY" : "SELL";
   if(!InpEnableTrading)
     {
      if(signal != 0 && entry != EMPTY_VALUE)
         Notify(StringFormat("%s %s %s %s (ไม่ได้เปิดเทรด)\nEntry %s\nSL %s\nTP1 %s\nTP2 %s\nTP3 %s", signal > 0 ? "🟢" : "🔴", sideTxt,
                             _Symbol, TfName(g_tf), Fmt(entry), Fmt(sl), Fmt(tps[0]), Fmt(tps[1]), Fmt(tps[2])));
      return true;
     }

   if(InpOppositeMode == OPPOSITE_ON_FLIP && flip != 0 && CountPositions(-flip) > 0)
      CloseSide(-flip, "Supertrend กลับทิศ");
   if(signal == 0)
     {
      Notify(StringFormat("ℹ Supertrend %s กลับเป็น%s แต่ไม่มีป้าย (ตัวกรองสัญญาณ)", _Symbol, DirText(dir0)), false);
      return true;
     }
   if(InpOppositeMode == OPPOSITE_ON_SIGNAL && CountPositions(-signal) > 0)
      CloseSide(-signal, "ป้ายฝั่งตรงข้าม");

   long elapsed = (long)(TimeCurrent() - barOpen);
   if(elapsed > (long)PeriodSeconds(g_tf) * InpMaxDelayPct / 100)
     {
      Notify(StringFormat("⏭ ป้าย %s %s %s ผ่านมานานแล้ว (EA เพิ่งเริ่ม) ไม่เข้า", sideTxt, _Symbol, TfName(g_tf)), false);
      return true;
     }
   if(entry == EMPTY_VALUE || sl == EMPTY_VALUE || tps[0] == EMPTY_VALUE)
      return true;
   string blocked = EaFilterReasons(entry, sl);
   if(blocked != "")
     {
      Notify(StringFormat("⏸ ป้าย %s %s %s ไม่เข้า: %s", sideTxt, _Symbol, TfName(g_tf), blocked));
      return true;
     }
   if(CountPositions(signal) > 0)
     {
      Notify(StringFormat("ℹ ป้าย %s %s แต่ยังมีออเดอร์ฝั่งเดียวกันเปิดอยู่ ไม่เปิดซ้อน", sideTxt, _Symbol), false);
      return true;
     }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      Notify(StringFormat("⚠ ป้าย %s %s แต่ยังไม่ได้เปิด Algo Trading จึงไม่ได้เข้า", sideTxt, _Symbol));
      return true;
     }
   OpenGroup(signal, entry, sl, tps);
   return true;
  }

//+------------------------------------------------------------------+
//| Panel, real results and sent levels                              |
//+------------------------------------------------------------------+
string LotText()
  {
   if(InpLotMode == LOT_RISK_PERCENT)
      return StringFormat("ตามเงินทุน เสี่ยง %.2f%%", InpRiskPercent);
   return StringFormat("คงที่ %.2f lot", InpFixedLots);
  }

// Lots of open EA positions per side.
double OpenLots(const int side)
  {
   double lots = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      long type = PositionGetInteger(POSITION_TYPE);
      if((side > 0 && type == POSITION_TYPE_BUY) || (side < 0 && type == POSITION_TYPE_SELL))
         lots += PositionGetDouble(POSITION_VOLUME);
     }
   return lots;
  }

void DrawPanel()
  {
   if(!InpShowPanel || InpPanelMode == DASH_HIDDEN)
     {
      ObjectsDeleteAll(0, g_prefix + "Dpanel_");
      return;
     }
   bool full = InpPanelMode == DASH_FULL;
   color fg = ChartFg();
   color head = C'91,156,246';
   color up = C'8,153,129', down = C'242,54,69';
   string last = g_lastEvent;
   if(StringLen(last) > 70)
      last = StringSubstr(last, 0, 67) + "...";
   TBegin(2);
   TCell("ST TP/SL EA v" + EA_VERSION, head);
   TCell(_Symbol, head);
   TCell("EA เทรดที่ TF", fg, "EA เข้าออเดอร์ตามแท่งของ TF นี้ ไม่ว่ากราฟจะเปิด TF ไหน");
   TCell(TfName(g_tf), head);
   if(full)
     {
      TCell("กราฟแสดง TF", fg, "ป้ายและสถิติบนกราฟเป็นของ TF ที่กราฟเปิดอยู่ สลับดูได้ EA ยังเทรด TF เดิม");
      TCell(TfName(PERIOD_CURRENT) + ((ENUM_TIMEFRAMES)_Period == g_tf ? " (ป้ายตรงกับที่ EA เข้า)" : " (ดูอย่างเดียว)"), fg);
     }
   TCell("เปิดเทรด", fg, "ปิด = EA แสดงสัญญาณและแจ้งเตือนอย่างเดียว ไม่ส่งคำสั่ง");
   TCell(InpEnableTrading ? "ใช่" : "ไม่ (ดูอย่างเดียว)", InpEnableTrading ? up : down);
   TCell("เทรนด์", fg);
   TCell(DirText(g_lastDir), g_lastDir < 0 ? up : g_lastDir > 0 ? down : fg);
   //--- Last signal on this chart's timeframe, with its levels
   if(g_eng.recCount > 0 && g_eng.entry != EMPTY_VALUE)
     {
      int side = g_eng.recs[g_eng.recCount - 1].side;
      string state = g_eng.tDir != 0 ? "ยังวิ่งอยู่" : "จบแล้ว";
      TCell("ป้ายล่าสุด " + TfName(PERIOD_CURRENT), fg, "ป้ายล่าสุดบนกราฟนี้ ราคาตามเส้นบนกราฟ (ก่อนปรับสเปรด)");
      TCell(StringFormat("%s %s · Entry %s (%s)", side > 0 ? "BUY" : "SELL",
                         TimeToString(g_eng.recs[g_eng.recCount - 1].time, TIME_DATE | TIME_MINUTES), Fmt(g_eng.entry), state),
            side > 0 ? up : down);
      TCell("SL / TP1 / TP2 / TP3", fg);
      TCell(StringFormat("%s / %s / %s / %s", Fmt(g_eng.sl), Fmt(g_eng.tp1), Fmt(g_eng.tp2), Fmt(g_eng.tp3)), fg);
     }
   TCell("ออเดอร์ของ EA", fg, "ไม่นับออเดอร์ที่เปิดเองด้วยมือ (แยกด้วย Magic number)");
   TCell(StringFormat("BUY %d (%.2f) · SELL %d (%.2f)", CountPositions(1), OpenLots(1), CountPositions(-1), OpenLots(-1)), fg);
   if(full)
     {
      TCell("ล็อต", fg);
      TCell(LotText(), fg);
      TCell("บัญชี", fg, "Hedging: แยกออเดอร์ตาม TP · Netting: ออเดอร์เดียว EA ปิดบางส่วนที่ TP1/TP2");
      TCell(g_netting ? "Netting" : "Hedging", fg);
      TCell("Magic", fg);
      TCell(IntegerToString((long)g_magic), fg);
     }
   TCell("ตัวกรอง EA", fg, "ตัวกรองที่กำลังหยุดการเข้าออเดอร์ใหม่ (ถ้าเปิดใช้)");
   TCell(g_filterState, g_filterState == "ปกติ" ? up : down);
   TCell("ล่าสุด", fg);
   TCell(last, fg, g_lastEvent);
   TEnd("panel", CORNER_LEFT_UPPER);
  }

double g_resNet[4];
int    g_resWins[4], g_resLosses[4];

// Real results of this EA from the account history (today / week / month / all).
void ComputeResults()
  {
   datetime now = TimeCurrent();
   datetime dayStart = DayStart(now);
   MqlDateTime dt;
   TimeToStruct(dayStart, dt);
   datetime weekStart = (datetime)((long)dayStart - ((dt.day_of_week + 6) % 7) * 86400);
   dt.day = 1;
   datetime monthStart = StructToTime(dt);
   datetime starts[4];
   starts[0] = dayStart;
   starts[1] = weekStart;
   starts[2] = monthStart;
   starts[3] = 0;
   ArrayInitialize(g_resNet, 0.0);
   ArrayInitialize(g_resWins, 0);
   ArrayInitialize(g_resLosses, 0);
   if(HistorySelect(0, now + 86400))
     {
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
        {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0 || (ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != g_magic || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol)
            continue;
         datetime t = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         double v = HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) + HistoryDealGetDouble(deal, DEAL_COMMISSION);
         long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
         bool isClose = entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT;
         for(int p = 0; p < 4; p++)
           {
            if(t < starts[p])
               continue;
            g_resNet[p] += v;
            if(isClose)
              {
               if(HistoryDealGetDouble(deal, DEAL_PROFIT) > 0.0)
                  g_resWins[p]++;
               else
                  g_resLosses[p]++;
              }
           }
        }
     }
  }

void DrawResults()
  {
   if(InpResultsMode == DASH_HIDDEN)
     {
      ObjectsDeleteAll(0, g_prefix + "Dres_");
      return;
     }
   string names[4] = {"วันนี้", "สัปดาห์นี้", "เดือนนี้", "ทั้งหมด"};
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   color fg = ChartFg();
   color head = C'91,156,246';
   color up = C'8,153,129', down = C'242,54,69';
   string tip = "นับจากประวัติบัญชีจริงของ EA นี้ (Magic เดียวกัน) · กำไรสุทธิหักสเปรด/ค่าคอม/swap แล้ว · ปิดบางส่วนนับเป็นครั้งละ 1";
   if(InpResultsMode == DASH_COMPACT)
     {
      TBegin(2);
      TCell("ผลงาน EA วันนี้", head, tip);
      TCell(StringFormat("%+.2f %s", g_resNet[0], cur), g_resNet[0] >= 0.0 ? up : down);
      TCell("เดือนนี้", fg, tip);
      TCell(StringFormat("%+.2f %s", g_resNet[2], cur), g_resNet[2] >= 0.0 ? up : down);
     }
   else
     {
      TBegin(5);
      TCell("ผลงานจริง EA", head, tip);
      TCell("ปิด", head, "จำนวนครั้งที่ปิดออเดอร์");
      TCell("ชนะ/แพ้", head);
      TCell("อัตราชนะ", head);
      TCell("กำไรสุทธิ " + cur, head);
      for(int p = 0; p < 4; p++)
        {
         int closes = g_resWins[p] + g_resLosses[p];
         TCell(names[p], fg);
         TCell(IntegerToString(closes), fg);
         TCell(IntegerToString(g_resWins[p]) + "/" + IntegerToString(g_resLosses[p]), fg);
         TCell(closes > 0 ? DoubleToString(100.0 * g_resWins[p] / closes, 1) + " %" : "-", fg);
         TCell(StringFormat("%+.2f", g_resNet[p]), g_resNet[p] >= 0.0 ? up : down);
        }
     }
   TEnd("res", InpResultsCorner);
  }

// Small grey text with the SL / TP prices actually sent to the broker.
void DrawSentLevels()
  {
   string pfx = g_prefix + "lv_";
   ObjectsDeleteAll(0, pfx);
   if(!InpShowSentLevels)
      return;
   datetime t0 = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(t0 == 0)
      return;
   datetime tx = (datetime)((long)t0 + (long)PeriodSeconds() * (InpPriceLabelOffset + 9));
   color clr = Blend(ChartFg(), ChartBg(), 0.45);
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurPosition())
         continue;
      string key = GvPos(ticket);
      double sp = GvGet(key + "_SP", 0.0);
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      string comment = PositionGetString(POSITION_COMMENT);
      string tpName = "TP";
      int at = StringFind(comment, "TP");
      if(at >= 0)
         tpName = StringSubstr(comment, at, 3);
      string spText = sp > 0.0 ? " (สเปรด " + Fmt(sp) + ")" : "";
      string items[3];
      double prices[3];
      items[0] = "ส่งจริง SL " + Fmt(sl) + spText;
      prices[0] = sl;
      items[1] = "ส่งจริง " + (g_netting ? "TP" : tpName) + " " + Fmt(tp) + spText;
      prices[1] = tp;
      items[2] = "เข้าจริง " + Fmt(PositionGetDouble(POSITION_PRICE_OPEN));
      prices[2] = PositionGetDouble(POSITION_PRICE_OPEN);
      for(int k = 0; k < 3; k++)
        {
         if(prices[k] <= 0.0)
            continue;
         string name = pfx + DoubleToString(prices[k], _Digits) + "_" + IntegerToString(k);
         if(ObjectFind(0, name) >= 0)
            continue;
         ObjectCreate(0, name, OBJ_TEXT, 0, tx, prices[k]);
         ObjectSetString(0, name, OBJPROP_TEXT, items[k]);
         ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 7);
         ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
         ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
         n++;
        }
      if(g_netting)
        {
         double levels[2];
         levels[0] = GvGet(key + "_T1", 0.0);
         levels[1] = GvGet(key + "_T2", 0.0);
         for(int k = 0; k < 2; k++)
           {
            if(levels[k] <= 0.0 || GvGet(key + "_V" + IntegerToString(k + 1), 0.0) <= 0.0)
               continue;
            string name = pfx + "n" + IntegerToString(k);
            ObjectCreate(0, name, OBJ_TEXT, 0, tx, levels[k]);
            ObjectSetString(0, name, OBJPROP_TEXT, "EA ปิดบางส่วน TP" + IntegerToString(k + 1) + " " + Fmt(levels[k]) + spText);
            ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
            ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 7);
            ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
            ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT);
            ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
           }
        }
     }
  }

void RefreshScreen()
  {
   string reasons = "";
   if(!InpEnableTrading)
      reasons += "ปิดเทรดไว้; ";
   if(InpUseTradeHours && !InTradeHours())
      reasons += "นอกช่วงเวลา; ";
   if(DailyLossReason() != "")
      reasons += "ขาดทุนวันนี้ถึงขีด; ";
   if(InpUseMaxTradesDay && GvGet(GvPrefix() + "N" + IntegerToString(DayNumber()), 0.0) >= InpMaxTradesPerDay)
      reasons += "เทรดครบวันนี้; ";
   if(NewsReason() != "")
      reasons += "ช่วงข่าว; ";
   g_filterState = reasons == "" ? "ปกติ" : "หยุดเข้า: " + reasons;
   ArrayInitialize(g_stack, 0);
   ArrayInitialize(g_cornerW, 0);
   g_geoNow = "";
   DrawPanel();
   if(InpResultsMode != DASH_HIDDEN && (g_resultsDirty || (long)TimeCurrent() - (long)g_resultsTime >= 60))
     {
      ComputeResults();
      g_resultsDirty = false;
      g_resultsTime = TimeCurrent();
     }
   DrawResults();
   DrawDashboards();
   CheckLayout();
   DrawSentLevels();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| System report at start (copy it when asking for help)            |
//+------------------------------------------------------------------+
string FillingText()
  {
   long f = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   string s = "";
   if((f & SYMBOL_FILLING_FOK) != 0)
      s += "FOK ";
   if((f & SYMBOL_FILLING_IOC) != 0)
      s += "IOC ";
   return s == "" ? "RETURN" : s;
  }

void LogSystemReport()
  {
   Log(LOG_NORMAL, "===== รายงานตรวจระบบ v" + EA_VERSION + " =====");
   Log(LOG_NORMAL, StringFormat("บัญชี %s · %s · เลเวอเรจ 1:%d · บาลานซ์ %.2f %s · เซิร์ฟเวอร์ %s · MT5 build %d",
                                g_netting ? "Netting" : "Hedging", AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO ? "Demo" : "จริง/อื่น",
                                (int)AccountInfoInteger(ACCOUNT_LEVERAGE), AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoString(ACCOUNT_CURRENCY),
                                AccountInfoString(ACCOUNT_SERVER), (int)TerminalInfoInteger(TERMINAL_BUILD)));
   Log(LOG_NORMAL, StringFormat("คู่ %s · ทศนิยม %d · point %s · tick %s มูลค่า tick %.5f · contract %.2f · ล็อต %.2f–%.2f ขั้น %.2f",
                                _Symbol, _Digits, DoubleToString(_Point, _Digits), DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), _Digits),
                                SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE),
                                SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP)));
   Log(LOG_NORMAL, StringFormat("ระยะ SL ขั้นต่ำ %d points · freeze %d points · filling %s · สเปรดตอนนี้ %d points · โหมดเทรดของคู่ %d",
                                (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL),
                                FillingText(), (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD), (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)));
   Log(LOG_NORMAL, StringFormat("EA เทรด %s · กราฟ %s · Magic %I64u · เปิดเทรด %s · Algo Trading: เทอร์มินัล %s / EA %s",
                                TfName(g_tf), TfName(PERIOD_CURRENT), g_magic, InpEnableTrading ? "ใช่" : "ไม่ (ดูอย่างเดียว)",
                                TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "เปิด" : "ปิด", MQLInfoInteger(MQL_TRADE_ALLOWED) ? "เปิด" : "ปิด"));
   Log(LOG_NORMAL, StringFormat("สัญญาณ: Factor %.2f ATR %d SL×%.2f TP %.1f/%.1f/%.1fR · ADX กรอง %s · TF ใหญ่ %s · EMA200 %s · เบรก %s · เข้าซ้ำ %s/%s/%s",
                                InpFactor, InpAtrPeriod, InpSlAtrMult, InpTp1R, InpTp2R, InpTp3R,
                                InpUseAdxFilter ? DoubleToString(InpAdxSignalMin, 1) : "ปิด",
                                InpHtfFilterTf != PERIOD_CURRENT ? TfName(InpHtfFilterTf) : "ปิด", InpUseEma200Filter ? "เปิด" : "ปิด",
                                InpBreakoutSignals ? "เปิด" : "ปิด", InpReentrySt ? "เปิด" : "ปิด", InpReentryEma ? "เปิด" : "ปิด", InpReentryEmaFast ? "เปิด" : "ปิด"));
   Log(LOG_NORMAL, StringFormat("ล็อต: %s · แบ่ง TP %.0f/%.0f/%.0f%% · ป้ายตรงข้าม: %s · กันทุน %s · SL→TP1 %s · Trailing %s%s",
                                LotText(), InpPart1Pct, InpPart2Pct, InpPart3Pct, EnumToString(InpOppositeMode),
                                InpBeAfterTp1 ? "เปิด" : "ปิด", InpSlToTp1AfterTp2 ? "เปิด" : "ปิด", InpTrailSupertrend ? "เปิด" : "ปิด",
                                InpTrailSupertrend && InpTrailNoTp3 ? " (ไม่ตั้ง TP3)" : ""));
   Log(LOG_NORMAL, StringFormat("ตัวกรอง EA: สเปรด %s · ช่วงเวลา %s · ขาดทุน/วัน %s · เทรด/วัน %s · พักหลัง SL %s · ข่าว %s",
                                InpUseSpreadFilter ? DoubleToString(InpMaxSpreadPctOfSl, 1) + "%" : "ปิด",
                                InpUseTradeHours ? InpTradeHours : "ปิด",
                                InpUseDailyLossLimit ? DoubleToString(InpDailyLossValue, 2) + (InpDailyLossType == LOSS_PERCENT ? "%" : " " + AccountInfoString(ACCOUNT_CURRENCY)) : "ปิด",
                                InpUseMaxTradesDay ? IntegerToString(InpMaxTradesPerDay) : "ปิด",
                                InpUseCooldown ? IntegerToString(InpCooldownBars) + " แท่ง" : "ปิด",
                                InpUseNewsFilter ? (MQLInfoInteger(MQL_TESTER) ? "เปิด (ใช้ไม่ได้ใน backtest)" : "เปิด") : "ปิด"));
   int positions = CountPositions(1) + CountPositions(-1);
   if(positions > 0)
      Log(LOG_NORMAL, StringFormat("พบออเดอร์ของ EA นี้ค้างอยู่ %d ออเดอร์ จะดูแลต่อ", positions));
   Log(LOG_NORMAL, "===== จบรายงาน =====");
  }

//+------------------------------------------------------------------+
//| Expert events                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpFactor <= 0.0 || InpAtrPeriod < 1 || InpSlAtrMult <= 0.0 || InpTp1R <= 0.0 || InpTp2R <= 0.0 || InpTp3R <= 0.0
      || InpAdxLength < 1 || InpAdxSmoothing < 1 || InpPivotLength < 1 || InpKeyLevelsCount < 1
      || InpRiskPercent <= 0.0 || InpFixedLots <= 0.0)
     {
      Print("[ST67][EA] ค่าที่ตั้งไม่ถูกต้อง (ต้องมากกว่า 0)");
      return INIT_PARAMETERS_INCORRECT;
     }
   int hFrom, hTo;
   if(InpUseTradeHours && !ParseHours(hFrom, hTo))
     {
      Print("[ST67][EA] รูปแบบช่วงเวลาไม่ถูกต้อง ต้องเป็น HH:MM-HH:MM เช่น 08:00-22:00");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_tf = InpTradeTf == PERIOD_CURRENT ? (ENUM_TIMEFRAMES)_Period : InpTradeTf;
   g_magic = InpMagic > 0 ? InpMagic : AutoMagic();
   g_prefix = "STEA" + IntegerToString((long)g_magic) + "_";
   //--- Free space right of the last candle for the Entry/SL/TP price labels.
   if(InpShowIndicator && (InpShowPriceLabels || InpShowLevels))
     {
      g_prevChartShift = ChartGetInteger(0, CHART_SHIFT);
      ChartSetInteger(0, CHART_SHIFT, true);
     }
   g_trade.SetExpertMagicNumber(g_magic);
   g_trade.SetDeviationInPoints((ulong)MathMax(0, InpSlippagePts));
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_netting = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   if(InpHtfFilterTf != PERIOD_CURRENT && PeriodSeconds(InpHtfFilterTf) <= PeriodSeconds(g_tf))
      Log(LOG_NORMAL, "ไม่ใช้ตัวกรอง TF ใหญ่บน TF ที่เทรด เพราะ " + TfName(InpHtfFilterTf) + " ไม่ใหญ่กว่า " + TfName(g_tf));
   for(int k = 0; k < 5; k++)
     {
      g_tfLast[k] = 0;
      g_tfOk[k] = false;
      g_tfSignals[k] = 0;
      g_tfWins[k] = 0;
      g_tfLosses[k] = 0;
      g_tfSumR[k] = 0.0;
     }
   g_lastBarTime = 0;
   g_viewBar = 0;
   g_haveData = false;
   ObjectsDeleteAll(0, g_prefix);
   LogSystemReport();
   Notify(StringFormat("▶ EA v%s เริ่มทำงาน %s เทรดที่ %s · กราฟแสดง %s · Magic %I64u · %s%s", EA_VERSION, _Symbol, TfName(g_tf),
                       TfName(PERIOD_CURRENT), g_magic, g_netting ? "Netting" : "Hedging", InpEnableTrading ? "" : " · ไม่ได้เปิดเทรด"), false);
   if(RecomputeView())
      g_viewBar = iTime(_Symbol, PERIOD_CURRENT, 0);
   EventSetTimer(5);
   RefreshScreen();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(g_prevChartShift == 0 && reason == REASON_REMOVE)
      ChartSetInteger(0, CHART_SHIFT, false);
   ObjectsDeleteAll(0, g_prefix);
   Comment("");
   ChartRedraw();
  }

void OnTick()
  {
   if(InpEnableTrading)
      ManagePositions();
   bool refresh = false;
   datetime viewBar = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(viewBar != 0 && viewBar != g_viewBar && RecomputeView())
     {
      g_viewBar = viewBar;
      refresh = true;
     }
   datetime barOpen = iTime(_Symbol, g_tf, 0);
   if(barOpen != 0 && barOpen != g_lastBarTime && OnNewSignalBar(barOpen))
     {
      g_lastBarTime = barOpen;
      SweepGlobals();
      refresh = true;
     }
   if(refresh)
      RefreshScreen();
  }

void OnTimer()
  {
   if(g_haveData && !InpHideAllDashboards && InpTfStatsMode != DASH_HIDDEN && (long)TimeCurrent() - (long)g_tfComputed >= 60)
      ComputeTfTable(false);
   RefreshScreen();
  }

// Report SL / TP / stop-out closes done by the broker.
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != g_magic || HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;
   g_resultsDirty = true;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   long reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   string what;
   if(reason == DEAL_REASON_TP)
      what = "✅ ถึง TP";
   else
      if(reason == DEAL_REASON_SL)
        {
         what = "🛑 โดน SL";
         GlobalVariableSet(GvPrefix() + "LASTSL", (double)TimeCurrent());
        }
      else
         if(reason == DEAL_REASON_SO)
            what = "⚠ Stop out (มาร์จิ้นไม่พอ)";
         else
            return;   // closes made by this EA are reported where they happen
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                   + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   Notify(StringFormat("%s %s %.2f lot ที่ %s กำไร/ขาดทุน %+.2f %s", what, _Symbol,
                       HistoryDealGetDouble(trans.deal, DEAL_VOLUME), Fmt(HistoryDealGetDouble(trans.deal, DEAL_PRICE)),
                       profit, AccountInfoString(ACCOUNT_CURRENCY)));
  }
//+------------------------------------------------------------------+

