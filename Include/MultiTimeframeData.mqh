#ifndef MULTI_TIMEFRAME_DATA_MQH
#define MULTI_TIMEFRAME_DATA_MQH

#include "TradeLogger.mqh"

// One buffer owns the history cache for one symbol/timeframe pair.
class CTimeframeBuffer
  {
private:
   string         m_symbol;
   ENUM_TIMEFRAMES m_timeframe;
   int            m_requestedBars;
   datetime       m_lastClosedBar;
   bool           m_configured;
   bool           m_snapshotValid;
   bool           m_dataErrorReported;
   MqlRates       m_rates[];

   bool IsSupportedTimeframe(const ENUM_TIMEFRAMES timeframe) const
     {
      return (timeframe == PERIOD_D1 || timeframe == PERIOD_H4 ||
              timeframe == PERIOD_H1 || timeframe == PERIOD_M15);
     }

   bool ReportDataError(CTradeLogger &logger,
                        const string eventName,
                        const string details)
     {
      m_snapshotValid = false;
      if(!m_dataErrorReported)
         logger.Log(EA_LOG_WARNING, "data", eventName, details);
      m_dataErrorReported = true;
      return false;
     }

   bool IsValidRate(const MqlRates &rate) const
     {
      if(rate.time <= 0 ||
         !MathIsValidNumber(rate.open) ||
         !MathIsValidNumber(rate.high) ||
         !MathIsValidNumber(rate.low) ||
         !MathIsValidNumber(rate.close))
         return false;

      return (rate.high >= rate.low &&
              rate.open >= rate.low && rate.open <= rate.high &&
              rate.close >= rate.low && rate.close <= rate.high);
     }

   bool ValidateSnapshot() const
     {
      int count = ArraySize(m_rates);
      if(count != m_requestedBars)
         return false;

      for(int i = 0; i < count; i++)
        {
         if(!IsValidRate(m_rates[i]))
            return false;
         // Series arrays are newest-first. Trading-session gaps are valid.
         if(i > 0 && m_rates[i].time >= m_rates[i - 1].time)
            return false;
        }
      return true;
     }

public:
   CTimeframeBuffer()
     {
      m_symbol = "";
      m_timeframe = PERIOD_CURRENT;
      m_requestedBars = 0;
      m_lastClosedBar = 0;
      m_configured = false;
      m_snapshotValid = false;
      m_dataErrorReported = false;
     }

   // Configure one independent symbol/timeframe history cache.
   bool Configure(const string symbol,
                  const ENUM_TIMEFRAMES timeframe,
                  const int requestedBars,
                  CTradeLogger &logger)
     {
      if(StringLen(symbol) == 0)
        {
         logger.Log(EA_LOG_ERROR, "data", "invalid_symbol", "Symbol cannot be empty.");
         return false;
        }
      if(!IsSupportedTimeframe(timeframe))
        {
         logger.Log(EA_LOG_ERROR, "data", "unsupported_timeframe",
                    StringFormat("Only D1, H4, H1, and M15 are supported; requested=%s",
                                 EnumToString(timeframe)));
         return false;
        }
      if(requestedBars < 1)
        {
         logger.Log(EA_LOG_ERROR, "data", "invalid_history_size",
                    "Requested completed-candle count must be at least one.");
         return false;
        }

      long exists = 0;
      if(!SymbolInfoInteger(symbol, SYMBOL_EXIST, exists) || exists == 0 ||
         !SymbolSelect(symbol, true))
        {
         logger.Log(EA_LOG_ERROR, "data", "invalid_symbol",
                    StringFormat("Symbol does not exist or cannot be selected: %s", symbol));
         return false;
        }

      m_symbol = symbol;
      m_timeframe = timeframe;
      m_requestedBars = requestedBars;
      m_lastClosedBar = 0;
      m_snapshotValid = false;
      m_dataErrorReported = false;
      m_configured = true;
      ArraySetAsSeries(m_rates, true);
      return true;
     }

   // Refresh the cache using shift 1 onward; shift 0 (the forming bar) is excluded.
   bool Refresh(CTradeLogger &logger)
     {
      if(!m_configured)
         return ReportDataError(logger, "buffer_not_configured",
                                "Configure the symbol/timeframe buffer before refreshing.");

      long exists = 0;
      if(!SymbolInfoInteger(m_symbol, SYMBOL_EXIST, exists) || exists == 0)
         return ReportDataError(logger, "invalid_symbol",
                                StringFormat("Symbol is no longer available: %s", m_symbol));

      datetime closedBarTime = iTime(m_symbol, m_timeframe, 1);
      if(closedBarTime == 0)
         return ReportDataError(logger, "closed_bar_unavailable",
                                StringFormat("symbol=%s; timeframe=%s; error=%d",
                                             m_symbol, EnumToString(m_timeframe), GetLastError()));

      long synchronized = 0;
      if(!SeriesInfoInteger(m_symbol, m_timeframe, SERIES_SYNCHRONIZED, synchronized) ||
         synchronized == 0)
        {
         // Request the history while the terminal synchronizes this series.
         ArraySetAsSeries(m_rates, true);
         CopyRates(m_symbol, m_timeframe, 1, m_requestedBars, m_rates);
         return ReportDataError(logger, "series_not_synchronized",
                                StringFormat("symbol=%s; timeframe=%s; retrying on next refresh",
                                             m_symbol, EnumToString(m_timeframe)));
        }

      int availableBars = Bars(m_symbol, m_timeframe);
      if(availableBars < m_requestedBars + 1)
        {
         ArraySetAsSeries(m_rates, true);
         int partialCount = CopyRates(m_symbol, m_timeframe, 1, m_requestedBars, m_rates);
         return ReportDataError(logger, "insufficient_history",
                                StringFormat("symbol=%s; timeframe=%s; required_completed=%d; available_total=%d; copied=%d",
                                             m_symbol, EnumToString(m_timeframe),
                                             m_requestedBars, availableBars, partialCount));
        }

      if(m_snapshotValid && closedBarTime == m_lastClosedBar)
         return true;

      ArraySetAsSeries(m_rates, true);
      ResetLastError();
      int copied = CopyRates(m_symbol, m_timeframe, 1, m_requestedBars, m_rates);
      int copyError = GetLastError();
      if(copied != m_requestedBars)
         return ReportDataError(logger, "rates_unavailable",
                                StringFormat("symbol=%s; timeframe=%s; required=%d; copied=%d; error=%d",
                                             m_symbol, EnumToString(m_timeframe),
                                             m_requestedBars, copied, copyError));

      datetime confirmedClosedBar = iTime(m_symbol, m_timeframe, 1);
      if(confirmedClosedBar == 0 || m_rates[0].time != confirmedClosedBar)
         return ReportDataError(logger, "rates_changed_during_copy",
                                StringFormat("symbol=%s; timeframe=%s; copied_newest=%s; current_newest=%s",
                                             m_symbol, EnumToString(m_timeframe),
                                             TimeToString(m_rates[0].time, TIME_DATE | TIME_MINUTES),
                                             TimeToString(confirmedClosedBar, TIME_DATE | TIME_MINUTES)));

      if(!ValidateSnapshot())
         return ReportDataError(logger, "invalid_history_snapshot",
                                StringFormat("symbol=%s; timeframe=%s; count=%d",
                                             m_symbol, EnumToString(m_timeframe), copied));

      bool recovered = m_dataErrorReported;
      m_lastClosedBar = confirmedClosedBar;
      m_snapshotValid = true;
      m_dataErrorReported = false;
      if(recovered)
         logger.Log(EA_LOG_INFO, "data", "history_synchronized",
                    StringFormat("symbol=%s; timeframe=%s; bars=%d",
                                 m_symbol, EnumToString(m_timeframe), copied));
      logger.Log(EA_LOG_INFO, "data", "snapshot_updated",
                 StringFormat("symbol=%s; timeframe=%s; newest_completed=%s; bars=%d",
                              m_symbol, EnumToString(m_timeframe),
                              TimeToString(m_lastClosedBar, TIME_DATE | TIME_MINUTES), copied));
      return true;
     }

   // Copy completed candles, where shift 0 means the most recent closed candle.
   bool GetCompletedCandles(const int startShift,
                            const int count,
                            MqlRates &destination[])
     {
      if(!m_snapshotValid || startShift < 0 || count < 1 ||
         startShift + count > ArraySize(m_rates))
         return false;

      if(ArrayResize(destination, count) != count)
         return false;
      ArraySetAsSeries(destination, true);
      for(int i = 0; i < count; i++)
         destination[i] = m_rates[startShift + i];
      return true;
     }

   // Read a completed candle by shift: 0 is newest, 1 is the preceding candle.
   bool GetCompletedCandle(const int shift, MqlRates &candle)
     {
      if(!m_snapshotValid || shift < 0 || shift >= ArraySize(m_rates))
         return false;
      candle = m_rates[shift];
      return true;
     }

   bool GetOpen(const int shift, double &value)
     {
      MqlRates candle;
      if(!GetCompletedCandle(shift, candle))
         return false;
      value = candle.open;
      return true;
     }

   bool GetHigh(const int shift, double &value)
     {
      MqlRates candle;
      if(!GetCompletedCandle(shift, candle))
         return false;
      value = candle.high;
      return true;
     }

   bool GetLow(const int shift, double &value)
     {
      MqlRates candle;
      if(!GetCompletedCandle(shift, candle))
         return false;
      value = candle.low;
      return true;
     }

   bool GetClose(const int shift, double &value)
     {
      MqlRates candle;
      if(!GetCompletedCandle(shift, candle))
         return false;
      value = candle.close;
      return true;
     }

   bool GetTimestamp(const int shift, datetime &value)
     {
      MqlRates candle;
      if(!GetCompletedCandle(shift, candle))
         return false;
      value = candle.time;
      return true;
     }

   // Reports a newer completed-bar timestamp without changing caller state.
   bool IsNewCandle(const datetime lastObservedClosedBar,
                    bool &isNew,
                    CTradeLogger &logger)
     {
      isNew = false;
      if(!m_configured || lastObservedClosedBar < 0)
         return ReportDataError(logger, "new_candle_check_invalid",
                                "Buffer is not configured or the observed timestamp is invalid.");

      long synchronized = 0;
      if(!SeriesInfoInteger(m_symbol, m_timeframe, SERIES_SYNCHRONIZED, synchronized) ||
         synchronized == 0)
         return ReportDataError(logger, "new_candle_series_not_synchronized",
                                StringFormat("symbol=%s; timeframe=%s",
                                             m_symbol, EnumToString(m_timeframe)));

      datetime currentClosedBar = iTime(m_symbol, m_timeframe, 1);
      if(currentClosedBar == 0)
         return ReportDataError(logger, "new_candle_time_unavailable",
                                StringFormat("symbol=%s; timeframe=%s; error=%d",
                                             m_symbol, EnumToString(m_timeframe), GetLastError()));
      isNew = (lastObservedClosedBar > 0 && currentClosedBar > lastObservedClosedBar);
      return true;
     }

   bool IsHistoryAvailable(const int minimumCompletedBars) const
     {
      return (minimumCompletedBars > 0 && m_snapshotValid &&
              ArraySize(m_rates) >= minimumCompletedBars);
     }

   int CompletedCandleCount() const
     {
      if(!m_snapshotValid)
         return 0;
      return ArraySize(m_rates);
     }

   datetime LatestClosedBarTime() const
     {
      if(!m_snapshotValid)
         return 0;
      return m_lastClosedBar;
     }

   string Symbol() const
     {
      return m_symbol;
     }

   ENUM_TIMEFRAMES Timeframe() const
     {
      return m_timeframe;
     }
  };

// A manager instance owns four independent timeframe caches for one symbol.
// Create one manager per symbol when analysing multiple instruments.
class CMarketDataManager
  {
private:
   string           m_symbol;
   CTimeframeBuffer m_daily;
   CTimeframeBuffer m_h4;
   CTimeframeBuffer m_h1;
   CTimeframeBuffer m_m15;
   bool             m_initialized;

   CTimeframeBuffer *BufferFor(const ENUM_TIMEFRAMES timeframe)
     {
      switch(timeframe)
        {
         case PERIOD_D1:  return GetPointer(m_daily);
         case PERIOD_H4:  return GetPointer(m_h4);
         case PERIOD_H1:  return GetPointer(m_h1);
         case PERIOD_M15: return GetPointer(m_m15);
         default:         return NULL;
        }
     }

public:
   CMarketDataManager()
     {
      m_symbol = "";
      m_initialized = false;
     }

   bool Initialize(const string symbol,
                   const int requestedBars,
                   CTradeLogger &logger)
     {
      m_initialized = false;
      if(StringLen(symbol) == 0 || requestedBars < 1)
        {
         logger.Log(EA_LOG_ERROR, "data", "invalid_configuration",
                    "A symbol and at least one requested candle are required.");
         return false;
        }

      m_symbol = symbol;
      if(!m_daily.Configure(m_symbol, PERIOD_D1, requestedBars, logger) ||
         !m_h4.Configure(m_symbol, PERIOD_H4, requestedBars, logger) ||
         !m_h1.Configure(m_symbol, PERIOD_H1, requestedBars, logger) ||
         !m_m15.Configure(m_symbol, PERIOD_M15, requestedBars, logger))
         return false;

      m_initialized = true;
      // History may still be downloading; later timer calls retry without
      // treating a temporary synchronization delay as an invalid setup.
      Refresh(logger);
      return true;
     }

   bool Refresh(CTradeLogger &logger)
     {
      if(!m_initialized)
         return false;

      bool dailyReady = m_daily.Refresh(logger);
      bool h4Ready = m_h4.Refresh(logger);
      bool h1Ready = m_h1.Refresh(logger);
      bool m15Ready = m_m15.Refresh(logger);
      return (dailyReady && h4Ready && h1Ready && m15Ready);
     }

   bool GetCompletedCandles(const ENUM_TIMEFRAMES timeframe,
                            const int startShift,
                            const int count,
                            MqlRates &destination[])
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetCompletedCandles(startShift, count, destination);
     }

   bool GetCompletedCandle(const ENUM_TIMEFRAMES timeframe,
                           const int shift,
                           MqlRates &candle)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetCompletedCandle(shift, candle);
     }

   bool GetOpen(const ENUM_TIMEFRAMES timeframe, const int shift, double &value)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetOpen(shift, value);
     }

   bool GetHigh(const ENUM_TIMEFRAMES timeframe, const int shift, double &value)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetHigh(shift, value);
     }

   bool GetLow(const ENUM_TIMEFRAMES timeframe, const int shift, double &value)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetLow(shift, value);
     }

   bool GetClose(const ENUM_TIMEFRAMES timeframe, const int shift, double &value)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetClose(shift, value);
     }

   bool GetTimestamp(const ENUM_TIMEFRAMES timeframe, const int shift, datetime &value)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.GetTimestamp(shift, value);
     }

   bool IsNewCandle(const ENUM_TIMEFRAMES timeframe,
                    const datetime lastObservedClosedBar,
                    bool &isNew,
                    CTradeLogger &logger)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
        {
         isNew = false;
         logger.Log(EA_LOG_ERROR, "data", "new_candle_check_unsupported_timeframe",
                    EnumToString(timeframe));
         return false;
        }
      return buffer.IsNewCandle(lastObservedClosedBar, isNew, logger);
     }

   bool IsHistoryAvailable(const ENUM_TIMEFRAMES timeframe,
                           const int minimumCompletedBars)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return false;
      return buffer.IsHistoryAvailable(minimumCompletedBars);
     }

   datetime LatestClosedBarTime(const ENUM_TIMEFRAMES timeframe)
     {
      CTimeframeBuffer *buffer = BufferFor(timeframe);
      if(CheckPointer(buffer) != POINTER_DYNAMIC)
         return 0;
      return buffer.LatestClosedBarTime();
     }

   string Symbol() const
     {
      return m_symbol;
     }
  };

#endif
