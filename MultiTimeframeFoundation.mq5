#property strict
#property version   "1.00"
#property description "Analysis-only multi-timeframe EA foundation"

#include "Include\TradeLogger.mqh"
#include "Include\MarketBias.mqh"
#include "Include\MarketStructure.mqh"
#include "Include\DailyBias.mqh"
#include "Include\POIManager.mqh"
#include "Include\Mitigation.mqh"
#include "Include\Confirmation.mqh"
#include "Include\RiskManager.mqh"
#include "Include\TradeExecutor.mqh"
#include "Include\MultiTimeframeData.mqh"

input string InpTradingSymbol          = "";       // Blank uses the chart symbol
input double InpRiskPercent            = 1.0;
input int    InpMaxSpreadPoints        = 30;
input ulong  InpMagicNumber            = 20261223;
input int    InpMaxOpenPositions       = 1;
input string InpTradingSessions        = "00:00-23:59"; // HH:MM-HH:MM;HH:MM-HH:MM
input bool   InpEnableBuying            = true;
input bool   InpEnableSelling           = true;
input bool   InpEnableStrategyExecution = false;

const int REQUIRED_HISTORY_BARS = 100;

CTradeLogger       g_logger;
CMarketBias        g_marketBias;
CMarketStructure   g_marketStructure;
CDailyBias         g_dailyBias;
CPOIManager        g_poiManager;
CMitigation        g_mitigation;
CConfirmation      g_confirmation;
CRiskManager       g_riskManager;
CTradeExecutor     g_tradeExecutor;
CMarketDataManager g_marketData;

string g_tradingSymbol = "";
datetime g_lastAnalyzedDailyBar = 0;

bool IsValidTimeToken(const string token)
  {
   if(StringLen(token) != 5 || StringGetCharacter(token, 2) != ':')
      return false;

   for(int i = 0; i < StringLen(token); i++)
     {
      if(i == 2)
         continue;
      ushort character = StringGetCharacter(token, i);
      if(character < '0' || character > '9')
         return false;
     }

   int hour   = (int)StringToInteger(StringSubstr(token, 0, 2));
   int minute = (int)StringToInteger(StringSubstr(token, 3, 2));
   return (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59);
  }

bool IsValidSessionConfiguration(const string configuration)
  {
   string sessions[];
   int sessionCount = StringSplit(configuration, StringGetCharacter(";", 0), sessions);
   if(sessionCount < 1)
      return false;

   for(int i = 0; i < sessionCount; i++)
     {
      StringTrimLeft(sessions[i]);
      StringTrimRight(sessions[i]);
      string bounds[];
      if(StringSplit(sessions[i], StringGetCharacter("-", 0), bounds) != 2)
         return false;

      StringTrimLeft(bounds[0]);
      StringTrimRight(bounds[0]);
      StringTrimLeft(bounds[1]);
      StringTrimRight(bounds[1]);
      if(!IsValidTimeToken(bounds[0]) || !IsValidTimeToken(bounds[1]))
         return false;
     }
   return true;
  }

bool ValidateInputs()
  {
   bool valid = true;
   if(!g_riskManager.ValidateRiskPercent(InpRiskPercent))
     {
      g_logger.Log(EA_LOG_ERROR, "inputs", "invalid_risk_percent",
                   "Risk percentage must be greater than 0 and no greater than 100.");
      valid = false;
     }
   if(InpMaxSpreadPoints < 0)
     {
      g_logger.Log(EA_LOG_ERROR, "inputs", "invalid_max_spread",
                   "Maximum spread points cannot be negative.");
      valid = false;
     }
   if(InpMaxOpenPositions < 1)
     {
      g_logger.Log(EA_LOG_ERROR, "inputs", "invalid_max_positions",
                   "Maximum open positions must be at least 1.");
      valid = false;
     }
   if(!IsValidSessionConfiguration(InpTradingSessions))
     {
      g_logger.Log(EA_LOG_ERROR, "inputs", "invalid_trading_sessions",
                   "Use one or more HH:MM-HH:MM windows separated by semicolons.");
      valid = false;
     }

   g_tradingSymbol = InpTradingSymbol;
   StringTrimLeft(g_tradingSymbol);
   StringTrimRight(g_tradingSymbol);
   if(StringLen(g_tradingSymbol) == 0)
      g_tradingSymbol = _Symbol;
   if(!SymbolSelect(g_tradingSymbol, true))
     {
      g_logger.Log(EA_LOG_ERROR, "inputs", "symbol_unavailable",
                   StringFormat("Could not select symbol '%s'.", g_tradingSymbol));
      valid = false;
     }
   return valid;
  }

int OnInit()
  {
   g_logger.Log(EA_LOG_INFO, "lifecycle", "initializing", "Analysis-only mode.");
   if(!ValidateInputs())
      return INIT_PARAMETERS_INCORRECT;

   if(!g_marketData.Initialize(g_tradingSymbol, REQUIRED_HISTORY_BARS, g_logger))
     {
      g_logger.Log(EA_LOG_ERROR, "data", "initialization_failed",
                   "Could not initialize the multi-timeframe data manager.");
      return INIT_FAILED;
     }

   DailyBiasConfig dailyBiasConfig;
   g_dailyBias.SetDefaultConfig(dailyBiasConfig);
   dailyBiasConfig.analysisBars = REQUIRED_HISTORY_BARS;
   if(!g_dailyBias.Configure(g_tradingSymbol, dailyBiasConfig, g_logger))
     {
      g_logger.Log(EA_LOG_ERROR, "daily_bias", "initialization_failed",
                   "Could not configure the daily directional-bias engine.");
      return INIT_FAILED;
     }
   if(!EventSetTimer(1))
     {
      g_logger.Log(EA_LOG_ERROR, "lifecycle", "timer_start_failed",
                   StringFormat("error=%d", GetLastError()));
      return INIT_FAILED;
     }

   bool allStrategyModulesImplemented =
      g_marketBias.IsImplemented() &&
      g_marketStructure.IsImplemented() &&
      g_poiManager.IsImplemented() &&
      g_mitigation.IsImplemented() &&
      g_confirmation.IsImplemented();
   bool executionEnabled = g_tradeExecutor.CanExecute(
      InpEnableStrategyExecution, allStrategyModulesImplemented);
   if(InpEnableStrategyExecution && !executionEnabled)
      g_logger.Log(EA_LOG_WARNING, "execution", "execution_blocked",
                   "Strategy modules are not implemented; analysis-only mode remains enforced.");

   g_logger.Log(EA_LOG_INFO, "lifecycle", "initialized",
                StringFormat("symbol=%s; risk_percent=%.2f; max_spread_points=%d; magic=%I64u; max_positions=%d; sessions=%s; buying=%s; selling=%s; execution_enabled=%s",
                             g_tradingSymbol, InpRiskPercent, InpMaxSpreadPoints,
                             InpMagicNumber, InpMaxOpenPositions, InpTradingSessions,
                             InpEnableBuying ? "true" : "false",
                             InpEnableSelling ? "true" : "false",
                             executionEnabled ? "true" : "false"));
   return INIT_SUCCEEDED;
  }

void OnTimer()
  {
   g_marketData.Refresh(g_logger);
   datetime latestDailyBar = g_marketData.LatestClosedBarTime(PERIOD_D1);
   if(latestDailyBar > 0 && latestDailyBar != g_lastAnalyzedDailyBar)
     {
      if(g_dailyBias.Analyze(g_marketData, 0, g_logger))
         g_lastAnalyzedDailyBar = latestDailyBar;
     }
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_logger.Log(EA_LOG_INFO, "lifecycle", "deinitialized",
                StringFormat("reason=%d", reason));
  }
