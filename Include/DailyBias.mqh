#ifndef DAILY_BIAS_MQH
#define DAILY_BIAS_MQH

#include "MarketStructure.mqh"

enum DAILY_BIAS_DIRECTION
  {
   DAILY_BIAS_UNDETERMINED = 0,
   DAILY_BIAS_NEUTRAL,
   DAILY_BIAS_BULLISH,
   DAILY_BIAS_BEARISH
  };

enum DAILY_LIQUIDITY_TARGET_TYPE
  {
   DAILY_TARGET_PREVIOUS_DAY_HIGH = 0,
   DAILY_TARGET_PREVIOUS_DAY_LOW,
   DAILY_TARGET_SWING_HIGH,
   DAILY_TARGET_SWING_LOW,
   DAILY_TARGET_UNDETERMINED
  };

enum DAILY_DOL_POLICY
  {
   DAILY_DOL_UNSELECTED = 0,
   DAILY_DOL_PREVIOUS_DAY_HIGH,
   DAILY_DOL_PREVIOUS_DAY_LOW,
   DAILY_DOL_LATEST_UNTOUCHED_SWING_HIGH,
   DAILY_DOL_LATEST_UNTOUCHED_SWING_LOW,
   DAILY_DOL_NEAREST_UNTOUCHED_ABOVE,
   DAILY_DOL_NEAREST_UNTOUCHED_BELOW
  };

enum DAILY_SWEEP_DIRECTION_RULE
  {
   DAILY_SWEEP_DIRECTION_UNSELECTED = 0,
   DAILY_SWEEP_WICK_REJECTION,
   DAILY_SWEEP_CLOSE_CONTINUATION
  };

struct DailyBiasConfig
  {
   int                       swingLeftBars;
   int                       swingRightBars;
   int                       analysisBars;
   MARKET_BOS_METHOD         bosMethod;
   DAILY_DOL_POLICY          dolPolicy;
   DAILY_SWEEP_DIRECTION_RULE sweepDirectionRule;
   bool                      useStructureEvidence;
   bool                      useSweepEvidence;
   bool                      useDisplacementEvidence;
   bool                      useTargetEvidence;
   double                    sweepTolerancePoints;
   double                    minimumDisplacementBodyPoints;
   int                       minimumDirectionalEvidence;
  };

struct DailySweepObservation
  {
   double referencePrice;
   double wickTolerancePoints;
   bool   wickBeyond;
   bool   closeBeyond;
   bool   wickOnly;
  };

struct DailyLiquidityTarget
  {
   double                       price;
   DAILY_LIQUIDITY_TARGET_TYPE  targetType;
   ENUM_TIMEFRAMES              sourceTimeframe;
   datetime                     identificationTimestamp;
   bool                         untouched;
   bool                         reached;
   bool                         wickBeyondAtDecision;
   bool                         closeBeyondAtDecision;
   bool                         wickOnlyAtDecision;
  };

struct DailyBiasSnapshot
  {
   string                    symbol;
   datetime                  decisionBarTime;
   DAILY_BIAS_DIRECTION      direction;
   MarketStructureSnapshot   structure;
   double                    previousDayHigh;
   double                    previousDayLow;
   double                    previousDayRange;
   DailySweepObservation     previousDayHighSweep;
   DailySweepObservation     previousDayLowSweep;
   DailySweepObservation     latestSwingHighSweep;
   DailySweepObservation     latestSwingLowSweep;
   DAILY_BIAS_DIRECTION      structureEvidence;
   // These fields are interpretations governed by the configured policy.
   DAILY_BIAS_DIRECTION      sweepEvidence;
   DAILY_BIAS_DIRECTION      displacementEvidence;
   DAILY_BIAS_DIRECTION      targetEvidence;
   bool                      displacementRuleApplied;
   DAILY_BIAS_DIRECTION      sweepInterpretation;
   DAILY_BIAS_DIRECTION      displacementInterpretation;
   DAILY_BIAS_DIRECTION      targetInterpretation;
   // Raw candle-body magnitude; this is not itself a displacement signal.
   double                    displacementBodyPoints;
   double                    displacementThresholdPoints;
   double                    sweepTolerancePoints;
   DAILY_DOL_POLICY          dolPolicy;
   DAILY_SWEEP_DIRECTION_RULE sweepDirectionRule;
   bool                      structureEvidenceEnabled;
   bool                      sweepInterpretationEnabled;
   bool                      displacementInterpretationEnabled;
   bool                      targetInterpretationEnabled;
   int                       bullishEvidenceCount;
   int                       bearishEvidenceCount;
   bool                      hasSelectedTarget;
   DailyLiquidityTarget      selectedTarget;
   string                    reason;
  };

struct DailyBiasLogKey
  {
   datetime                    timestamp;
   double                      price;
   DAILY_LIQUIDITY_TARGET_TYPE targetType;
   int                         eventCode;
  };

class CDailyBias
  {
private:
   string                m_symbol;
   DailyBiasConfig       m_config;
   CMarketStructure      m_structureEngine;
   bool                  m_configured;
   bool                  m_snapshotValid;
   double                m_point;
   double                m_sweepTolerancePoints;
   DailyBiasSnapshot     m_snapshot;
   DailyLiquidityTarget m_targets[];
   DailyBiasLogKey       m_loggedEvents[];
   string                m_lastError;
   datetime              m_lastBiasLogTime;

   bool IsValidDolPolicy(const DAILY_DOL_POLICY policy) const
     {
      return (policy >= DAILY_DOL_UNSELECTED &&
              policy <= DAILY_DOL_NEAREST_UNTOUCHED_BELOW);
     }

   bool IsValidSweepRule(const DAILY_SWEEP_DIRECTION_RULE rule) const
     {
      return (rule == DAILY_SWEEP_DIRECTION_UNSELECTED ||
              rule == DAILY_SWEEP_WICK_REJECTION ||
              rule == DAILY_SWEEP_CLOSE_CONTINUATION);
     }

   bool ReportError(const string eventName,
                    const string details,
                    CTradeLogger &logger)
     {
      if(m_lastError != eventName)
         logger.Log(EA_LOG_WARNING, "daily_bias", eventName, details);
      m_lastError = eventName;
      m_snapshotValid = false;
      return false;
     }

   string DirectionName(const DAILY_BIAS_DIRECTION direction) const
     {
      switch(direction)
        {
         case DAILY_BIAS_BULLISH: return "BULLISH";
         case DAILY_BIAS_BEARISH: return "BEARISH";
         case DAILY_BIAS_NEUTRAL: return "NEUTRAL";
         default:                 return "UNDETERMINED";
        }
     }

   string TargetTypeName(const DAILY_LIQUIDITY_TARGET_TYPE targetType) const
     {
      switch(targetType)
        {
         case DAILY_TARGET_PREVIOUS_DAY_HIGH: return "PDH";
         case DAILY_TARGET_PREVIOUS_DAY_LOW:  return "PDL";
         case DAILY_TARGET_SWING_HIGH:        return "DAILY_SWING_HIGH";
         case DAILY_TARGET_SWING_LOW:         return "DAILY_SWING_LOW";
         case DAILY_TARGET_UNDETERMINED:      return "UNDETERMINED";
         default:                             return "UNKNOWN";
        }
     }

   void ResetSweep(DailySweepObservation &observation) const
     {
      observation.referencePrice = 0.0;
      observation.wickTolerancePoints = m_sweepTolerancePoints;
      observation.wickBeyond = false;
      observation.closeBeyond = false;
      observation.wickOnly = false;
     }

   void ResetTarget(DailyLiquidityTarget &target) const
     {
      target.price = 0.0;
      target.targetType = DAILY_TARGET_UNDETERMINED;
      target.sourceTimeframe = PERIOD_CURRENT;
      target.identificationTimestamp = 0;
      target.untouched = false;
      target.reached = false;
      target.wickBeyondAtDecision = false;
      target.closeBeyondAtDecision = false;
      target.wickOnlyAtDecision = false;
     }

   void DetectHighLevel(const MqlRates &candle,
                        const double level,
                        DailySweepObservation &observation) const
     {
      observation.referencePrice = level;
      observation.wickTolerancePoints = m_sweepTolerancePoints;
      observation.wickBeyond =
         (candle.high > level + m_sweepTolerancePoints * m_point);
      observation.closeBeyond = (candle.close > level);
      observation.wickOnly = (observation.wickBeyond && candle.close <= level);
     }

   void DetectLowLevel(const MqlRates &candle,
                       const double level,
                       DailySweepObservation &observation) const
     {
      observation.referencePrice = level;
      observation.wickTolerancePoints = m_sweepTolerancePoints;
      observation.wickBeyond =
         (candle.low < level - m_sweepTolerancePoints * m_point);
      observation.closeBeyond = (candle.close < level);
      observation.wickOnly = (observation.wickBeyond && candle.close >= level);
     }

   bool HasLoggedEvent(const DailyLiquidityTarget &target,
                       const int eventCode) const
     {
      for(int i = 0; i < ArraySize(m_loggedEvents); i++)
         if(m_loggedEvents[i].timestamp == target.identificationTimestamp &&
            m_loggedEvents[i].targetType == target.targetType &&
            m_loggedEvents[i].eventCode == eventCode &&
            MathAbs(m_loggedEvents[i].price - target.price) <= m_point * 0.5)
            return true;
      return false;
     }

   void LogTargetEvent(const DailyLiquidityTarget &target,
                       const int eventCode,
                       const string eventName,
                       CTradeLogger &logger)
     {
      if(HasLoggedEvent(target, eventCode))
         return;

      int size = ArraySize(m_loggedEvents);
      if(ArrayResize(m_loggedEvents, size + 1) != size + 1)
        {
         logger.Log(EA_LOG_ERROR, "daily_bias", "event_log_storage_failed",
                    "Could not retain liquidity event log state.");
         return;
        }
      m_loggedEvents[size].timestamp = target.identificationTimestamp;
      m_loggedEvents[size].price = target.price;
      m_loggedEvents[size].targetType = target.targetType;
      m_loggedEvents[size].eventCode = eventCode;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      logger.Log(EA_LOG_INFO, "daily_bias", eventName,
              StringFormat("symbol=%s; target_type=%s; price=%.*f; identified_at=%s; untouched=%s; reached=%s; wick_beyond=%s; close_beyond=%s; sweep_tolerance_points=%.2f",
                              m_symbol, TargetTypeName(target.targetType), digits,
                              target.price,
                              TimeToString(target.identificationTimestamp,
                                           TIME_DATE | TIME_MINUTES),
                              target.untouched ? "true" : "false",
                              target.reached ? "true" : "false",
                              target.wickBeyondAtDecision ? "true" : "false",
                              target.closeBeyondAtDecision ? "true" : "false",
                              m_sweepTolerancePoints));
     }

   bool WasTargetReached(const DAILY_LIQUIDITY_TARGET_TYPE targetType,
                         const double price,
                         const int firstAvailableShift,
                         const MqlRates &history[],
                         const int historyCount) const
     {
      int endIndex = firstAvailableShift;
      if(endIndex < 0 || endIndex >= historyCount)
         return false;

      bool isHighTarget = (targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH ||
                           targetType == DAILY_TARGET_SWING_HIGH);
      for(int i = 0; i <= endIndex; i++)
        {
         if(isHighTarget && history[i].high >= price - m_point * 0.5)
            return true;
         if(!isHighTarget && history[i].low <= price + m_point * 0.5)
            return true;
        }
      return false;
     }

   bool AddTarget(const DAILY_LIQUIDITY_TARGET_TYPE targetType,
                  const double price,
                  const datetime identifiedAt,
                  const int identificationShift,
                  const MqlRates &decisionCandle,
                  const MqlRates &history[],
                  const int historyCount,
                  DailySweepObservation &observation,
                  CTradeLogger &logger)
     {
      if(price <= 0.0 || identifiedAt <= 0)
         return ReportError("invalid_liquidity_level",
                            StringFormat("symbol=%s; type=%s; price=%f; identified_at=%I64d",
                                         m_symbol, TargetTypeName(targetType),
                                         price, (long)identifiedAt), logger);
      if(identificationShift < 0 || identificationShift >= historyCount)
         return ReportError("invalid_target_identification_shift",
                            StringFormat("symbol=%s; type=%s; shift=%d; history_count=%d",
                                         m_symbol, TargetTypeName(targetType),
                                         identificationShift, historyCount), logger);

      bool highTarget = (targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH ||
                         targetType == DAILY_TARGET_SWING_HIGH);
      if(highTarget)
         DetectHighLevel(decisionCandle, price, observation);
      else
         DetectLowLevel(decisionCandle, price, observation);

      DailyLiquidityTarget target;
      target.price = price;
      target.targetType = targetType;
      target.sourceTimeframe = PERIOD_D1;
      target.identificationTimestamp = identifiedAt;
      target.reached = WasTargetReached(targetType, price, identificationShift,
                                        history, historyCount);
      target.untouched = !target.reached;
      target.wickBeyondAtDecision = observation.wickBeyond;
      target.closeBeyondAtDecision = observation.closeBeyond;
      target.wickOnlyAtDecision = observation.wickOnly;

      int size = ArraySize(m_targets);
      if(ArrayResize(m_targets, size + 1) != size + 1)
         return ReportError("target_storage_failed",
                            "Unable to allocate liquidity target storage.", logger);
      m_targets[size] = target;

      LogTargetEvent(target, 1, "liquidity_target_identified", logger);
      if(target.reached)
         LogTargetEvent(target, 2, "liquidity_target_reached", logger);
      if(observation.wickBeyond)
         LogTargetEvent(target, observation.wickOnly ? 4 : 3,
                        observation.wickOnly ? "liquidity_wick_only_sweep" :
                        "liquidity_wick_beyond", logger);
      if(observation.closeBeyond)
         LogTargetEvent(target, 5, "liquidity_candle_close_beyond", logger);
      return true;
     }

   DAILY_BIAS_DIRECTION SweepDirection() const
     {
      bool bullish = false;
      bool bearish = false;
      for(int i = 0; i < ArraySize(m_targets); i++)
        {
         const DailyLiquidityTarget target = m_targets[i];
         if(m_config.sweepDirectionRule == DAILY_SWEEP_WICK_REJECTION)
           {
            if(target.wickOnlyAtDecision)
              {
               if(target.targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH ||
                  target.targetType == DAILY_TARGET_SWING_HIGH)
                  bearish = true;
               else
                  bullish = true;
              }
           }
         else if(m_config.sweepDirectionRule == DAILY_SWEEP_CLOSE_CONTINUATION)
           {
            if(target.closeBeyondAtDecision)
              {
               if(target.targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH ||
                  target.targetType == DAILY_TARGET_SWING_HIGH)
                  bullish = true;
               else
                  bearish = true;
              }
           }
        }
      if(bullish && bearish)
         return DAILY_BIAS_NEUTRAL;
      if(bullish)
         return DAILY_BIAS_BULLISH;
      if(bearish)
         return DAILY_BIAS_BEARISH;
      return DAILY_BIAS_UNDETERMINED;
     }

   bool SelectTarget(const double currentClose, int &selectedIndex) const
     {
      selectedIndex = -1;
      if(m_config.dolPolicy == DAILY_DOL_UNSELECTED)
         return false;

      double bestDistance = DBL_MAX;
      datetime latestIdentification = 0;
      for(int i = 0; i < ArraySize(m_targets); i++)
        {
         DailyLiquidityTarget target = m_targets[i];
         if(!target.untouched)
            continue;

         bool matchesPolicy = false;
         if(m_config.dolPolicy == DAILY_DOL_PREVIOUS_DAY_HIGH)
            matchesPolicy = (target.targetType == DAILY_TARGET_PREVIOUS_DAY_HIGH);
         else if(m_config.dolPolicy == DAILY_DOL_PREVIOUS_DAY_LOW)
            matchesPolicy = (target.targetType == DAILY_TARGET_PREVIOUS_DAY_LOW);
         else if(m_config.dolPolicy == DAILY_DOL_LATEST_UNTOUCHED_SWING_HIGH)
            matchesPolicy = (target.targetType == DAILY_TARGET_SWING_HIGH);
         else if(m_config.dolPolicy == DAILY_DOL_LATEST_UNTOUCHED_SWING_LOW)
            matchesPolicy = (target.targetType == DAILY_TARGET_SWING_LOW);
         else if(m_config.dolPolicy == DAILY_DOL_NEAREST_UNTOUCHED_ABOVE)
            matchesPolicy = (target.price > currentClose + m_point * 0.5);
         else if(m_config.dolPolicy == DAILY_DOL_NEAREST_UNTOUCHED_BELOW)
            matchesPolicy = (target.price < currentClose - m_point * 0.5);

         if(!matchesPolicy)
            continue;

         if(m_config.dolPolicy == DAILY_DOL_LATEST_UNTOUCHED_SWING_HIGH ||
            m_config.dolPolicy == DAILY_DOL_LATEST_UNTOUCHED_SWING_LOW)
           {
            if(target.identificationTimestamp > latestIdentification)
              {
               latestIdentification = target.identificationTimestamp;
               selectedIndex = i;
              }
           }
         else
           {
            double distance = MathAbs(target.price - currentClose);
            if(distance < bestDistance)
              {
               bestDistance = distance;
               selectedIndex = i;
              }
           }
        }
      return (selectedIndex >= 0);
     }

   DAILY_BIAS_DIRECTION TargetDirection(const double currentClose,
                                        const int targetIndex) const
     {
      if(targetIndex < 0 || targetIndex >= ArraySize(m_targets))
         return DAILY_BIAS_UNDETERMINED;
      if(m_targets[targetIndex].price > currentClose + m_point * 0.5)
         return DAILY_BIAS_BULLISH;
      if(m_targets[targetIndex].price < currentClose - m_point * 0.5)
         return DAILY_BIAS_BEARISH;
      return DAILY_BIAS_NEUTRAL;
     }

   void AppendReason(string &reason, const string addition) const
     {
      if(StringLen(reason) > 0)
         reason += ";";
      reason += addition;
     }

   void AddEvidence(const DAILY_BIAS_DIRECTION evidence,
                    const string label,
                    int &bullishCount,
                    int &bearishCount,
                    bool &neutralEvidence,
                    string &reason) const
     {
      if(evidence == DAILY_BIAS_BULLISH)
        {
         bullishCount++;
         AppendReason(reason, label + "_bullish");
        }
      else if(evidence == DAILY_BIAS_BEARISH)
        {
         bearishCount++;
         AppendReason(reason, label + "_bearish");
        }
      else if(evidence == DAILY_BIAS_NEUTRAL)
        {
         neutralEvidence = true;
         AppendReason(reason, label + "_neutral_or_conflicting");
        }
      else
         AppendReason(reason, label + "_unavailable");
     }

   bool IsValidBiasConfiguration(const DailyBiasConfig &config) const
     {
      if(config.swingLeftBars < 1 || config.swingRightBars < 1 ||
         config.analysisBars < config.swingLeftBars + config.swingRightBars + 1 ||
         !MathIsValidNumber(config.sweepTolerancePoints) ||
         config.sweepTolerancePoints < 0.0 ||
         !MathIsValidNumber(config.minimumDisplacementBodyPoints) ||
         config.minimumDisplacementBodyPoints < 0.0 ||
         config.minimumDirectionalEvidence < 1 ||
         config.minimumDirectionalEvidence > 4 ||
         !IsValidDolPolicy(config.dolPolicy) ||
         !IsValidSweepRule(config.sweepDirectionRule))
         return false;
      if(config.useSweepEvidence &&
         config.sweepDirectionRule == DAILY_SWEEP_DIRECTION_UNSELECTED)
         return false;
      if(config.useTargetEvidence && config.dolPolicy == DAILY_DOL_UNSELECTED)
         return false;
      return (config.bosMethod == MARKET_BOS_UNSELECTED ||
              config.bosMethod == MARKET_BOS_CANDLE_CLOSE ||
              config.bosMethod == MARKET_BOS_CANDLE_WICK);
     }

public:
   CDailyBias()
     {
      m_symbol = "";
      m_configured = false;
      m_snapshotValid = false;
      m_point = 0.0;
      m_sweepTolerancePoints = 0.0;
      m_lastError = "";
      m_lastBiasLogTime = 0;
     }

   // Fill an explicit, conservative starting configuration for callers to edit.
   void SetDefaultConfig(DailyBiasConfig &config) const
     {
      config.swingLeftBars = 2;
      config.swingRightBars = 2;
      config.analysisBars = 100;
      config.bosMethod = MARKET_BOS_UNSELECTED;
      config.dolPolicy = DAILY_DOL_UNSELECTED;
      config.sweepDirectionRule = DAILY_SWEEP_DIRECTION_UNSELECTED;
      config.useStructureEvidence = true;
      config.useSweepEvidence = false;
      config.useDisplacementEvidence = false;
      config.useTargetEvidence = false;
      config.sweepTolerancePoints = 0.0;
      config.minimumDisplacementBodyPoints = 0.0;
      config.minimumDirectionalEvidence = 1;
     }

   // Configure an independent daily-bias state for the supplied symbol.
   bool Configure(const string symbol,
                  const DailyBiasConfig &config,
                  CTradeLogger &logger)
     {
      m_configured = false;
      m_snapshotValid = false;
      if(StringLen(symbol) == 0 || !IsValidBiasConfiguration(config))
        {
         logger.Log(EA_LOG_ERROR, "daily_bias", "invalid_configuration",
                    "Check symbol, swing window, analysis history, evidence threshold, BOS/DOL, and sweep settings.");
         return false;
        }

      long exists = 0;
      if(!SymbolInfoInteger(symbol, SYMBOL_EXIST, exists) || exists == 0 ||
         !SymbolSelect(symbol, true))
        {
         logger.Log(EA_LOG_ERROR, "daily_bias", "invalid_symbol",
                    StringFormat("Symbol does not exist or cannot be selected: %s", symbol));
         return false;
        }
      double point = 0.0;
      if(!SymbolInfoDouble(symbol, SYMBOL_POINT, point) || point <= 0.0)
        {
         logger.Log(EA_LOG_ERROR, "daily_bias", "invalid_symbol_point",
                    StringFormat("Could not read point size for %s.", symbol));
         return false;
        }

      m_symbol = symbol;
      m_config = config;
      m_point = point;
      m_sweepTolerancePoints = config.sweepTolerancePoints;
      if(!m_structureEngine.Configure(symbol, config.swingLeftBars,
                                      config.swingRightBars, config.bosMethod,
                                      logger))
         return false;

      m_configured = true;
      m_snapshotValid = false;
      m_lastError = "";
      m_lastBiasLogTime = 0;
      ArrayResize(m_targets, 0);
      ArrayResize(m_loggedEvents, 0);
      return true;
     }

   // Analyze a completed D1 candle and older broker D1 bars only.
   bool Analyze(CMarketDataManager &data,
                const int asOfShift,
                CTradeLogger &logger)
     {
      m_snapshotValid = false;
      ArrayResize(m_targets, 0);
      if(!m_configured)
         return ReportError("module_not_configured",
                            "Call Configure before daily analysis.", logger);
      if(data.Symbol() != m_symbol)
         return ReportError("symbol_mismatch",
                            StringFormat("configured=%s; data_manager=%s",
                                         m_symbol, data.Symbol()), logger);
      if(asOfShift < 0)
         return ReportError("invalid_as_of_shift",
                            StringFormat("as_of_shift=%d", asOfShift), logger);

      int historyRequired = asOfShift + m_config.analysisBars;
      int previousDayShift = asOfShift + 1;
      if(historyRequired < previousDayShift + 1)
         historyRequired = previousDayShift + 1;
      if(!data.IsHistoryAvailable(PERIOD_D1, historyRequired))
         return ReportError("insufficient_daily_history",
                            StringFormat("symbol=%s; required_completed=%d; analysis_bars=%d",
                                         m_symbol, historyRequired, m_config.analysisBars),
                            logger);

      MqlRates decisionCandle;
      MqlRates previousDayCandle;
      if(!data.GetCompletedCandle(PERIOD_D1, asOfShift, decisionCandle) ||
         !data.GetCompletedCandle(PERIOD_D1, previousDayShift, previousDayCandle))
         return ReportError("daily_reference_unavailable",
                            StringFormat("symbol=%s; decision_shift=%d; previous_day_shift=%d",
                                         m_symbol, asOfShift, previousDayShift), logger);

      MqlRates history[];
      if(!data.GetCompletedCandles(PERIOD_D1, asOfShift,
                                   m_config.analysisBars, history))
         return ReportError("daily_history_unavailable",
                            StringFormat("symbol=%s; start_shift=%d; count=%d",
                                         m_symbol, asOfShift, m_config.analysisBars), logger);

      MarketStructureSnapshot structureSnapshot;
      MarketSwing swings[];
      if(!m_structureEngine.Analyze(data, PERIOD_D1, asOfShift,
                                    m_config.analysisBars, structureSnapshot,
                                    swings, logger))
         return ReportError("daily_structure_unavailable",
                            StringFormat("symbol=%s; timeframe=D1; as_of_shift=%d",
                                         m_symbol, asOfShift), logger);

      m_snapshot.symbol = m_symbol;
      m_snapshot.decisionBarTime = decisionCandle.time;
      m_snapshot.direction = DAILY_BIAS_UNDETERMINED;
      m_snapshot.structure = structureSnapshot;
      m_snapshot.previousDayHigh = previousDayCandle.high;
      m_snapshot.previousDayLow = previousDayCandle.low;
      m_snapshot.previousDayRange = previousDayCandle.high - previousDayCandle.low;
      ResetSweep(m_snapshot.previousDayHighSweep);
      ResetSweep(m_snapshot.previousDayLowSweep);
      ResetSweep(m_snapshot.latestSwingHighSweep);
      ResetSweep(m_snapshot.latestSwingLowSweep);
      m_snapshot.structureEvidence = DAILY_BIAS_UNDETERMINED;
      m_snapshot.sweepEvidence = DAILY_BIAS_UNDETERMINED;
      m_snapshot.displacementEvidence = DAILY_BIAS_UNDETERMINED;
      m_snapshot.targetEvidence = DAILY_BIAS_UNDETERMINED;
      m_snapshot.displacementRuleApplied = false;
      m_snapshot.sweepInterpretation = DAILY_BIAS_UNDETERMINED;
      m_snapshot.displacementInterpretation = DAILY_BIAS_UNDETERMINED;
      m_snapshot.targetInterpretation = DAILY_BIAS_UNDETERMINED;
      m_snapshot.displacementBodyPoints =
         MathAbs(decisionCandle.close - decisionCandle.open) / m_point;
      m_snapshot.displacementThresholdPoints =
         m_config.minimumDisplacementBodyPoints;
      m_snapshot.sweepTolerancePoints = m_sweepTolerancePoints;
      m_snapshot.dolPolicy = m_config.dolPolicy;
      m_snapshot.sweepDirectionRule = m_config.sweepDirectionRule;
      m_snapshot.structureEvidenceEnabled = m_config.useStructureEvidence;
      m_snapshot.sweepInterpretationEnabled = m_config.useSweepEvidence;
      m_snapshot.displacementInterpretationEnabled =
         m_config.useDisplacementEvidence;
      m_snapshot.targetInterpretationEnabled = m_config.useTargetEvidence;
      m_snapshot.bullishEvidenceCount = 0;
      m_snapshot.bearishEvidenceCount = 0;
      m_snapshot.hasSelectedTarget = false;
      ResetTarget(m_snapshot.selectedTarget);
      m_snapshot.reason = "";

      if(!AddTarget(DAILY_TARGET_PREVIOUS_DAY_HIGH,
                    m_snapshot.previousDayHigh, decisionCandle.time, 0,
                    decisionCandle, history, ArraySize(history),
                    m_snapshot.previousDayHighSweep, logger) ||
         !AddTarget(DAILY_TARGET_PREVIOUS_DAY_LOW,
                    m_snapshot.previousDayLow, decisionCandle.time, 0,
                    decisionCandle, history, ArraySize(history),
                    m_snapshot.previousDayLowSweep, logger))
         return false;

      datetime latestSwingHighTime = 0;
      datetime latestSwingLowTime = 0;
      for(int i = 0; i < ArraySize(swings); i++)
        {
         bool isHigh = (swings[i].type == MARKET_SWING_HIGH);
         DAILY_LIQUIDITY_TARGET_TYPE type = isHigh ?
                                            DAILY_TARGET_SWING_HIGH :
                                            DAILY_TARGET_SWING_LOW;
         int confirmationIndex = swings[i].confirmationShift - asOfShift;
         DailySweepObservation observation;
         ResetSweep(observation);
         if(!AddTarget(type, swings[i].price, swings[i].confirmationBarTime,
                       confirmationIndex, decisionCandle, history,
                       ArraySize(history), observation, logger))
            return false;

         if(isHigh && swings[i].pivotTime >= latestSwingHighTime)
           {
            latestSwingHighTime = swings[i].pivotTime;
            m_snapshot.latestSwingHighSweep = observation;
           }
         if(!isHigh && swings[i].pivotTime >= latestSwingLowTime)
           {
            latestSwingLowTime = swings[i].pivotTime;
            m_snapshot.latestSwingLowSweep = observation;
           }
        }

      m_snapshot.structureEvidence = DAILY_BIAS_UNDETERMINED;
      if(m_config.useStructureEvidence)
        {
         if(structureSnapshot.trend == MARKET_TREND_BULLISH)
            m_snapshot.structureEvidence = DAILY_BIAS_BULLISH;
         else if(structureSnapshot.trend == MARKET_TREND_BEARISH)
            m_snapshot.structureEvidence = DAILY_BIAS_BEARISH;
         else if(structureSnapshot.trend == MARKET_TREND_RANGING)
            m_snapshot.structureEvidence = DAILY_BIAS_NEUTRAL;
        }

      if(m_config.useSweepEvidence)
        {
         m_snapshot.sweepEvidence = SweepDirection();
         m_snapshot.sweepInterpretation = m_snapshot.sweepEvidence;
        }

      if(m_config.useDisplacementEvidence &&
         m_snapshot.displacementBodyPoints >= m_config.minimumDisplacementBodyPoints &&
         decisionCandle.close != decisionCandle.open)
        {
         m_snapshot.displacementRuleApplied = true;
         if(decisionCandle.close > decisionCandle.open)
            m_snapshot.displacementEvidence = DAILY_BIAS_BULLISH;
         else if(decisionCandle.close < decisionCandle.open)
            m_snapshot.displacementEvidence = DAILY_BIAS_BEARISH;
         m_snapshot.displacementInterpretation = m_snapshot.displacementEvidence;
        }

      int selectedTargetIndex = -1;
      if(SelectTarget(decisionCandle.close, selectedTargetIndex))
        {
         m_snapshot.hasSelectedTarget = true;
         m_snapshot.selectedTarget = m_targets[selectedTargetIndex];
         m_snapshot.targetEvidence =
            TargetDirection(decisionCandle.close, selectedTargetIndex);
         m_snapshot.targetInterpretation = m_snapshot.targetEvidence;
         LogTargetEvent(m_snapshot.selectedTarget, 6,
                        "dol_target_selected", logger);
        }
      else if(m_config.dolPolicy != DAILY_DOL_UNSELECTED)
         AppendReason(m_snapshot.reason, "no_untouched_target_matches_policy");
      else
         AppendReason(m_snapshot.reason, "dol_policy_unselected");
      if(m_config.useTargetEvidence && !m_snapshot.hasSelectedTarget)
         m_snapshot.targetEvidence = DAILY_BIAS_UNDETERMINED;
      if(m_config.useTargetEvidence && !m_snapshot.hasSelectedTarget)
         m_snapshot.targetInterpretation = DAILY_BIAS_UNDETERMINED;

      int bullishCount = 0;
      int bearishCount = 0;
      bool neutralEvidence = false;
      string evidenceReasons = "";
      if(m_config.useStructureEvidence)
         AddEvidence(m_snapshot.structureEvidence, "structure", bullishCount,
                     bearishCount, neutralEvidence, evidenceReasons);
      if(m_config.useSweepEvidence)
         AddEvidence(m_snapshot.sweepEvidence, "sweep", bullishCount,
                     bearishCount, neutralEvidence, evidenceReasons);
      if(m_config.useDisplacementEvidence)
         AddEvidence(m_snapshot.displacementEvidence, "displacement",
                     bullishCount, bearishCount, neutralEvidence, evidenceReasons);
      if(m_config.useTargetEvidence)
         AddEvidence(m_snapshot.targetEvidence, "target", bullishCount,
                     bearishCount, neutralEvidence, evidenceReasons);

      m_snapshot.bullishEvidenceCount = bullishCount;
      m_snapshot.bearishEvidenceCount = bearishCount;
      if(bullishCount > 0 && bearishCount > 0)
        {
         m_snapshot.direction = DAILY_BIAS_NEUTRAL;
         AppendReason(evidenceReasons, "conflicting_directional_evidence");
        }
      else if(neutralEvidence)
        {
         m_snapshot.direction = DAILY_BIAS_NEUTRAL;
         AppendReason(evidenceReasons, "neutral_structure_or_evidence");
        }
      else if(bullishCount >= m_config.minimumDirectionalEvidence)
        {
         m_snapshot.direction = DAILY_BIAS_BULLISH;
         AppendReason(evidenceReasons, "bullish_evidence_threshold_met");
        }
      else if(bearishCount >= m_config.minimumDirectionalEvidence)
        {
         m_snapshot.direction = DAILY_BIAS_BEARISH;
         AppendReason(evidenceReasons, "bearish_evidence_threshold_met");
        }
      else
        {
         m_snapshot.direction = DAILY_BIAS_UNDETERMINED;
         AppendReason(evidenceReasons, "insufficient_directional_evidence");
        }

      if(StringLen(evidenceReasons) == 0)
         evidenceReasons = "no_directional_evidence_enabled";
      if(StringLen(m_snapshot.reason) > 0)
         m_snapshot.reason += ";";
      m_snapshot.reason += evidenceReasons;

      m_snapshotValid = true;
      m_lastError = "";
      if(m_lastBiasLogTime != m_snapshot.decisionBarTime)
        {
         logger.Log(EA_LOG_INFO, "daily_bias", "bias_decision",
                    StringFormat("symbol=%s; decision_bar=%s; bias=%s; structure=%s; sweep_interpretation=%s; displacement_interpretation=%s; target_interpretation=%s; body_points=%.2f; displacement_threshold_points=%.2f; body_rule_applied=%s; sweep_tolerance_points=%.2f; sweep_rule=%d; dol_policy=%d; structure_enabled=%s; sweep_enabled=%s; displacement_enabled=%s; target_enabled=%s; has_selected_target=%s; bull_count=%d; bear_count=%d; reason=%s",
                                 m_symbol,
                                 TimeToString(m_snapshot.decisionBarTime,
                                              TIME_DATE | TIME_MINUTES),
                                 DirectionName(m_snapshot.direction),
                                 DirectionName(m_snapshot.structureEvidence),
                                 DirectionName(m_snapshot.sweepEvidence),
                                 DirectionName(m_snapshot.displacementEvidence),
                                 DirectionName(m_snapshot.targetEvidence),
                                 m_snapshot.displacementBodyPoints,
                                 m_snapshot.displacementThresholdPoints,
                                 m_snapshot.displacementRuleApplied ? "true" : "false",
                                 m_sweepTolerancePoints,
                                 (int)m_config.sweepDirectionRule,
                                 (int)m_config.dolPolicy,
                                 m_config.useStructureEvidence ? "true" : "false",
                                 m_config.useSweepEvidence ? "true" : "false",
                                 m_config.useDisplacementEvidence ? "true" : "false",
                                 m_config.useTargetEvidence ? "true" : "false",
                                 m_snapshot.hasSelectedTarget ? "true" : "false",
                                 bullishCount, bearishCount, m_snapshot.reason));
         m_lastBiasLogTime = m_snapshot.decisionBarTime;
        }
      return true;
     }

   // Detect a wick and a close independently for a previous-day high.
   void DetectPreviousDayHighSweep(const MqlRates &candle,
                                   const double level,
                                   DailySweepObservation &observation) const
     {
      DetectHighLevel(candle, level, observation);
     }

   // Detect a wick and a close independently for a previous-day low.
   void DetectPreviousDayLowSweep(const MqlRates &candle,
                                  const double level,
                                  DailySweepObservation &observation) const
     {
      DetectLowLevel(candle, level, observation);
     }

   // Detect a wick and a close independently beyond a confirmed swing high.
   void DetectSwingHighSweep(const MqlRates &candle,
                             const double level,
                             DailySweepObservation &observation) const
     {
      DetectHighLevel(candle, level, observation);
     }

   // Detect a wick and a close independently beyond a confirmed swing low.
   void DetectSwingLowSweep(const MqlRates &candle,
                            const double level,
                            DailySweepObservation &observation) const
     {
      DetectLowLevel(candle, level, observation);
     }

   // Return the latest analyzed directional classification.
   DAILY_BIAS_DIRECTION GetDailyBias() const
     {
      if(!m_snapshotValid)
         return DAILY_BIAS_UNDETERMINED;
      return m_snapshot.direction;
     }

   // Copy identified previous-day and confirmed-swing liquidity references.
   bool GetLiquidityTargets(DailyLiquidityTarget &targets[]) const
     {
      if(!m_snapshotValid)
         return false;
      int count = ArraySize(m_targets);
      if(ArrayResize(targets, count) != count)
         return false;
      for(int i = 0; i < count; i++)
         targets[i] = m_targets[i];
      return true;
     }

   // Return the previous broker D1 bar's high, not a 24-hour calendar offset.
   bool GetPreviousDayHigh(double &value) const
     {
      if(!m_snapshotValid)
         return false;
      value = m_snapshot.previousDayHigh;
      return true;
     }

   // Return the previous broker D1 bar's low, not a 24-hour calendar offset.
   bool GetPreviousDayLow(double &value) const
     {
      if(!m_snapshotValid)
         return false;
      value = m_snapshot.previousDayLow;
      return true;
     }

   // Copy the transparent evidence and decision snapshot from the last analysis.
   bool GetBiasSnapshot(DailyBiasSnapshot &snapshot) const
     {
      if(!m_snapshotValid)
         return false;
      snapshot = m_snapshot;
      return true;
     }

   // One instance owns one symbol's structure, targets, and logging state.
   bool IsConfiguredFor(const string symbol) const
     {
      return (m_configured && m_symbol == symbol);
     }
  };

#endif
