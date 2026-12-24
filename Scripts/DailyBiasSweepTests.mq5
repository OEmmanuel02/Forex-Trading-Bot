#property strict
#property script_show_inputs
#property description "Controlled-candle tests for DailyBias sweep observations"

#include "..\Include\DailyBias.mqh"

void CheckResult(const bool condition, const string name, int &failures)
  {
   PrintFormat("ASSERT | %s | result=%s",
               name, condition ? "PASS" : "FAIL");
   if(!condition)
     {
      failures++;
     }
  }

int OnStart()
  {
   Print("DAILYBIAS TEST: OnStart entered successfully");

   CTradeLogger logger;
   Print("DAILYBIAS TEST: immediately before CDailyBias bias construction");
   CDailyBias bias;
   Print("DAILYBIAS TEST: immediately after CDailyBias bias construction");

   DailyBiasConfig config;
   int failures = 0;
   bias.SetDefaultConfig(config);
   config.sweepTolerancePoints = 2.0;

   Print("DAILYBIAS TEST: immediately before CDailyBias invalidBias construction");
   CDailyBias invalidBias;
   Print("DAILYBIAS TEST: immediately after CDailyBias invalidBias construction");

   DailyBiasConfig invalidConfig;
   invalidBias.SetDefaultConfig(invalidConfig);
   invalidConfig.sweepTolerancePoints = -1.0;

   Print("DAILYBIAS TEST: before first Configure() call (invalid tolerance case)");
   bool invalidConfigureResult = invalidBias.Configure(_Symbol, invalidConfig, logger);
   PrintFormat("DAILYBIAS TEST: after first Configure() call | result=%s",
               invalidConfigureResult ? "true" : "false");

   Print("DAILYBIAS TEST: before first test assertion");
   CheckResult(!invalidConfigureResult,
               "negative sweep tolerance is rejected", failures);

   Print("DAILYBIAS TEST: before valid Configure() call");
   bool configureResult = bias.Configure(_Symbol, config, logger);
   PrintFormat("DAILYBIAS TEST: after valid Configure() call | result=%s",
               configureResult ? "true" : "false");
   if(!configureResult)
     {
      PrintFormat("FAIL | configure sweep test for symbol %s", _Symbol);
      return 1;
     }

   double point = 0.0;
   if(!SymbolInfoDouble(_Symbol, SYMBOL_POINT, point) || point <= 0.0)
     {
      Print("FAIL | read symbol point size");
      return 2;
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

   PrintFormat("DAILYBIAS TEST: all tests finished | failures=%d", failures);
   return (failures == 0) ? 0 : 3;
  }
