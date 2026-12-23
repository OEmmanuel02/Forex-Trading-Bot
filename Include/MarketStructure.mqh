#ifndef MARKET_STRUCTURE_MQH
#define MARKET_STRUCTURE_MQH

#include "MultiTimeframeData.mqh"

enum MARKET_TREND
  {
   MARKET_TREND_UNDETERMINED = 0,
   MARKET_TREND_RANGING,
   MARKET_TREND_BULLISH,
   MARKET_TREND_BEARISH
  };

enum MARKET_SWING_TYPE
  {
   MARKET_SWING_HIGH = 0,
   MARKET_SWING_LOW
  };

enum MARKET_SWING_CLASS
  {
   MARKET_SWING_UNCLASSIFIED = 0,
   MARKET_SWING_HH,
   MARKET_SWING_HL,
   MARKET_SWING_LH,
   MARKET_SWING_LL,
   MARKET_SWING_EQUAL_HIGH,
   MARKET_SWING_EQUAL_LOW
  };

enum MARKET_BOS_METHOD
  {
   MARKET_BOS_UNSELECTED = 0,
   MARKET_BOS_CANDLE_CLOSE,
   MARKET_BOS_CANDLE_WICK
  };

struct MarketSwing
  {
   ENUM_TIMEFRAMES   timeframe;
   MARKET_SWING_TYPE type;
   MARKET_SWING_CLASS classification;
   datetime          pivotTime;
   datetime          confirmationBarTime;
   int               pivotShift;
   int               confirmationShift;
   double            price;
  };

struct MarketStructureSnapshot
  {
   ENUM_TIMEFRAMES    timeframe;
   datetime           decisionBarTime;
   MARKET_TREND       trend;
   MARKET_SWING_CLASS lastHighClass;
   MARKET_SWING_CLASS lastLowClass;
   double             lastHighPrice;
   double             lastLowPrice;
   int                confirmedHighCount;
   int                confirmedLowCount;
   MARKET_BOS_METHOD  bosMethod;
   double             bosHighReference;
   double             bosLowReference;
   bool               bullishCloseBreak;
   bool               bearishCloseBreak;
   bool               bullishWickBreak;
   bool               bearishWickBreak;
   bool               bullishWickOnlyBreak;
   bool               bearishWickOnlyBreak;
   bool               bullishBOS;
   bool               bearishBOS;
  };

struct MarketStructureLogKey
  {
   ENUM_TIMEFRAMES timeframe;
   datetime        time;
   int             eventCode;
   int             method;
  };

struct MarketStructureLoggedSwingKey
  {
   ENUM_TIMEFRAMES timeframe;
   datetime        time;
   int             type;
  };

class CMarketStructure
  {
private:
   string             m_symbol;
   int                m_leftBars;
   int                m_rightBars;
   double             m_priceTolerance;
   MARKET_BOS_METHOD  m_bosMethod;
   bool               m_configured;
   bool               m_bosWarningReported;
   string             m_lastErrorEvent[4];
   datetime           m_lastSnapshotBar[4];
   MarketStructureLoggedSwingKey m_loggedSwings[];
   MarketStructureLogKey m_loggedEvents[];

   int TimeframeIndex(const ENUM_TIMEFRAMES timeframe) const
     {
      switch(timeframe)
        {
         case PERIOD_D1:  return 0;
         case PERIOD_H4:  return 1;
         case PERIOD_H1:  return 2;
         case PERIOD_M15: return 3;
         default:         return -1;
        }
     }

   string SwingClassName(const MARKET_SWING_CLASS classification) const
     {
      switch(classification)
        {
         case MARKET_SWING_HH:         return "HH";
         case MARKET_SWING_HL:         return "HL";
         case MARKET_SWING_LH:         return "LH";
         case MARKET_SWING_LL:         return "LL";
         case MARKET_SWING_EQUAL_HIGH:  return "EQUAL_HIGH";
         case MARKET_SWING_EQUAL_LOW:   return "EQUAL_LOW";
         default:                      return "UNCLASSIFIED";
        }
     }

   string TrendName(const MARKET_TREND trend) const
     {
      switch(trend)
        {
         case MARKET_TREND_BULLISH: return "BULLISH";
         case MARKET_TREND_BEARISH: return "BEARISH";
         case MARKET_TREND_RANGING: return "RANGING";
         default:                   return "UNDETERMINED";
        }
     }

   bool IsSupportedTimeframe(const ENUM_TIMEFRAMES timeframe) const
     {
      return (TimeframeIndex(timeframe) >= 0);
     }

   bool IsValidBreakMethod(const MARKET_BOS_METHOD method) const
     {
      return (method == MARKET_BOS_UNSELECTED ||
              method == MARKET_BOS_CANDLE_CLOSE ||
              method == MARKET_BOS_CANDLE_WICK);
     }

   bool ReportAnalysisError(const ENUM_TIMEFRAMES timeframe,
                            const string eventName,
                            const string details,
                            CTradeLogger &logger)
     {
      int index = TimeframeIndex(timeframe);
      if(index < 0)
        {
         logger.Log(EA_LOG_ERROR, "market_structure", eventName, details);
         return false;
        }
      if(m_lastErrorEvent[index] != eventName)
         logger.Log(EA_LOG_WARNING, "market_structure", eventName, details);
      m_lastErrorEvent[index] = eventName;
      return false;
     }

   bool IsValidCandle(const MqlRates &candle) const
     {
      return (candle.time > 0 &&
              MathIsValidNumber(candle.open) &&
              MathIsValidNumber(candle.high) &&
              MathIsValidNumber(candle.low) &&
              MathIsValidNumber(candle.close) &&
              candle.high >= candle.low &&
              candle.open >= candle.low && candle.open <= candle.high &&
              candle.close >= candle.low && candle.close <= candle.high);
     }

   bool IsSwingHigh(const MqlRates &rates[],
                    const int candidate,
                    const int count) const
     {
      if(candidate < m_rightBars || candidate + m_leftBars >= count)
         return false;

      double high = rates[candidate].high;
      for(int offset = 1; offset <= m_leftBars; offset++)
         if(rates[candidate + offset].high >= high)
            return false;
      for(int offset = 1; offset <= m_rightBars; offset++)
         if(rates[candidate - offset].high >= high)
            return false;
      return true;
     }

   bool IsSwingLow(const MqlRates &rates[],
                   const int candidate,
                   const int count) const
     {
      if(candidate < m_rightBars || candidate + m_leftBars >= count)
         return false;

      double low = rates[candidate].low;
      for(int offset = 1; offset <= m_leftBars; offset++)
         if(rates[candidate + offset].low <= low)
            return false;
      for(int offset = 1; offset <= m_rightBars; offset++)
         if(rates[candidate - offset].low <= low)
            return false;
      return true;
     }

   bool HasLoggedSwing(const ENUM_TIMEFRAMES timeframe,
                       const datetime time,
                       const MARKET_SWING_TYPE type) const
     {
      for(int i = 0; i < ArraySize(m_loggedSwings); i++)
         if(m_loggedSwings[i].timeframe == timeframe &&
            m_loggedSwings[i].time == time &&
            m_loggedSwings[i].type == (int)type)
            return true;
      return false;
     }

   void LogSwingOnce(const MarketSwing &swing, CTradeLogger &logger)
     {
      if(HasLoggedSwing(swing.timeframe, swing.pivotTime, swing.type))
         return;

      int size = ArraySize(m_loggedSwings);
      if(ArrayResize(m_loggedSwings, size + 1) != size + 1)
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "swing_log_storage_failed",
                    "Could not retain swing log de-duplication state.");
         return;
        }
      m_loggedSwings[size].timeframe = swing.timeframe;
      m_loggedSwings[size].time = swing.pivotTime;
      m_loggedSwings[size].type = (int)swing.type;

      string swingName = (swing.type == MARKET_SWING_HIGH) ?
                         "confirmed_swing_high" : "confirmed_swing_low";
      logger.Log(EA_LOG_INFO, "market_structure", swingName,
                 StringFormat("symbol=%s; timeframe=%s; pivot_time=%s; confirmed_at_bar=%s; price=%.*f; classification=%s",
                              m_symbol, EnumToString(swing.timeframe),
                              TimeToString(swing.pivotTime, TIME_DATE | TIME_MINUTES),
                              TimeToString(swing.confirmationBarTime, TIME_DATE | TIME_MINUTES),
                              (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS), swing.price,
                              SwingClassName(swing.classification)));

      if(swing.classification != MARKET_SWING_UNCLASSIFIED)
        {
         string classificationName = SwingClassName(swing.classification);
         StringToLower(classificationName);
         logger.Log(EA_LOG_INFO, "market_structure", classificationName,
                    StringFormat("symbol=%s; timeframe=%s; pivot_time=%s; price=%.*f",
                                 m_symbol, EnumToString(swing.timeframe),
                                 TimeToString(swing.pivotTime, TIME_DATE | TIME_MINUTES),
                                 (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS), swing.price));
        }
     }

   bool HasLoggedEvent(const ENUM_TIMEFRAMES timeframe,
                       const datetime time,
                       const int eventCode,
                       const MARKET_BOS_METHOD method) const
     {
      for(int i = 0; i < ArraySize(m_loggedEvents); i++)
         if(m_loggedEvents[i].timeframe == timeframe &&
            m_loggedEvents[i].time == time &&
            m_loggedEvents[i].eventCode == eventCode &&
            m_loggedEvents[i].method == (int)method)
            return true;
      return false;
     }

   void LogBreakEventOnce(const ENUM_TIMEFRAMES timeframe,
                          const datetime time,
                          const int eventCode,
                          const MARKET_BOS_METHOD method,
                          const string eventName,
                          const double level,
                          CTradeLogger &logger)
     {
      if(HasLoggedEvent(timeframe, time, eventCode, method))
         return;

      int size = ArraySize(m_loggedEvents);
      if(ArrayResize(m_loggedEvents, size + 1) != size + 1)
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "event_log_storage_failed",
                    "Could not retain break-event log de-duplication state.");
         return;
        }
      m_loggedEvents[size].timeframe = timeframe;
      m_loggedEvents[size].time = time;
      m_loggedEvents[size].eventCode = eventCode;
      m_loggedEvents[size].method = (int)method;

      logger.Log(EA_LOG_INFO, "market_structure", eventName,
                 StringFormat("symbol=%s; timeframe=%s; bar_time=%s; level=%.*f; method=%s",
                              m_symbol, EnumToString(timeframe),
                              TimeToString(time, TIME_DATE | TIME_MINUTES),
                              (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS), level,
                              method == MARKET_BOS_CANDLE_CLOSE ? "CLOSE" :
                              (method == MARKET_BOS_CANDLE_WICK ? "WICK" : "UNSELECTED")));
     }

   MARKET_SWING_CLASS ClassifyHigh(const double price,
                                   const double previousPrice) const
     {
      if(price > previousPrice + m_priceTolerance)
         return MARKET_SWING_HH;
      if(price < previousPrice - m_priceTolerance)
         return MARKET_SWING_LH;
      return MARKET_SWING_EQUAL_HIGH;
     }

   MARKET_SWING_CLASS ClassifyLow(const double price,
                                  const double previousPrice) const
     {
      if(price > previousPrice + m_priceTolerance)
         return MARKET_SWING_HL;
      if(price < previousPrice - m_priceTolerance)
         return MARKET_SWING_LL;
      return MARKET_SWING_EQUAL_LOW;
     }

   void ClassifyTrend(MarketStructureSnapshot &snapshot) const
     {
      bool highClassified = (snapshot.lastHighClass != MARKET_SWING_UNCLASSIFIED);
      bool lowClassified = (snapshot.lastLowClass != MARKET_SWING_UNCLASSIFIED);
      if(!highClassified || !lowClassified)
        {
         snapshot.trend = MARKET_TREND_UNDETERMINED;
         return;
        }

      if(snapshot.lastHighClass == MARKET_SWING_HH &&
         snapshot.lastLowClass == MARKET_SWING_HL)
         snapshot.trend = MARKET_TREND_BULLISH;
      else if(snapshot.lastHighClass == MARKET_SWING_LH &&
              snapshot.lastLowClass == MARKET_SWING_LL)
         snapshot.trend = MARKET_TREND_BEARISH;
      else
         snapshot.trend = MARKET_TREND_RANGING;
     }

   bool EvaluateBreaks(const MqlRates &rates[],
                       const int count,
                       MarketStructureSnapshot &snapshot,
                       CTradeLogger &logger)
     {
      if(count < 2)
         return ReportAnalysisError(snapshot.timeframe, "insufficient_bos_candles",
                                    "At least two completed candles are needed to evaluate a break.",
                                    logger);

      bool hasHighReference = (snapshot.bosHighReference > 0.0);
      bool hasLowReference = (snapshot.bosLowReference > 0.0);
      if(!hasHighReference || !hasLowReference)
         ReportAnalysisError(snapshot.timeframe, "insufficient_bos_reference",
                             StringFormat("symbol=%s; timeframe=%s; prior_confirmed_high=%s; prior_confirmed_low=%s",
                                          m_symbol, EnumToString(snapshot.timeframe),
                                          hasHighReference ? "available" : "unavailable",
                                          hasLowReference ? "available" : "unavailable"),
                             logger);

      if(hasHighReference)
        {
         double level = snapshot.bosHighReference;
         snapshot.bullishCloseBreak =
            (rates[0].close > level + m_priceTolerance &&
             rates[1].close <= level + m_priceTolerance);
         snapshot.bullishWickBreak =
            (rates[0].high > level + m_priceTolerance &&
             rates[1].high <= level + m_priceTolerance);
         snapshot.bullishWickOnlyBreak =
            (snapshot.bullishWickBreak && !snapshot.bullishCloseBreak);

         if(snapshot.bullishCloseBreak)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 1,
                              MARKET_BOS_CANDLE_CLOSE, "bullish_close_break",
                              level, logger);
         if(snapshot.bullishWickOnlyBreak)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 2,
                              MARKET_BOS_CANDLE_WICK, "bullish_wick_only_break",
                              level, logger);
         if(m_bosMethod == MARKET_BOS_CANDLE_CLOSE)
            snapshot.bullishBOS = snapshot.bullishCloseBreak;
         else if(m_bosMethod == MARKET_BOS_CANDLE_WICK)
            snapshot.bullishBOS = snapshot.bullishWickBreak;
         if(snapshot.bullishBOS)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 3,
                              m_bosMethod, "bullish_bos", level, logger);
        }

      if(hasLowReference)
        {
         double level = snapshot.bosLowReference;
         snapshot.bearishCloseBreak =
            (rates[0].close < level - m_priceTolerance &&
             rates[1].close >= level - m_priceTolerance);
         snapshot.bearishWickBreak =
            (rates[0].low < level - m_priceTolerance &&
             rates[1].low >= level - m_priceTolerance);
         snapshot.bearishWickOnlyBreak =
            (snapshot.bearishWickBreak && !snapshot.bearishCloseBreak);

         if(snapshot.bearishCloseBreak)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 4,
                              MARKET_BOS_CANDLE_CLOSE, "bearish_close_break",
                              level, logger);
         if(snapshot.bearishWickOnlyBreak)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 5,
                              MARKET_BOS_CANDLE_WICK, "bearish_wick_only_break",
                              level, logger);
         if(m_bosMethod == MARKET_BOS_CANDLE_CLOSE)
            snapshot.bearishBOS = snapshot.bearishCloseBreak;
         else if(m_bosMethod == MARKET_BOS_CANDLE_WICK)
            snapshot.bearishBOS = snapshot.bearishWickBreak;
         if(snapshot.bearishBOS)
            LogBreakEventOnce(snapshot.timeframe, snapshot.decisionBarTime, 6,
                              m_bosMethod, "bearish_bos", level, logger);
        }

      if(m_bosMethod == MARKET_BOS_UNSELECTED && !m_bosWarningReported)
        {
         logger.Log(EA_LOG_WARNING, "market_structure", "bos_method_unselected",
                    "BOS events are not enabled. Explicitly select candle-close or candle-wick mode.");
         m_bosWarningReported = true;
        }
      return true;
     }

public:
   CMarketStructure()
     {
      m_symbol = "";
      m_leftBars = 0;
      m_rightBars = 0;
      m_priceTolerance = 0.0;
      m_bosMethod = MARKET_BOS_UNSELECTED;
      m_configured = false;
      m_bosWarningReported = false;
      for(int i = 0; i < 4; i++)
        {
         m_lastErrorEvent[i] = "";
         m_lastSnapshotBar[i] = 0;
        }
     }

   // Configure strict swing pivots and explicitly choose or disable BOS mode.
   bool Configure(const string symbol,
                  const int leftBars,
                  const int rightBars,
                  const MARKET_BOS_METHOD bosMethod,
                  CTradeLogger &logger)
     {
      if(StringLen(symbol) == 0 || leftBars < 1 || rightBars < 1 ||
         !IsValidBreakMethod(bosMethod))
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "invalid_configuration",
                    "Symbol is required; left/right bars must be positive; BOS method must be explicitly valid.");
         return false;
        }

      long exists = 0;
      if(!SymbolInfoInteger(symbol, SYMBOL_EXIST, exists) || exists == 0 ||
         !SymbolSelect(symbol, true))
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "invalid_symbol",
                    StringFormat("Symbol does not exist: %s", symbol));
         return false;
        }
      double point = 0.0;
      if(!SymbolInfoDouble(symbol, SYMBOL_POINT, point) || point <= 0.0)
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "invalid_symbol_point",
                    StringFormat("Could not read point size for symbol %s.", symbol));
         return false;
        }

      m_symbol = symbol;
      m_leftBars = leftBars;
      m_rightBars = rightBars;
      m_priceTolerance = point * 0.5;
      m_bosMethod = bosMethod;
      m_configured = true;
      m_bosWarningReported = false;
      ArrayResize(m_loggedSwings, 0);
      ArrayResize(m_loggedEvents, 0);
      for(int i = 0; i < 4; i++)
        {
         m_lastErrorEvent[i] = "";
         m_lastSnapshotBar[i] = 0;
        }
      return true;
     }

   // Change the BOS rule explicitly; UNSELECTED disables BOS classification.
   bool SetBOSMethod(const MARKET_BOS_METHOD bosMethod, CTradeLogger &logger)
     {
      if(!m_configured || !IsValidBreakMethod(bosMethod))
        {
         logger.Log(EA_LOG_ERROR, "market_structure", "invalid_bos_method",
                    "Configure the module first and select a supported BOS method.");
         return false;
        }
      m_bosMethod = bosMethod;
      m_bosWarningReported = false;
      return true;
     }

   // Analyze a completed decision candle and older history only.
   // analysisBars is the requested window size; asOfShift is relative to the
   // latest completed candle in the data manager (0 means the latest).
   bool Analyze(CMarketDataManager &data,
                const ENUM_TIMEFRAMES timeframe,
                const int asOfShift,
                const int analysisBars,
                MarketStructureSnapshot &snapshot,
                MarketSwing &swings[],
                CTradeLogger &logger)
     {
      if(!m_configured)
         return ReportAnalysisError(timeframe, "module_not_configured",
                                    "Configure market-structure parameters before analysis.", logger);
      if(!IsSupportedTimeframe(timeframe))
         return ReportAnalysisError(timeframe, "unsupported_timeframe",
                                    "Only D1, H4, H1, and M15 are supported.", logger);
      if(data.Symbol() != m_symbol)
         return ReportAnalysisError(timeframe, "symbol_mismatch",
                                    StringFormat("configured=%s; data_manager=%s",
                                                 m_symbol, data.Symbol()), logger);
      if(asOfShift < 0 || analysisBars < m_leftBars + m_rightBars + 1)
         return ReportAnalysisError(timeframe, "invalid_analysis_window",
                                    StringFormat("as_of_shift=%d; bars=%d; minimum_bars=%d",
                                                 asOfShift, analysisBars,
                                                 m_leftBars + m_rightBars + 1), logger);

      int requiredBars = asOfShift + analysisBars;
      if(!data.IsHistoryAvailable(timeframe, requiredBars))
         return ReportAnalysisError(timeframe, "insufficient_history",
                                    StringFormat("symbol=%s; timeframe=%s; required_completed=%d",
                                                 m_symbol, EnumToString(timeframe), requiredBars),
                                    logger);

      MqlRates rates[];
      if(!data.GetCompletedCandles(timeframe, asOfShift, analysisBars, rates))
         return ReportAnalysisError(timeframe, "completed_rates_unavailable",
                                    StringFormat("symbol=%s; timeframe=%s; start_shift=%d; count=%d",
                                                 m_symbol, EnumToString(timeframe),
                                                 asOfShift, analysisBars), logger);

      for(int i = 0; i < analysisBars; i++)
        {
         if(!IsValidCandle(rates[i]) ||
            (i > 0 && rates[i].time >= rates[i - 1].time))
            return ReportAnalysisError(timeframe, "invalid_completed_history",
                                       StringFormat("symbol=%s; timeframe=%s; array_index=%d",
                                                    m_symbol, EnumToString(timeframe), i),
                                       logger);
        }

      snapshot.timeframe = timeframe;
      snapshot.decisionBarTime = rates[0].time;
      snapshot.trend = MARKET_TREND_UNDETERMINED;
      snapshot.lastHighClass = MARKET_SWING_UNCLASSIFIED;
      snapshot.lastLowClass = MARKET_SWING_UNCLASSIFIED;
      snapshot.lastHighPrice = 0.0;
      snapshot.lastLowPrice = 0.0;
      snapshot.confirmedHighCount = 0;
      snapshot.confirmedLowCount = 0;
      snapshot.bosMethod = m_bosMethod;
      snapshot.bosHighReference = 0.0;
      snapshot.bosLowReference = 0.0;
      snapshot.bullishCloseBreak = false;
      snapshot.bearishCloseBreak = false;
      snapshot.bullishWickBreak = false;
      snapshot.bearishWickBreak = false;
      snapshot.bullishWickOnlyBreak = false;
      snapshot.bearishWickOnlyBreak = false;
      snapshot.bullishBOS = false;
      snapshot.bearishBOS = false;
      ArrayResize(swings, 0);

      bool havePreviousHigh = false;
      bool havePreviousLow = false;
      double previousHigh = 0.0;
      double previousLow = 0.0;

      // Iterate from oldest to newest. A candidate is only tested after all
      // right-hand bars are completed and present in this as-of data window.
      for(int candidate = analysisBars - 1 - m_leftBars;
          candidate >= m_rightBars;
          candidate--)
        {
         if(IsSwingHigh(rates, candidate, analysisBars))
           {
            MarketSwing swing;
            swing.timeframe = timeframe;
            swing.type = MARKET_SWING_HIGH;
            swing.classification = havePreviousHigh ?
                                   ClassifyHigh(rates[candidate].high, previousHigh) :
                                   MARKET_SWING_UNCLASSIFIED;
            swing.pivotTime = rates[candidate].time;
            swing.confirmationBarTime = rates[candidate - m_rightBars].time;
            swing.pivotShift = asOfShift + candidate;
            swing.confirmationShift = asOfShift + candidate - m_rightBars;
            swing.price = rates[candidate].high;
            int swingCount = ArraySize(swings);
            if(ArrayResize(swings, swingCount + 1) != swingCount + 1)
               return ReportAnalysisError(timeframe, "swing_storage_failed",
                                          "Unable to allocate swing result storage.", logger);
            swings[swingCount] = swing;
            LogSwingOnce(swing, logger);
            previousHigh = swing.price;
            havePreviousHigh = true;
            snapshot.lastHighClass = swing.classification;
            snapshot.lastHighPrice = swing.price;
            snapshot.confirmedHighCount++;

            // A swing confirmed on the decision candle itself cannot be the
            // prior BOS reference for that candle.
            if(swing.confirmationShift > asOfShift)
               snapshot.bosHighReference = swing.price;
           }

         if(IsSwingLow(rates, candidate, analysisBars))
           {
            MarketSwing swing;
            swing.timeframe = timeframe;
            swing.type = MARKET_SWING_LOW;
            swing.classification = havePreviousLow ?
                                   ClassifyLow(rates[candidate].low, previousLow) :
                                   MARKET_SWING_UNCLASSIFIED;
            swing.pivotTime = rates[candidate].time;
            swing.confirmationBarTime = rates[candidate - m_rightBars].time;
            swing.pivotShift = asOfShift + candidate;
            swing.confirmationShift = asOfShift + candidate - m_rightBars;
            swing.price = rates[candidate].low;
            int swingCount = ArraySize(swings);
            if(ArrayResize(swings, swingCount + 1) != swingCount + 1)
               return ReportAnalysisError(timeframe, "swing_storage_failed",
                                          "Unable to allocate swing result storage.", logger);
            swings[swingCount] = swing;
            LogSwingOnce(swing, logger);
            previousLow = swing.price;
            havePreviousLow = true;
            snapshot.lastLowClass = swing.classification;
            snapshot.lastLowPrice = swing.price;
            snapshot.confirmedLowCount++;

            if(swing.confirmationShift > asOfShift)
               snapshot.bosLowReference = swing.price;
           }
        }

      ClassifyTrend(snapshot);
      int timeframeIndex = TimeframeIndex(timeframe);
      if(snapshot.bosHighReference > 0.0 && snapshot.bosLowReference > 0.0)
         m_lastErrorEvent[timeframeIndex] = "";
      if(m_lastSnapshotBar[timeframeIndex] != snapshot.decisionBarTime)
        {
         logger.Log(EA_LOG_INFO, "market_structure", "structure_snapshot",
                    StringFormat("symbol=%s; timeframe=%s; decision_bar=%s; trend=%s; highs=%d; lows=%d; latest_high=%s; latest_low=%s",
                                 m_symbol, EnumToString(timeframe),
                                 TimeToString(snapshot.decisionBarTime, TIME_DATE | TIME_MINUTES),
                                 TrendName(snapshot.trend), snapshot.confirmedHighCount,
                                 snapshot.confirmedLowCount,
                                 SwingClassName(snapshot.lastHighClass),
                                 SwingClassName(snapshot.lastLowClass)));
         m_lastSnapshotBar[timeframeIndex] = snapshot.decisionBarTime;
        }

      if(!EvaluateBreaks(rates, analysisBars, snapshot, logger))
         return false;
      return true;
     }

   // The module is implemented even when callers leave BOS unselected.
   bool IsImplemented() const
     {
      return true;
     }
  };

#endif
