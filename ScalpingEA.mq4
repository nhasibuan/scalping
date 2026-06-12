//+------------------------------------------------------------------+
//|  ScalpingEA.mq4                                                  |
//|  Strategy : ADX + ATR + Stochastic %K | Martingale | Scalping   |
//|  Features : Breakeven, Trailing Stop, TP $1 money-based          |
//|  Author   : Delima                                               |
//+------------------------------------------------------------------+
#property strict

//=== INPUT PARAMETERS ==============================================
// --- General ---
extern int    MagicNumber       = 12345;
extern int    Slippage          = 3;

// --- Timeframe ---
extern ENUM_TIMEFRAMES TF       = PERIOD_M5; // M1 or M5

// --- ADX Settings ---
extern int    ADX_Period        = 14;
extern double ADX_MinStrength   = 20.0;    // minimum ADX to consider trend valid

// --- ATR Settings ---
extern int    ATR_Period        = 14;
extern double ATR_Multiplier    = 1.0;     // SL = ATR * multiplier

// --- Stochastic %K Settings ---
extern int    Stoch_K           = 5;
extern int    Stoch_D           = 3;
extern int    Stoch_Slowing     = 3;
extern double Stoch_Overbought  = 80.0;
extern double Stoch_Oversold    = 20.0;

// --- Money Management ---
extern double BaseLot           = 0.01;
extern double MaxLot            = 1.00;
extern double TP_Dollar         = 1.00;    // Take profit in USD
extern double SL_ATR_Mult       = 1.5;     // SL = ATR * this multiplier

// --- Martingale ---
extern bool   UseMartingale     = true;
extern double MartingaleMultip  = 2.0;     // Lot multiplier after loss
extern int    MaxMartingaleLevel= 4;       // Max consecutive multiplications

// --- Breakeven ---
extern bool   UseBreakeven      = true;
extern double BE_ProfitPips     = 5.0;     // Move SL to BE after X pips profit

// --- Trailing Stop ---
extern bool   UseTrailing       = true;
extern double TrailingPips      = 8.0;     // Trailing distance in pips
extern double TrailingStep      = 2.0;     // Step to move SL in pips

//=== GLOBAL VARIABLES ===============================================
int    g_martingaleLevel  = 0;
int    g_lastOrderType    = -1;   // OP_BUY or OP_SELL
double g_currentLot       = 0;
double g_pip              = 0;

//=== INIT ===========================================================
int OnInit()
{
    g_pip         = (Digits == 5 || Digits == 3) ? Point * 10 : Point;
    g_currentLot  = BaseLot;
    Print("[ScalpingEA] Init OK | Pip=", g_pip);
    return INIT_SUCCEEDED;
}

//=== DEINIT =========================================================
void OnDeinit(const int reason)
{
    Print("[ScalpingEA] Deinitialized. Reason=", reason);
}

//=== MAIN TICK ======================================================
void OnTick()
{
    if (!IsNewBar()) return;

    ManageOpenTrades();

    if (CountOrders() > 0) return; // one order at a time per magic

    int signal = GetTradeSignal();

    if (signal == OP_BUY)  OpenOrder(OP_BUY);
    if (signal == OP_SELL) OpenOrder(OP_SELL);
}

//=== INDICATOR HELPERS ==============================================
double GetADX()
{
    return iADX(Symbol(), TF, ADX_Period, PRICE_CLOSE, MODE_MAIN, 1);
}

double GetATR()
{
    return iATR(Symbol(), TF, ATR_Period, 1);
}

double GetStochK()
{
    return iStochastic(Symbol(), TF, Stoch_K, Stoch_D, Stoch_Slowing,
                       MODE_SMA, 0, MODE_MAIN, 1);
}

double GetPlusDI()
{
    return iADX(Symbol(), TF, ADX_Period, PRICE_CLOSE, MODE_PLUSDI, 1);
}

double GetMinusDI()
{
    return iADX(Symbol(), TF, ADX_Period, PRICE_CLOSE, MODE_MINUSDI, 1);
}

//=== SIGNAL LOGIC ===================================================
// Entry rules:
//   BUY  : ADX > MinStrength AND +DI > -DI AND %K < Oversold (rising momentum)
//   SELL : ADX > MinStrength AND -DI > +DI AND %K > Overbought (falling momentum)
int GetTradeSignal()
{
    double adx    = GetADX();
    double plusDI = GetPlusDI();
    double minusDI= GetMinusDI();
    double stochK = GetStochK();

    if (adx < ADX_MinStrength) return -1; // no trend, no trade

    if (plusDI > minusDI && stochK < Stoch_Oversold)  return OP_BUY;
    if (minusDI > plusDI && stochK > Stoch_Overbought) return OP_SELL;

    return -1;
}

//=== CANDLE SPEED CHECK =============================================
// Optional filter: only trade if current candle speed >= ATR
bool IsCandleFast()
{
    double candleBody = MathAbs(Open[1] - Close[1]);
    double atr        = GetATR();
    return (candleBody >= atr * 0.5); // at least 50% of ATR
}

//=== ORDER EXECUTION ================================================
void OpenOrder(int orderType)
{
    if (!IsCandleFast()) return; // candle speed filter

    double atr   = GetATR();
    double lot   = NormalizeLot(g_currentLot);
    double price = (orderType == OP_BUY) ? Ask : Bid;
    double sl    = CalculateSL(orderType, atr);
    double tp    = CalculateTPByMoney(orderType, lot);

    int ticket = OrderSend(
        Symbol(), orderType, lot, price, Slippage,
        sl, tp, "ScalpingEA", MagicNumber, 0,
        (orderType == OP_BUY) ? clrBlue : clrRed
    );

    if (ticket < 0)
    {
        Print("[ScalpingEA] OrderSend failed. Error=", GetLastError());
        return;
    }

    g_lastOrderType = orderType;
    Print("[ScalpingEA] Order opened. Ticket=", ticket,
          " | Type=", orderType, " | Lot=", lot,
          " | SL=", sl, " | TP=", tp);
}

//=== CALCULATE SL ===================================================
double CalculateSL(int orderType, double atr)
{
    double slDist = atr * SL_ATR_Mult;
    if (orderType == OP_BUY)
        return NormalizeDouble(Bid - slDist, Digits);
    return NormalizeDouble(Ask + slDist, Digits);
}

//=== CALCULATE TP BY MONEY ($1) =====================================
// Formula: pips = TP_Dollar / (lot * pip_value_per_lot)
// pip_value = MarketInfo MODE_TICKVALUE * (pip / Point)
double CalculateTPByMoney(int orderType, double lot)
{
    double tickValue = MarketInfo(Symbol(), MODE_TICKVALUE);
    double pipValue  = tickValue * (g_pip / Point);
    if (pipValue <= 0 || lot <= 0) return 0;

    double tpPips    = TP_Dollar / (lot * pipValue);
    double tpDist    = tpPips * g_pip;

    if (orderType == OP_BUY)
        return NormalizeDouble(Ask + tpDist, Digits);
    return NormalizeDouble(Bid - tpDist, Digits);
}

//=== TRADE MANAGEMENT (BE + TRAILING) ===============================
void ManageOpenTrades()
{
    for (int i = OrdersTotal() - 1; i >= 0; i--)
    {
        if (!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
        if (OrderMagicNumber() != MagicNumber) continue;
        if (OrderSymbol() != Symbol()) continue;

        if (UseBreakeven)  ApplyBreakeven();
        if (UseTrailing)   ApplyTrailingStop();
        CheckTPByMoney();
    }
}

void ApplyBreakeven()
{
    double openPrice = OrderOpenPrice();
    double currentSL = OrderStopLoss();
    int    type      = OrderType();

    if (type == OP_BUY)
    {
        double profitPips = (Bid - openPrice) / g_pip;
        if (profitPips >= BE_ProfitPips && currentSL < openPrice)
        {
            double newSL = NormalizeDouble(openPrice + g_pip, Digits);
            OrderModify(OrderTicket(), openPrice, newSL,
                        OrderTakeProfit(), 0, clrYellow);
            Print("[BE] Buy SL moved to breakeven at ", newSL);
        }
    }
    else if (type == OP_SELL)
    {
        double profitPips = (openPrice - Ask) / g_pip;
        if (profitPips >= BE_ProfitPips &&
            (currentSL > openPrice || currentSL == 0))
        {
            double newSL = NormalizeDouble(openPrice - g_pip, Digits);
            OrderModify(OrderTicket(), openPrice, newSL,
                        OrderTakeProfit(), 0, clrYellow);
            Print("[BE] Sell SL moved to breakeven at ", newSL);
        }
    }
}

void ApplyTrailingStop()
{
    double trailDist = TrailingPips * g_pip;
    double trailStep = TrailingStep * g_pip;
    int    type      = OrderType();
    double currentSL = OrderStopLoss();

    if (type == OP_BUY)
    {
        double idealSL = NormalizeDouble(Bid - trailDist, Digits);
        if (idealSL > currentSL + trailStep)
        {
            OrderModify(OrderTicket(), OrderOpenPrice(), idealSL,
                        OrderTakeProfit(), 0, clrAqua);
        }
    }
    else if (type == OP_SELL)
    {
        double idealSL = NormalizeDouble(Ask + trailDist, Digits);
        if (idealSL < currentSL - trailStep || currentSL == 0)
        {
            OrderModify(OrderTicket(), OrderOpenPrice(), idealSL,
                        OrderTakeProfit(), 0, clrAqua);
        }
    }
}

// Close trade if floating profit >= TP_Dollar (money-based exit)
void CheckTPByMoney()
{
    if (OrderProfit() >= TP_Dollar)
    {
        bool closed = OrderClose(OrderTicket(),
                                 OrderLots(),
                                 (OrderType() == OP_BUY ? Bid : Ask),
                                 Slippage, clrGreen);
        if (closed)
        {
            Print("[TP] Closed at $", TP_Dollar, " profit. Ticket=", OrderTicket());
            OnTradeClosed(true);
        }
    }
}

//=== MARTINGALE LOGIC ===============================================
void OnTradeClosed(bool wasWin)
{
    if (!UseMartingale)
    {
        g_currentLot      = BaseLot;
        g_martingaleLevel = 0;
        return;
    }

    if (wasWin)
    {
        g_currentLot      = BaseLot;
        g_martingaleLevel = 0;
        Print("[Martingale] Win. Reset lot=", g_currentLot);
    }
    else
    {
        if (g_martingaleLevel < MaxMartingaleLevel)
        {
            g_martingaleLevel++;
            g_currentLot = NormalizeLot(g_currentLot * MartingaleMultip);
            Print("[Martingale] Loss. Level=", g_martingaleLevel,
                  " Next lot=", g_currentLot);
        }
        else
        {
            Print("[Martingale] Max level reached. Reset lot.");
            g_currentLot      = BaseLot;
            g_martingaleLevel = 0;
        }
    }
}

//=== UTILITIES ======================================================
bool IsNewBar()
{
    static datetime lastBarTime = 0;
    datetime currentBarTime     = iTime(Symbol(), TF, 0);
    if (currentBarTime != lastBarTime)
    {
        lastBarTime = currentBarTime;
        return true;
    }
    return false;
}

int CountOrders()
{
    int count = 0;
    for (int i = OrdersTotal() - 1; i >= 0; i--)
    {
        if (!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
        if (OrderMagicNumber() == MagicNumber &&
            OrderSymbol()      == Symbol())
            count++;
    }
    return count;
}

double NormalizeLot(double lot)
{
    double minLot  = MarketInfo(Symbol(), MODE_MINLOT);
    double maxLot  = MathMin(MaxLot, MarketInfo(Symbol(), MODE_MAXLOT));
    double lotStep = MarketInfo(Symbol(), MODE_LOTSTEP);
    lot = MathRound(lot / lotStep) * lotStep;
    return MathMax(minLot, MathMin(maxLot, lot));
}
//+------------------------------------------------------------------+