#property strict
#property script_show_inputs
#property description "Runtime integration checks for the DailyBias module"

#include "..\Include\DailyBias.mqh"

input string InpIntegrationSymbol = "EURUSD";

const int DATA_HISTORY_BARS = 120;
const int ANALYSIS_HISTORY_BARS = 80;
const int HISTORICAL_AS_OF_SHIFT = 10;
const int SHORT_HISTORY_BARS = 5;
const int SHORT_ANALYSIS_BARS = 10;
const int DATA_REFRESH_ATTEMPTS = 20;
const int DATA_REFRESH_DELAY_MS = 250;

void RecordCheck(const bool passed,
                 const string name,
                 int &passedCount,
                 int &failedCount)
  {
   PrintFormat("INTEGRATION ASSERT | %s | result=%s",
               name, passed ? "PASS" : "FAIL");
   if(passed)
      passedCount++;
   else
      failedCount++;
  }

bool WaitForDailyHistory(CMarketDataManager &data,
                         const int requiredBars,
                         CTradeLogger &logger)
  {
   for(int attempt = 0; attempt < DATA_REFRESH_ATTEMPTS; attempt++)
     {
      if(data.IsHistoryAvailable(PERIOD_D1, requiredBars))
         return true;
      data.Refresh(logger);
      Sleep(DATA_REFRESH_DELAY_MS);
     }
   return data.IsHistoryAvailable(PERIOD_D1, requiredBars);
  }

int OnStart()
  {
   Print("DAILYBIAS INTEGRATION: OnStart entered");
   CTradeLogger logger;
   int passedCount = 0;
   int failedCount = 0;
   int skippedCount = 0;

   string symbol = InpIntegrationSymbol;
   StringTrimLeft(symbol);
   StringTrimRight(symbol);
   if(StringLen(symbol) == 0)
     {
      Print("INTEGRATION FATAL | test symbol is empty");
      return 10;
     }

   PrintFormat("DAILYBIAS INTEGRATION: symbol=%s; data_history=%d; analysis_history=%d; as_of_shift=%d",
               symbol, DATA_HISTORY_BARS, ANALYSIS_HISTORY_BARS,
               HISTORICAL_AS_OF_SHIFT);

   DailyBiasConfig config;
   CDailyBias bias;
   bias.SetDefaultConfig(config);
   config.analysisBars = ANALYSIS_HISTORY_BARS;

   CDailyBias invalidBias;
   DailyBiasConfig invalidConfig;
   invalidBias.SetDefaultConfig(invalidConfig);
   invalidConfig.sweepTolerancePoints = -1.0;
   bool invalidConfigAccepted =
      invalidBias.Configure(symbol, invalidConfig, logger);
   RecordCheck(!invalidConfigAccepted,
               "negative sweep tolerance rejected by Configure",
               passedCount, failedCount);

   bool configured = bias.Configure(symbol, config, logger);
   RecordCheck(configured && bias.IsConfiguredFor(symbol),
               "DailyBias configured for requested symbol",
               passedCount, failedCount);
   if(!configured)
     {
      PrintFormat("INTEGRATION FATAL | DailyBias Configure failed for %s", symbol);
      PrintFormat("DAILYBIAS INTEGRATION SUMMARY | passed=%d; failed=%d; skipped=%d",
                  passedCount, failedCount, skippedCount);
      return 11;
     }

   CMarketDataManager data;
   bool dataInitialized = data.Initialize(symbol, DATA_HISTORY_BARS, logger);
   RecordCheck(dataInitialized && data.Symbol() == symbol,
               "multi-timeframe data manager initialized for symbol",
               passedCount, failedCount);
   if(!dataInitialized)
     {
      PrintFormat("INTEGRATION FATAL | data manager initialization failed for %s", symbol);
      PrintFormat("DAILYBIAS INTEGRATION SUMMARY | passed=%d; failed=%d; skipped=%d",
                  passedCount, failedCount, skippedCount);
      return 12;
     }

   bool dailyHistoryReady =
      WaitForDailyHistory(data, DATA_HISTORY_BARS, logger);
   RecordCheck(dailyHistoryReady,
               "completed D1 history available in data manager",
               passedCount, failedCount);
   if(!dailyHistoryReady)
     {
      PrintFormat("INTEGRATION FATAL | D1 history unavailable; requested=%d",
                  DATA_HISTORY_BARS);
      PrintFormat("DAILYBIAS INTEGRATION SUMMARY | passed=%d; failed=%d; skipped=%d",
                  passedCount, failedCount, skippedCount);
      return 13;
     }

   double point = 0.0;
   bool pointAvailable =
      SymbolInfoDouble(symbol, SYMBOL_POINT, point) && point > 0.0;
   RecordCheck(pointAvailable, "symbol point size available",
               passedCount, failedCount);
   if(!pointAvailable)
     {
      PrintFormat("INTEGRATION FATAL | point size unavailable for %s", symbol);
      PrintFormat("DAILYBIAS INTEGRATION SUMMARY | passed=%d; failed=%d; skipped=%d",
                  passedCount, failedCount, skippedCount);
      return 14;
     }

   MqlRates latestCompleted;
   bool latestCandleAvailable =
      data.GetCompletedCandle(PERIOD_D1, 0, latestCompleted);
   datetime latestClosedTime = data.LatestClosedBarTime(PERIOD_D1);
   bool completedCandleValid =
      latestCandleAvailable &&
      latestCompleted.time > 0 &&
      latestCompleted.time == latestClosedTime;
   RecordCheck(completedCandleValid,
               "latest completed D1 candle agrees with cached close timestamp",
               passedCount, failedCount);
   if(completedCandleValid)
     {
      datetime currentD1Open = iTime(symbol, PERIOD_D1, 0);
      if(currentD1Open > 0)
         RecordCheck(latestCompleted.time < currentD1Open,
                     "returned D1 candle precedes the current D1 bar",
                     passedCount, failedCount);
      else
        {
         Print("INTEGRATION SKIP | current D1 open time unavailable for extra completion check");
         skippedCount++;
        }
     }

   MqlRates previousD1;
   bool previousCandleAvailable =
      data.GetCompletedCandle(PERIOD_D1, 1, previousD1);
   RecordCheck(previousCandleAvailable && previousD1.time > 0,
               "previous completed D1 candle available",
               passedCount, failedCount);
   if(!previousCandleAvailable)
     {
      Print("INTEGRATION FATAL | prior D1 candle unavailable");
      PrintFormat("DAILYBIAS INTEGRATION SUMMARY | passed=%d; failed=%d; skipped=%d",
                  passedCount, failedCount, skippedCount);
      return 15;
     }

   bool latestAnalysisSucceeded = bias.Analyze(data, 0, logger);
   RecordCheck(latestAnalysisSucceeded,
               "DailyBias latest completed D1 analysis succeeds",
               passedCount, failedCount);

   DailyBiasSnapshot latestSnapshot;
   bool latestSnapshotAvailable = bias.GetBiasSnapshot(latestSnapshot);
   RecordCheck(latestSnapshotAvailable,
               "DailyBias snapshot available after analysis",
               passedCount, failedCount);
   if(latestAnalysisSucceeded && latestSnapshotAvailable)
     {
      double pdh = 0.0;
      double pdl = 0.0;
      bool pdhAvailable = bias.GetPreviousDayHigh(pdh);
      bool pdlAvailable = bias.GetPreviousDayLow(pdl);
      bool previousDayLevelsMatch =
         pdhAvailable && pdlAvailable &&
         MathAbs(pdh - previousD1.high) <= point * 0.1 &&
         MathAbs(pdl - previousD1.low) <= point * 0.1 &&
         pdh >= pdl;
      RecordCheck(previousDayLevelsMatch,
                  "PDH/PDL match previous broker D1 candle high/low",
                  passedCount, failedCount);

      RecordCheck(latestSnapshot.symbol == symbol &&
                  latestSnapshot.decisionBarTime == latestCompleted.time &&
                  latestSnapshot.structure.timeframe == PERIOD_D1 &&
                  latestSnapshot.structure.decisionBarTime == latestCompleted.time,
                  "latest bias and structure snapshot timestamps align with completed D1 candle",
                  passedCount, failedCount);

      DAILY_BIAS_DIRECTION latestBias = bias.GetDailyBias();
      bool validBiasValue =
         latestBias >= DAILY_BIAS_UNDETERMINED &&
         latestBias <= DAILY_BIAS_BEARISH &&
         latestBias == latestSnapshot.direction;
      RecordCheck(validBiasValue,
                  "GetDailyBias agrees with snapshot and returns a defined enum",
                  passedCount, failedCount);

      DailyLiquidityTarget targets[];
      bool targetsAvailable = bias.GetLiquidityTargets(targets);
      bool hasPdhTarget = false;
      bool hasPdlTarget = false;
      bool targetsWellFormed = targetsAvailable;
      for(int i = 0; i < ArraySize(targets); i++)
        {
         if(targets[i].targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH)
            hasPdhTarget = true;
         if(targets[i].targetType == DAILY_TARGET_PREVIOUS_DAY_LOW)
            hasPdlTarget = true;
         if(targets[i].price <= 0.0 ||
            targets[i].sourceTimeframe != PERIOD_D1 ||
            targets[i].identificationTimestamp <= 0)
            targetsWellFormed = false;
        }
      RecordCheck(targetsAvailable && ArraySize(targets) >= 2 &&
                  hasPdhTarget && hasPdlTarget && targetsWellFormed,
                  "liquidity targets include valid PDH and PDL references",
                  passedCount, failedCount);

      RecordCheck(!latestSnapshot.hasSelectedTarget &&
                  latestSnapshot.selectedTarget.targetType ==
                  DAILY_TARGET_UNDETERMINED,
                  "default unselected DOL policy leaves selected target undetermined",
                  passedCount, failedCount);

      PrintFormat("MARKET OBSERVATION | symbol=%s; D1_time=%s; bias=%d; trend=%d; confirmed_highs=%d; confirmed_lows=%d; structure_last_high=%d; structure_last_low=%d; PDH=%.*f; PDL=%.*f; previous_range=%.*f; target_count=%d; selected_target=%s",
                  symbol,
                  TimeToString(latestSnapshot.decisionBarTime,
                               TIME_DATE | TIME_MINUTES),
                  (int)latestSnapshot.direction,
                  (int)latestSnapshot.structure.trend,
                  latestSnapshot.structure.confirmedHighCount,
                  latestSnapshot.structure.confirmedLowCount,
                  (int)latestSnapshot.structure.lastHighClass,
                  (int)latestSnapshot.structure.lastLowClass,
                  (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS), pdh,
                  (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS), pdl,
                  (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS),
                  latestSnapshot.previousDayRange,
                  ArraySize(targets),
                  latestSnapshot.hasSelectedTarget ? "true" : "false");
      PrintFormat("MANUAL REVIEW ONLY | market bias/trend and swing observations above describe broker history; no expected direction is asserted.");
     }
   else
     {
      Print("INTEGRATION SKIP | PDH/PDL, structure and target checks require a successful latest analysis and snapshot");
      skippedCount += 5;
     }

   MqlRates historicalDecision;
   MqlRates historicalPreviousDay;
   bool historicalCandlesAvailable =
      data.GetCompletedCandle(PERIOD_D1, HISTORICAL_AS_OF_SHIFT,
                              historicalDecision) &&
      data.GetCompletedCandle(PERIOD_D1, HISTORICAL_AS_OF_SHIFT + 1,
                              historicalPreviousDay);
   RecordCheck(historicalCandlesAvailable,
               "historical as-of and preceding D1 candles available",
               passedCount, failedCount);
   if(historicalCandlesAvailable)
     {
      bool historicalAnalysisSucceeded =
         bias.Analyze(data, HISTORICAL_AS_OF_SHIFT, logger);
      RecordCheck(historicalAnalysisSucceeded,
                  "historical as-of DailyBias analysis succeeds",
                  passedCount, failedCount);
      DailyBiasSnapshot historicalSnapshot;
      bool historicalSnapshotAvailable =
         bias.GetBiasSnapshot(historicalSnapshot);
      RecordCheck(historicalSnapshotAvailable &&
                  historicalSnapshot.decisionBarTime == historicalDecision.time &&
                  historicalSnapshot.structure.decisionBarTime ==
                  historicalDecision.time,
                  "historical snapshot timestamp matches requested completed candle",
                  passedCount, failedCount);
      if(historicalAnalysisSucceeded && historicalSnapshotAvailable)
        {
         bool historicalLevelsMatch =
            MathAbs(historicalSnapshot.previousDayHigh -
                    historicalPreviousDay.high) <= point * 0.1 &&
            MathAbs(historicalSnapshot.previousDayLow -
                    historicalPreviousDay.low) <= point * 0.1;
         RecordCheck(historicalLevelsMatch,
                     "historical PDH/PDL use only the preceding as-of D1 candle",
                     passedCount, failedCount);
         PrintFormat("HISTORICAL OBSERVATION | symbol=%s; as_of_shift=%d; decision_time=%s; prior_D1_time=%s; bias=%d; trend=%d",
                     symbol, HISTORICAL_AS_OF_SHIFT,
                     TimeToString(historicalSnapshot.decisionBarTime,
                                  TIME_DATE | TIME_MINUTES),
                     TimeToString(historicalPreviousDay.time,
                                  TIME_DATE | TIME_MINUTES),
                     (int)historicalSnapshot.direction,
                     (int)historicalSnapshot.structure.trend);
        }
     }
   else
     {
      Print("INTEGRATION SKIP | required historical as-of D1 candles unavailable");
      skippedCount += 3;
     }

   CMarketDataManager shortData;
   bool shortDataInitialized =
      shortData.Initialize(symbol, SHORT_HISTORY_BARS, logger);
   RecordCheck(shortDataInitialized,
               "short-history data manager initialization succeeds",
               passedCount, failedCount);
   if(shortDataInitialized &&
      WaitForDailyHistory(shortData, SHORT_HISTORY_BARS, logger))
     {
      DailyBiasConfig shortConfig;
      CDailyBias shortBias;
      shortBias.SetDefaultConfig(shortConfig);
      shortConfig.analysisBars = SHORT_ANALYSIS_BARS;
      bool shortBiasConfigured =
         shortBias.Configure(symbol, shortConfig, logger);
      RecordCheck(shortBiasConfigured,
                  "short-history bias engine configuration succeeds",
                  passedCount, failedCount);

      if(shortBiasConfigured)
        {
         bool shortAnalysisSucceeded =
            shortBias.Analyze(shortData, 0, logger);
         RecordCheck(!shortAnalysisSucceeded,
                     "analysis rejects request exceeding cached D1 history",
                     passedCount, failedCount);
        }
     }
   else
     {
      Print("INTEGRATION SKIP | insufficient-history scenario could not establish a synchronized short D1 cache");
      skippedCount++;
     }

   PrintFormat("DAILYBIAS INTEGRATION SUMMARY | symbol=%s; passed=%d; failed=%d; skipped=%d",
               symbol, passedCount, failedCount, skippedCount);
   return (failedCount == 0) ? 0 : 1;
  }
