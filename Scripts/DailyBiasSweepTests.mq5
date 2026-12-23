#property strict
#property script_show_inputs
#property description "Controlled-candle tests for DailyBias sweep observations"

#include "..\Include\DailyBias.mqh"

void CheckResult(const bool condition, const string name, int &failures)
  {
   if(condition)
      PrintFormat("PASS | %s", name);
   else
     {
      PrintFormat("FAIL | %s", name);
      failures++;
     }
  }

void OnStart()
  {
   CTradeLogger logger;
   CDailyBias bias;
   DailyBiasConfig config;
   int failures = 0;
   bias.SetDefaultConfig(config);
   config.sweepTolerancePoints = 2.0;

   CDailyBias invalidBias;
   DailyBiasConfig invalidConfig;
   invalidBias.SetDefaultConfig(invalidConfig);
   invalidConfig.sweepTolerancePoints = -1.0;
   CheckResult(!invalidBias.Configure(_Symbol, invalidConfig, logger),
               "negative sweep tolerance is rejected", failures);

   if(!bias.Configure(_Symbol, config, logger))
     {
      PrintFormat("FAIL | configure sweep test for symbol %s", _Symbol);
      return;
     }

   double point = 0.0;
   if(!SymbolInfoDouble(_Symbol, SYMBOL_POINT, point) || point <= 0.0)
     {
      Print("FAIL | read symbol point size");
      return;
     }

   double highLevel = 1.10000;
   double lowLevel = 1.09000;
   DailySweepObservation observation;
   MqlRates candle;

   candle.open = highLevel - 5.0 * point;
   candle.high = highLevel;
   candle.low = highLevel - 8.0 * point;
   candle.close = highLevel - 2.0 * point;
   bias.DetectPreviousDayHighSweep(candle, highLevel, observation);
   CheckResult(!observation.wickBeyond && !observation.closeBeyond &&
               !observation.wickOnly, "high touch is not penetration", failures);

   candle.high = highLevel + point;
   bias.DetectSwingHighSweep(candle, highLevel, observation);
   CheckResult(!observation.wickBeyond, "penetration within tolerance is ignored", failures);

   candle.high = highLevel + 2.0 * point;
   bias.DetectSwingHighSweep(candle, highLevel, observation);
   CheckResult(!observation.wickBeyond, "exact tolerance boundary is not penetration", failures);

   candle.high = highLevel + 3.0 * point;
   candle.close = highLevel - point;
   bias.DetectPreviousDayHighSweep(candle, highLevel, observation);
   CheckResult(observation.wickBeyond && !observation.closeBeyond &&
               observation.wickOnly, "high wick-only penetration", failures);

   candle.close = highLevel + point;
   bias.DetectSwingHighSweep(candle, highLevel, observation);
   CheckResult(observation.wickBeyond && observation.closeBeyond &&
               !observation.wickOnly, "high candle close beyond", failures);

   candle.open = lowLevel + 5.0 * point;
   candle.low = lowLevel;
   candle.high = lowLevel + 8.0 * point;
   candle.close = lowLevel + 2.0 * point;
   bias.DetectPreviousDayLowSweep(candle, lowLevel, observation);
   CheckResult(!observation.wickBeyond && !observation.closeBeyond &&
               !observation.wickOnly, "low touch is not penetration", failures);

   candle.low = lowLevel - point;
   bias.DetectSwingLowSweep(candle, lowLevel, observation);
   CheckResult(!observation.wickBeyond, "low penetration within tolerance is ignored", failures);

   candle.low = lowLevel - 2.0 * point;
   bias.DetectSwingLowSweep(candle, lowLevel, observation);
   CheckResult(!observation.wickBeyond, "low exact tolerance boundary is not penetration", failures);

   candle.low = lowLevel - 3.0 * point;
   candle.close = lowLevel + point;
   bias.DetectSwingLowSweep(candle, lowLevel, observation);
   CheckResult(observation.wickBeyond && !observation.closeBeyond &&
               observation.wickOnly, "low wick-only penetration", failures);

   candle.close = lowLevel - point;
   bias.DetectPreviousDayLowSweep(candle, lowLevel, observation);
   CheckResult(observation.wickBeyond && observation.closeBeyond &&
               !observation.wickOnly, "low candle close beyond", failures);

   PrintFormat("DailyBias sweep tests complete | failures=%d", failures);
  }
