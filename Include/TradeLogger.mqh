#ifndef TRADE_LOGGER_MQH
#define TRADE_LOGGER_MQH

enum EA_LOG_LEVEL
  {
   EA_LOG_INFO = 0,
   EA_LOG_WARNING,
   EA_LOG_ERROR
  };

class CTradeLogger
  {
private:
   string LevelName(const EA_LOG_LEVEL level)
     {
      switch(level)
        {
         case EA_LOG_WARNING: return "WARNING";
         case EA_LOG_ERROR:   return "ERROR";
         default:             return "INFO";
        }
     }

public:
   void Log(const EA_LOG_LEVEL level,
            const string component,
            const string eventName,
            const string details = "")
     {
      PrintFormat("%s | level=%s | component=%s | event=%s | details=%s",
                  TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
                  LevelName(level), component, eventName, details);
     }
  };

#endif
