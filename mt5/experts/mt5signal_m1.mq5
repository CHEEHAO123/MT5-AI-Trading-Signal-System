//+------------------------------------------------------------------+
//|  GoldMonitor M1 (mt5signal_m1.mq5)                               |
//|  Copyright 2026, Chee Hao                                        |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Chee Hao"
#property version   "1.00"
#property description "XAUUSD M1 signal EA: fresh M1 SAR flip, confirmed by M5 & M15 trend-SAR + MACD alignment; alerts to Telegram. No AI analysis."
#property strict

input string InpBotToken       = ""; // Telegram Bot Token
input string InpChatId         = ""; // Telegram Chat ID (M1 Signals)
input string InpServerBaseUrl = "http://127.0.0.1:5000/"; // Analysis server URL (news only)
input bool   InpEnableNews      = true; // Enable news (posts to InpChatId — set the same chat as mt5signal_ai.mq5 and you'll get the news message twice there)

int lastSignalType = 0;

int handleSAR_M1;
int handleSAR_M5;
int handleSAR_M15;
int handleMACD_M5;
int handleMACD_M15;

//+------------------------------------------------------------------+
int OnInit()
{
    handleSAR_M1   = iSAR (_Symbol, PERIOD_M1,  0.02, 0.2);
    handleSAR_M5   = iSAR (_Symbol, PERIOD_M5,  0.02, 0.2);
    handleSAR_M15  = iSAR (_Symbol, PERIOD_M15, 0.02, 0.2);
    handleMACD_M5  = iMACD(_Symbol, PERIOD_M5,  12, 26, 9, PRICE_CLOSE);
    handleMACD_M15 = iMACD(_Symbol, PERIOD_M15, 12, 26, 9, PRICE_CLOSE);

    if (handleSAR_M1 == INVALID_HANDLE || handleSAR_M5 == INVALID_HANDLE ||
        handleSAR_M15 == INVALID_HANDLE || handleMACD_M5 == INVALID_HANDLE ||
        handleMACD_M15 == INVALID_HANDLE)
    {
        Print("Failed to create indicator handles!");
        return INIT_FAILED;
    }
    SendTelegram("🤖 EA 分析已开始，准备起飞 ！(M1 版本 MT5)");
    FetchAndSendNews();
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    IndicatorRelease(handleSAR_M1);
    IndicatorRelease(handleSAR_M5);
    IndicatorRelease(handleSAR_M15);
    IndicatorRelease(handleMACD_M5);
    IndicatorRelease(handleMACD_M15);
    SendTelegram("🛑 EA 已被停止。(M1 版本 MT5)");
}

//+------------------------------------------------------------------+
void OnTick()
{
    static datetime sarFlipTimeBull = 0;
    static datetime sarFlipTimeBear = 0;
    static datetime lastSignalCandle = 0;   // blocks duplicate signal within same M1 candle
    datetime currentCandle = iTime(_Symbol, PERIOD_M1, 0);

    double price     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double prevClose = iClose(_Symbol, PERIOD_M1, 1);

    double sar1M1Buf[1], sar2M1Buf[1];
    double sarM5Buf[1], sarM15Buf[1];
    double macd5MainBuf[1], macd5SigBuf[1];
    double macd15MainBuf[1], macd15SigBuf[1];

    if (CopyBuffer(handleSAR_M1,   0, 0, 1, sar1M1Buf)     < 1) return;
    if (CopyBuffer(handleSAR_M1,   0, 1, 1, sar2M1Buf)     < 1) return;
    if (CopyBuffer(handleSAR_M5,   0, 0, 1, sarM5Buf)      < 1) return;
    if (CopyBuffer(handleSAR_M15,  0, 0, 1, sarM15Buf)     < 1) return;
    if (CopyBuffer(handleMACD_M5,  0, 0, 1, macd5MainBuf)  < 1) return;
    if (CopyBuffer(handleMACD_M5,  1, 0, 1, macd5SigBuf)   < 1) return;
    if (CopyBuffer(handleMACD_M15, 0, 0, 1, macd15MainBuf) < 1) return;
    if (CopyBuffer(handleMACD_M15, 1, 0, 1, macd15SigBuf)  < 1) return;

    double sar1M1     = sar1M1Buf[0];
    double sar2M1     = sar2M1Buf[0];
    double sarM5      = sarM5Buf[0];
    double sarM15     = sarM15Buf[0];
    double macd5Main  = macd5MainBuf[0];
    double macd5Sig   = macd5SigBuf[0];
    double macd15Main = macd15MainBuf[0];
    double macd15Sig  = macd15SigBuf[0];

    double point   = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double pipSize = point * 10;

    // ── M1: fresh SAR flip only (the reversal trigger) ──
    bool sarM1FlipBull = (sar1M1 < price) && (sar2M1 > prevClose)
                         && (sarFlipTimeBull != currentCandle);
    bool sarM1FlipBear = (sar1M1 > price) && (sar2M1 < prevClose)
                         && (sarFlipTimeBear != currentCandle);

    // ── M5 / M15: trend-SAR (already on the trend side of price, no flip needed) ──
    bool m5TrendUp    = sarM5  < price;
    bool m5TrendDown  = sarM5  > price;
    bool m15TrendUp   = sarM15 < price;
    bool m15TrendDown = sarM15 > price;

    // ── M5 / M15: MACD momentum agrees with the trend direction ──
    bool m5MacdBull  = macd5Main  > macd5Sig;
    bool m5MacdBear  = macd5Main  < macd5Sig;
    bool m15MacdBull = macd15Main > macd15Sig;
    bool m15MacdBear = macd15Main < macd15Sig;

    bool m1Buy  = sarM1FlipBull && m5TrendUp   && m15TrendUp   && m5MacdBull && m15MacdBull;
    bool m1Sell = sarM1FlipBear && m5TrendDown && m15TrendDown && m5MacdBear && m15MacdBear;

    if (!m1Buy && !m1Sell && currentCandle != lastSignalCandle)
        lastSignalType = 0;

    double pipBuffer = 3 * point * 10;
    double slBuy      = sar1M1 - pipBuffer;
    double tpBuy      = price + (price - slBuy);
    double slSell     = sar1M1 + pipBuffer;
    double tpSell     = price - (slSell - price);
    double pipsToBuyTP  = (tpBuy  - price) / pipSize;
    double pipsToSellTP = (price  - tpSell) / pipSize;

    double minSLPoints = 5 * point * 10;

    // ── BUY Signal ──
    if (m1Buy && lastSignalType != 1)
    {
        double slDistancePoints = MathAbs(price - slBuy);
        if (slDistancePoints < minSLPoints) { Print("BUY blocked: SL too small = ", slDistancePoints); return; }

        SendTelegram("🟢🟢🟢 GOLD M1 - BUY NOW \n");
        string msg = BuildSignalMessage(
            true, price, slBuy, tpBuy, pipsToBuyTP,
            macd5Main, macd5Sig, macd15Main, macd15Sig
        );
        SendTelegram(msg);

        lastSignalType   = 1;
        sarFlipTimeBull  = currentCandle;
        lastSignalCandle = currentCandle;
    }
    // ── SELL Signal ──
    else if (m1Sell && lastSignalType != -1)
    {
        double slDistancePoints = MathAbs(slSell - price);
        if (slDistancePoints < minSLPoints) { Print("SELL blocked: SL too small = ", slDistancePoints); return; }

        SendTelegram("🔴🔴🔴 GOLD M1 - SELL NOW \n");
        string msg = BuildSignalMessage(
            false, price, slSell, tpSell, pipsToSellTP,
            macd5Main, macd5Sig, macd15Main, macd15Sig
        );
        SendTelegram(msg);

        lastSignalType   = -1;
        sarFlipTimeBear  = currentCandle;
        lastSignalCandle = currentCandle;
    }
}

//+------------------------------------------------------------------+
//  BuildSignalMessage()
//  M1 SAR is always the trigger (checkmark shown as-is); M5/M15
//  columns show trend-SAR + MACD agreement, both required to fire.
//+------------------------------------------------------------------+
string BuildSignalMessage(
    bool   isBuy,
    double price, double sl, double tp, double pips,
    double macd5Main, double macd5Sig,
    double macd15Main, double macd15Sig
)
{
    string nl   = "\n";
    string chkY = "✅";

    string sessionLabel = GetSessionInfo();
    string header  = isBuy ? "🟢🟢🟢 BUY - GOLD (M1)" : "🔴🔴🔴 SELL - GOLD (M1)";
    string slLine  = isBuy ? "🛑 SL      : " : "🛑 SL     : ";
    string tpLine  = isBuy ? "🎯 TP      : " : "🎯 TP     : ";

    string msg = header                                                       + nl
               + "Price      : "  + DoubleToString(price, 2)                   + nl
               + "M1-SAR       :" + chkY + " (flip)"                           + nl
               + "M5-SAR       :" + chkY + " (trend)"                          + nl
               + "M5-MACD     :"  + chkY                                       + nl
               + "M15-SAR      :" + chkY + " (trend)"                          + nl
               + "M15-MACD   :"   + chkY                                       + nl
               + "─────Risk TP:SL 1:1─────"                                    + nl
               + slLine + DoubleToString(sl, 2) + " (" + DoubleToString(pips, 1) + " pips）" + nl
               + tpLine + DoubleToString(tp, 2) + " (" + DoubleToString(pips, 1) + " pips）" + nl
               + "───────────────────"                                          + nl
               + "Time       :" + TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES) + nl
               + "Session    ：" + sessionLabel;

    return msg;
}

//+------------------------------------------------------------------+
//  GetSessionInfo() — same UTC session boundaries as mt5signal_ai.mq5
//+------------------------------------------------------------------+
string GetSessionInfo()
{
    MqlDateTime dt;
    TimeToStruct(TimeCurrent(), dt);
    int h = dt.hour;

    bool tokyo  = (h >= 0  && h < 9);
    bool london = (h >= 7  && h < 16);
    bool ny     = (h >= 12 && h < 21);

    if (london && ny)     return "伦敦/纽约重叠盘 (12:00-16:00 UTC) - 黄金交易最佳时间";
    if (tokyo  && london) return "东京/伦敦重叠盘 (07:00-09:00 UTC) - 黄金交易时间";

    if (ny)     return "纽约盘 (12:00-21:00 UTC) - 黄金交易时间";
    if (london) return "伦敦盘 (07:00-16:00 UTC) - 黄金交易时间";
    if (tokyo)  return "东京盘 (00:00-09:00 UTC) - 低波动时段， 小心交易 !";

    return "🌙 非交易活跃时段, 避免交易 ! ";
}

//+------------------------------------------------------------------+
bool SendTelegram(string message)
{
    if (MQLInfoInteger(MQL_TESTER))
    {
        string printMsg = message;
        StringReplace(printMsg, "\n", " | ");
        Print("📨 TELEGRAM: ", printMsg);
        return true;
    }

    string url = "https://api.telegram.org/bot" + InpBotToken + "/sendMessage";

    string jsonBody = "{\"chat_id\":\"" + InpChatId + "\","
                    + "\"text\":\""     + EscapeJson(message) + "\"}";

    char   post[];
    char   result[];
    string reqHeaders  = "Content-Type: application/json\r\n";
    string respHeaders;
    int len = StringToCharArray(jsonBody, post, 0, StringLen(jsonBody), CP_UTF8);
    ArrayResize(post, len - 1);  // remove null terminator

    int res = WebRequest("POST", url, reqHeaders, 5000, post, result, respHeaders);
    if (res == 200) { Print("Telegram sent OK"); return true; }
    else            { Print("Telegram error: ", GetLastError(), " HTTP: ", res,
                            " Body: ", CharArrayToString(result)); return false; }
}

string EscapeJson(const string text)
{
    string result = text;
    StringReplace(result, "\\", "\\\\");
    StringReplace(result, "\"", "\\\"");
    StringReplace(result, "\n", "\\n");
    StringReplace(result, "\r", "\\r");
    StringReplace(result, "\t", "\\t");
    return result;
}

//+------------------------------------------------------------------+
//  FetchAndSendNews()
//  Same shared Flask server as mt5signal_ai.mq5. See the "can 2 EAs
//  share 1 analyze.py" plan for how per-EA chat_id is handled there.
//+------------------------------------------------------------------+
bool FetchAndSendNews()
{
    if (MQLInfoInteger(MQL_TESTER))
    {
        Print("📰 NEWS SKIP (backtest mode)");
        return true;
    }

    if (!InpEnableNews)
    {
        Print("📰 NEWS SKIP (news disabled)");
        return true;
    }

    // &chat_id=...  routes the push to this EA's own Telegram chat
    string url = InpServerBaseUrl + "news?send_telegram=1&chat_id=" + InpChatId;

    char   post[];
    char   result[];
    string respHeaders;

    int res = WebRequest("GET", url, "", 8000, post, result, respHeaders);

    if (res == 200)
    {
        Print("📰 News fetched and sent to Telegram OK");
        return true;
    }
    else
    {
        Print("📰 News fetch failed. HTTP=", res, "  Error=", GetLastError());
        return false;
    }
}