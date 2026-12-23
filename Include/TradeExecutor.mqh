#ifndef TRADE_EXECUTOR_MQH
#define TRADE_EXECUTOR_MQH

class CTradeExecutor
  {
public:
   bool CanExecute(const bool explicitlyEnabled,
                   const bool allStrategyModulesImplemented) const
     {
      return (explicitlyEnabled && allStrategyModulesImplemented);
     }
  };

#endif
